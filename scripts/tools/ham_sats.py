#!/usr/bin/env python3
"""Other amateur satellites the station can record besides the ISS, on the ISS's RTL-SDR (2 m ones
on the Meteors' dongle with sdr_2m: meteor), recorded and decoded by receive_iss.sh:

  sstv     SSTV pictures (FM: Robot 36, PD, Martin), sstv_decode.py
  aprs     APRS (1200 baud AFSK), Dire Wolf
  voice    an FM voice repeater: the talking kept and noise-filtered (voice_clean.py)
  digital  pictures sent as data: SSDV or file transfers (digital_decode.py: GENESIS FSK of its
           own, the rest through gr-satellites: USP (Space-pi cubesats, SPUTNIX), GEOSCAN, and
           CCSDS 9k6 BPSK SSDV)

A pass records one downlink as its main one (APRS, else SSTV, else digital, else voice; SSTV on an
event's days) and every other downlink of the satellite that fits in the 2.4 MHz the dongle sees
at once: AO-123's voice (435.400) and SSDV (436.210) in the same pass, UmKA-1's SSTV and its USP
data on 437.625 from the same recording.

Which satellites, and when, is the setting ham_sats (shell HAM_SATS): names from SATS separated by
spaces, each either plain or with an event's dates:

    NO-44                              every pass
    UMKA-1@2026-12-05..2026-12-08      only passes on those (local) days, SSTV
    SONATE-2 SONATE-2@2026-12-05..2026-12-07   APRS every pass, SSTV during the event

    ham_sats.py catalogue                     every satellite this knows (name, NORAD, MHz, modes)
    ham_sats.py json [SETTING]                the enabled ones as JSON, for the web panel's map
    ham_sats.py enabled [SETTING]             the satellites the setting names, one a line
    ham_sats.py norad NAME                    its NORAD number
    ham_sats.py tleid NAME                    its TLE catalogue field (Alpha-5 above 99999)
    ham_sats.py tidy FILE                     rename six-digit satellites in a TLE file for predict
    ham_sats.py mode NAME EPOCH [SETTING]     sstv / aprs / digital / voice / skip for a pass at EPOCH
    ham_sats.py plan NAME EPOCH [SETTING]     the pass's main downlink and the others recorded with it
                                              (JSON: {"main": {...}, "extras": [...]})
    ham_sats.py freq NAME MODE                the MHz of that mode (sstv, aprs, voice, digital)
    ham_sats.py sstv_mode NAME                the SSTV mode it sends (for the log and the page)
    ham_sats.py band NAME                     2m or 70cm (2 m satellites can use the Meteors' dongle, sdr_2m)
    ham_sats.py check SETTING                 "ok", else what is wrong (exit 1)
    ham_sats.py status [SETTING]              a readable summary

SETTING defaults to $HAM_SATS. Frequencies and NORAD numbers from AMSAT's live image, FM and
digipeater lists, SatNOGS DB and gr-satellites' SatYAML files (checked 29/11/2026; GALAPAGOS and
IO-86 01/12/2026, public issue #7; the voice, SSDV and USP downlinks 05/12/2026; checked again
11/12/2026: NANOZOND-1 re-entered, QMR-KWT-2's FM repeater and SO-131 added); keep them in step
when one changes.
"""
import datetime as dt
import json
import os
import re
import sys

# The dongle sees 2.3814 MS/s around a centre 264.6 kHz below the main frequency; iq_fm.py takes
# channels within +/-45 % of that (rtl_sdr's filter edges are left out)
SPAN = 2.3814 * 0.45
CENTRE_BELOW = 0.2646


def sat(norad, long, call, *down):
    return {'norad': norad, 'long': long, 'call': call, 'down': list(down)}


def sstv(mhz, mode):
    return {'kind': 'sstv', 'mhz': mhz, 'mode': mode}


def aprs(mhz):
    return {'kind': 'aprs', 'mhz': mhz}


def voice(mhz, note=''):
    return {'kind': 'voice', 'mhz': mhz, 'note': note}


def digital(mhz, proto, grsat=None, what='pictures'):
    """proto: genesis (genesis.py), usp / geoscan / ssdv-ccsds (gr-satellites with the SatYAML
    file grsat, from gr-satellites or config/satyaml/)."""
    return {'kind': 'digital', 'mhz': mhz, 'proto': proto, 'grsat': grsat, 'what': what}


