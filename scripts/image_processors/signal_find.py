#!/usr/bin/env python3
"""Where a satellite's signal was in a channel, found after the pass (v1.27.0).

    signal_find.py tune CHANNEL.cs16 AUDIO.raw [RATE]

With the Doppler shift expected from the orbit taken out, a transmission stands still in its channel. What
is left is the error of the receiver's clock, of the orbit and of the satellite's own transmitter: 3.2 kHz
at 437.550 on the ISS's picture of 02/01/2027. bursts() finds the transmissions in a channel's spectra, and
where in the channel each sat; spectrogram.py marks them.

tune: an SSTV channel's samples (iq_fm.py --tap: the expected Doppler taken out, complex int16) are
moved by what was found, narrowed to the signal's own width and demodulated again into AUDIO.raw (s16 mono,
22 050 Hz, like iq_fm.py's), which is written only when a signal was found. stdout: {"signals": [...]}.
"""
import json
import os
import sys

import numpy as np

SEARCH = 5000.0          # Hz either side of the expected frequency
HALF = 5500.0            # half the width looked at: SSTV, voice and packets in FM
MIN_Z = 8.0
MIN_S = 6.0
MIN_LEVEL = 0.12         # the signal's mean power in the window, over the noise's


def _level(rows, f):
    """Each point's power over its row's noise (0 = noise), steady narrow lines taken out."""
    from scipy.ndimage import median_filter
    step = float(f[1] - f[0])
    rows = np.where(np.isfinite(rows), rows, np.nan)
    n = max(3, int(800 / step) | 1)
    db = median_filter(np.nan_to_num(rows, nan=float(np.nanmedian(rows))), size=(1, n), mode='nearest')
    return 10 ** ((db - np.nanmedian(db[:, np.abs(f) > 7000], axis=1, keepdims=True)) / 10) - 1


def bursts(rows, f, t):
    """[{start, end (the same clock as t), offset_hz, drift (Hz/s), half_hz, level_db}] of a channel's spectra:
    rows (dB, times x points), f the points' offsets from the channel's frequency (Hz; at least +/-11 kHz)."""
    from scipy.ndimage import uniform_filter1d
    rows, f, t = np.asarray(rows, np.float32), np.asarray(f, float), np.asarray(t, float)
    if len(t) < 20 or f[0] > -10000 or f[-1] < 10000:
        return []
    dt, step = float(np.median(np.diff(t))), float(f[1] - f[0])
    p = _level(rows, f)
    k = max(1, int(round(3.0 / dt)))
    sm = uniform_filter1d(p, k, axis=0)
    # the strongest window of +/-3.5 kHz near the middle against the channel's two edges
    w = uniform_filter1d(sm, max(1, int(7000 / step)), axis=1)
    mid = np.abs(f) <= SEARCH
    e = w[:, mid].max(axis=1)
    lo, hi = sm[:, (f < -8500)].mean(1), sm[:, (f > 8500)].mean(1)
    edge = (lo + hi) / 2
    dev = 1.4826 * np.median(np.abs((lo - hi) - np.median(lo - hi))) / 2 + 1e-6
    e = e - edge
    base = np.percentile(e, 20)
    on = (e - base > MIN_Z * dev) & (e > MIN_LEVEL)
    out, i = [], 0
    gap = int(4.0 / dt)
    while i < len(on):
        if not on[i]:
            i += 1
            continue
        j = last = i
        while j < len(on) and j - last <= gap:
            last = j if on[j] else last
            j += 1
        if (last - i + 1) * dt >= MIN_S:
            b = _measure(p, f, t, i, last + 1, step)
            if b:
                out.append(b)
        i = j
    return out


