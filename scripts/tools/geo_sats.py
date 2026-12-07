#!/usr/bin/env python3
"""Geostationary weather satellites whose LRIT/HRIT (xRIT) broadcast SatDump 1.2.3 decodes
(v2.21.0, public issue #8; docs/geostationary.md).

They sit over one point of the equator, so a dish (about 60 cm to 1 m for LRIT, 1 m or more for
HRIT) with its own 1.7 GHz LNA points at one of them for good and receives it all day:
receive_geo.sh runs SatDump without stop and geo_collect.py takes the full-disk pictures as they
are finished. One satellite at a time (setting geo_sat).

  geo_sats.py catalogue [LAT LON ALT]   every satellite: position, modes, frequencies, and with a
                                        station its azimuth and elevation
  geo_sats.py check VALUE               exit 1 with a message when VALUE (geo_sat) isn't known
  geo_sats.py names                     the names, one per line
  geo_sats.py look NAME LAT LON ALT     "<azimuth> <elevation>" (degrees, one decimal)
  geo_sats.py plan NAME MODE RECEIVER   JSON: pipeline, mhz, rate (S/s), mode used, symbol rate,
                                        ok (false: this receiver can't take that mode) and why
  geo_sats.py json LAT LON ALT          JSON for the web panel (every satellite, with az/el)

RECEIVER is receiver_type's spelling (rtlsdr, airspy_mini, airspy_r2, hackrf, sdrplay, mirisdr).
The positions were checked on 07/12/2026 (WMO OSCAR, NOAA, KMA, CMA, Roshydromet news and
RTL-SDR.com); update POS and NOTE when a satellite moves.
"""
import json
import math
import sys

# name: (longitude E, operator, {mode: (SatDump pipeline, MHz, symbol rate, roll-off)}, note)
# The first mode is the default: the one a small dish and an RTL-SDR can take.
SATS = {
    'ELEKTRO-L5': (76.0, 'Roshydromet', {
        'lrit': ('elektro_lrit', 1691.0, 294000, 0.5),
        'hrit': ('elektro_hrit', 1691.0, 1150000, 0.5)},
        'launched 12/2/2026, sending LRIT and HRIT from 76° E'),
    'ELEKTRO-L4': (165.8, 'Roshydromet', {
        'lrit': ('elektro_lrit', 1691.0, 294000, 0.5),
        'hrit': ('elektro_hrit', 1691.0, 1150000, 0.5)},
        'over the Pacific'),
    'ELEKTRO-L3': (-14.5, 'Roshydromet', {
        'lrit': ('elektro_lrit', 1691.0, 294000, 0.5),
        'hrit': ('elektro_hrit', 1691.0, 1150000, 0.5)},
        'moved to 14.5° W in 2026 (Europe and Africa); check that it is sending'),
    'GK-2A': (128.2, 'KMA', {
        'lrit': ('gk2a_lrit', 1692.14, 128000, 0.5),
        'hrit': ('gk2a_hrit', 1695.4, 3000000, 0.5)},
        'Korea; HRIT needs 6 MS/s (not an RTL-SDR)'),
    'GOES-19': (-75.2, 'NOAA', {
        'hrit': ('goes_hrit', 1694.1, 927000, 0.5)},
        'GOES-East: HRIT/EMWIN, the Americas'),
    'GOES-18': (-137.2, 'NOAA', {
        'hrit': ('goes_hrit', 1694.1, 927000, 0.5)},
        'GOES-West: HRIT/EMWIN, the Pacific and the Americas'),
    'FY-4A': (123.5, 'CMA', {
        'lrit': ('fengyun4_a_lrit', 1697.0, 90000, 0.25),
        'hrit': ('fengyun4_a_hrit23', 1679.0, 1000000, 0.25)},
        'China; moved to 123.5° E in 2025'),
    'FY-4B': (105.0, 'CMA', {
        'lrit': ('fengyun4_b_lrit', 1697.0, 120000, 0.25)},
        'China, the operational FY-4 over Asia'),
}

# the sample rates each receiver can give SatDump, smallest first (an RTL-SDR drops samples
# above about 2.4 MS/s)
RATES = {
    'rtlsdr': [1.024e6, 2.048e6, 2.4e6],
    'rtltcp': [1.024e6, 2.048e6],
    'airspy_mini': [3e6, 6e6],
    'airspy_r2': [2.5e6, 10e6],
    'hackrf': [2e6, 4e6, 8e6, 10e6],
    'sdrplay': [2e6, 6e6, 8e6],
    'mirisdr': [2e6, 4e6, 8e6],
}
SOURCE = {'rtlsdr': 'rtlsdr', 'rtltcp': 'rtltcp', 'airspy_mini': 'airspy', 'airspy_r2': 'airspy',
          'hackrf': 'hackrf', 'sdrplay': 'sdrplay', 'mirisdr': 'mirisdr'}


