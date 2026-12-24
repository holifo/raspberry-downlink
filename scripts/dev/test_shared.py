#!/usr/bin/env python3
"""What this project tells the others about its passes (run by check_syntax.sh)."""
import json
import os
import sqlite3
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'scripts/tools'))
from shared_passes import passes, serials  # noqa: E402

two = {'sdrs': {'70cm': {'main': True, 'serial': '2'}, '2m': {'main': False, 'serial': '1'}}}
one = {'sdrs': {'70cm': {'main': True, 'serial': '2'}, '2m': {'main': False, 'serial': '2', 'off': 'sdr'}}}
assert serials(json.dumps(two)) == ['1', '2']
assert serials(json.dumps(one)) == ['2']                       # the 2 m band is left out: its dongle is free
for unknown in (None, '', '{}', '[]', 'x', '{"sdrs": {}}', '{"sdrs": {"2m": {"main": true}}}',
                '{"sdrs": {"2m": {"serial": "1"}, "70cm": {"serial": ""}}}'):
    assert serials(unknown) is None, unknown
assert passes([{'sat': 'ISS', 'start': 1, 'end': 2, 'plan': None}]) == [{'sat': 'ISS', 'start': 1, 'end': 2}]

# shared_passes in common.sh, with a real database
with tempfile.TemporaryDirectory() as t:
    db = sqlite3.connect(t + '/p.db')
    db.execute('CREATE TABLE predict_passes (sat_name text, pass_start integer, pass_end integer, is_active integer, plan text)')
    db.executemany('INSERT INTO predict_passes VALUES (?,?,?,?,?)', [
        ('OLD', 1, 2, 1, None), ('SONATE-2', 4000000000, 4000000600, 1, json.dumps(one)), ('OFF', 4000000000, 4000000600, 0, None)])
    db.commit()
    db.close()
    fn = subprocess.run(['sed', '-n', '/^shared_passes()/,/^}/p', ROOT + '/scripts/common.sh'], capture_output=True, text=True).stdout
    sq = t + '/sqlite3'                                         # the command line tool may not be on this machine
    with open(sq, 'w') as f:
        f.write('#!/usr/bin/env python3\nimport json,sqlite3,sys\nc=sqlite3.connect(sys.argv[2]); c.row_factory=sqlite3.Row\n'
                "print(json.dumps([dict(r) for r in c.execute(sys.argv[3].rstrip().rstrip(';'))]))\n")
    os.chmod(sq, 0o755)
    subprocess.run(['bash', '-c', fn + '\nshared_passes'], check=True,
                   env=dict(os.environ, SQLITE3=sq, DB_FILE=t + '/p.db', SHARED_DIR=t, DOWNLINK_HOME=ROOT))
    got = json.load(open(t + '/downlink-passes.json'))['passes']
    assert got == [{'sat': 'SONATE-2', 'start': 4000000000, 'end': 4000000600, 'serials': ['2']}], got
print('shared passes tests: passed')
