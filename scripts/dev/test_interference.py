#!/usr/bin/env python3
"""The interference tools (v1.22.0): interference.py on a made-up pass, and a whole run of
noise_meter.py with a made-up rtl_sdr whose power supply is unplugged after a few seconds.

    scripts/dev/test_interference.py      exit status 0 when nothing failed"""
import json
import os
import sqlite3
import subprocess
import sys
import tempfile
import time

import numpy as np

REPO = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
TOOLS = os.path.join(REPO, 'scripts', 'tools')
sys.path.insert(0, TOOLS)
import interference as I

bad = 0


def check(name, ok, note=''):
    global bad
    bad += not ok
    print('{} {}{}'.format('ok  ' if ok else 'FAIL', name, '' if ok else ': ' + str(note)))


RATE, N = 2381400, 8192
rng = np.random.default_rng(1)
tmp = tempfile.mkdtemp()
live = os.path.join(tmp, 'srv', 'images', 'live')
os.makedirs(live)


# a pass: noise, a line 6 kHz under 145.825, packets on 145.825 a tenth of the time
def a_pass(line, db=30):
    centre = 145.825e6 - 264600
    fft = 20 + rng.normal(0, 1, (300, N))
    k = lambda hz: int(round((hz - centre) * N / RATE + N / 2))
    if line:
        fft[:, k(line)] += db
    fft[::10, k(145.825e6) - 3:k(145.825e6) + 4] += 35
    p = os.path.join(tmp, 'spectrum.npz')
    np.savez(p, t=np.arange(300.0), fft=fft.astype(np.float16), rate=RATE, center_hz=centre, target_hz=145.825e6)
    return p


out = os.path.join(live, 'interference.json')
now = int(time.time())
for i in range(7):
    p = subprocess.run([sys.executable, os.path.join(TOOLS, 'interference.py'), 'pass', a_pass(145.819e6), 'NO-44', str(now + i), out,
                        'aprs:145.825'], capture_output=True, text=True)
c = json.load(open(out))['channels'].get('NO-44 145.825', {})
check('a steady line in the channel', c and abs(c['seen'][-1][1] - 30) < 3 and abs(c['seen'][-1][2] - 145.819) < 0.0005, p.stdout + p.stderr)
check('the newest five passes are kept', [s[0] for s in c.get('seen', [])] == [now + i for i in range(2, 7)], c)
r = I.of_pass(a_pass(None), [('aprs', 145.825)])
check('packets alone are not interference', r[0][2] < 3, r)
r = I.of_pass(a_pass(145.845e6), [('aprs', 145.825)])
check('nor a line outside the channel', r[0][2] < 3, r)
check('a channel outside the recording is left out', I.of_pass(a_pass(None), [('sstv', 137.1)]) == [], '')

# the meter, with an rtl_sdr that sends a comb for 5 s and then noise
fake = os.path.join(tmp, 'bin')
os.makedirs(fake)
with open(os.path.join(fake, 'rtl_sdr'), 'w') as f:
    f.write('#!%s\n' % sys.executable + r'''
import sys, time, numpy as np
rng = np.random.default_rng(2); n = 2400000; t = np.arange(n)
noise = (rng.normal(0, 6, n) + 1j * rng.normal(0, 6, n)).astype(np.complex64)
comb = sum(0.9 * np.exp(2j * np.pi * (k * 30500 % n) * t / n) for k in range(-36, 37)).astype(np.complex64)
def u8(z):
    x = np.empty(2 * n, np.float32); x[0::2], x[1::2] = z.real, z.imag
    return np.clip(x + 127.5, 0, 255).astype(np.uint8).tobytes()
a, b = u8(noise + comb), u8(noise)
t0 = time.time(); i = 0
while True:
    sys.stdout.buffer.write(a if i < 5 else b); i += 1
    time.sleep(max(0, t0 + i * 0.5 - time.time()))
''')
os.chmod(os.path.join(fake, 'rtl_sdr'), 0o755)
home = os.path.join(tmp, 'home')
os.makedirs(os.path.join(home, '.ground-station'))
os.makedirs(os.path.join(home, 'dl', 'tmp'))
os.symlink(os.path.join(REPO, 'scripts'), os.path.join(home, 'dl', 'scripts'))
db = os.path.join(home, 'panel.db')
con = sqlite3.connect(db)
con.execute('CREATE TABLE predict_passes (sat_name TEXT, pass_start INT, pass_end INT, is_active INT, plan TEXT)')
con.commit()
env = dict(os.environ, HOME=home, DOWNLINK_HOME=os.path.join(home, 'dl'), DB_FILE=db, IMAGE_OUTPUT=os.path.join(tmp, 'srv', 'images'),
           PATH=fake + ':' + os.environ['PATH'], RD1_FAKE_RTLSDR='Realtek|RTL|00000001;Realtek|RTL|00000002',
           SATELLITES='ISS NO-44', SDR_70CM_DEVICE='00000002', SDR_2M_DEVICE='meteor', DEFAULT_GAIN='40',
           DOWNLINK_LOG=os.path.join(tmp, 'log'))
