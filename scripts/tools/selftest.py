#!/usr/bin/env python3
"""Receiver self-test (v2.17.0, Admin > Reception): ten seconds from each RTL-SDR with rtl_sdr,
then what the samples say.

    selftest.py status      the last result (JSON)
    selftest.py start       start a test in the background (JSON: ok, or error running|recording|pass|no_device)
    selftest.py run         the test itself (start runs it)

Per dongle (its role from rtlsdr_list.py roles, tuned to its band: Meteor 137.5 MHz, ISS/70 cm
436.5 MHz, at its gain): samples received against expected (a dongle that drops samples or sends
none), the noise floor (dBFS), clipping (samples at the ends of the 8-bit range: the gain is too
high or a strong signal is near) and the strongest signals in the 2.4 MHz seen. The result goes to
$STATUS_DIR/selftest.json. A test is refused while that dongle records, a band scan runs, or a pass
of its starts within 3 minutes; a pass that starts anyway is not delayed (10 s per dongle).
"""
import datetime
import json
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import band_scan as bs      # roles(), conflicts(), recording(), running(), gain_for(), env()

RATE = 2400000
SECONDS = 10
STATUS = os.path.join(os.environ.get('IMAGE_OUTPUT', '/srv/images'), 'live')
OUT = os.path.join(STATUS, 'selftest.json')
TUNE = {'iss': 436.5e6}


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


def analyse(raw, centre):
    import numpy as np
    b = np.frombuffer(raw, dtype=np.uint8)
    n = len(b) // 2
    out = {'samples': int(n), 'expected': RATE * SECONDS}
    if n < 65536:
        return out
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
    elif r.get('level_dbfs', -99) < -45:
        notes.append('low_level')
    if any(p[1] > 30 for p in r.get('peaks', [])):
        notes.append('strong_signal')
    return ('bad' if 'dropped' in notes else 'warn' if notes else 'ok'), notes


def test_one(dev):
    role = dev.get('role', 'spare')
    centre = TUNE.get(role, 137.5e6)
    gain = bs.gain_for(role)
    r = {'index': int(dev.get('index', 0)), 'serial': dev.get('serial', ''), 'name': (dev.get('model') or dev.get('maker') or 'RTL-SDR').strip(),
         'role': role, 'gain': gain}
    if bs.recording(role):
        r.update(result='skip', notes=['recording'])
        return r
    if bs.conflicts(role, int(time.time()), int(time.time()) + 180):
        r.update(result='skip', notes=['pass'])
        return r
    try:
        p = subprocess.run(['timeout', str(SECONDS + 15), 'rtl_sdr', '-d', str(r['index']), '-f', str(int(centre)), '-s', str(RATE),
                            '-g', str(gain), '-n', str(RATE * SECONDS), '-'], capture_output=True, timeout=SECONDS + 30)
        raw, err = p.stdout, p.stderr.decode('utf-8', 'replace')
    except (OSError, subprocess.SubprocessError) as e:
        raw, err = b'', str(e)
    r.update(analyse(raw, centre))
    r['result'], r['notes'] = verdict(r)
    if r['result'] == 'bad':
        r['error'] = ' '.join(l for l in err.splitlines() if l.strip())[-300:]
    return r


def run():
    devs = bs.roles()
    state = {'running': True, 'pid': os.getpid(), 'started': int(time.time()), 'devices': []}
    write(state)
    for d in devs:
        state['devices'].append(test_one(d))
        write(state)
    state.update(running=False, made=int(time.time()))
    write(state)
    bs.log('Receiver self-test: ' + '; '.join('#%d %s %s' % (d['index'], d['role'], d['result'] + (' (' + ', '.join(d['notes']) + ')' if d.get('notes') else ''))
                                              for d in state['devices']) or 'no RTL-SDR found')


def start():
    cur = read()
    if cur and cur.get('running') and pid_alive(cur.get('pid')):
        bs.out({'ok': False, 'error': 'running'})
    if bs.running():
        bs.out({'ok': False, 'error': 'scan'})
    if not bs.roles():
        bs.out({'ok': False, 'error': 'no_device'})
    subprocess.Popen([sys.executable, os.path.abspath(__file__), 'run'], start_new_session=True,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    bs.out({'ok': True})


if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else ''
    if cmd == 'status':
        cur = read() or {}
        if cur.get('running') and not pid_alive(cur.get('pid')):
            cur['running'] = False
        bs.out(cur)
    elif cmd == 'start':
        start()
    elif cmd == 'run':
        run()
    else:
        print(__doc__.strip())
        sys.exit(2)