SATS = {
    # Space-pi cubesats: SSTV during events, USP telemetry and file transfers (pictures) on the
    # same frequency (gr-satellites' SatYAML)
    'UMKA-1':       sat(57172, 'UmKA-1', 'RS40S', sstv(437.625, 'Robot 36'),
                        digital(437.625, 'usp', 'UmKA-1.yml')),
    'VIZARD-METEO': sat(57189, 'VIZARD-meteo', 'RS38S', sstv(437.825, 'Robot 36'),
                        digital(437.825, 'usp', 'VIZARD-METEO.yml')),
    'SAKHACUBE':    sat(67290, 'SakhaCube-Cholbon', 'RS18S', sstv(437.350, 'Robot 36'),
                        digital(437.350, 'usp', 'SAKHACUBE-CHOLBON.yml')),
    'UTMN-2':       sat(57203, 'UTMN-2', 'RS27S', sstv(436.125, 'Robot 36'),
                        digital(435.485, 'usp', 'UTMN-2.yml')),
    'MONITOR-4':    sat(57182, 'Monitor-4', 'RS57S', sstv(436.080, 'Robot 36'),
                        digital(436.080, 'usp', 'MONITOR-4.yml')),
    'MONITOR-3':    sat(57180, 'Monitor-3', 'RS58S', sstv(435.290, 'Robot 36'),
                        digital(435.290, 'usp', 'MONITOR-3.yml')),
    'LOBACHEVSKY':  sat(67284, 'Lobachevsky', 'RS83S', sstv(436.320, 'Robot 36')),
    'QMR-KWT-2':    sat(67291, 'QMR-KWT-2', 'RS95S', sstv(436.950, 'Robot 36'),
                        digital(436.950, 'usp', 'QMR-KWT-2.yml'),
                        voice(436.950, 'FM repeater, on by schedule')),
    'HYPERVIEW-1G': sat(61772, 'HyperView-1G', 'RS66S', digital(436.540, 'usp', 'HYPERVIEW-1G.yml')),
    'LUCA':         sat(67287, 'Luca', 'RS90S', digital(437.180, 'usp', 'Luca.yml')),
    'GALAPAGOS':    sat(67279, 'GALAPAGOS-UTE-SWSU', 'HC1PX', sstv(437.050, 'Robot 36')),
    # Geoscan platform: pictures as JPEG file transfers, 9k6 GFSK
    'GEOSCAN-2':    sat(64890, 'Geoscan-2', 'RS92S2', digital(436.160, 'geoscan', 'Geoscan-2.yml')),
    'GEOSCAN-4':    sat(64892, 'Geoscan-4', 'RS92S4', digital(435.335, 'geoscan', 'Geoscan-4.yml')),
    'GEOSCAN-5':    sat(64891, 'Geoscan-5', 'RS92S5', digital(436.660, 'geoscan', 'Geoscan-5.yml')),
    '239ALFEROV':   sat(64881, '239Alferov', 'RS61S', digital(436.270, 'geoscan', '239Alferov.yml')),
    # AMSAT-EA's HADES-SA (SO-127): SSDV in its own GENESIS FSK
    'HADES-SA':     sat(68446, 'HADES-SA (SpinnyONE)', 'SO-127', digital(436.875, 'genesis', what='SSDV')),
    # AO-123: FM voice repeater, and SSDV pictures in 9k6 BPSK (mostly switched on over Asia)
    'AO-123':       sat(61781, 'ASRTU-1', 'AO-123 / RS64S', voice(435.400, 'FM repeater'),
                        digital(436.210, 'ssdv-ccsds', 'ASRTU-1-SSDV.yml', what='SSDV')),
    # FM voice repeaters
    'SO-50':        sat(27607, 'SaudiSat-1C', 'SO-50', voice(436.795, 'FM repeater')),
    'PO-101':       sat(43678, 'Diwata-2', 'PO-101', voice(145.900, 'FM repeater, on by schedule')),
    # AMSAT-EA's UNNE-1B (SO-131, launched 01/10/2026, repeater on since 13/11/2026): FM voice,
    # with 200 bd FSK telemetry and APRS digipeats on the same downlink. Its NORAD number has six
    # digits: TLEs give it in Alpha-5 (A1101); tidy_tle() renames it for predict.
    'SO-131':       sat(101101, 'UNNE-1B (HADES-E2)', 'SO-131', voice(436.888, 'FM repeater')),
    # SSTV and APRS
    'SONATE-2':     sat(59112, 'SONATE-2', 'DP0SNX', sstv(145.880, 'Martin M1'), aprs(145.825)),
    'NO-44':        sat(26931, 'NO-44 (PCSat)', 'W3ADO-1', aprs(145.825)),
    # 6° inclination: only heard within about 30° of the equator (not from Europe)
    'IO-86':        sat(40931, 'LAPAN-A2 (IO-86)', 'YB0X-1', sstv(435.880, 'PD50'), aprs(145.825)),
}

