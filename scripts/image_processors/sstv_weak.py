#!/usr/bin/env python3
"""Robot 36 pictures too weak for sstv_decode.py's pulse by pulse search (v1.19.0).

sstv_decode.py needs to recognise single sync pulses; near the FM threshold only a few of a
picture's 240 are clear (the ISS's Series 36 on 31/12/2026: 9 of 240) though the ear, and a
spectrogram, still find the picture. Here:

  find()    the strength of the 1200 Hz tone is folded at the line period (150 ms) over 80 lines at
            a time: a pulse no single line shows stands far above the rest of the fold. Noise folds
            to 4 (in deviations of the fold), that picture to 8-30; MIN_Z in three windows in a row is asked
            for. Then the start code (VIS) gives the line the picture starts on, else the 240 lines
            with the most sync tone.
  decode()  every pixel's tone is read as the strongest of 37 tones (1450-2350 Hz) after those
            strengths, each divided by the noise at its moment, are averaged over the neighbouring
            lines and pixels: clean lines carry noisy ones. Only lightly, so text stays as sharp as
            the signal allows; lines that hold nothing are left as the noise they are (the owner:
            "You have added filters and I cannot read the text").

Used by sstv_decode.py; needs scipy (iq_fm.py does too).
"""
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, gaussian_filter1d
from scipy.signal import fftconvolve

LINE = 0.150                 # s; sync 9, porch 3, Y 88, separator 4.5, porch 1.5, colour 44 ms
LINES, WIDTH = 240, 320
GRID = 0.0005                # s, the fold's time step
FOLD = 80                    # lines folded at a time
STEP = 10
MIN_Z = 7.0
TONES = np.arange(1450, 2376, 25.0)
VIS_BITS = (0, 0, 0, 1, 0, 0, 0, 1)       # Robot 36 (8), least significant bit first, then parity
ROW_NOISE, ROW_CLEAR = 1.70, 1.85         # decode(): how clear a line's tones are, nothing .. plain (noise: 1.64)


def _tone(x, rate, hz, ms):
    """The strength of a tone through the audio, seen through a window of ms."""
    n = max(3, int(rate * ms / 1000))
    w = np.hanning(n + 2)[1:-1]
    w = (w / np.sqrt((w * w).sum())).astype(np.float32)
    ph = 2j * np.pi * hz * np.arange(n) / rate
    return np.abs(fftconvolve(x, (w * np.exp(ph)).astype(np.complex64), 'same')).astype(np.float32)


def _fold(s, t, lines, every=1, first=0):
    k = first + np.arange(0, lines - first, every)
    m = int(round(LINE / GRID))
    i = np.round((t + k[:, None] * LINE) / GRID).astype(int) + np.arange(m)[None]
    i = i[(i[:, 0] >= 0) & (i[:, -1] < len(s))]
    return s[i].mean(0) if len(i) else np.zeros(m, np.float32)


