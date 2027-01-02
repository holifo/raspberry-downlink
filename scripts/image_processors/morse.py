#!/usr/bin/env python3
"""Morse (CW) beacons in a data channel (v1.29.0).

    morse.py CHANNEL.cs16 [RATE]        complex int16, the expected Doppler taken out (iq_fm.py --iq)

stdout  {"morse": [{"start", "end" (seconds into the recording), "offset_hz", "wpm", "text", "sure"}]}

Some satellites key their callsign and a few readings between their packets: Geoscan-2 does for 48 s ("RS92S2
RS92S2 VB83 IB0 ..."). Steady lines are followed through the channel, which local interference has too; what
makes one Morse is that it is keyed, in dots, dashes and gaps of one length, and that they spell known
letters. A letter that can't be read is "_"; "sure" is the share of letters read.
"""
import json
import sys

import numpy as np

SEARCH = 7000.0                     # Hz either side of the channel's frequency
ROW = 0.25                          # s: the lines are looked for in rows this long
MIN_S = 5.0
CODE = {'.-': 'A', '-...': 'B', '-.-.': 'C', '-..': 'D', '.': 'E', '..-.': 'F', '--.': 'G', '....': 'H', '..': 'I',
        '.---': 'J', '-.-': 'K', '.-..': 'L', '--': 'M', '-.': 'N', '---': 'O', '.--.': 'P', '--.-': 'Q', '.-.': 'R',
        '...': 'S', '-': 'T', '..-': 'U', '...-': 'V', '.--': 'W', '-..-': 'X', '-.--': 'Y', '--..': 'Z',
        '-----': '0', '.----': '1', '..---': '2', '...--': '3', '....-': '4', '.....': '5', '-....': '6',
        '--...': '7', '---..': '8', '----.': '9', '.-.-.-': '.', '--..--': ',', '..--..': '?', '-..-.': '/',
        '-...-': '=', '.-.-.': '+', '-....-': '-', '---...': ':', '.--.-.': '@', '-.-.-': ' ', '...-.-': ' '}


