#!/usr/bin/env python3
"""Space weather for the Home tab (v2.15.0): NOAA SWPC's planetary K index.

    space_weather.py OUT.json [KP_FILE FORECAST_FILE]

Downloads the observed Kp list and the 3-day Kp forecast from services.swpc.noaa.gov (or reads
the two files given, for tests) and writes OUT.json:

    {"kp": 2.33, "kp_time": <epoch of the newest observed value>, "max24": <highest observed in
     the last 24 h>, "forecast": <highest predicted in the next 24 h>, "made": <epoch>,
     "source": "NOAA SWPC"}

Both the old file layout (an array of arrays, the first one the column names, values as text)
and the one SWPC moved to in 2026 (an array of objects with numbers) are read. Exits 1 without
touching OUT when nothing usable came back, so the last good file stays.
"""
import calendar
import json
import os
import sys
import time
import urllib.request

KP_URL = 'https://services.swpc.noaa.gov/products/noaa-planetary-k-index.json'
FC_URL = 'https://services.swpc.noaa.gov/products/noaa-planetary-k-index-forecast.json'
UA = {'User-Agent': 'raspberry-downlink (satellite ground station)'}


def fetch(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=30) as r:
        return json.loads(r.read().decode('utf-8'))


def rows(data):
    """Records as dicts with lower-case keys, from either layout."""
    if not isinstance(data, list) or not data:
        return []
    if isinstance(data[0], list):
        head = [str(h).strip().lower() for h in data[0]]
        return [dict(zip(head, r)) for r in data[1:] if isinstance(r, list)]
    return [{str(k).strip().lower(): v for k, v in r.items()} for r in data if isinstance(r, dict)]


def when(tag):
    """'2026-12-06 09:00:00.000' or '2026-12-06T09:00:00' (UTC) -> epoch, else None."""
    s = str(tag or '').strip().replace('T', ' ').replace('Z', '')
    for fmt, n in (('%Y-%m-%d %H:%M:%S', 19), ('%Y-%m-%d %H:%M', 16)):
        try:
            return calendar.timegm(time.strptime(s[:n], fmt))
        except ValueError:
            continue
    return None


def kp_of(r):
    v = r.get('kp', r.get('kp_index', r.get('estimated_kp')))
    try:
        return float(v)
    except (TypeError, ValueError):
        return None


def series(data):
    out = []
    for r in rows(data):
        t, k = when(r.get('time_tag')), kp_of(r)
        if t is not None and k is not None:
            out.append((t, k, str(r.get('observed', '')).strip().lower()))
    return sorted(out)


def main():
    if len(sys.argv) not in (2, 4):
        print(__doc__.strip(), file=sys.stderr)
        return 2
    out = sys.argv[1]
    try:
        if len(sys.argv) == 4:
            kp = json.load(open(sys.argv[2]))
            fc = json.load(open(sys.argv[3]))
        else:
            kp = fetch(KP_URL)
            try:
                fc = fetch(FC_URL)
            except Exception as e:   # the forecast is a bonus
                print('Kp forecast not fetched: %s' % e, file=sys.stderr)
                fc = []
    except Exception as e:
        print('Kp not fetched: %s' % e, file=sys.stderr)
        return 1
    now = time.time()
    obs = series(kp)
    if not obs:
        print('Kp: no values in the reply', file=sys.stderr)
        return 1
    t_last, k_last, _ = obs[-1]
    recent = [k for t, k, _ in obs if t >= now - 24 * 3600]
    ahead = [k for t, k, o in series(fc) if o in ('predicted', 'estimated', '') and now - 3 * 3600 <= t <= now + 24 * 3600]
    res = {'kp': round(k_last, 2), 'kp_time': int(t_last),
           'max24': round(max(recent), 2) if recent else None,
           'forecast': round(max(ahead), 2) if ahead else None,
           'made': int(now), 'source': 'NOAA SWPC'}
    tmp = out + '.tmp'
    with open(tmp, 'w') as f:
        json.dump(res, f)
    os.chmod(tmp, 0o644)
    os.replace(tmp, out)
    print('Kp %.1f (highest in 24 h %s, forecast %s)' % (k_last, res['max24'], res['forecast']))
    return 0


if __name__ == '__main__':
    sys.exit(main())
