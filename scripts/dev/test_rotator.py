#!/usr/bin/env python3
'''Tests of scripts/tools/rotator.py (the same file in Raspberry-SatWX and Raspberry-Downlink).

  python3 scripts/dev/test_rotator.py [-v]

The geometry and the clash rule always; with Hamlib's rotctld on PATH also the real protocol
against its dummy rotator (model 1): goto, status, stop, park, a peer's plan over HTTP and one
pass followed (replayed from a fixed TLE with ROTATOR_TEST_SHIFT).
'''
import http.server
import json
import os
import shutil
import socket
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'scripts', 'tools'))
import rotator  # noqa: E402

VERBOSE = '-v' in sys.argv
FAILS = []
TLE = '''METEOR-M2 3
1 57166U 23091A   26184.68036579  .00000027  00000+0  30645-4 0  9995
2 57166  98.6079 239.3206 0005025 116.1939 243.9757 14.24048310156863
'''


def check(ok, what):
  if not ok:
    FAILS.append(what)
    print('FAIL', what)
  elif VERBOSE:
    print('ok  ', what)


def cfg(**kw):
  c = rotator.Config()
  c.az_min, c.az_max, c.el_max, c.offset = 0, 360, 90, 0
  c.lead, c.tolerance, c.park, c.park_after = 60, 2, (0.0, 0.0), True
  c.lat, c.lon, c.alt, c.peer, c.project = 36.1, 28.08, 125, '', 'satwx'
  c.enable, c.sats = True, set()
  for k, v in kw.items():
    setattr(c, k, v)
  return c


def test_geometry():
  east = [(i, 60 + i * 2, 10 + i * 5) for i in range(10)]          # 60..78°, never crosses north
  mode, mv = rotator.plan_moves(east, cfg())
  check(mode == 'normal' and abs(mv[0][1] - 60) < 1e-6, 'a pass in the east: normal, as it is')
  north = [(i, (340 + i * 5) % 360, 30) for i in range(10)]        # 340 -> 25° across north
  mode, mv = rotator.plan_moves(north, cfg())
  check(mode == 'jump', 'across north on a 0-360 rotator without flip: one swing (%s)' % mode)
  check(all(0 <= m[1] <= 360 for m in mv), 'the swing stays within the limits')
  mode, mv = rotator.plan_moves(north, cfg(az_min=-180, az_max=540))
  check(mode == 'normal' and max(m[1] for m in mv) - min(m[1] for m in mv) < 50,
        'across north with overlap (-180..540): smooth, no swing')
  mode, mv = rotator.plan_moves(north, cfg(el_max=180))
  check(mode == 'flip' and all(m[2] >= 90 for m in mv) and all(0 <= m[1] <= 360 for m in mv),
        'across north with 180° elevation: flipped over the top')
  check(rotator.from_rotator(cfg(), 160 + 180, 150) == (160.0, 30.0), 'a flipped reading reads back true')
  mode, mv = rotator.plan_moves(east, cfg(offset=10))
  check(abs(mv[0][1] - 70) < 1e-6 and rotator.from_rotator(cfg(offset=10), 70, 20)[0] == 60.0,
        'the azimuth offset is added going out and taken off coming back')
  mv = [(0, 350.0, 10.0), (10, 10.0, 20.0)]
  check(rotator.at(mv, 5)[0] in (350.0, 10.0), 'a swing is not interpolated through the middle')
  check(abs(rotator.at([(0, 10.0, 0.0), (10, 30.0, 20.0)], 5)[0] - 20) < 1e-6, 'interpolated between points')
  check(rotator.to_rotator(cfg(), -10, 95) == (350.0, 90.0), 'by hand: wrapped azimuth, capped elevation')


def p(project, sat, start, dur, elev, lead=60):
  return {'project': project, 'sat': sat, 'start': start, 'end': start + dur, 'max_elev': elev, 'lead': lead}


def test_rule():
  a = p('satwx', 'METEOR-M2 3', 1000, 600, 40)
  b = p('downlink', 'ISS', 1300, 500, 70)
  c = p('downlink', 'SO-50', 3000, 600, 20)
  d = decide = rotator.decide([a, b, c])
  check([x['use'] for x in d] == ['clash', 'track', 'track'], 'the higher of two overlapping passes wins')
  check(d[0]['by']['sat'] == 'ISS', 'the loser names the winner')
  e = p('satwx', 'METEOR-M2 4', 1650, 600, 70)                     # same height as b, overlapping it
  d = rotator.decide([b, e])
  check([x['use'] for x in d] == ['track', 'clash'], 'same height: the earlier start wins')
  f = p('satwx', 'METEOR-M2 4', 1000, 600, 70)                     # same start and height as g
  g = p('downlink', 'AO-91', 1000, 600, 70)
  d1, d2 = rotator.decide([f, g]), rotator.decide([g, f])
  check(sorted(x['use'] for x in d1) == ['clash', 'track'] and
        {x['sat']: x['use'] for x in d1} == {x['sat']: x['use'] for x in d2},
        'a full tie still has one winner, whatever the order')
  h = p('satwx', 'METEOR-M2 3', 1000 + 600 + 30 + 60, 600, 10)     # starts (with lead) as a ends + settle
  check(rotator.winner(h, [a, h]) is None, 'back to back passes do not clash')
  # both stations decide alone: each sees the other's list; never both "track"
  for one, two in ((a, b), (e, b), (f, g)):
    w1 = rotator.winner(one, [one, two]) is None
    w2 = rotator.winner(two, [one, two]) is None
    check(w1 != w2, 'exactly one of %s / %s gets it' % (one['sat'], two['sat']))


