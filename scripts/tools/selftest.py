#!/usr/bin/env python3
"""Receiver self-test (v2.17.0, Admin > Reception): ten seconds from each RTL-SDR with rtl_sdr,
then what the samples say.

    selftest.py status      the last result (JSON)
    selftest.py start       start a test in the background (JSON: ok, or error running|recording|pass|no_device)
    selftest.py run         the test itself (start runs it)
    selftest.py sweep       start a gain sweep in the background (v2.23.0; JSON like start)
    selftest.py run-sweep   the sweep itself

Gain sweep: per dongle, two seconds at each of the R820T's gain steps from 0 to 49.6 dB, tuned to
its band. At low gain the noise floor is the dongle's own (its converter's); once the antenna's
noise (sky, LNA) reaches the converter it rises dB for dB with the gain. The suggested gain is the
lowest step where the floor stands GAIN_RISE dB over the floor at 0 dB, so the dongle's own noise
costs well under 1 dB of signal-to-noise, and never a step where the samples clip or the level
comes within OVERLOAD_DBFS of full scale (strong signals would then mix and spread). A dongle whose
floor never rises that far (no LNA, a weak antenna) gets the highest gain that doesn't overload.
The result (with a ready sdr_gains line) is the sweep part of the same selftest.json.

Per dongle (its role from rtlsdr_list.py roles, tuned to its band: 70 cm 436.5 MHz, 2 m 145.9 MHz,
at its gain): samples received against expected (a dongle that drops samples or sends
none), the noise floor (dBFS), clipping (samples at the ends of the 8-bit range: the gain is too
high or a strong signal is near) and the strongest signals in the 2.4 MHz seen. The result goes to
$STATUS_DIR/selftest.json. A test is refused while that dongle records, a band scan runs, or a pass
of its starts within 3 minutes; a pass that starts anyway is not delayed (10 s per dongle).
"""
import json
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rtlsdr_list          # noqa: E402
import band_scan as bs      # roles(), conflicts(), recording(), running(), gain_for(), env()

RATE = 2400000
SECONDS = 10
STATUS = os.path.join(os.environ.get('IMAGE_OUTPUT', '/srv/images'), 'live')
OUT = os.path.join(STATUS, 'selftest.json')
TUNE = {'70cm': 436.5e6, '2m': 145.9e6, '2m+70cm': 436.5e6, 'geo': 1691.0e6}
# R820T steps. Not 0: rtl_sdr -g 0 means automatic gain, which made v2.23.0-v2.23.2's first step
# (the noise baseline) far too loud, so every rise came out low and the suggestions too high
GAINS = [0.9, 7.7, 14.4, 20.7, 25.4, 29.7, 33.8, 37.2, 40.2, 42.1, 44.5, 48.0, 49.6]
SWEEP_SECONDS = 2
GAIN_RISE = 6.0          # dB the floor must rise over the dongle's own noise
OVERLOAD_DBFS = -12.0    # the signal level a step must stay under (0 = full scale)
CLIP_MAX = 0.05          # % of samples at the ends of the 8-bit range


def write(obj):
    os.makedirs(STATUS, exist_ok=True)
    with open(OUT + '.tmp', 'w') as f:
        json.dump(obj, f)
    os.replace(OUT + '.tmp', OUT)


def read():
    try:
        with open(OUT) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def pid_alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except (OSError, ValueError, TypeError):
        return False


