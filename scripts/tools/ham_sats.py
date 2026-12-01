#!/usr/bin/env python3
"""Other amateur satellites the station can record besides the ISS: SSTV pictures (FM, Robot 36,
PD or Martin) and APRS (1200 baud AFSK), with the same recording and decoding as the ISS
(receive_iss.sh), on the ISS's RTL-SDR.

Which ones, and when, is the setting ham_sats (shell HAM_SATS): names from SATS separated by
spaces, each either plain or with an event's dates:

    NO-44                              every pass (APRS satellites: their APRS)
    UMKA-1@2026-12-05..2026-12-08      only passes on those (local) days, SSTV
    SONATE-2 SONATE-2@2026-12-05..2026-12-07   APRS every pass, SSTV during the event

A satellite with both SSTV and APRS records SSTV on an event's days and APRS on its other plain
passes. An SSTV-only satellite listed plain records every pass and keeps those that had a picture.

    ham_sats.py catalogue                     every satellite this knows (name, NORAD, MHz, modes)
    ham_sats.py json [SETTING]                the enabled ones as JSON, for the web panel's map
    ham_sats.py enabled [SETTING]             the satellites the setting names, one a line
    ham_sats.py norad NAME                    its NORAD number
    ham_sats.py mode NAME EPOCH [SETTING]     sstv / aprs / skip for a pass starting at EPOCH
    ham_sats.py freq NAME MODE                the MHz of that mode
    ham_sats.py sstv_mode NAME                the SSTV mode it sends (for the log and the page)
    ham_sats.py band NAME                     2m or 70cm (2 m satellites can use the Meteors' dongle, sdr_2m)
    ham_sats.py check SETTING                 "ok", else what is wrong (exit 1)
    ham_sats.py status [SETTING]              a readable summary

SETTING defaults to $HAM_SATS. Frequencies and NORAD numbers from AMSAT's live image and
digipeater lists and SatNOGS DB (checked 29/11/2026; GALAPAGOS and IO-86 added 01/12/2026, public issue #7); keep them in step when one changes.
"""
import datetime as dt
import os
import re
import sys

# name: NORAD, SSTV MHz (or None), its SSTV mode, APRS MHz (or None), the longer name, callsign
SATS = {
    'UMKA-1':       (57172, 437.625, 'Robot 36', None,    'UmKA-1',              'RS40S'),
    'VIZARD-METEO': (57189, 437.825, 'Robot 36', None,    'VIZARD-meteo',        'RS38S'),
    'SAKHACUBE':    (67290, 437.350, 'Robot 36', None,    'SakhaCube-Cholbon',   'RS18S'),
    'UTMN-2':       (57203, 436.125, 'Robot 36', None,    'UTMN-2',              'RS27S'),
    'MONITOR-4':    (57182, 436.080, 'Robot 36', None,    'Monitor-4',           'RS57S'),
    'MONITOR-3':    (57180, 435.290, 'Robot 36', None,    'Monitor-3',           'RS58S'),
    'LOBACHEVSKY':  (67284, 436.320, 'Robot 36', None,    'Lobachevsky',         'RS83S'),
    'QMR-KWT-2':    (67291, 436.950, 'Robot 36', None,    'QMR-KWT-2',           'RS95S'),
    'GALAPAGOS':    (67279, 437.050, 'Robot 36', None,    'GALAPAGOS-UTE-SWSU',  'HC1PX'),
    'SONATE-2':     (59112, 145.880, 'Martin M1', 145.825, 'SONATE-2',           'DP0SNX'),
    'NO-44':        (26931, None,    None,       145.825, 'NO-44 (PCSat)',       'W3ADO-1'),
    # 6° inclination: only heard within about 30° of the equator (not from Europe)
    'IO-86':        (40931, 435.880, 'PD50',     145.825, 'LAPAN-A2 (IO-86)',    'YB0X-1'),
}

ENTRY = re.compile(r'^([A-Z0-9-]+)(?:@(\d{4}-\d{2}-\d{2})\.\.(\d{4}-\d{2}-\d{2}))?$')


def entries(setting):
    """[(name, from, to)] from the setting; from/to are None for a plain entry. Unknown names and
    malformed entries are left out (check() reports them)."""
    out = []
    for word in (setting or '').upper().split():
        m = ENTRY.match(word)
        if m and m.group(1) in SATS:
            out.append((m.group(1), m.group(2), m.group(3)))
    return out