def test_sats():
  '''ROTATOR_SATS: only the satellites on the list use the rotator (public issue #13).'''
  every, some = cfg(), cfg(sats=rotator.sat_list('meteor-m2-3, SO-50'))
  check(rotator.uses(every, 'ISS'), 'an empty list: every satellite')
  check(rotator.uses(some, 'METEOR-M2 3') and rotator.uses(some, 'SO-50') and not rotator.uses(some, 'ISS'),
        'a list: only those on it, spaces as dashes, any case')
  tmp = tempfile.mkdtemp()
  t = int(time.time())
  db = os.path.join(tmp, 'panel.db')
  make_db(db, [('ISS', t + 1000, t + 1600, 80), ('SO-50', t + 1200, t + 1900, 30)])
  c = cfg(db=db, sats=some.sats, status_dir=tmp)
  got = {x['sat']: x['use'] for x in rotator.cmd_plan(c)['passes']}
  check(got == {'ISS': 'off', 'SO-50': 'track'},
        'a higher pass of a satellite off the list does not take the rotator (%s)' % got)
  got = {x['sat']: x['use'] for x in rotator.cmd_plan(cfg(db=db))['passes']}
  check(got == {'ISS': 'track', 'SO-50': 'clash'}, 'without a list the higher pass wins (%s)' % got)
  check([x['sat'] for x in rotator.own_passes(c, t, t + 7200)] == ['SO-50'],
        'the pass that decides about parking is one that uses the rotator')
  check(rotator.cmd_track(c, tle_path, 'ISS', t + 1000, t + 1600) == 0 and not rotator.read_status(c),
        'a job left for a satellite off the list does nothing')
  shutil.rmtree(tmp, ignore_errors=True)


def free_port():
  s = socket.socket()
  s.bind(('127.0.0.1', 0))
  port = s.getsockname()[1]
  s.close()
  return port


class Peer(http.server.BaseHTTPRequestHandler):
  plan = {}

  def do_GET(self):
    body = json.dumps(Peer.plan).encode() if self.path == '/rotator/plan' else b'{}'
    self.send_response(200 if self.path == '/rotator/plan' else 404)
    self.send_header('Content-Type', 'application/json')
    self.end_headers()
    self.wfile.write(body)

  def log_message(self, *a):
    pass


def make_db(path, passes):
  db = sqlite3.connect(path)
  db.execute('CREATE TABLE predict_passes (sat_name text, pass_start int, pass_end int, max_elev int, is_active int)')
  for sat, s, e, el in passes:
    db.execute('INSERT INTO predict_passes VALUES (?, ?, ?, ?, 1)', (sat, s, e, el))
  db.commit()
  db.close()


def next_pass(c):
  '''A real pass of the fixture's satellite a day after its TLE epoch: (rise, set, max elev).'''
  import datetime
  import ephem
  body = rotator.sat_body(tle_path, 'METEOR-M2 3')
  obs = ephem.Observer()
  obs.lat, obs.lon, obs.elevation, obs.pressure = str(c.lat), str(c.lon), c.alt, 0
  obs.date = ephem.Date('2026/07/04 00:00:00')
  while True:
    r = obs.next_pass(body)
    rise, top_el, sett = r[0], r[3], r[4]
    if top_el and float(top_el) * 57.3 > 30:
      def ep(d):
        return int(d.datetime().replace(tzinfo=datetime.timezone.utc).timestamp())
      return ep(rise), ep(sett), round(float(top_el) * 57.2958)
    obs.date = sett + ephem.minute


