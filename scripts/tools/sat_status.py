#!/usr/bin/env python3
"""Are the satellites this station records still on the air? (v1.15.0)

Once a week (scripts/sat_status.sh, setting sat_status_check) this asks SatNOGS DB, the community's
satellite and transmitter list, about every satellite in the `satellites` setting and compares it
with the station's own catalogue (ham_sats.py):

  - the satellite has re-entered or is marked dead in SatNOGS DB
  - a downlink the station records is marked inactive there (alive false, or status inactive/invalid)
  - SatNOGS DB knows no transmitter within 10 kHz of a downlink the station records

The result goes to $STATUS_DIR/sat-status.json, which the Home tab and the Satellites page show.
Nothing is changed by itself: the satellites stay in the setting until the owner removes them.

    sat_status.py check OUT SETTING            ask SatNOGS DB, write OUT, print a summary
    sat_status.py check OUT SETTING --from DIR read DIR/sat-<norad>.json, DIR/tx-<norad>.json (tests)

Exit 0 when OUT was written, 1 when SatNOGS DB could not be reached at all (OUT is kept)."""
import json
import os
import sys
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ham_sats  # noqa: E402

API = 'https://db.satnogs.org/api'
NEAR_HZ = 10000          # a transmitter this close to our downlink is the same one (Doppler, drift)
UA = 'Raspberry-Downlink (satellite status check)'


def fetch(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept': 'application/json'})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read().decode('utf-8'))


def get(norad, src):
    """(satellite record or None, [transmitters]) for one NORAD number."""
    if src:
        def load(name):
            try:
                with open(os.path.join(src, name), encoding='utf-8') as f:
                    return json.load(f)
            except OSError:
                return []
        sats, txs = load('sat-%d.json' % norad), load('tx-%d.json' % norad)
    else:
        sats = fetch('%s/satellites/?norad_cat_id=%d&format=json' % (API, norad))
        txs = fetch('%s/transmitters/?satellite__norad_cat_id=%d&format=json' % (API, norad))
    sat = sats[0] if isinstance(sats, list) and sats else (sats if isinstance(sats, dict) else None)
    return sat, txs if isinstance(txs, list) else []


def tx_alive(t):
    status = str(t.get('status') or '').lower()
    return t.get('alive', True) is not False and status not in ('inactive', 'invalid')


def judge(name, sat, txs):
    """The problems of one satellite: [{'what': gone|dead|tx_off|tx_unknown, 'mhz', 'kind'}]."""
    out = []
    status = str((sat or {}).get('status') or '').lower()
    if status == 're-entered' or (sat or {}).get('decayed'):
        return [{'what': 'gone'}]
    if status == 'dead':
        out.append({'what': 'dead'})
    seen = set()
    for d in ham_sats.SATS[name]['down']:
        hz = int(round(d['mhz'] * 1e6))
        if hz in seen:              # one frequency, two uses (the ISS's 145.800)
            continue
        seen.add(hz)
        near = [t for t in txs if t.get('downlink_low')
                and abs(int(t['downlink_low']) - hz) <= NEAR_HZ]
        if not near:
            out.append({'what': 'tx_unknown', 'mhz': d['mhz'], 'kind': d['kind']})
        elif not any(tx_alive(t) for t in near):
            if 'event' in str(d.get('mode', '')).lower():
                continue            # on only during events (the ISS's SSTV): inactive in between
            out.append({'what': 'tx_off', 'mhz': d['mhz'], 'kind': d['kind']})
    return out


def check(out_path, setting, src=None):
    result, asked, failed = {}, 0, 0
    for name in ham_sats.enabled(setting):
        norad = ham_sats.SATS[name]['norad']
        try:
            sat, txs = get(norad, src)
            asked += 1
        except Exception as e:      # one satellite failing doesn't stop the others
            failed += 1
            result[name] = {'norad': norad, 'error': str(e)[:120]}
            continue
        result[name] = {'norad': norad, 'status': (sat or {}).get('status') or 'unknown',
                        'problems': judge(name, sat, txs)}
        if not src:
            time.sleep(1)           # gently: one satellite a second
    if not asked and failed:
        print('SatNOGS DB could not be reached (%d satellites)' % failed)
        return 1
    data = {'made': int(time.time()), 'source': 'db.satnogs.org', 'sats': result}
    tmp = out_path + '.tmp'
    with open(tmp, 'w', encoding='utf-8') as f:
        json.dump(data, f, indent=1)
    os.replace(tmp, out_path)
    bad = {n: r['problems'] for n, r in result.items() if r.get('problems')}
    print('%d satellite(s) checked, %d with a remark%s' % (
        asked, len(bad), ': ' + '; '.join('%s %s' % (n, ', '.join(
            p['what'] + ('@%.3f' % p['mhz'] if 'mhz' in p else '') for p in ps)) for n, ps in bad.items())
        if bad else ''))
    return 0


def main(argv):
    if len(argv) >= 4 and argv[1] == 'check':
        src = argv[argv.index('--from') + 1] if '--from' in argv else None
        return check(argv[2], argv[3], src)
    sys.exit(__doc__)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