def lines(x, rate):
    """Narrow lines that last: [(times, offsets in Hz)]."""
    from scipy.ndimage import median_filter
    n, per = 1024, int(rate * ROW)
    w, at = np.hanning(n).astype(np.float32), np.arange(0, per - n + 1, n // 2)
    f = (np.arange(n) - n / 2) * rate / n
    k = np.abs(f) <= SEARCH + 500
    f, live, done = f[k], [], []
    for a in range(0, len(x) // 2 // per, 200):
        v = np.asarray(x[2 * a * per:2 * (a + 200) * per], np.float32)
        z = (v[0::2] + 1j * v[1::2])[:len(v) // 2 // per * per].reshape(-1, per)
        p = sum(np.abs(np.fft.fft(z[:, i:i + n] * w, axis=1)) ** 2 for i in at)
        p = np.fft.fftshift(p, axes=1)[:, k]
        p = p / (median_filter(p, size=(1, 41), mode='nearest') + 1e-9)
        half = (f[1] - f[0]) / 2
        for r, row in enumerate(p):
            t = (a + r + 0.5) * ROW
            top = [i for i in np.argsort(-row)[:16] if row[i] > 3 and 0 < i < len(row) - 1
                   and row[i] >= row[i - 1] and row[i] >= row[i + 1]][:8]
            free = set(top)
            # the line's place between two points, from the strength of its neighbours
            at_f = {i: float(f[i] + half * np.clip(np.log(row[i + 1] / row[i - 1]) / np.log(row[i] ** 2 / row[i + 1] / row[i - 1] + 1e-9), -1, 1))
                    for i in top}
            for c in sorted(live, key=lambda c: -len(c['t'])):       # the longest line has the first choice
                gap = t - c['t'][-1]
                if gap > 4.0:
                    continue
                m = min(len(c['t']), 24)
                slope = np.polyfit(c['t'][-m:], c['f'][-m:], 1)[0] if m >= 12 else 0.0
                want = np.median(c['f'][-3:]) + slope * gap
                near = [i for i in free if abs(at_f[i] - want) <= 70 + 40 * gap]
                if near:
                    i = min(near, key=lambda i: abs(at_f[i] - want))
                    free.discard(i)
                    c['t'].append(t)
                    c['f'].append(at_f[i])
            live += [{'t': [t], 'f': [at_f[i]]} for i in free]
            over = [c for c in live if t - c['t'][-1] > 4.0]
            if over:
                done += [c for c in over if len(c['t']) >= 8]
                live = [c for c in live if t - c['t'][-1] <= 4.0]
    return [(np.array(c['t']), np.array(c['f'])) for c in done + live
            if len(c['t']) >= 8 and c['t'][-1] - c['t'][0] >= MIN_S and abs(np.median(c['f'])) <= SEARCH]


def envelope(x, rate, t, f):
    """A line's strength over the noise, 200 times a second, from 1.5 s before it to 1.5 s after: (start, values)."""
    from scipy import signal
    from scipy.ndimage import median_filter
    a, b = max(0, int((t[0] - 1.5) * rate)), min(len(x) // 2, int((t[-1] + 1.5) * rate))
    v = np.asarray(x[2 * a:2 * b], np.float32)
    at = np.interp(np.arange(a, b) / rate, t, median_filter(f, size=9, mode='nearest'))
    z = (v[0::2] + 1j * v[1::2]) * np.exp(-2j * np.pi * np.cumsum(at) / rate)
    d = rate // 1050
    z = signal.oaconvolve(z, np.ones(d * 2) / (d * 2), 'same')[::d]
    fs = rate / d
    e = np.abs(signal.oaconvolve(z, signal.firwin(int(fs * 0.06) | 1, 30 / (fs / 2)), 'same'))
    m = np.arange(int(len(e) / fs * 200)) / 200
    return a / rate, np.interp(m, np.arange(len(e)) / fs, e)


def keyed(e, lo, hi, fs):
    """When the key was down. The satellite turns and fades, and its first dots are weaker: what counts is a part of
    the strength it has within a second, not of the whole."""
    from scipy.ndimage import maximum_filter1d, uniform_filter1d
    near = np.clip(uniform_filter1d(maximum_filter1d(e, 2 * fs), fs), lo + 0.45 * (hi - lo), None) - lo
    up, down = lo + 0.46 * near, lo + 0.38 * near
    on, state = np.zeros(len(e), bool), False
    for i, v in enumerate(e):
        state = v > (down[i] if state else up[i])
        on[i] = state
    return on


def dot(runs, mark):
    """(error, length in samples) of the dot that makes all marks 1 or 3 long and all gaps 1, 3 or 7."""
    def miss(r, whole):
        return np.mean(np.min([np.abs(r - w) / ((w + 1) // 2) for w in whole], axis=0))
    return min((miss(runs[mark] / u, (1, 3)) + miss(np.minimum(runs[~mark] / u, 7), (1, 3, 7)), u) for u in np.arange(6, 52, 0.4))


def read(e, fs=200):
    """The Morse in a line's strength: {text, wpm, sure, first, last (s)}, or None."""
    from scipy.ndimage import uniform_filter1d
    raw, width, u = e, 7, None
    for _ in range(2):                               # again when the dot's length is known: smoothed to suit it
        e = uniform_filter1d(raw, width)
        lo, hi = np.percentile(e, 15), np.percentile(e, 92)
        if hi < 2.0 * lo:                            # not keyed
            return None
        on = keyed(e, lo, hi, fs)
        edge = np.flatnonzero(np.diff(on.astype(int))) + 1
        if len(edge) < 20:
            return None
        # clicks and dropouts shorter than a third of a dot are not keying
        keep = []
        for a, b in zip(edge[:-1], edge[1:]):
            if keep and (b - a < (u or 6) / 3 or bool(on[a]) == keep[-1][2]):
                keep[-1][1] = int(b)
            else:
                keep.append([int(a), int(b), bool(on[a])])
        err, u = dot(np.array([b - a for a, b, _ in keep]), np.array([o for _, _, o in keep]))
        width = max(5, int(u * 0.6))
    if err > 0.5:
        return None
    text, c, marks = '', '', [k for k in keep if k[2]]
    if not marks:
        return None
    dashes = sum(b - a > 2 * u for a, b, _ in marks)
    for a, b, o in keep + [[0, int(9 * u), False]]:
        if o:
            c += '-' if b - a > 2 * u else '.'
        elif b - a > 2 * u and c:
            text += CODE.get(c, '_') + (' ' if b - a > 5 * u else '')
            c = ''
    text = ' '.join(text.split())
    letters = text.replace(' ', '')
    sure = 1 - letters.count('_') / max(1, len(letters))
    short = sum(letters.count(x) for x in 'ETI')
    if len(letters) < 6 or sure < 0.7 or short > 0.6 * len(letters) or not 0.1 < dashes / len(marks) < 0.9:
        return None
    return {'text': text, 'wpm': round(1.2 * fs / u), 'sure': round(sure, 2), 'first': marks[0][0] / fs, 'last': marks[-1][1] / fs}


def find(path, rate=44100):
    x = np.memmap(path, dtype='<i2', mode='r')
    out = []
    for t, f in lines(x, rate):
        a, e = envelope(x, rate, t, f)
        r = read(e)
        if r:
            out.append({'start': round(a + r['first'], 1), 'end': round(a + r['last'], 1), 'offset_hz': round(float(np.median(f))),
                        'wpm': r['wpm'], 'sure': r['sure'], 'text': r['text']})
    out.sort(key=lambda m: m['start'])
    return out


def main(a):
    if not a:
        print(__doc__)
        return 1
    print(json.dumps({'morse': find(a[0], int(a[1]) if len(a) > 1 else 44100)}))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