json.dump({'dongles': [{'serial': '00000001', 'role': 'meteor'}]}, open(os.path.join(home, '.ground-station', 'claims-satwx.json'), 'w'))


def meter(act, *a, say=None):
    p = subprocess.run([sys.executable, os.path.join(TOOLS, 'noise_meter.py'), act] + list(a), env=env, capture_output=True,
                       text=True, input=json.dumps(say or {}))
    try:
        return json.loads(p.stdout)
    except ValueError:
        return {'stderr': p.stderr}


def now_live():
    return json.load(open(os.path.join(live, 'noise-meter.json')))


def passes(path, rows):
    json.dump({'serial': '00000001', 'passes': rows}, open(os.path.join(home, '.ground-station', path), 'w'))


s = meter('status')
check('both bands, 2 m on the shared dongle', [(b['band'], b['serial'], b['shared']) for b in s.get('bands', [])] ==
      [('2m', '00000001', True), ('70cm', '00000002', False)], s)
passes('satwx-passes.json', [{'sat': 'METEOR-M2-3', 'start': int(time.time()) + 180, 'end': int(time.time()) + 900}])
s = meter('start', say={'band': '2m'})
check('not just before a Meteor pass', s.get('error') == 'pass' and 'METEOR' in s.get('pass', ''), s)
passes('satwx-passes.json', [])
t = int(time.time())
con.execute("INSERT INTO predict_passes VALUES ('ISS', ?, ?, 1, ?)", (t + 90, t + 600, json.dumps({'sdrs': {'70cm': {'serial': '00000002'}}})))
con.commit()
s = meter('start', say={'band': '70cm'})
check("nor before a pass on the band's own dongle", s.get('error') == 'pass', s)
s = meter('start', say={'band': '2m'})
check('a pass on the other dongle does not matter', s.get('ok'), s)
seen, held, end = [], '', time.time() + 20
while time.time() < end:
    d = now_live()
    if d.get('state') == 'on' and (not seen or d['t'] != seen[-1]['t']):
        seen.append(d)
        for h in os.listdir(os.path.join(home, '.ground-station', 'holds')):
            held = open(os.path.join(home, '.ground-station', 'holds', h)).read()
    if len(seen) > 3 and seen[-1]['level'] < 3:
        break
    time.sleep(0.1)
check('the comb is measured', seen and seen[0]['level'] > 15 and seen[0]['lines'] > 50, [x.get('level') for x in seen])
check('unplugged, the number falls', seen and seen[-1]['level'] < 3 and seen[-1]['lines'] == 0, [(x['level'], x['lines']) for x in seen])
check("each satellite's channel", seen and {n[0] for n in seen[0]['near']} == {'ISS', 'NO-44'} and all(n[2] < 3 for n in seen[-1]['near']),
      seen and seen[-1]['near'])
check('the other projects are told', held.split() == ['0', '00000001'], held)
s = meter('yield', '1')
check('a pass on the other dongle leaves it alone', s.get('stopped') is False, s)
s = meter('yield', '0')
d = now_live()
check('a pass stops it', s.get('stopped') and d.get('state') == 'ended' and d.get('why') == 'pass', d.get('why'))
check('nothing is left behind', not os.listdir(os.path.join(home, '.ground-station', 'holds')) and
      not os.path.exists(os.path.join(home, 'dl', 'tmp', 'noise-meter.json')))
subprocess.run(['rm', '-rf', tmp])
sys.exit(1 if bad else 0)