# Satellites that were in the catalogue and are gone: a setting that still names one is not an
# error (an upgrade must not fail on it); they are left out and status() says why
GONE = {
    'NANOZOND-1': 're-entered on 20/04/2026',
}

ALPHA5 = 'ABCDEFGHJKLMNPQRSTUVWXYZ'      # Alpha-5 letters (no I, no O) for 100000-339999


def tle_id(norad):
    """The catalogue field of a TLE: the number, or Alpha-5 above 99999 (101101 = 'A1101')."""
    n = int(norad)
    return '%05d' % n if n < 100000 else ALPHA5[n // 10000 - 10] + '%04d' % (n % 10000)


def placeholder(norad):
    """A five-digit number for a six-digit satellite, for tools that read the field as a number
    (predict): 90000 + its last four digits."""
    n = int(norad)
    return n if n < 100000 else 90000 + n % 10000


def tle_sum(line):
    return sum(int(c) if c.isdigit() else (1 if c == '-' else 0) for c in line[:68]) % 10


def tidy_tle(lines):
    """TLE lines (name, 1, 2 repeated) with every Alpha-5 catalogue field of a known satellite
    renamed to its placeholder() number and the checksums put right."""
    ids = {tle_id(s['norad']): '%05d' % placeholder(s['norad']) for s in SATS.values() if s['norad'] >= 100000}
    out = []
    for line in lines:
        line = line.rstrip('\r\n')
        if len(line) >= 69 and line[0] in '12' and line[2:7] in ids:
            line = line[:2] + ids[line[2:7]] + line[7:68]
            line += str(tle_sum(line))
        out.append(line)
    return out


KINDS = ('aprs', 'sstv', 'digital', 'voice')         # the main downlink's order of preference


def down(name, kind):
    """The satellite's first downlink of that kind, or None."""
    for d in SATS[name]['down']:
        if d['kind'] == kind:
            return d
    return None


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
        elif m.group(1) in GONE:
            continue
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
    """What a pass of NAME starting at EPOCH records as its main downlink: sstv, aprs, digital,
    voice or skip. An event's days: SSTV (else the plain order); a plain entry: APRS, else SSTV,
    else digital pictures, else voice."""
    day = dt.datetime.fromtimestamp(int(epoch)).date().isoformat()     # the station's local day
    mine = [e for e in entries(setting) if e[0] == name]
    if any(e[1] and e[1] <= day <= e[2] for e in mine):
        if down(name, 'sstv'):
            return 'sstv'
    elif not any(e[1] is None for e in mine):
        return 'skip'
    for k in KINDS:
        if down(name, k):
            return k
    return 'skip'


def plan(name, epoch, setting):
    """The main downlink of the pass and the satellite's others that fit in the recorded band."""
    m = mode(name, epoch, setting)
    if m == 'skip':
        return {'main': None, 'extras': []}
    main = down(name, m)
    centre = main['mhz'] - CENTRE_BELOW
    extras = [d for d in SATS[name]['down']
              if d is not main and d['kind'] != 'aprs' and not (d['kind'] == 'sstv' and m == 'aprs')
              and abs(d['mhz'] - centre) < SPAN]
    return {'main': main, 'extras': extras}


def band_of(name):
    return band(*[d['mhz'] for d in SATS[name]['down']])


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


def describe(d):
    if d['kind'] == 'sstv':
        return f"SSTV {d['mhz']:.3f} MHz ({d['mode']})"
    if d['kind'] == 'aprs':
        return f"APRS {d['mhz']:.3f} MHz"
    if d['kind'] == 'voice':
        return f"FM voice {d['mhz']:.3f} MHz" + (f" ({d['note']})" if d.get('note') else '')
    return f"{d['what']} {d['mhz']:.3f} MHz ({PROTO_NAMES.get(d['proto'], d['proto'])})"


PROTO_NAMES = {'usp': 'USP', 'geoscan': 'Geoscan', 'genesis': 'GENESIS FSK', 'ssdv-ccsds': '9k6 BPSK'}


def status(setting):
    lines = []
    today = dt.date.today().isoformat()
    names = enabled(setting)
    for word in (setting or '').upper().split():
        g = word.split('@')[0]
        if g in GONE:
            lines.append(f"{g}: {GONE[g]}, left out")
    if not names:
        return 'No other amateur satellites are recorded (ham_sats is empty).'
    for name in names:
        s = SATS[name]
        parts = []
        mine = [e for e in entries(setting) if e[0] == name]
        if any(e[1] is None for e in mine):
            p = plan(name, 0, name)
            parts.append('every pass: ' + ' + '.join(describe(d) for d in [p['main']] + p['extras']))
        for _, a, b in (e for e in mine if e[1]):
            state = 'over' if b < today else ('coming' if a > today else 'now')
            d = down(name, 'sstv')
            parts.append(f'{a} to {b} ({state}): {describe(d) if d else "every downlink"}')
        lines.append(f"{s['long']} ({s['call']}, NORAD {s['norad']}): " + '; '.join(parts))
    return '\n'.join(lines)


def legacy(name):
    """The fields the web panel's map and Satellites page read (ham-sats.json)."""
    s = SATS[name]
    st, ap, vo = down(name, 'sstv'), down(name, 'aprs'), down(name, 'voice')
    return {'norad': s['norad'], 'tle': placeholder(s['norad']), 'sstv': st and st['mhz'], 'sstv_mode': st and st['mode'],
            'aprs': ap and ap['mhz'], 'voice': vo and vo['mhz'],
            'digital': [{'mhz': d['mhz'], 'what': d['what'], 'proto': PROTO_NAMES.get(d['proto'], d['proto'])}
                        for d in s['down'] if d['kind'] == 'digital'],
            'long': s['long'], 'call': s['call'], 'band': band_of(name)}


def main(argv):
    if not argv:
        print(__doc__)
        return 1
    cmd, args = argv[0], argv[1:]
    env = os.environ.get('HAM_SATS', '')
    if cmd == 'catalogue':
        for name, s in SATS.items():
            print(f"{name:13} {s['long']} ({s['call']}), NORAD {s['norad']}: "
                  f"{', '.join(describe(d) for d in s['down'])}")
    elif cmd == 'json':
        print(json.dumps({name: legacy(name) for name in enabled(args[0] if args else env)}))
    elif cmd == 'enabled':
        print('\n'.join(enabled(args[0] if args else env)))
    elif cmd == 'tleid' and args and args[0] in SATS:
        print(tle_id(SATS[args[0]]['norad']))
    elif cmd == 'tidy' and args:
        with open(args[0]) as f:
            lines = tidy_tle(f.readlines())
        with open(args[0], 'w') as f:
            f.write('\n'.join(lines) + '\n')
    elif cmd in ('norad', 'sstv_mode') and args and args[0] in SATS:
        st = down(args[0], 'sstv')
        print(SATS[args[0]]['norad'] if cmd == 'norad' else (st['mode'] if st else ''))
    elif cmd == 'freq' and len(args) == 2 and args[0] in SATS:
        d = down(args[0], args[1])
        if d is None:
            return 1
        print(f"{d['mhz']:.3f}")
    elif cmd == 'band' and args and args[0] in SATS:
        print(band_of(args[0]))
    elif cmd == 'mode' and len(args) >= 2 and args[0] in SATS:
        print(mode(args[0], args[1], args[2] if len(args) > 2 else env))
    elif cmd == 'plan' and len(args) >= 2 and args[0] in SATS:
        print(json.dumps(plan(args[0], args[1], args[2] if len(args) > 2 else env)))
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
