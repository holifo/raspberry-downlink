#!/usr/bin/env python3
"""Send decoded frames to SatNOGS DB as telemetry (v1.9.0, setting satnogs_upload).

    satnogs_sids.py FRAMES.json NORAD [--dry-run]

FRAMES.json   [{"t": Unix time or null, "hex": "..."}] (digital_decode.py --frames)
NORAD         the satellite's catalogue number (ham_sats.py norad NAME)

Environment: CALLSIGN (sent as the source), LAT, LON (the station, decimal degrees), START (Unix
time used for a frame with no time of its own), DOWNLINK_VERSION.

Each frame is one POST to https://db.satnogs.org/api/telemetry/ in the Simple Downlink Share
Convention (SiDS): noradID, source, timestamp (UTC, ISO 8601), frame (hex), locator longLat,
longitude / latitude as 23.7300E / 37.9800N. No account is needed; the frames are public on
db.satnogs.org under the callsign. The times are the recording's (gr-satellites stamps the frames
it decodes from it): within the pass, not to the second.

stdout   "<sent> <failed>"; errors to stderr. Never more than MAX frames a pass.
"""
import datetime
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

URL = 'https://db.satnogs.org/api/telemetry/'
MAX = 500


def iso(t):
    return datetime.datetime.fromtimestamp(t, datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%S.') + \
        '%03dZ' % int((t % 1) * 1000)


def main(a):
    if len(a) < 2:
        print(__doc__)
        return 1
    dry = '--dry-run' in a
    call = os.environ.get('CALLSIGN', '').strip().upper()
    if not call:
        print('satnogs_sids: no callsign set, nothing sent', file=sys.stderr)
        print('0 0')
        return 0
    lat, lon = float(os.environ.get('LAT', '0')), float(os.environ.get('LON', '0'))
    start = float(os.environ.get('START', '0') or 0)
    try:
        frames = json.load(open(a[0]))
    except (OSError, ValueError):
        frames = []
    base = {'noradID': str(int(a[1])), 'source': call, 'locator': 'longLat',
            'longitude': '%.4f%s' % (abs(lon), 'E' if lon >= 0 else 'W'),
            'latitude': '%.4f%s' % (abs(lat), 'N' if lat >= 0 else 'S'),
            'version': 'Raspberry-Downlink ' + os.environ.get('DOWNLINK_VERSION', '')}
    sent = failed = 0
    for fr in frames[:MAX]:
        t = fr.get('t') or start or time.time()
        body = dict(base, timestamp=iso(float(t)), frame=fr['hex'])
        if dry:
            print(json.dumps(body), file=sys.stderr)
            sent += 1
            continue
        data = urllib.parse.urlencode(body).encode()
        for attempt in (1, 2):
            try:
                req = urllib.request.Request(URL, data=data, method='POST',
                                             headers={'User-Agent': base['version'].strip()})
                with urllib.request.urlopen(req, timeout=20) as r:
                    if 200 <= r.status < 300:
                        sent += 1
                        break
            except urllib.error.HTTPError as e:
                if attempt == 2 or e.code < 500:
                    print('satnogs_sids: HTTP %d for a frame' % e.code, file=sys.stderr)
                    failed += 1
                    break
            except (urllib.error.URLError, OSError) as e:
                if attempt == 2:
                    print('satnogs_sids: %s' % e, file=sys.stderr)
                    failed += 1
            time.sleep(2)
        time.sleep(0.2)
    print(sent, failed)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