def check(setting):
    problems = []
    for word in (setting or '').split():
        m = ENTRY.match(word.upper())
        if not m:
            problems.append(f"'{word}' is not NAME or NAME@YYYY-MM-DD..YYYY-MM-DD")
        elif m.group(1) not in SATS:
            problems.append(f"'{m.group(1)}' is not a satellite this knows ({', '.join(SATS)})")
        elif m.group(2):
            try:
                a, b = dt.date.fromisoformat(m.group(2)), dt.date.fromisoformat(m.group(3))
            except ValueError:
                problems.append(f"'{word}' has a date that doesn't exist")
                continue
            if b < a:
                problems.append(f"'{word}' ends before it starts")
    return problems


def mode(name, epoch, setting):
    """What a pass of NAME starting at EPOCH records: sstv, aprs or skip."""
    nor, sstv, _, aprs, *_ = SATS[name]
    day = dt.datetime.fromtimestamp(int(epoch)).date().isoformat()     # the station's local day
    mine = [e for e in entries(setting) if e[0] == name]
    if any(e[1] and e[1] <= day <= e[2] for e in mine):
        return 'sstv' if sstv else 'aprs'
    if any(e[1] is None for e in mine):
        return 'aprs' if aprs else 'sstv'
    return 'skip'


def band(*mhz):
    """'2m' when every frequency given (None ignored) is below 300 MHz, else '70cm'."""
    f = [m for m in mhz if m]
    return '2m' if f and all(m < 300 for m in f) else '70cm'


def enabled(setting):
    seen = []
    for name, *_ in entries(setting):
        if name not in seen:
            seen.append(name)
    return seen


def status(setting):
    lines = []
    today = dt.date.today().isoformat()
    names = enabled(setting)
    if not names:
        return 'No other amateur satellites are recorded (ham_sats is empty).'
    for name in names:
        nor, sstv, smode, aprs, long, call = SATS[name]
        parts = []
        mine = [e for e in entries(setting) if e[0] == name]
        if any(e[1] is None for e in mine):
            parts.append(f'every pass: {"APRS " + format(aprs, ".3f") if aprs else "SSTV " + format(sstv, ".3f")} MHz')
        for _, a, b in (e for e in mine if e[1]):
            state = 'over' if b < today else ('coming' if a > today else 'now')
            what = f'SSTV {sstv:.3f} MHz ({smode})' if sstv else f'APRS {aprs:.3f} MHz'
            parts.append(f'{a} to {b} ({state}): {what}')
        lines.append(f'{long} ({call}, NORAD {nor}): ' + '; '.join(parts))
    return '\n'.join(lines)


def main(argv):
    if not argv:
        print(__doc__)
        return 1
    cmd, args = argv[0], argv[1:]
    env = os.environ.get('HAM_SATS', '')
    if cmd == 'catalogue':
        for name, (nor, sstv, smode, aprs, long, call) in SATS.items():
            modes = []
            if sstv:
                modes.append(f'SSTV {sstv:.3f} MHz {smode}')
            if aprs:
                modes.append(f'APRS {aprs:.3f} MHz')
            print(f'{name:13} {long} ({call}), NORAD {nor}: {", ".join(modes)}')
    elif cmd == 'json':
        import json
        out = {}
        for name in enabled(args[0] if args else env):
            nor, sstv, smode, aprs, long, call = SATS[name]
            out[name] = {'norad': nor, 'sstv': sstv, 'sstv_mode': smode, 'aprs': aprs,
                         'long': long, 'call': call, 'band': band(sstv, aprs)}
        print(json.dumps(out))
    elif cmd == 'enabled':
        print('\n'.join(enabled(args[0] if args else env)))
    elif cmd in ('norad', 'sstv_mode') and args and args[0] in SATS:
        nor, sstv, smode, *_ = SATS[args[0]]
        print(nor if cmd == 'norad' else (smode or ''))
    elif cmd == 'freq' and len(args) == 2 and args[0] in SATS:
        _, sstv, _, aprs, *_ = SATS[args[0]]
        f = sstv if args[1] == 'sstv' else aprs
        if f is None:
            return 1
        print(f'{f:.3f}')
    elif cmd == 'band' and args and args[0] in SATS:
        _, sstv, _, aprs, *_ = SATS[args[0]]
        print(band(sstv, aprs))
    elif cmd == 'mode' and len(args) >= 2 and args[0] in SATS:
        print(mode(args[0], args[1], args[2] if len(args) > 2 else env))
    elif cmd == 'check':
        problems = check(args[0] if args else env)
        print('; '.join(problems) if problems else 'ok')
        return 1 if problems else 0
    elif cmd == 'status':
        print(status(args[0] if args else env))
    else:
        print(__doc__)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
