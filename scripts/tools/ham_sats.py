#!/usr/bin/env python3
"""The satellites the station can record (the ISS is one of them since v1.5.0), recorded and
decoded by receive_sat.sh:

  sstv     SSTV pictures (FM: Robot 36, PD, Martin), sstv_decode.py
  aprs     APRS (1200 baud AFSK), Dire Wolf
  voice    FM voice (a crew or a repeater): the talking kept and noise-filtered (voice_clean.py)
  digital  pictures sent as data: SSDV or file transfers (digital_decode.py: GENESIS FSK of its
           own, the rest through gr-satellites: USP (Space-pi cubesats, SPUTNIX), GEOSCAN, and
           CCSDS 9k6 BPSK SSDV)

Every pass records every downlink of the satellite: one whole-band recording (2.38 MHz, rtl_sdr +
iq_fm.py) per band (2 m below 300 MHz, else 70 cm) on that band's RTL-SDR (sdr_2m_device,
sdr_70cm_device, a satellite's own in sat_sdrs). Each band is tuned for its "anchor" downlink
(APRS, else SSTV, else data, else voice) and takes the band's other downlinks that fit in the
2.38 MHz the dongle sees as channels of the same recording. The main band is the anchor's band of
the satellite's first downlink of that order (the ISS: APRS 437.825, 70 cm); the other band is
recorded at the same time when it has its own dongle.

Which satellites, and when, is the setting satellites (shell SATELLITES): names from SATS
separated by spaces, each either plain or with an event's dates:

    ISS NO-44                          every pass
    UMKA-1@2026-12-05..2026-12-08      only passes on those (local) days
    SONATE-2 SONATE-2@2026-12-05..2026-12-07   (a plain entry wins: every pass)

    ham_sats.py catalogue                     every satellite this knows (name, NORAD, MHz, modes)
    ham_sats.py json [SETTING]                the enabled ones as JSON, for the web panel's map
    ham_sats.py enabled [SETTING]             the satellites the setting names, one a line
    ham_sats.py norad NAME                    its NORAD number
    ham_sats.py tleid NAME                    its TLE catalogue field (Alpha-5 above 99999)
    ham_sats.py tidy FILE                     rename six-digit satellites in a TLE file for predict
    ham_sats.py active NAME EPOCH [SETTING]   "yes" when a pass starting at EPOCH is recorded, else "no"
    ham_sats.py bands NAME                    its bands, the main one first ("70cm 2m")
    ham_sats.py plan NAME                     what each band records (JSON: {"main", "bands": {band:
                                              {"anchor", "downs", "out"}}})
    ham_sats.py channels NAME BAND            the band's downlinks for the shell, the anchor first:
                                              "kind mhz proto satyaml voicefile" a line
    ham_sats.py freq NAME KIND                the MHz of its first downlink of that kind
    ham_sats.py sstv_mode NAME                the SSTV mode it sends (for the log and the page)
    ham_sats.py check SETTING                 "ok", else what is wrong (exit 1)
    ham_sats.py status [SETTING]              a readable summary

SETTING defaults to $SATELLITES. Frequencies and NORAD numbers from AMSAT's live image, FM and
digipeater lists, ARISS, SatNOGS DB and gr-satellites' SatYAML files (checked 29/11/2026; GALAPAGOS
and IO-86 01/12/2026, public issue #7; the voice, SSDV and USP downlinks 05/12/2026; checked again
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
    # The ISS (ARISS): APRS digipeater, SSTV during ARISS events, the crew's voice and the
    # cross-band repeater, on both bands (APRS moved to 70 cm in 2026; ARISS's status page says
    # which is on). 145.800 carries both the 2 m SSTV events and the crew's voice: one channel,
    # decoded both ways.
    'ISS':          sat(25544, 'International Space Station', 'RS0ISS / NA1SS',
                        aprs(437.825), sstv(437.550, 'Robot 36 (ARISS events)'),
                        voice(437.800, 'cross-band repeater'),
                        aprs(145.825), sstv(145.800, 'PD120 (ARISS events)'), voice(145.800, 'crew voice')),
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


KINDS = ('aprs', 'sstv', 'digital', 'voice')         # a band's anchor: the order of preference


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


def active(name, epoch, setting):
    """True when a pass of NAME starting at EPOCH is recorded: a plain entry, every pass; an
    event's entry, the passes on its (local) days."""
    day = dt.datetime.fromtimestamp(int(epoch)).date().isoformat()     # the station's local day
    mine = [e for e in entries(setting) if e[0] == name]
    return any(e[1] is None or e[1] <= day <= e[2] for e in mine)


def band_of_mhz(mhz):
    return '2m' if 0 < mhz < 300 else '70cm'


