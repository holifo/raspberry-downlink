#!/usr/bin/env python3
"""Where a satellite's signal really sat in its channel: the receiver's frequency error (v1.9.0).

    freq_offset.py npz SPECTRUM.npz TLE SAT LAT LON     a band's recording (iq_fm.py's zoom rows,
                                                        the expected Doppler shift taken out here)
    freq_offset.py iq CHANNEL.cs16 [RATE]               a data channel (iq_fm.py --iq: the Doppler
                                                        shift already taken out)

stdout  {"offset_hz": .., "snr": .., "rows": .., "mhz": ..} or {} when no signal stood out.

With the expected Doppler shift taken out, the satellite's signal stays at one place in the channel
for the whole pass, while fixed signals (spurs, local transmitters) drift across it. The channel's
spectra are cleaned of narrow lines (a running median 1 kHz wide), the rows where something
wide stands out are added up, and the centre of what they have in common is the offset: positive
when the signal sat above the frequency it was expected at. The dongle's own error is most of it
(a few ppm: 2.3 kHz at 437 MHz for 5 ppm); the satellite's transmitter and the orbit add a little,
which is why ppm.py learns from many passes and satellites, not one.
"""
import json
import sys

import numpy as np

SEARCH = 9000.0          # Hz either side of the expected frequency (20 ppm at 437 MHz)
MIN_SNR = 1.5            # how far the summed signal must stand above the summed noise
AGREE = 1500.0           # Hz: the pass's first and second halves must agree this well


def rows_from_iq(path, rate=44100, n=1024, row_s=0.2):
    """Spectra (dB) of a complex int16 channel: FFTs with 50 % overlap, a row every row_s."""
    x = np.fromfile(path, dtype='<i2').astype(np.float32)
    z = (x[0::2] + 1j * x[1::2]) / 32768.0
    w = np.hanning(n).astype(np.float32)
    per, hop, rows = int(rate * row_s), n // 2, []
    for s in range(0, len(z) - per, per):
        seg, acc, k = z[s:s + per], np.zeros(n), 0
        for i in range(0, len(seg) - n + 1, hop):
            acc += np.abs(np.fft.fft(seg[i:i + n] * w)) ** 2
            k += 1
        if k:
            rows.append(10 * np.log10(np.fft.fftshift(acc / k) + 1e-12))
    return np.array(rows, np.float32), (np.arange(n) - n / 2) * rate / n


def rows_from_npz(path, tle, sat, lat, lon):
    """iq_fm.py's zoom rows (the anchor channel) with the expected Doppler shift taken out."""
    import os
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import spectrogram
    d = np.load(path)
    if 'zoom' not in d.files or len(d['zt']) < 3:
        return None, None, None
    zt, zoom = d['zt'], d['zoom'].astype(np.float32)
    zr = float(d['zoom_rate']) if 'zoom_rate' in d.files else 44100.0
    target = float(d['target_hz'])
    n = zoom.shape[1]
    f = (np.arange(n) - n / 2) * zr / n
    dop = spectrogram.doppler(tle, sat, lat, lon, zt, target)
    if dop is None:
        return None, None, None
    step = zr / n
    grid = np.arange(-(SEARCH + 3000), SEARCH + 3000 + step / 2, step)
    out = np.empty((len(zt), len(grid)), np.float32)
    for i in range(len(zt)):
        src = grid + dop[i]
        ok = np.abs(src) <= 0.9 * zr / 2
        out[i] = np.interp(src, f, zoom[i])
        out[i, ~ok] = np.median(out[i, ok]) if ok.any() else 0
    return out, grid, target


def offset(rows, f):
    """(offset Hz, snr, rows used) of the one wide signal that stays put, else None."""
    from scipy.ndimage import median_filter, uniform_filter1d
    if rows is None or len(rows) < 3:
        return None
    step = float(f[1] - f[0])
    keep = np.abs(f) <= SEARCH + 3000
    rows, f = rows[:, keep], f[keep]
    sm = median_filter(rows, size=(1, max(3, int(1000 / step) | 1)), mode='nearest')
    ex = sm - np.median(sm, axis=1, keepdims=True)
    inner = np.abs(f) <= SEARCH
    pk = uniform_filter1d(ex, max(1, int(2000 / step)), axis=1)[:, inner].max(axis=1)
    mad = 1.4826 * np.median(np.abs(pk - np.median(pk)))
    sel = pk > np.median(pk) + 4 * mad
    if sel.sum() < 2:
        return None
    fi = f[inner]

    def centre(rows_ex):
        prof = uniform_filter1d((10 ** (rows_ex / 10) - 1).mean(axis=0), max(1, int(1000 / step)))[inner]
        base = np.median(prof)
        noise = 1.4826 * np.median(np.abs(prof - base))
        if noise <= 0:
            return None
        wgt = (prof - base - noise).clip(0)
        if wgt.sum() <= 0:
            return None
        return float((wgt * fi).sum() / wgt.sum()), float((prof.max() - base) / noise)

    whole = centre(ex[sel])
    if whole is None or whole[1] < MIN_SNR:
        return None
    # the satellite stays put through the pass; a signal that drifts (a local transmitter seen
    # through the Doppler correction) lands in different places in the pass's two halves
    idx = np.where(sel)[0]
    if len(idx) >= 8:
        a, b = centre(ex[idx[:len(idx) // 2]]), centre(ex[idx[len(idx) // 2:]])
        if a is not None and b is not None and abs(a[0] - b[0]) > AGREE:
            return None
    return whole[0], whole[1], int(sel.sum())


def main(a):
    if len(a) >= 2 and a[0] == 'iq':
        rows, f = rows_from_iq(a[1], int(a[2]) if len(a) > 2 else 44100)
        mhz = None
    elif len(a) == 6 and a[0] == 'npz':
        rows, f, target = rows_from_npz(a[1], a[2], a[3], a[4], a[5])
        mhz = target / 1e6 if target else None
    else:
        print(__doc__)
        return 1
    r = offset(rows, f)
    out = {}
    if r:
        out = {'offset_hz': round(r[0]), 'snr': round(r[1], 1), 'rows': r[2]}
        if mhz:
            out['mhz'] = round(mhz, 4)
    print(json.dumps(out))
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except Exception as e:                # never fails a pass
        print('freq_offset: %s' % e, file=sys.stderr)
        print('{}')