def analyse(raw, centre, s16=False):
    import numpy as np
    b = np.frombuffer(raw[:len(raw) // 4 * 4], '<i2') if s16 else np.frombuffer(raw, dtype=np.uint8)
    n = len(b) // 2
    out = {'samples': int(n), 'expected': RATE * SECONDS}
    if n < 65536:
        return out
    if s16:                                       # an SDRplay (v1.25.0)
        clip = float(np.mean((b <= -32700) | (b >= 32700)))
        iq = b[:2 * n].astype(np.float32) / 32768.0
    else:
        clip = float(np.mean((b == 0) | (b == 255)))
        iq = (b[:2 * n].astype(np.float32) - 127.4) / 128.0
    x = iq[0::2] + 1j * iq[1::2]
    nfft, segs = 4096, min(400, n // 4096)
    win = np.hanning(nfft).astype(np.float32)
    step = max(1, (n - nfft) // segs)
    psd = np.zeros(nfft)
    for k in range(segs):
        seg = x[k * step:k * step + nfft] * win
        psd += np.abs(np.fft.fftshift(np.fft.fft(seg))) ** 2
    psd = 10 * np.log10(psd / segs / (win ** 2).sum() + 1e-20)
    psd[nfft // 2 - 3:nfft // 2 + 4] = np.median(psd)          # the DC spike
    edge = nfft // 20                                         # the filter's roll-off at the edges
    inner = psd[edge:-edge]
    floor = float(np.median(inner))
    f = centre + (np.arange(nfft) - nfft / 2) * RATE / nfft
    peaks, i = [], edge
    while i < nfft - edge:
        if psd[i] > floor + 12:
            j = i
            while j < nfft - edge and psd[j] > floor + 6:
                j += 1
            k = i + int(np.argmax(psd[i:j]))
            peaks.append([round(f[k] / 1e6, 3), round(float(psd[k] - floor), 1)])
            i = j
        i += 1
    peaks.sort(key=lambda p: -p[1])
    out.update(noise_dbfs=round(floor, 1), clip_pct=round(100 * clip, 3),
               level_dbfs=round(float(10 * np.log10(np.mean(np.abs(x) ** 2) + 1e-20)), 1),
               peaks=peaks[:6], centre_mhz=round(centre / 1e6, 3))
    return out


def verdict(r):
    notes = []
    if r.get('samples', 0) == 0:
        return 'bad', ['no_samples']
    if r['samples'] < 0.9 * r['expected']:
        notes.append('dropped')
    if r.get('clip_pct', 0) > 0.5:
        notes.append('clipping')
    elif r.get('level_dbfs', -99) < (-75 if r.get('sdrplay') else -45):      # 14 bits reach deeper than 8
        notes.append('low_level')
    if any(p[1] > 30 for p in r.get('peaks', [])):
        notes.append('strong_signal')
    return ('bad' if 'dropped' in notes else 'warn' if notes else 'ok'), notes


def test_one(dev):
    role = dev.get('role', 'spare')
    centre = TUNE.get(role, TUNE.get(role.split('+')[-1], 137.5e6))
    gain = bs.gain_for(role, dev.get('index'))
    r = {'index': int(dev.get('index', 0)), 'serial': dev.get('serial', ''), 'name': (dev.get('model') or dev.get('maker') or 'RTL-SDR').strip(),
         'role': role, 'gain': gain}
    if bs.recording(role):
        r.update(result='skip', notes=['recording'])
        return r
    if bs.conflicts(role, int(time.time()), int(time.time()) + 180):
        r.update(result='skip', notes=['pass'])
        return r
    sdrplay = dev.get('maker') == 'SDRplay'
    if sdrplay:
        r['sdrplay'] = True
    try:
        band = '2m' if centre < 300e6 else '70cm'
        cmd = rtlsdr_list.recorder(r['index'], r['serial'], 'sdrplay' if sdrplay else 'rtlsdr', RATE, centre, gain, RATE * SECONDS,
                                   socket=rtlsdr_list.antenna(bs.env('SDRPLAY_ANTENNAS'), band))
        p = subprocess.run(['timeout', str(SECONDS + 15)] + cmd, capture_output=True, timeout=SECONDS + 30)
        raw, err = p.stdout, p.stderr.decode('utf-8', 'replace')
    except (OSError, subprocess.SubprocessError) as e:
        raw, err = b'', str(e)
    r.update(analyse(raw, centre, sdrplay))
    r['result'], r['notes'] = verdict(r)
    if r['result'] == 'bad':
        r['error'] = ' '.join(l for l in err.splitlines() if l.strip())[-300:]
    return r


def run():
    devs = bs.roles()
    state = {'running': True, 'pid': os.getpid(), 'started': int(time.time()), 'devices': []}
    if (read() or {}).get('sweep'):
        state['sweep'] = read()['sweep']          # the last gain sweep stays
    write(state)
    for d in devs:
        state['devices'].append(test_one(d))
        write(state)
    state.update(running=False, made=int(time.time()))
    write(state)
    bs.log('Receiver self-test: ' + '; '.join('#%d %s %s' % (d['index'], d['role'], d['result'] + (' (' + ', '.join(d['notes']) + ')' if d.get('notes') else ''))
                                              for d in state['devices']) or 'no RTL-SDR found')


def sweep_one(dev):
    """The gain sweep of one dongle: a row per gain step, and the gain suggested."""
    role = dev.get('role', 'spare')
    centre = TUNE.get(role, TUNE.get(role.split('+')[-1], 137.5e6))
    r = {'index': int(dev.get('index', 0)), 'serial': dev.get('serial', ''), 'role': role,
         'name': (dev.get('model') or dev.get('maker') or 'RTL-SDR').strip(), 'centre_mhz': round(centre / 1e6, 3),
         'now': bs.gain_for(role, dev.get('index')), 'steps': []}
    if bs.recording(role):
        r.update(result='skip', notes=['recording'])
        return r
    if bs.conflicts(role, int(time.time()), int(time.time()) + 120):
        r.update(result='skip', notes=['pass'])
        return r
    global SECONDS
    SECONDS = SWEEP_SECONDS
    for g in GAINS:
        try:
            p = subprocess.run(['timeout', str(SWEEP_SECONDS + 15), 'rtl_sdr', '-d', str(r['index']), '-f', str(int(centre)),
                                '-s', str(RATE), '-g', str(g), '-n', str(RATE * SWEEP_SECONDS), '-'],
                               capture_output=True, timeout=SWEEP_SECONDS + 30)
            raw = p.stdout
        except (OSError, subprocess.SubprocessError):
            raw = b''
        a = analyse(raw, centre)
        if 'noise_dbfs' not in a:
            r.update(result='bad', notes=['no_samples'])
            return r
        r['steps'].append({'gain': g, 'noise': a['noise_dbfs'], 'level': a['level_dbfs'], 'clip': a['clip_pct'],
                           'peaks': len(a.get('peaks', [])), 'top': a['peaks'][0][1] if a.get('peaks') else 0})
    s = r['steps']
    base = s[0]['noise']
    for x in s:
        x['rise'] = round(x['noise'] - base, 1)
        x['over'] = x['clip'] > CLIP_MAX or x['level'] > OVERLOAD_DBFS
    ok = [x for x in s if not x['over']]
    notes = []
    if not ok:
        best, notes = s[0], ['overload_all']
    else:
        top = max(x['gain'] for x in ok)
        good = [x for x in ok if x['rise'] >= GAIN_RISE and x['gain'] <= top]
        if good:
            best = good[0]
        else:
            best = [x for x in ok if x['gain'] == top][0]
            notes.append('weak')
        if any(x['over'] for x in s):
            notes.append('overload_high')
    r.update(result='ok', best=best['gain'], best_rise=best['rise'], notes=notes)
    return r


def sweep_line(devs):
    """The sdr_gains line for the sweep's suggestions: roles (2m, 70cm) for the station's
    dongles, the serial for the others."""
    parts = []
    for d in devs:
        if d.get('result') != 'ok':
            continue
        role = d['role'].split('+')[0]
        key = {'meteor': 'meteor', '2m': '2m', '70cm': '70cm', 'geo': 'lrit'}.get(role) or d.get('serial') or str(d['index'])
        if d['role'] == '2m+70cm':      # one dongle for both bands: named by its serial
            key = d.get('serial') or str(d['index'])
        g = d['best']
        parts.append('%s=%s' % (key, 'max' if g >= 49.6 else ('%g' % g)))
    return ' '.join(parts)


def run_sweep():
    devs = bs.scannable()
    cur = read() or {}
    sw = {'running': True, 'pid': os.getpid(), 'started': int(time.time()), 'devices': []}
    cur['sweep'] = sw
    write(cur)
    for d in devs:
        sw['devices'].append(sweep_one(d))
        cur = read() or {}
        cur['sweep'] = sw
        write(cur)
    sw.update(running=False, made=int(time.time()), line=sweep_line(sw['devices']))
    cur = read() or {}
    cur['sweep'] = sw
    write(cur)
    bs.log('Gain sweep: ' + ('; '.join('#%d %s %s' % (d['index'], d['role'], ('best %g dB' % d['best']) if d.get('result') == 'ok'
                                                                       else d.get('result', '?')) for d in sw['devices'])
                             or 'no RTL-SDR found') + (' - suggested sdr_gains: ' + sw['line'] if sw['line'] else ''))


def start_sweep():
    cur = read() or {}
    for part in (cur, cur.get('sweep') or {}):
        if part.get('running') and pid_alive(part.get('pid')):
            bs.out({'ok': False, 'error': 'running'})
    if bs.running():
        bs.out({'ok': False, 'error': 'scan'})
    if not bs.scannable():
        bs.out({'ok': False, 'error': 'no_device'})
    bs.stop_meter()
    subprocess.Popen([sys.executable, os.path.abspath(__file__), 'run-sweep'], start_new_session=True,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    bs.out({'ok': True})


def start():
    cur = read() or {}
    for part in (cur, cur.get('sweep') or {}):
        if part.get('running') and pid_alive(part.get('pid')):
            bs.out({'ok': False, 'error': 'running'})
    if bs.running():
        bs.out({'ok': False, 'error': 'scan'})
    if not bs.roles():
        bs.out({'ok': False, 'error': 'no_device'})
    bs.stop_meter()
    subprocess.Popen([sys.executable, os.path.abspath(__file__), 'run'], start_new_session=True,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    bs.out({'ok': True})


if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else ''
    if cmd == 'status':
        cur = read() or {}
        if cur.get('running') and not pid_alive(cur.get('pid')):
            cur['running'] = False
        sw = cur.get('sweep')
        if isinstance(sw, dict) and sw.get('running') and not pid_alive(sw.get('pid')):
            sw['running'] = False
        bs.out(cur)
    elif cmd == 'start':
        start()
    elif cmd == 'run':
        run()
    elif cmd == 'sweep':
        start_sweep()
    elif cmd == 'run-sweep':
        run_sweep()
    else:
        print(__doc__.strip())
        sys.exit(2)
