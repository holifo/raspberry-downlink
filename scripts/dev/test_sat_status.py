#!/usr/bin/env python3
"""The weekly satellite status check (scripts/tools/sat_status.py), with made-up SatNOGS DB answers
(run by check_syntax.sh)."""
import json
import os
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'scripts/tools'))
from sat_status import judge  # noqa: E402

iss_tx = [{'alive': True, 'status': 'active', 'downlink_low': 437825000},
          {'alive': False, 'status': 'inactive', 'downlink_low': 437550000},   # SSTV: events only
          {'alive': True, 'status': 'active', 'downlink_low': 437800000},
          {'alive': True, 'status': 'active', 'downlink_low': 145825000},
          {'alive': True, 'status': 'active', 'downlink_low': 145800000}]
assert judge('ISS', {'status': 'alive'}, iss_tx) == [], judge('ISS', {'status': 'alive'}, iss_tx)
assert judge('UMKA-1', {'status': 're-entered'}, []) == [{'what': 'gone'}]
assert judge('UMKA-1', {'status': 'alive', 'decayed': '2026-10-01'}, []) == [{'what': 'gone'}]
p = judge('NO-44', {'status': 'alive'}, [{'alive': False, 'status': 'inactive', 'downlink_low': 145827500}])
assert p == [{'what': 'tx_off', 'mhz': 145.825, 'kind': 'aprs'}], p        # 2.5 kHz off: the same transmitter
p = judge('NO-44', {'status': 'dead'}, [{'alive': True, 'downlink_low': 145900000}])
assert [x['what'] for x in p] == ['dead', 'tx_unknown'], p               # 75 kHz away: another one

with tempfile.TemporaryDirectory() as t:
    for name, data in {'sat-25544.json': [{'status': 'alive'}], 'tx-25544.json': iss_tx,
                       'sat-57172.json': [{'status': 're-entered'}], 'tx-57172.json': []}.items():
        with open(os.path.join(t, name), 'w') as f:
            json.dump(data, f)
    out = os.path.join(t, 'out.json')
    r = subprocess.run([sys.executable, '-I', os.path.join(ROOT, 'scripts/tools/sat_status.py'), 'check', out,
                        'ISS UMKA-1 UMKA-1@2026-01-01..2026-01-02 NOT-A-SAT', '--from', t],
                       capture_output=True, text=True)
    assert r.returncode == 0, r.stderr
    j = json.load(open(out))
    assert sorted(j['sats']) == ['ISS', 'UMKA-1'] and j['sats']['UMKA-1']['problems'] == [{'what': 'gone'}], j
print('sat_status tests: passed')