def norm(name):
    return (name or '').strip().upper()


def look(name, lat, lon, alt):
    """Azimuth and elevation (degrees) of satellite NAME from the station (WGS84, metres)."""
    a, f = 6378137.0, 1 / 298.257223563
    e2 = f * (2 - f)
    p, l = math.radians(lat), math.radians(lon)
    n = a / math.sqrt(1 - e2 * math.sin(p) ** 2)
    st = ((n + alt) * math.cos(p) * math.cos(l), (n + alt) * math.cos(p) * math.sin(l),
          (n * (1 - e2) + alt) * math.sin(p))
    r, sl = 42164170.0, math.radians(SATS[name][0])
    d = (r * math.cos(sl) - st[0], r * math.sin(sl) - st[1], -st[2])
    east = -math.sin(l) * d[0] + math.cos(l) * d[1]
    north = -math.sin(p) * math.cos(l) * d[0] - math.sin(p) * math.sin(l) * d[1] + math.cos(p) * d[2]
    up = math.cos(p) * math.cos(l) * d[0] + math.cos(p) * math.sin(l) * d[1] + math.sin(p) * d[2]
    az = math.degrees(math.atan2(east, north)) % 360
    el = math.degrees(math.atan2(up, math.hypot(east, north)))
    return round(az, 1), round(el, 1)


def plan(name, mode, receiver):
    lon, op, modes, note = SATS[name]
    used = mode if mode in modes else next(iter(modes))
    pipe, mhz, sym, alpha = modes[used]
    rates = RATES.get(receiver, [])
    need = sym * (1 + alpha)            # the signal's width
    rate = next((r for r in rates if need <= 0.85 * r and r >= 2 * sym), None)
    out = {'sat': name, 'lon': lon, 'mode': used, 'asked': mode, 'pipeline': pipe, 'mhz': mhz, 'symbolrate': sym,
           'rate': rate or 0, 'source': SOURCE.get(receiver, receiver), 'ok': rate is not None,
           'why': ''}
    if rate is None:
        out['why'] = '{} {} needs about {:.1f} MS/s; {} gives at most {:.1f} MS/s'.format(
            name, used.upper(), max(need / 0.85, 2 * sym) / 1e6, receiver,
            (rates[-1] if rates else 0) / 1e6)
    elif used != mode:
        out['why'] = '{} sends no {}: recording its {}'.format(name, mode.upper(), used.upper())
    return out


def catalogue(station=None):
    rows = []
    for name, (lon, op, modes, note) in SATS.items():
        pos = '{:.1f}° {}'.format(abs(lon), 'E' if lon >= 0 else 'W')
        m = ', '.join('{} {} MHz'.format(k.upper(), v[1]) for k, v in modes.items())
        line = '{:<11} {:>8}  {:<11} {}'.format(name, pos, op, m)
        if station:
            az, el = look(name, *station)
            line += '  az {:5.1f} el {:5.1f}{}'.format(az, el, '' if el >= 5 else '  (not visible)')
        rows.append(line + '\n            ' + note)
    return '\n'.join(rows)


def main(a):
    if len(a) >= 1 and a[0] == 'catalogue':
        print(catalogue(tuple(float(x) for x in a[1:4]) if len(a) >= 4 else None))
        return 0
    if len(a) == 1 and a[0] == 'names':
        print('\n'.join(SATS))
        return 0
    if len(a) == 2 and a[0] == 'check':
        v = norm(a[1])
        if v and v not in SATS:
            print('geo_sat: "{}" is not a geostationary satellite this knows ({})'.format(
                a[1], ', '.join(SATS)), file=sys.stderr)
            return 1
        return 0
    if len(a) == 5 and a[0] == 'look':
        name = norm(a[1])
        if name not in SATS:
            return 1
        print('{} {}'.format(*look(name, float(a[2]), float(a[3]), float(a[4]))))
        return 0
    if len(a) == 4 and a[0] == 'plan':
        name = norm(a[1])
        if name not in SATS:
            print(json.dumps({'ok': False, 'why': 'unknown satellite ' + a[1]}))
            return 1
        print(json.dumps(plan(name, a[2].strip().lower(), a[3].strip())))
        return 0
    if len(a) == 4 and a[0] == 'json':
        st = (float(a[1]), float(a[2]), float(a[3]))
        out = {}
        for name, (lon, op, modes, note) in SATS.items():
            az, el = look(name, *st)
            out[name] = {'lon': lon, 'operator': op, 'note': note, 'az': az, 'el': el,
                         'modes': {k: {'mhz': v[1], 'pipeline': v[0], 'symbolrate': v[2]}
                                   for k, v in modes.items()}}
        print(json.dumps(out))
        return 0
    print(__doc__.split('\n\n')[2], file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
