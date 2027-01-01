#!/usr/bin/env python3
"""Steady lines in a band: local interference, such as a switching power supply's (v1.22.0).

    interference.py pass SPECTRUM.npz SAT EPOCH OUT.json KIND:MHZ [KIND:MHZ ...]

A power supply, a LED driver or a cable near the antenna puts carriers on fixed frequencies, often a
whole comb of them at equal distances. A satellite's signal moves with its Doppler shift and comes
and goes; these stay. `pass` looks at a pass's spectra (iq_fm.py's 8192 bins over 2.38 MHz, 290 Hz
each) for lines that were there most of the time, and keeps, for every downlink of the satellite, how
far the strongest one inside its channel stands over the noise. Lib\\Interference (the Home page's
warning) and Admin > Interference read that file. noise_meter.py uses the same functions live.

OUT.json  {"made", "channels": {"NO-44 145.825": {"sat", "mhz", "band", "kind",
           "seen": [[epoch, dB, line MHz], ...]}}}            the newest KEEP passes each
"""
import fcntl
import json
import os
import sys
import time

import numpy as np

KEEP = 5                 # passes kept per downlink
LINE_DB = 6.0            # a bin this far over the noise around it is part of a line
SEGMENTS = 22            # band_level(): pieces of about 100 kHz
EDGE = 0.04              # of the band at either side, where the receiver's filter falls off
HALF = 6000.0            # Hz: half an FM channel; the Doppler shift comes on top


def relative(db):
    """Each bin's dB over the noise around it (a running median about 75 kHz wide), the dongle's
    own spike in the middle taken out."""
    db = np.array(db, np.float64)
    n = len(db)
    mid, w = n // 2, max(1, n // 2048)
    db[mid - w:mid + w + 1] = (db[mid - w - 1] + db[mid + w + 1]) / 2
    half = max(8, n // 64)
    pad = np.pad(db, half, mode='edge')
    return db - np.median(np.lib.stride_tricks.sliding_window_view(pad, 2 * half + 1), axis=1)


def band_level(rel):
    """How strong the lines over the whole band are, in dB: the strongest in each of 22 pieces, and
    of those the middle value. One strong transmitter fills one piece and hardly counts; a power
    supply's comb is in all of them. About 1 when there is only noise."""
    n = len(rel)
    cut = rel[int(n * EDGE):n - int(n * EDGE)]
    return max(0.0, float(np.median([p.max() for p in np.array_split(cut, SEGMENTS)])))


def count_lines(rel):
    n = len(rel)
    hot = rel[int(n * EDGE):n - int(n * EDGE)] > LINE_DB
    return int(np.count_nonzero(hot[1:] & ~hot[:-1]) + int(hot[0]))


def near(rel, centre, rate, mhz):
    """The strongest line that a satellite's channel meets during a pass: (dB, its MHz), or None when
    the channel isn't in the recorded band. 2.4e-5 is the largest Doppler shift of a low orbit."""
    n, hz = len(rel), mhz * 1e6
    reach = HALF + hz * 2.4e-5
    a = int(np.floor((hz - reach - centre) * n / rate + n / 2))
    b = int(np.ceil((hz + reach - centre) * n / rate + n / 2)) + 1
    if a < 0 or b > n:
        return None
    k = a + int(np.argmax(rel[a:b]))
    return max(0.0, float(rel[k])), (centre + (k - n / 2) * rate / n) / 1e6


def of_pass(path, channels):
    """[(kind, mhz, dB, line MHz)] from a pass's spectrum.npz; the lower quartile over the pass, so
    what comes and goes (packets, a picture, somebody's transmission) doesn't count."""
    d = np.load(path)
    if len(d['t']) < 20:
        return []
    rel = relative(np.percentile(d['fft'].astype(np.float32), 25, axis=0))
    out = []
    for kind, mhz in channels:
        r = near(rel, float(d['center_hz']), float(d['rate']), mhz)
        if r:
            out.append((kind, mhz) + r)
    return out


def record(out_file, sat, epoch, found):
    """Adds a pass to OUT.json; two passes ending together take turns."""
    lock = os.open(os.path.dirname(os.path.abspath(out_file)), os.O_RDONLY)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            with open(out_file) as f:
                chans = json.load(f)['channels']
            chans = dict(chans)
        except (OSError, ValueError, KeyError, TypeError):
            chans = {}
        for kind, mhz, db, line in found:
            key = '{} {:.3f}'.format(sat, mhz)
            old = chans.get(key)
            seen = [s for s in (old.get('seen') if isinstance(old, dict) else None) or [] if s[0] != epoch]
            seen = sorted(seen + [[epoch, round(db, 1), round(line, 4)]])[-KEEP:]
            chans[key] = {'sat': sat, 'mhz': mhz, 'band': '2m' if mhz < 300 else '70cm', 'kind': kind, 'seen': seen}
        # a satellite no longer recorded goes after two months
        chans = {k: c for k, c in chans.items() if c['seen'][-1][0] > time.time() - 60 * 86400 or c['sat'] == sat}
        tmp = '{}.{}.part'.format(out_file, os.getpid())
        with open(tmp, 'w') as f:
            json.dump({'made': int(time.time()), 'channels': chans}, f)
        os.chmod(tmp, 0o644)
        os.replace(tmp, out_file)
    finally:
        os.close(lock)


def main():
    if len(sys.argv) < 7 or sys.argv[1] != 'pass':
        sys.exit(__doc__)
    path, sat, epoch, out_file = sys.argv[2], sys.argv[3], int(sys.argv[4]), sys.argv[5]
    chans = []
    for c in sys.argv[6:]:
        kind, mhz = c.split(':')
        chans.append((kind, float(mhz)))
    found = of_pass(path, chans)
    if found:
        record(out_file, sat, epoch, found)
    for kind, mhz, db, line in found:
        print('{} {:.3f} {:.0f} {:.4f}'.format(kind, mhz, db, line))


if __name__ == '__main__':
    main()
