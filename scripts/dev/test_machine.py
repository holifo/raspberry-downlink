#!/usr/bin/env python3
"""scripts/tools/machine.py on made-up hardware (run by check_syntax.sh)."""
import os
import subprocess
import sys
import tempfile

TOOL = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), 'scripts/tools/machine.py')
CASES = [      # device-tree model, DMI vendor, product, version -> name, full name
    ('Raspberry Pi 4 Model B Rev 1.4\0', '', '', '', 'Pi', 'Raspberry Pi 4 Model B Rev 1.4'),
    ('Radxa ROCK 5B\0', '', '', '', 'Radxa ROCK 5B', 'Radxa ROCK 5B'),
    ('', 'GIGABYTE', 'GB-BACE-3160', '1.x', 'BRIX', 'GIGABYTE GB-BACE-3160'),
    ('', 'Gigabyte Technology Co., Ltd.', 'B450M DS3H', 'Default string', 'PC', 'Gigabyte Technology Co. Ltd. B450M DS3H'),
    ('', 'Intel(R) Client Systems', 'NUC8i5BEH', 'J72747-306', 'NUC', 'Intel(R) Client Systems NUC8i5BEH'),
    ('', 'Dell Inc.', 'OptiPlex 3050', '', 'OptiPlex 3050', 'Dell Inc. OptiPlex 3050'),
    ('', 'LENOVO', '10M7000ABC', 'ThinkCentre M710q', 'ThinkCentre M710q', 'LENOVO ThinkCentre M710q (10M7000ABC)'),
    ('', 'HP', 'HP EliteDesk 800 G3 DM 35W', '', 'HP EliteDesk 800 G3 DM 35W', 'HP EliteDesk 800 G3 DM 35W'),
    ('', 'To Be Filled By O.E.M.', 'To Be Filled By O.E.M.', '', 'PC', 'PC'),
    ('', 'System manufacturer', 'System Product Name', 'System Version', 'PC', 'PC'),
    ('', 'QEMU', 'Standard PC (Q35 + ICH9, 2009)', '', 'PC', None),
    ('', 'Micro-Star International Co., Ltd.', 'MS-7B98', '1.0', 'PC', 'Micro-Star International Co. Ltd. MS-7B98'),
    ('', "<b>x'$(id)", "`id`<script>Evil", '', None, None),
    ('', '', '', '', 'PC', 'PC'),
]
bad = 0
for board, vendor, product, version, want, whole in CASES:
    with tempfile.TemporaryDirectory() as t:
        os.makedirs(t + '/proc/device-tree')
        os.makedirs(t + '/sys/class/dmi/id')
        for path, text in (('/proc/device-tree/model', board), ('/sys/class/dmi/id/sys_vendor', vendor),
                           ('/sys/class/dmi/id/product_name', product), ('/sys/class/dmi/id/product_version', version)):
            if text:
                with open(t + path, 'w') as f:
                    f.write(text + '\n')
        env = dict(os.environ, MACHINE_ROOT=t)
        got = [subprocess.run([sys.executable, TOOL] + a, env=env, capture_output=True, text=True).stdout.strip() for a in ([], ['full'])]
    if (want and got[0] != want) or (whole and got[1] != whole) or set('<>\'"`$&') & set(''.join(got)):
        bad += 1
        print('FAIL machine name for %r: %r' % ((board, vendor, product, version), got))
print('machine name tests: %s' % ('%d failed' % bad if bad else 'passed'))
sys.exit(1 if bad else 0)
