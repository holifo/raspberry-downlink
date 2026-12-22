#!/usr/bin/env python3
"""Each RTL-SDR's frequency correction, learned from the satellites it hears (v1.9.0).

    ppm.py for SERIAL BAND              the correction to record with: "<ppm> <manual|learned|none>"
    ppm.py record TS SAT BAND SERIAL MHZ OFFSET_HZ SNR APPLIED_PPM
                                        keep one pass's measurement (freq_offset.py)
    ppm.py status                       JSON: per RTL-SDR its measurements and what it would use

Environment: DB_FILE (the station's panel.db), AUTO_PPM (true/false), SDR_PPM ("SERIAL=ppm",
"70cm=ppm", "2m=ppm" entries, space-separated: a fixed correction that wins over the learned one).

A measurement: the signal sat OFFSET_HZ from where it was expected while the recording used
APPLIED_PPM, so the correction that would have centred it is APPLIED_PPM - OFFSET_HZ / MHZ
(librtlsdr: ppm > 0 when the crystal runs fast; a slow crystal tunes low and signals show up
high). The learned correction is the median of the last LAST measurements of 60 days, once there
are MIN_CHECKS from at least two satellites (one satellite's own transmitter error can't move it),
measurements more than SPREAD ppm from the median left out; rtl_sdr takes whole ppm.
"""
import json
import os
import sqlite3
import sys
import time

LAST, MIN_CHECKS, SPREAD, DAYS, LIMIT = 20, 3, 3.0, 60, 60


def db():
    path = os.environ.get('DB_FILE', '')
    if not path or not os.path.isfile(path):
        return None
    c = sqlite3.connect(path, timeout=10)
    c.execute("CREATE TABLE IF NOT EXISTS freq_checks (id integer PRIMARY KEY AUTOINCREMENT, ts integer NOT NULL, "
              "sat_name text, band text, serial text, mhz real, offset_hz integer, snr real, applied_ppm integer, "
              "ideal_ppm real)")
    return c


def same_serial(a, b):
    return a == b or (a.lstrip('0') != '' and a.lstrip('0') == b.lstrip('0'))


def manual(serial, band):
    """The SDR_PPM entry for this dongle (its serial wins over its band), else None."""
    by_band = None
    for e in os.environ.get('SDR_PPM', '').split():
        k, _, v = e.partition('=')
        try:
            v = int(round(float(v)))
        except ValueError:
            continue
        if serial and same_serial(k, serial):
            return v
        if k.lower() == band.lower():
            by_band = v
    return by_band


def learned(conn, serial):
    """(ppm or None, the checks it came from, satellites)."""
    if conn is None or not serial:
        return None, [], 0
    rows = conn.execute("SELECT ideal_ppm, sat_name FROM freq_checks WHERE serial = ? AND ts > ? "
                        "AND ideal_ppm IS NOT NULL ORDER BY ts DESC LIMIT ?",
                        (serial, int(time.time()) - DAYS * 86400, LAST)).fetchall()
    vals = sorted(r[0] for r in rows)
    if len(vals) < MIN_CHECKS:
        return None, vals, len({r[1] for r in rows})
    med = vals[len(vals) // 2] if len(vals) % 2 else (vals[len(vals) // 2 - 1] + vals[len(vals) // 2]) / 2
    kept = [r for r in rows if abs(r[0] - med) <= SPREAD]
    sats = len({r[1] for r in kept})
    if len(kept) < MIN_CHECKS or sats < 2:
        return None, vals, sats
    k = sorted(r[0] for r in kept)
    m = k[len(k) // 2] if len(k) % 2 else (k[len(k) // 2 - 1] + k[len(k) // 2]) / 2
    if abs(m) > LIMIT:
        return None, vals, sats
    return int(round(m)), vals, sats


def main(a):
    if len(a) == 3 and a[0] == 'for':
        serial, band = a[1], a[2]
        m = manual(serial, band)
        if m is not None:
            print(m, 'manual')
            return 0
        if os.environ.get('AUTO_PPM', 'true') == 'true':
            p, _, _ = learned(db(), serial)
            if p is not None:
                print(p, 'learned')
                return 0
        print(0, 'none')
        return 0
    if len(a) == 9 and a[0] == 'record':
        ts, sat, band, serial, mhz, off, snr, applied = a[1:]
        conn = db()
        if conn is None:
            return 0
        mhz, off, applied = float(mhz), float(off), int(applied)
        ideal = applied - off / mhz            # Hz / MHz = ppm
        conn.execute("INSERT INTO freq_checks (ts, sat_name, band, serial, mhz, offset_hz, snr, applied_ppm, ideal_ppm) "
                     "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                     (int(ts), sat, band, serial, mhz, int(round(off)), float(snr), applied, round(ideal, 2)))
        conn.commit()
        print(round(ideal, 2))
        return 0
    if len(a) == 1 and a[0] == 'status':
        conn = db()
        out = []
        if conn is not None:
            for (serial,) in conn.execute("SELECT DISTINCT serial FROM freq_checks WHERE serial != '' AND ts > ?",
                                          (int(time.time()) - DAYS * 86400,)).fetchall():
                p, vals, sats = learned(conn, serial)
                last = conn.execute("SELECT ts, sat_name, offset_hz, applied_ppm, ideal_ppm FROM freq_checks "
                                    "WHERE serial = ? ORDER BY ts DESC LIMIT 1", (serial,)).fetchone()
                out.append({'serial': serial, 'learned': p, 'checks': len(vals), 'satellites': sats,
                            'last': dict(zip(('ts', 'sat', 'offset_hz', 'applied', 'ideal'), last)) if last else None})
        print(json.dumps(out))
        return 0
    print(__doc__)
    return 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