def test_live():
  if not shutil.which('rotctld'):
    print('test_rotator: rotctld not on PATH, the live part skipped')
    return
  port = free_port()
  daemon = subprocess.Popen(['rotctld', '-m', '1', '-T', '127.0.0.1', '-t', str(port)],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
  peer_port = free_port()
  srv = http.server.HTTPServer(('127.0.0.1', peer_port), Peer)
  threading.Thread(target=srv.serve_forever, daemon=True).start()
  try:
    time.sleep(0.8)
    tmp = tempfile.mkdtemp()
    c = cfg(host='127.0.0.1', port=port, status_dir=tmp, db=os.path.join(tmp, 'panel.db'),
            peer='http://127.0.0.1:%d' % peer_port)
    out = rotator.cmd_goto(c, 30, 20)
    check(out.get('ok'), 'goto answered by rotctld')
    time.sleep(2)
    st = rotator.cmd_status(c)
    check(st['connected'] and st['az'] > 0, 'status reads a moving position (%s)' % st.get('az'))
    check(rotator.cmd_stop(c).get('ok'), 'stop')
    check(rotator.cmd_goto(c, 10, 120).get('error') == 'range', 'an elevation over 90 is refused')
    bad = cfg(host='127.0.0.1', port=free_port())
    check(rotator.cmd_goto(bad, 10, 10).get('error') == 'rotctld', 'no rotctld: a clear error, no hang')

    # one real pass, replayed; the peer has a lower pass at the same time (it loses)
    rise, sett, top = next_pass(c)
    end = rise + 40
    make_db(c.db, [('METEOR-M2 3', rise, sett, top)])
    Peer.plan = {'project': 'downlink', 'rotator': True,
                 'passes': [{'sat': 'SO-50', 'start': rise + 20, 'end': rise + 500, 'max_elev': top - 5, 'lead': 60}]}
    rotator.SHIFT = rise - 2 - time.time()
    plan = rotator.cmd_plan(cfg(**dict(c.__dict__)), hours=2)
    rotator.SHIFT = 0
    uses = {x['sat']: x['use'] for x in plan['passes']}
    check(uses == {'METEOR-M2 3': 'track', 'SO-50': 'clash'}, 'plan with the peer: %s' % uses)
    c.lead = 3
    env = dict(os.environ, ROTATOR_TEST_SHIFT=str(rise - 2 - time.time()), ROTATOR_ENABLE='true',
               ROTATOR_HOST='127.0.0.1', ROTATOR_PORT=str(port), ROTATOR_LEAD='3', ROTATOR_PEER=c.peer,
               ROTATOR_PARK='90 0', LAT=str(c.lat), LON=str(c.lon), ALT=str(c.alt), DB_FILE=c.db,
               STATUS_DIR=tmp, PROJECT='satwx', ROTATOR_EL_MAX='90')
    t0 = time.time()
    seen, lag = set(), []
    proc = subprocess.Popen([sys.executable, os.path.join(ROOT, 'scripts', 'tools', 'rotator.py'), 'track',
                             tle_path, 'METEOR-M2 3', str(rise), str(end)], env=env,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    while proc.poll() is None and time.time() - t0 < 120:
      st = rotator.read_status(c)
      if st.get('state'):
        seen.add(st['state'])
      if st.get('state') == 'tracking' and 'az' in st:
        d = abs((st['az'] - st['taz'] + 180) % 360 - 180)
        lag.append(max(d, abs(st['el'] - st['tel'])))
      time.sleep(0.5)
    err = proc.stderr.read()
    check(proc.returncode == 0, 'the tracker ended well (%s)' % err.strip().splitlines()[-1:])
    check({'pointing', 'tracking'} <= seen, 'it pointed early, then followed (%s)' % sorted(seen))
    check(lag and min(lag[-5:]) < 5, 'the antenna keeps up with the satellite (last errors %s)' % [round(x, 1) for x in lag[-5:]])
    st = rotator.read_status(c)
    check(st.get('state') == 'parked' and st.get('track'), 'parked afterwards, with the track for the panel')
    check(st.get('mode') in ('normal', 'jump', 'flip'), 'the mode is recorded (%s)' % st.get('mode'))

    # the same pass when the peer's is higher: no tracking at all
    Peer.plan['passes'][0]['max_elev'] = top + 5
    env['ROTATOR_TEST_SHIFT'] = str(rise - 2 - time.time())
    proc = subprocess.run([sys.executable, os.path.join(ROOT, 'scripts', 'tools', 'rotator.py'), 'track',
                           tle_path, 'METEOR-M2 3', str(rise), str(end)], env=env,
                          capture_output=True, text=True, timeout=60)
    st = rotator.read_status(c)
    check(st.get('state') == 'clash' and st.get('by', {}).get('sat') == 'SO-50',
          'a higher pass of the peer takes the rotator (%s)' % st.get('state'))
    # a pass deleted from the schedule is not followed
    make_db(c.db + '2', [])
    env2 = dict(env, DB_FILE=c.db + '2', ROTATOR_TEST_SHIFT=str(rise - 2 - time.time()))
    proc = subprocess.run([sys.executable, os.path.join(ROOT, 'scripts', 'tools', 'rotator.py'), 'track',
                           tle_path, 'METEOR-M2 3', str(rise), str(end)], env=env2,
                          capture_output=True, text=True, timeout=60)
    check('no longer scheduled' in proc.stderr, 'a deleted pass is not followed')
    shutil.rmtree(tmp, ignore_errors=True)
  finally:
    daemon.terminate()
    srv.shutdown()


if __name__ == '__main__':
  tmpd = tempfile.mkdtemp()
  tle_path = os.path.join(tmpd, 'test.tle')
  with open(tle_path, 'w') as f:
    f.write(TLE)
  test_geometry()
  test_rule()
  test_sats()
  test_live()
  shutil.rmtree(tmpd, ignore_errors=True)
  print('rotator tests: %d failures' % len(FAILS))
  sys.exit(1 if FAILS else 0)
