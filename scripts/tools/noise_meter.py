#!/usr/bin/env python3
"""The interference meter (Admin > Interference, v1.22.0): how strong a band's steady lines are, once
a second, so the thing that makes them is found by unplugging one thing after another.

    noise_meter.py status             the bands that can be measured and the run so far (JSON)
    noise_meter.py start  < JSON      {"band": "2m|70cm"}
    noise_meter.py stop
    noise_meter.py yield INDEX        a pass needs that RTL-SDR (common.sh band_scan_yield)

It records with the band's own RTL-SDR, antenna and gain, Raspberry-SatWX's shared one too: the
recording is announced in ~/.ground-station/holds like a pass's, so Raspberry-AeroLink lets go of the
dongle and Raspberry-SatWX can stop it. It ends by itself after MINUTES, or before the next pass.
live/noise-meter.json is rewritten once a second while it runs (see measure())."""
import json
import os
import signal
import subprocess
import sys
import time

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import band_scan as bs
import ham_sats
import interference
import rtlsdr_list
import shared_passes

MINUTES = 15
RATE = 2400000
BINS = 8192
BEFORE = 60                     # s: free again this long before a pass
BEFORE_METEOR = 150             # Raspberry-SatWX's passes; Raspberry-AeroLink keeps two minutes too
SHORTEST = 60                   # s: not worth starting for less
SHARED = os.path.expanduser('~/.ground-station')
STATE = os.path.join(bs.HOME, 'tmp', 'noise-meter.json')
LIVE = os.path.join(bs.IMAGE_OUTPUT, 'live', 'noise-meter.json')
TOOLS = os.path.dirname(os.path.abspath(__file__))
DRAWN = 400                     # points of the spectrum the page draws


def tool(*args):
    try:
        return subprocess.run([sys.executable, os.path.join(TOOLS, 'rtlsdr_list.py')] + [str(a) for a in args],
                              capture_output=True, text=True, timeout=20).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ''


def dongle(band):
    """(index, serial, shared) of the RTL-SDR that records the band, or None (common.sh band_sdr)."""
    meteor = bs.satwx_meteor()
    got = tool('band', band, bs.env('SDR_70CM_DEVICE'), bs.env('SDR_2M_DEVICE'), meteor or '0',
               'rtlsdr' if meteor else 'none').split()
    if len(got) != 2 or got[1] == 'none' or not got[0].isdigit():
        return None
    return int(got[0]), tool('at', got[0]), got[1] == 'shared'


def load(path):
    try:
        with open(path) as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def next_use(serial, shared, now):
    """(epoch the dongle must be free, "SAT hh:mm") for the next pass on it, or (None, '')."""
    found = []
    try:
        import sqlite3
        con = sqlite3.connect('file:' + bs.DB + '?mode=ro', uri=True, timeout=5)
        rows = con.execute("SELECT sat_name, pass_start, plan FROM predict_passes WHERE (is_active = 1 OR is_active IS NULL) "
                           "AND pass_end > ? AND pass_start < ? AND sat_name NOT LIKE 'METEOR%'", (now, now + 86400)).fetchall()
        con.close()
        for sat, start, plan in rows:
            used = shared_passes.serials(plan)
            if used is None or not serial or serial in used:
                found.append((int(start) - BEFORE, int(start), sat))
    except Exception:
        pass
    if shared:
        d = load(os.path.join(SHARED, 'satwx-passes.json'))
        for p in d.get('passes') or []:
            if p.get('end', p.get('start', 0)) > now and p.get('start'):
                found.append((int(p['start']) - BEFORE_METEOR, int(p['start']), str(p.get('sat') or 'Meteor')))
    if not found:
        return None, ''
    free, start, sat = min(found)
    return free, '{} {}'.format(sat, time.strftime('%H:%M', time.localtime(start)))


def channels():
    """[(sat, kind, MHz)] of the satellites this station records."""
    return [(s, d['kind'], d['mhz']) for s in ham_sats.enabled(bs.env('SATELLITES')) for d in ham_sats.SATS[s]['down']]


def centre(band, chans):
    """Where to tune: as many of the band's downlinks as possible inside, none in the middle, where the
    dongle has its own spike."""
    mhz = sorted({m for _, _, m in chans if ham_sats.band_of_mhz(m) == band})
    if not mhz:
        return 145.9 if band == '2m' else 436.5
    best = None
    lo, hi = mhz[0] - 1.0, mhz[-1] + 1.0
    for i in range(int((hi - lo) / 0.01) + 1):
        c = lo + i * 0.01
        inside = [m for m in mhz if abs(m - c) < RATE / 1e6 * 0.45]
        clear = all(abs(m - c) > 0.03 for m in inside)
        key = (len(inside) if clear else 0, -abs(c - (mhz[0] + mhz[-1]) / 2))
        if best is None or key > best[0]:
            best = (key, c)
    return round(best[1], 3)


def alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except (OSError, ValueError, TypeError):
        return False


def running():
    st = load(STATE)
    return st if st and alive(st.get('runner')) else None


def write(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = '{}.{}.part'.format(path, os.getpid())
    with open(tmp, 'w') as f:
        json.dump(obj, f)
    os.chmod(tmp, 0o644)
    os.replace(tmp, path)


def status():
    now, bands = time.time(), []
    for b in ('2m', '70cm'):
        d = dongle(b)
        if d:
            free, who = next_use(d[1], d[2], now)
            bands.append({'band': b, 'index': d[0], 'serial': d[1], 'shared': d[2], 'next': who,
                          'left': None if free is None else max(0, int(free - now))})
    bs.out({'ok': True, 'bands': bands, 'running': bool(running())})


def recording(index):
    """A pass records with this dongle now (receive_sat.sh's marks)."""
    import glob
    for m in glob.glob(os.path.join(bs.HOME, 'tmp', 'sat-sdr-*')):
        try:
            with open(m) as f:
                i = f.read().split()[0]
            if i == str(index) and alive(os.path.basename(m).split('-')[2]):
                return True
        except (OSError, IndexError):
            pass
    return False


def start():
    try:
        band = json.loads(sys.stdin.read() or '{}').get('band')
    except (ValueError, AttributeError):
        band = None
    if band not in ('2m', '70cm'):
        bs.out({'ok': False, 'error': 'bad_request'}, 1)
    if bs.running():
        bs.out({'ok': False, 'error': 'scan'}, 2)
    halt()
    d = dongle(band)
    if not d:
        bs.out({'ok': False, 'error': 'no_device'}, 1)
    index, serial, shared = d
    if recording(index):
        bs.out({'ok': False, 'error': 'recording'}, 2)
    now = time.time()
    free, who = next_use(serial, shared, now)
    ends = now + MINUTES * 60
    if free is not None and free < ends:
        ends = free
    if ends - now < SHORTEST:
        bs.out({'ok': False, 'error': 'pass', 'pass': who}, 2)
    chans = channels()
    info = {'band': band, 'index': index, 'serial': serial, 'shared': shared, 'started': int(now), 'ends': int(ends),
            'pass': who if free is not None and ends == free else '', 'centre': centre(band, chans),
            'gain': gain(band, index, shared)}
    # it goes on after this command (and the web request) ends
    with open(bs.env('DOWNLINK_LOG', os.devnull), 'a') as log:
        p = subprocess.Popen([sys.executable, os.path.abspath(__file__), 'run', json.dumps(info)], stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=log, start_new_session=True)
    write(STATE, dict(info, runner=p.pid))
    write(LIVE, dict(info, state='waiting', t=time.time()))
    bs.out({'ok': True})


def gain(band, index, shared):
    """The gain the passes use on this band. Not 0: with automatic gain the noise moves by itself."""
    g = ''
    if bs.env('SDR_GAINS'):
        meteor = bs.satwx_meteor()
        g = tool('gain', bs.env('SDR_GAINS'), index, bs.env('SDR_70CM_DEVICE'), bs.env('SDR_2M_DEVICE'), meteor or '0',
                 'rtlsdr' if meteor else 'none', band)
    try:
        v = float(g or bs.env('DEFAULT_GAIN', '40'))
    except ValueError:
        v = 40.0
    return '%g' % (v if v > 0 else 40.0)


def spectrum(raw, win, s16=False):
    """One second's mean spectrum in dB, the lowest frequency first."""
    if s16:                                    # an SDRplay (v1.25.0), at the scale of 8 bits
        x = np.frombuffer(raw, '<i2').astype(np.float32) / 256
    else:
        x = np.frombuffer(raw, np.uint8).astype(np.float32) - 127.5
    z = (x[0::2] + 1j * x[1::2])[:len(x) // 2 // BINS * BINS].reshape(-1, BINS)[::2]
    p = np.zeros(BINS)
    for i in range(0, len(z), 32):
        f = np.fft.fft(z[i:i + 32] * win, axis=1)
        p += (f.real ** 2 + f.imag ** 2).sum(axis=0)
    return np.fft.fftshift(10 * np.log10(p / max(1, len(z)) / BINS + 1e-9))


def measure(db, centre_mhz, band, chans):
    """{level: the band's lines (interference.band_level), lines: how many, floor: the noise itself in
    dB (only its changes mean something), spec: the band in DRAWN points, dB over the noise,
    near: [[sat, MHz, dB, line MHz], ...] the line inside each downlink's channel}"""
    rel = interference.relative(db)
    near = []
    for sat, kind, mhz in chans:
        if ham_sats.band_of_mhz(mhz) == band:
            r = interference.near(rel, centre_mhz * 1e6, RATE, mhz)
            if r:
                near.append([sat, mhz, round(r[0], 1), round(r[1], 4)])
    n = len(rel)
    cut = rel[int(n * interference.EDGE):n - int(n * interference.EDGE)]
    return {'level': round(interference.band_level(rel), 1), 'lines': interference.count_lines(rel),
            'floor': round(float(np.median(db)), 1), 'near': near,
            'spec': [round(float(p.max()), 1) for p in np.array_split(cut, DRAWN)]}


def run(info):
    """The detached part: waits for the dongle, then a measurement a second until the end."""
    hold = os.path.join(SHARED, 'holds', str(os.getpid()))
    chans, proc, why = channels(), None, 'error'
    stopped = []

    def end(*_):                               # the recorder too, in case no samples come
        stopped.append(1)
        if proc:
            proc.terminate()
    signal.signal(signal.SIGTERM, end)
    last = {}
    half = RATE * (1 - 2 * interference.EDGE) / 2e6
    base = dict(info, lo=round(info['centre'] - half, 3), hi=round(info['centre'] + half, 3))
    try:
        os.makedirs(os.path.dirname(hold), exist_ok=True)
        with open(hold, 'w') as f:
            f.write('{} {}\n'.format(info['index'], info['serial']))
        until = time.time() + 40
        while tool('holders', info['index']) and time.time() < until and not stopped:
            write(LIVE, dict(base, state='waiting', t=time.time()))
            time.sleep(1)
        if tool('holders', info['index']) and not stopped:
            why = 'busy'
            return
        kind = tool('kind', info['index'])
        size = 4 if kind == 'sdrplay' else 2   # bytes a sample
        cmd = rtlsdr_list.recorder(
            info['index'], info['serial'], kind, RATE, info['centre'] * 1e6, info['gain'],
            bias=not info['shared'] and bs.env('BIAS_TEE_2M' if info['band'] == '2m' else 'BIAS_TEE_70CM') == 'true',
            socket=rtlsdr_list.antenna(bs.env('SDRPLAY_ANTENNAS'), info['band']))
        if not stopped:
            proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            bs.log('Interference meter: {} on {} #{} at {} MHz'.format(info['band'], 'SDRplay' if size == 4 else 'RTL-SDR', info['index'], info['centre']))
        win = np.hanning(BINS).astype(np.float32)
        first = True
        while proc and not stopped:
            if time.time() >= info['ends']:
                why = 'pass' if info['pass'] else 'time'
                break
            raw = proc.stdout.read(RATE * size)
            if stopped:
                break
            if len(raw) < RATE * size:            # rtl_sdr ended: Raspberry-SatWX took it, or no dongle
                why = 'taken' if not first else 'error'
                break
            if first:                          # the tuner settles in the first second
                first = False
                continue
            last = dict(base, state='on', t=round(time.time(), 1), **measure(spectrum(raw, win, size == 4), info['centre'], info['band'], chans))
            write(LIVE, last)
        if stopped:
            why = load(STATE).get('stop') or 'stopped'
    finally:
        if proc:
            proc.terminate()
            try:
                proc.wait(5)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        for f in (hold, STATE):
            try:
                os.remove(f)
            except OSError:
                pass
        write(LIVE, dict(last or base, state='ended', why=why, t=time.time()))
        bs.log('Interference meter ended ({}){}'.format(why, ', level {} dB'.format(last['level']) if last else ''))


def halt(why='stopped', index=None):
    """Stops a run and waits until its RTL-SDR is free."""
    st = running()
    if not st or (index is not None and str(st.get('index')) != str(index)):
        return False
    write(STATE, dict(st, stop=why))
    try:
        os.kill(int(st['runner']), signal.SIGTERM)
    except OSError:
        pass
    for _ in range(50):
        if not running():
            break
        time.sleep(0.2)
    return True


def main():
    act = sys.argv[1] if len(sys.argv) > 1 else ''
    if act == 'status':
        status()
    elif act == 'start':
        start()
    elif act == 'stop':
        bs.out({'ok': True, 'stopped': halt()})
    elif act == 'yield' and len(sys.argv) > 2:
        bs.out({'ok': True, 'stopped': halt('pass', sys.argv[2])})
    elif act == 'run' and len(sys.argv) > 2:
        run(json.loads(sys.argv[2]))
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main()