def _measure(p, f, t, i, j, step):
    """A transmission's place: the centre of its power, in pieces of 2 s, and a straight line through them."""
    dt = float(np.median(np.diff(t)))
    n = max(1, int(round(2.0 / dt)))
    c, prof = 0.0, p[i:j].mean(0)
    for _ in range(6):                              # the centre of what lies within HALF of it
        k = np.abs(f - c) <= HALF
        g = np.clip(prof[k] - np.median(prof[np.abs(f) > 8500]), 0, None)
        if g.sum() <= 0:
            return None
        c = float((g * f[k]).sum() / g.sum())
    at, off = [], []
    for a in range(i, max(i + 1, j - n + 1), n):
        q, cc = p[a:a + n].mean(0), c
        q = q - np.median(q[np.abs(f) > 8500])
        for _ in range(3):
            k = np.abs(f - cc) <= HALF + 500
            if q[k].sum() <= 0:
                break
            cc = float(np.clip((q[k] * f[k]).sum() / q[k].sum(), c - 4000, c + 4000))
        at.append(float(t[a:a + n].mean()))
        off.append(cc)
    at, off = np.array(at), np.array(off)
    m0, slope = float(at.mean()), 0.0
    if len(at) >= 5:                                # Theil-Sen: a fade or a click doesn't tilt it
        a, b = np.triu_indices(len(at), 1)
        slope = float(np.median((off[b] - off[a]) / (at[b] - at[a])))
        if abs(slope) > 150:
            slope = 0.0
    centre = float(np.median(off - slope * (at - m0)))
    if abs(centre) > SEARCH - 500:
        return None
    # how wide: 98 % of its power, with the line taken out
    line = centre + slope * (t[i:j] - m0)
    grid = np.arange(-9000, 9001, step)
    al = np.mean([np.interp(grid + o, f, r) for o, r in zip(line, p[i:j])], axis=0)
    al = np.clip(al - np.median(np.sort(al)[:len(al) // 4]), 0, None)
    half = 9000.0
    if al.sum() > 0:
        r = np.abs(grid)
        o = np.argsort(r)
        half = float(r[o][np.searchsorted(np.cumsum(al[o]) / al.sum(), 0.98)])
    return {'start': round(float(t[i]), 2), 'end': round(float(t[j - 1] + dt), 2), 'middle': round(m0, 2),
            'offset_hz': round(centre), 'drift': round(slope, 1), 'half_hz': round(half),
            'level_db': round(float(10 * np.log10(max(prof[np.abs(f - centre) <= 4000].mean(), 1e-3))), 1)}


def tune(path, out, rate=44100):
    """Find the signals in an SSTV channel and demodulate it again around them."""
    from scipy import signal
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import freq_offset
    if os.path.getsize(path) < rate * 4 * 20:
        return []
    rows, f = freq_offset.rows_from_iq(path, rate)
    dt = 0.2
    t = np.arange(len(rows)) * dt
    found = bursts(rows, f, t)
    if not found:
        return []
    x = np.memmap(path, dtype='<i2', mode='r')
    n = len(x) // 2
    at, off = [0.0], [found[0]['offset_hz']]
    for b in found:                                 # the offset through the pass; held between the signals
        for s in (b['start'] - 1, b['end'] + 1):
            at.append(max(s, at[-1] + 1e-3))
            off.append(b['offset_hz'] + b['drift'] * (s - b['middle']))
    half = float(np.clip(max(b['half_hz'] for b in found) + 800, 5500, 9000))
    lp = signal.firwin(193, half / (rate / 2)).astype(np.float32)
    d3 = signal.firwin(41, 0.5 * 0.85).astype(np.float32)
    phase, last, zi, zl, zd = 0.0, np.complex64(1), np.zeros(1), np.zeros(192, np.complex64), np.zeros(40, np.float32)
    with open(out + '.new', 'wb') as o:
        for a in range(0, n - n % 2, rate * 10):
            b = min(a + rate * 10, n - n % 2)
            v = np.asarray(x[2 * a:2 * b], np.float32)
            z = v[0::2] + 1j * v[1::2]
            ph = phase - 2 * np.pi * np.cumsum(np.interp(np.arange(a, b) / rate, at, off)) / rate
            phase = float(ph[-1] % (2 * np.pi))
            y, zl = signal.lfilter(lp, 1, (z * np.exp(1j * ph)).astype(np.complex64), zi=zl)
            fm = np.angle(y * np.conj(np.concatenate(([last], y[:-1])))).astype(np.float32) * ((1 << 14) / np.pi)
            last = y[-1]
            au, zd = signal.lfilter(d3, 1, fm, zi=zd)
            au, zi = signal.lfilter([1, -1], [1, -0.9995], au[0::2], zi=zi)
            o.write(np.clip(au, -32767, 32767).astype('<i2').tobytes())
    os.replace(out + '.new', out)
    return found


def main(a):
    if len(a) not in (3, 4) or a[0] != 'tune':
        print(__doc__)
        return 1
    print(json.dumps({'signals': tune(a[1], a[2], int(a[3]) if len(a) == 4 else 44100)}))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