def _peak(f):
    """(z, phase in s) of a fold's peak; z 0 when a second peak elsewhere is nearly as high (a hum)."""
    med = np.median(f)
    dev = 1.4826 * np.median(np.abs(f - med)) + 1e-9
    k = int(f.argmax())
    away = np.abs((np.arange(len(f)) - k + len(f) // 2) % len(f) - len(f) // 2) > 0.015 / GRID
    if f[away].max() - med > 0.6 * (f[k] - med):
        return 0.0, k * GRID
    return float((f[k] - med) / dev), k * GRID


def _phase_gap(a, b):
    return abs((a - b + LINE / 2) % LINE - LINE / 2)


def find(x, rate):
    """The pictures' first lines: [{t0, z}], t0 the start (s) of the first line's sync pulse."""
    n = int((len(x) / rate - 0.01) / GRID)
    if n * GRID < FOLD * LINE:
        return []
    at = (np.arange(n) * GRID * rate).astype(int)
    st = {h: _tone(x, rate, h, 9)[at] for h in (1200, 1500, 1700, 1900, 2100, 2300)}
    s = st[1200] / (np.sqrt(sum(v * v for v in st.values())) + 1e-9)
    runs = []
    for t in np.arange(0, n * GRID - FOLD * LINE, STEP * LINE):
        z, ph = _peak(_fold(s, t, FOLD))
        if z < MIN_Z:
            continue
        # every line has the pulse: a mode with lines twice as long (Robot 72) only every other
        a, b = (_fold(s, t, FOLD, 2, i) for i in (0, 1))
        k = int(ph / GRID)
        up = sorted((a[k] - np.median(a), b[k] - np.median(b)))
        if up[0] < 0.4 * up[1]:
            continue
        ph = (t + ph) % LINE
        last = runs[-1] if runs else None
        if last and t - last['b'] <= 3 * STEP * LINE + 0.01 and _phase_gap(ph, last['ph'][-1]) < 0.003:
            last['b'] = t
            last['ph'].append(ph)
            last['z'].append(z)
        else:
            runs.append({'a': t, 'b': t, 'ph': [ph], 'z': [z]})
    vis = {h: _tone(x, rate, h, 20)[at] for h in (1100, 1200, 1300, 1900)}
    out = []
    for r in runs:
        if len(r['z']) < 3:
            continue
        ref = r['ph'][int(np.argmax(r['z']))]
        ph = float((ref + np.median([(p - ref + LINE / 2) % LINE - LINE / 2 for p in r['ph']])) % LINE)
        start = ph - 0.0045                       # the pulse's middle -> its start
        # the first line: anywhere from a picture ending in the run's first window to one
        # starting in its last; a strong one is already seen in windows it fills only partly, so
        # its run is longer than that allows: then from the run's first window on (v1.27.0)
        lo = int(np.ceil((max(min(r['b'] + FOLD * LINE - LINES * LINE - 6, r['a']), 0) - start) / LINE))
        hi = int((min(r['a'] + FOLD * LINE, n * GRID - 1) - start) / LINE)
        first = start + np.arange(lo, max(hi, lo + 1)) * LINE

        def seen(d, t):
            i = np.round(np.asarray(t) / GRID).astype(int)
            return np.where((i >= 0) & (i < n), d[np.clip(i, 0, n - 1)], 0)
        code = np.zeros(len(first))
        lead = [-0.890 + 0.05 * k for k in range(12)]
        for d in lead:
            code += (seen(vis[1900], first + d) - seen(vis[1200], first + d)) / len(lead)
        for k, bit in enumerate(VIS_BITS):
            d = -0.255 + 0.03 * k
            code += (1 if bit else -1) * (seen(vis[1100], first + d) - seen(vis[1300], first + d)) / 8
        zc = (code - np.median(code)) / (1.4826 * np.median(np.abs(code - np.median(code))) + 1e-9)
        # the sync tone at the pulses over what lies between them, for 240 lines from each start
        k = np.arange(lo, max(hi, lo + 1) + LINES)
        on = seen(s, start + 0.0045 + k * LINE) - np.median(s)
        total = np.convolve(on, np.ones(LINES), 'valid')[:len(first)]
        ok = total > 0.6 * total.max()            # a start code may only be where the lines agree
        best = int(np.argmax(np.where(ok, zc, -1e9)))
        if zc[best] < 6:
            best = int(total.argmax())
        out.append({'t0': float(first[best]), 'z': float(max(r['z'])), 'vis': bool(zc[best] >= 6)})
    # two runs of one picture (a deep fade between them) start on the same line
    pics = []
    for p in sorted(out, key=lambda p: -p['z']):
        if all(abs(p['t0'] - q['t0']) > 0.8 * LINES * LINE for q in pics):
            pics.append(p)
    return sorted(pics, key=lambda p: p['t0'])


def tune(x, rate, t0):
    """(start, line length) of the picture, from where its sync pulses lie in four parts of it (v1.27.0):
    find() is a millisecond or two off, which shifts the picture and leaves a stripe along its right edge, and
    a receiver's clock error slants it. What doesn't fit a straight line is left alone."""
    s = _tone(x, rate, 1200, 3) / (sum(_tone(x, rate, h, 3) for h in (1200, 1500, 1900, 2300)) + 1e-9)
    step, span = 0.0001, 0.005
    d = np.arange(-span - 0.006, 0.009 + span + 0.006, step)
    part, got = LINES // 4, []
    for k in range(0, LINES, part):
        i = np.round((t0 + np.arange(k, k + part)[:, None] * LINE + d) * rate).astype(int)
        i = i[(i[:, 0] >= 0) & (i[:, -1] < len(s))]
        if len(i) < part // 2:
            continue
        f = s[i].mean(0)
        n = int(0.009 / step)                     # the pulse against 4 ms on either side of it
        m = int(0.004 / step)
        c = np.concatenate(([0], np.cumsum(f)))
        j = np.arange(m, len(f) - n - m)
        score = (c[j + n] - c[j]) / n - (c[j] - c[j - m] + c[j + n + m] - c[j + n]) / (2 * m)
        b = int(score.argmax())
        if score[b] > 0.06 and 0 < b < len(score) - 1:
            got.append((k + part / 2, float(d[j[b]])))
    if len(got) < 2:
        return t0, LINE
    k, off = np.array(got).T
    slope = np.polyfit(k, off, 1)[0] if len(got) >= 3 else 0.0
    if abs(slope) > 2e-5 or np.abs(off - np.polyval(np.polyfit(k, off, 1), k)).max() > 0.0008:
        slope = 0.0                               # over 130 ppm, or parts that disagree: the middle only
    return t0 + float(np.median(off - slope * k)), LINE + float(slope)


def _read(img, sy, sx):
    """Tone strengths (rows x pixels x tones) -> brightness 0-255 and how clear each tone is."""
    img = gaussian_filter(img, (sy, sx, 0), mode='nearest')
    clear = img.max(-1) / (np.median(img, -1) + 1e-9)
    k = img.argmax(-1)
    w = np.clip(1 - np.abs(np.arange(len(TONES)) - k[..., None]) / 7, 0, None) * img * img
    hz = (w * TONES).sum(-1) / (w.sum(-1) + 1e-12)
    return np.clip((hz - 1500) / 800 * 255, 0, 255), clear


def _repair(img, bad):
    """Where a click of the FM receiver hid the picture (bad), the nearest good lines above and below
    it; nothing else is touched, so text stays as sharp as it came (v1.27.0)."""
    out = img.copy()
    rows = np.arange(len(img))
    for c in np.where(bad.any(0))[0]:
        b = bad[:, c]
        if b.mean() < 0.5:
            out[b, c] = np.interp(rows[b], rows[~b], img[~b, c])
    return out


def _clicks(img, y, size, off):
    """Pixels far from every line near them, in a stretch where the receiver clicked (y: how loud the audio is
    above the picture's tones there, over its usual level)."""
    from scipy.ndimage import binary_dilation, median_filter
    return binary_dilation((np.abs(img - median_filter(img, (size, 1), mode='nearest')) > off) & (y > 2), np.ones((1, 5)))


def _hold(img, n):
    """The last n pixels of a line are heard together with the tone after it: they keep the one before."""
    img[:, -n:] = img[:, -n - 1:-n]
    return img


def decode(x, rate, t0):
    """(picture, lines that hold something, the lines' share) of the picture starting at t0."""
    a = max(0, int((t0 - 1) * rate))
    x = x[a:int((t0 + LINES * LINE + 1) * rate)]
    t0 -= a / rate
    t0, line = tune(x, rate, t0)
    hi = min(6000, 0.45 * rate)
    noise = sum(_tone(x, rate, h, 5) ** 2 for h in np.arange(3000, hi, 200))
    loud = noise / (np.median(noise) + 1e-12)
    noise = gaussian_filter1d(noise / len(np.arange(3000, hi, 200)), 0.02 * rate) + 1e-12
    lines = t0 + np.arange(LINES)[:, None] * line

    def where(off, dur, w):
        i = np.round((lines + (off + (np.arange(w) + 0.5) * dur / w) / 1000) * rate).astype(int)
        return np.clip(i, 0, len(x) - 1), (i >= 0) & (i < len(x))
    (iy, oy), (ic, oc), (ip, op) = where(12, 88, WIDTH), where(106, 44, WIDTH), where(101, 2.5, 5)
    vy, vc = (np.empty((LINES, WIDTH, len(TONES)), np.float32) for _ in range(2))
    sep = np.zeros((2, 2))
    for j, h in enumerate(TONES):
        p = _tone(x, rate, h, 3) ** 2 / noise
        vy[..., j] = p[iy] * oy
        vc[..., j] = _tone(x, rate, h, 5)[ic] ** 2 / noise[ic] * oc
        for g, m in ((0, h <= 1600), (1, h >= 2200)):       # the separator: 1500 R-Y, 2300 Hz B-Y
            if m:
                q = np.minimum(p[ip] * op, 20)
                sep[0, g] += q[0::2].mean()
                sep[1, g] += q[1::2].mean()
    y, clear = _read(vy, 0.8, 1.0)
    y = _hold(_repair(y, _clicks(y, loud[iy], 7, 70)), 3)
    red = 0 if sep[0, 0] * sep[1, 1] >= sep[0, 1] * sep[1, 0] else 1     # which lines carry R-Y
    colour = []
    for first in (red, 1 - red):
        c, _ = _read(vc[first::2], 2, 7)
        c = _hold(c, 9)
        colour.append(np.repeat(gaussian_filter(np.clip(c, 40, 220), (1, 3)), 2, 0))
    rows = gaussian_filter1d(clear.mean(1), 4)
    keep = gaussian_filter1d(np.clip((rows - ROW_NOISE) / (ROW_CLEAR - ROW_NOISE), 0, 1), 1.5)[:, None]
    cr, cb = (128 + keep * (c - 128) for c in colour)       # no colour where it is noise only
    rgb = np.stack([y + 1.402 * (cr - 128), y - 0.344136 * (cb - 128) - 0.714136 * (cr - 128),
                    y + 1.772 * (cb - 128)], -1)
    held = int((keep[:, 0] > 0.5).sum())
    return Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8)), held, held / LINES