def anchor(downs):
    """The downlink a band's recording is tuned for: APRS, else SSTV, else data, else voice (the
    first in the catalogue's order of that kind)."""
    for k in KINDS:
        for d in downs:
            if d['kind'] == k:
                return d
    return downs[0] if downs else None


def bands(name):
    """The satellite's bands, the main one first: the band of its anchor over all downlinks."""
    by = {}
    for d in SATS[name]['down']:
        by.setdefault(band_of_mhz(d['mhz']), []).append(d)
    main = band_of_mhz(anchor(SATS[name]['down'])['mhz'])
    return [main] + [b for b in by if b != main]


def plan(name):
    """What each band records: its anchor, the downlinks within the recorded 2.38 MHz (the anchor
    first) and those that don't fit (left out)."""
    out = {'main': None, 'bands': {}}
    for b in bands(name):
        downs = [d for d in SATS[name]['down'] if band_of_mhz(d['mhz']) == b]
        a = anchor(downs)
        centre = a['mhz'] - CENTRE_BELOW
        fit = [a] + [d for d in downs if d is not a and abs(d['mhz'] - centre) < SPAN]
        out['bands'][b] = {'anchor': a, 'downs': fit, 'out': [d for d in downs if d not in fit]}
        out['main'] = out['main'] or b
    return out


def voice_file(name, d):
    """The file name a voice downlink's cleaned audio gets: -repeater for a satellite's repeater
    when it has other voice too (the ISS's cross-band one), else -voice (the web panel knows both)."""
    voices = [x for x in SATS[name]['down'] if x['kind'] == 'voice']
    return 'repeater' if len(voices) > 1 and 'repeater' in (d.get('note') or '') else 'voice'


def channels(name, band):
    """The band's downlinks for receive_sat.sh, the anchor first."""
    p = plan(name)['bands'].get(band)
    if not p:
        return []
    return [(d['kind'], '%.3f' % d['mhz'], d.get('proto') or '-', d.get('grsat') or '-',
             voice_file(name, d) if d['kind'] == 'voice' else '-') for d in p['downs']]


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
BAND_NAMES = {'2m': '2 m', '70cm': '70 cm'}


def status(setting):
    lines = []
    today = dt.date.today().isoformat()
    names = enabled(setting)
    for word in (setting or '').upper().split():
        g = word.split('@')[0]
        if g in GONE:
            lines.append(f"{g}: {GONE[g]}, left out")
    if not names:
        return 'No satellites are recorded (satellites is empty).'
    for name in names:
        s = SATS[name]
        p = plan(name)
        what = '; '.join(BAND_NAMES[b] + ': ' + ' + '.join(describe(d) for d in v['downs'])
                         for b, v in p['bands'].items())
        mine = [e for e in entries(setting) if e[0] == name]
        if any(e[1] is None for e in mine):
            when = 'every pass'
        else:
            when = ', '.join(f"{a} to {b} ({'over' if b < today else ('coming' if a > today else 'now')})"
                             for _, a, b in mine)
        lines.append(f"{s['long']} ({s['call']}, NORAD {s['norad']}), {when}: {what}")
    return '\n'.join(lines)


def legacy(name):
    """The fields the web panel's map and Satellites page read (ham-sats.json)."""
    s = SATS[name]
    st, ap, vo = down(name, 'sstv'), down(name, 'aprs'), down(name, 'voice')
    return {'norad': s['norad'], 'tle': placeholder(s['norad']), 'sstv': st and st['mhz'], 'sstv_mode': st and st['mode'],
            'aprs': ap and ap['mhz'], 'voice': vo and vo['mhz'],
            'digital': [{'mhz': d['mhz'], 'what': d['what'], 'proto': PROTO_NAMES.get(d['proto'], d['proto'])}
                        for d in s['down'] if d['kind'] == 'digital'],
            'downs': [{'kind': d['kind'], 'mhz': d['mhz'], 'text': describe(d)} for d in s['down']],
            'long': s['long'], 'call': s['call'], 'band': '+'.join(bands(name))}


def main(argv):
    if not argv:
        print(__doc__)
        return 1
    cmd, args = argv[0], argv[1:]
    env = os.environ.get('SATELLITES', os.environ.get('HAM_SATS', ''))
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
    elif cmd == 'bands' and args and args[0] in SATS:
        print(' '.join(bands(args[0])))
    elif cmd == 'active' and len(args) >= 2 and args[0] in SATS:
        print('yes' if active(args[0], args[1], args[2] if len(args) > 2 else env) else 'no')
    elif cmd == 'plan' and args and args[0] in SATS:
        print(json.dumps(plan(args[0])))
    elif cmd == 'channels' and len(args) == 2 and args[0] in SATS:
        for c in channels(args[0], args[1]):
            print(' '.join(c))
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
