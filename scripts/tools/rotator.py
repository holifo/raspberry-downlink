#!/usr/bin/env python3
'''The antenna rotator: points it through each pass, by hand from Admin > Rotator, and shares it
between Raspberry-SatWX and Raspberry-Downlink (the same file in both projects: keep them in step).

The rotator itself is driven by Hamlib's rotctld (any Hamlib model), on this computer or on
another one (ROTATOR_HOST/ROTATOR_PORT); this script speaks rotctld's network protocol, so it
needs no Hamlib library of its own.

  rotator.py track TLE SAT START END    follow one pass: point at the rise point ROTATOR_LEAD s
                                         before START, follow the satellite, park afterwards
  rotator.py status                     JSON: where it points, what it is doing
  rotator.py goto AZ EL                 point by hand (refused while a pass is followed;
                                         goto - reads {"az": .., "el": ..} on stdin)
  rotator.py stop                       stop at once (also ends a pass being followed)
  rotator.py park                       go to ROTATOR_PARK
  rotator.py plan [HOURS]               JSON: the coming passes of both projects, and which get it
  rotator.py uses SAT                   "yes" when this satellite's passes use the rotator, else "no"

Sharing: each project's web panel lists its passes at /rotator/plan. Before a pass, the tracker
reads the other project's list (ROTATOR_PEER, its web panel's address) and its own database, and
follows the pass only if it beats every pass it overlaps (from LEAD s before the start to the
end): the higher maximum elevation wins, then the earlier start, then the project's name, then
the satellite's. Both stations reach the same answer on their own, so they never fight over it.

Settings (from the project's conf, through scripts/rotator.sh): ROTATOR_ENABLE, ROTATOR_HOST,
ROTATOR_PORT, ROTATOR_AZ_MIN, ROTATOR_AZ_MAX, ROTATOR_EL_MAX, ROTATOR_AZ_OFFSET, ROTATOR_PARK,
ROTATOR_PARK_AFTER, ROTATOR_LEAD, ROTATOR_TOLERANCE, ROTATOR_PEER, ROTATOR_SATS (the satellites
that use it, empty = all; a name's spaces as dashes: METEOR-M2-3); LAT, LON, ALT; DB_FILE,
STATUS_DIR, PROJECT.
'''
import json
import math
import os
import re
import signal
import socket
import sqlite3
import sys
import time
import urllib.request

PROJECTS = {'satwx': 'Raspberry-SatWX', 'downlink': 'Raspberry-Downlink'}
STEP = 1.0           # s between target updates while following a pass
POLL = 2.0           # s between position reads (and status file writes)
SAMPLE = 5           # s between precomputed track points
SETTLE = 30          # s after the end that a pass still holds the rotator
PARK_GAP = 300       # no parking when this project's next pass starts within this many s
TRACK_POINTS = 10    # s between the track points written for the web panel
SHIFT = float(os.environ.get('ROTATOR_TEST_SHIFT', '0') or 0)   # tests only: replay a past pass


def now():
  return time.time() + SHIFT


def env(name, default=''):
  return os.environ.get(name, default)


def num(name, default):
  try:
    return float(env(name, str(default)))
  except ValueError:
    return float(default)


def sat_key(name):
  '''A satellite's name as ROTATOR_SATS writes it: METEOR-M2 3 -> METEOR-M2-3.'''
  return '-'.join(str(name).upper().split())


def sat_list(setting):
  return {sat_key(w) for w in (setting or '').replace(',', ' ').split()}


def uses(cfg, sat):
  '''Do this satellite's passes use the rotator (ROTATOR_SATS; empty = every satellite)?'''
  return not cfg.sats or sat_key(sat) in cfg.sats


class Config:
  '''The rotator's settings, from the environment.'''
  def __init__(self):
    self.enable = env('ROTATOR_ENABLE', 'false').lower() == 'true'
    self.host = env('ROTATOR_HOST', '127.0.0.1') or '127.0.0.1'
    self.port = int(num('ROTATOR_PORT', 4533))
    self.az_min = num('ROTATOR_AZ_MIN', 0)
    self.az_max = num('ROTATOR_AZ_MAX', 360)
    self.el_max = num('ROTATOR_EL_MAX', 90)
    self.offset = num('ROTATOR_AZ_OFFSET', 0)
    park = env('ROTATOR_PARK', '0 0').replace(',', ' ').split()
    try:
      self.park = (float(park[0]), float(park[1]))
    except (IndexError, ValueError):
      self.park = (0.0, 0.0)
    self.park_after = env('ROTATOR_PARK_AFTER', 'true').lower() == 'true'
    self.lead = max(0, int(num('ROTATOR_LEAD', 60)))
    self.tolerance = max(0.1, num('ROTATOR_TOLERANCE', 2))
    self.peer = env('ROTATOR_PEER').strip().rstrip('/')
    self.sats = sat_list(env('ROTATOR_SATS'))
    self.lat, self.lon, self.alt = num('LAT', 0), num('LON', 0), num('ALT', 0)
    self.db = env('DB_FILE')
    self.status_dir = env('STATUS_DIR')
    self.project = env('PROJECT', 'satwx')


# ---------------------------------------------------------------------------------------------
# rotctld

class RotatorError(Exception):
  pass


class Rotctld:
  '''A connection to rotctld, using its extended answers (every one ends with "RPRT n").'''
  def __init__(self, host, port, timeout=5):
    self.host, self.port, self.timeout = host, port, timeout
    self.sock = None
    self.buf = b''

  def connect(self):
    if self.sock is None:
      try:
        self.sock = socket.create_connection((self.host, self.port), self.timeout)
      except OSError as e:
        raise RotatorError('no connection to rotctld at %s:%d (%s)' % (self.host, self.port, e))
      self.sock.settimeout(self.timeout)
      self.buf = b''

  def close(self):
    if self.sock is not None:
      try:
        self.sock.close()
      except OSError:
        pass
    self.sock = None

  def command(self, cmd):
    '''Send one command; return the answer's lines without the RPRT line.'''
    self.connect()
    try:
      self.sock.sendall(('+' + cmd + '\n').encode())
      while not re.search(rb'RPRT *-?\d+ *\n', self.buf):
        data = self.sock.recv(4096)
        if not data:
          raise OSError('connection closed')
        self.buf += data
    except OSError as e:
      self.close()
      raise RotatorError('rotctld at %s:%d stopped answering (%s)' % (self.host, self.port, e))
    text, _, rest = self.buf.partition(b'RPRT')
    code, _, self.buf = rest.partition(b'\n')
    try:
      rc = int(code.strip())
    except ValueError:
      rc = -1
    if rc != 0:
      raise RotatorError('rotctld refused "%s" (RPRT %s)' % (cmd, code.decode(errors='replace').strip()))
    return [l.strip() for l in text.decode(errors='replace').splitlines() if l.strip()]

  def position(self):
    az = el = None
    for line in self.command('p'):
      key, _, val = line.partition(':')
      if key.strip().lower() == 'azimuth':
        az = float(val)
      elif key.strip().lower() == 'elevation':
        el = float(val)
    if az is None or el is None:
      raise RotatorError('rotctld gave no position')
    return az, el

  def set_position(self, az, el):
    self.command('P %.2f %.2f' % (az, el))

  def stop(self):
    self.command('S')


# ---------------------------------------------------------------------------------------------
# geometry: from true azimuth/elevation to what the rotator is told

def unwrap(azs):
  '''Azimuths without the jump at north, so a pass across it is one smooth run.'''
  out = []
  for a in azs:
    if out:
      prev = out[-1]
      a = prev + ((a - prev + 180) % 360 - 180)
    out.append(a)
  return out


def fit(azs, lo, hi, start_near=None):
  '''Move an unwrapped run of azimuths by whole turns so all of it lies within lo..hi; the turn
  nearest start_near (where the rotator points now) if several fit. None if none does.'''
  best = None
  for k in range(-3, 4):
    shifted = [a + 360 * k for a in azs]
    if min(shifted) >= lo - 1e-6 and max(shifted) <= hi + 1e-6:
      cost = abs(shifted[0] - start_near) if start_near is not None else abs(k)
      if best is None or cost < best[0]:
        best = (cost, shifted)
  return best[1] if best else None


def plain(az, lo, hi):
  '''One azimuth within lo..hi (the rotator's own range), taking the turn nearest lo's side.'''
  a = az % 360
  while a < lo:
    a += 360
  while a > hi and a - 360 >= lo:
    a -= 360
  return min(max(a, lo), hi)


def plan_moves(points, cfg, now_az=None):
  '''points: [(t, az, el)] true positions. Returns (mode, [(t, rot_az, rot_el)]) in the rotator's
  frame (offset added): "normal" when the whole pass fits without crossing a stop, "flip" when
  the rotator can go past 90 degrees of elevation and that avoids the stop, else "jump" (it
  swings round once where the pass crosses the stop).'''
  lo, hi = cfg.az_min, cfg.az_max
  az = unwrap([p[1] + cfg.offset for p in points])
  el = [min(max(p[2], 0.0), min(cfg.el_max, 90.0)) for p in points]
  near = now_az if now_az is not None else None
  run = fit(az, lo, hi, near)
  if run is not None:
    return 'normal', [(p[0], a, e) for p, a, e in zip(points, run, el)]
  if cfg.el_max >= 179:
    run = fit(unwrap([a + 180 for a in az]), lo, hi, near)
    if run is not None:
      return 'flip', [(p[0], a, 180 - e) for p, a, e in zip(points, run, el)]
  return 'jump', [(p[0], plain(a, lo, hi), e) for p, a, e in zip(points, az, el)]


def to_rotator(cfg, az, el):
  '''A position given by hand (true azimuth/elevation) in the rotator's frame.'''
  return plain(az + cfg.offset, cfg.az_min, cfg.az_max), min(max(el, 0.0), cfg.el_max)


def from_rotator(cfg, az, el):
  '''What the rotator reports, as a true azimuth (0-360) and elevation (0-90).'''
  if el > 90:                                  # flipped over the top
    az, el = az + 180, 180 - el
  return round((az - cfg.offset) % 360, 1), round(el, 1)


def at(moves, t):
  '''The rotator position for time t, between the precomputed points.'''
  if t <= moves[0][0]:
    return moves[0][1], moves[0][2]
  for (t0, a0, e0), (t1, a1, e1) in zip(moves, moves[1:]):
    if t0 <= t <= t1:
      f = (t - t0) / float(t1 - t0) if t1 > t0 else 0
      if abs(a1 - a0) > 180:                    # the swing of a "jump": go there at once
        return (a1, e1) if f > 0.5 else (a0, e0)
      return a0 + (a1 - a0) * f, e0 + (e1 - e0) * f
  return moves[-1][1], moves[-1][2]


# ---------------------------------------------------------------------------------------------
# orbits

def sat_body(tle_file, name):
  import ephem
  with open(tle_file) as f:
    lines = [l.strip() for l in f if l.strip()]
  for i in range(len(lines) - 2):
    if lines[i] == name and lines[i + 1].startswith('1 ') and lines[i + 2].startswith('2 '):
      return ephem.readtle(lines[i], lines[i + 1], lines[i + 2])
  return None


def pass_points(cfg, body, start, end, step=SAMPLE):
  '''True azimuth/elevation from start to end every step s (and at end).'''
  import datetime
  import ephem
  obs = ephem.Observer()
  obs.lat, obs.lon, obs.elevation = str(cfg.lat), str(cfg.lon), cfg.alt
  obs.pressure = 0
  pts = []
  times = list(range(int(start), int(end), step)) + [int(end)]
  for t in times:
    obs.date = ephem.Date(datetime.datetime.fromtimestamp(t, datetime.timezone.utc).replace(tzinfo=None))
    body.compute(obs)
    pts.append((t, math.degrees(body.az), math.degrees(body.alt)))
  return pts


# ---------------------------------------------------------------------------------------------
# who gets the rotator

def own_passes(cfg, since, until, every=False):
  '''This project's scheduled passes between since and until, as plan entries: those that use the
  rotator (ROTATOR_SATS), or all of them with every.'''
  if not cfg.db or not os.path.exists(cfg.db):
    return []
  try:
    db = sqlite3.connect('file:%s?mode=ro' % cfg.db, uri=True, timeout=10)
    rows = db.execute('SELECT sat_name, pass_start, pass_end, max_elev FROM predict_passes '
                      'WHERE is_active = 1 AND pass_end >= ? AND pass_start <= ? '
                      'ORDER BY pass_start', (int(since), int(until))).fetchall()
    db.close()
  except sqlite3.Error:
    return []
  return [{'project': cfg.project, 'sat': r[0], 'start': int(r[1]), 'end': int(r[2]),
           'max_elev': float(r[3] or 0), 'lead': cfg.lead} for r in rows if every or uses(cfg, r[0])]


def peer_plan(cfg, timeout=6):
  '''The other project's passes from its web panel's /rotator/plan; [] when it doesn't use the
  rotator or can't be reached (then this station goes ahead: a missing peer never blocks it).
  Returns (passes, note).'''
  if not cfg.peer:
    return [], ''
  url = cfg.peer + '/rotator/plan'
  try:
    req = urllib.request.Request(url, headers={'User-Agent': 'ground-station-rotator'})
    with urllib.request.urlopen(req, timeout=timeout) as r:
      data = json.loads(r.read(1 << 20).decode())
  except Exception as e:                       # noqa: anything: the peer is only advisory
    return [], 'peer %s not reachable (%s)' % (url, e.__class__.__name__)
  if not isinstance(data, dict) or not data.get('rotator'):
    return [], ''
  proj = str(data.get('project', 'peer'))
  if proj == cfg.project:
    return [], 'the peer address points at this project itself'
  out = []
  for p in data.get('passes') or []:
    try:
      out.append({'project': proj, 'sat': str(p['sat']), 'start': int(p['start']),
                  'end': int(p['end']), 'max_elev': float(p.get('max_elev') or 0),
                  'lead': int(p.get('lead', 60))})
    except (KeyError, TypeError, ValueError):
      continue
  return out, ''


def window(p):
  return p['start'] - p.get('lead', 0), p['end'] + SETTLE


def overlaps(a, b):
  a0, a1 = window(a)
  b0, b1 = window(b)
  return a0 < b1 and b0 < a1


def rank(p):
  '''Bigger wins: higher pass, then earlier start, then project name, then satellite.'''
  return (round(p['max_elev'], 1), -p['start'], p['project'] == 'downlink', p['sat'])


def same(a, b):
  return a['project'] == b['project'] and a['sat'] == b['sat'] and abs(a['start'] - b['start']) <= 90


def winner(p, others):
  '''None if p gets the rotator, else the pass it loses to.'''
  for o in others:
    if same(o, p) or not overlaps(p, o):
      continue
    if rank(o) > rank(p):
      return o
  return None


def decide(passes):
  '''Every pass with its "use": "track", or "clash" with the pass that wins.'''
  out = []
  for p in passes:
    w = winner(p, passes)
    q = dict(p)
    q['use'] = 'track' if w is None else 'clash'
    if w is not None:
      q['by'] = {'project': w['project'], 'sat': w['sat'], 'start': w['start'], 'max_elev': w['max_elev']}
    out.append(q)
  return out


# ---------------------------------------------------------------------------------------------
# status file (STATUS_DIR/rotator.json, read by the web panel)

def status_path(cfg):
  return os.path.join(cfg.status_dir, 'rotator.json') if cfg.status_dir else ''


def stop_path(cfg):
  return os.path.join(cfg.status_dir, 'rotator.stop') if cfg.status_dir else ''


def write_status(cfg, data):
  path = status_path(cfg)
  if not path:
    return
  data = dict(data, updated=int(now()), project=cfg.project)
  tmp = path + '.tmp'
  try:
    with open(tmp, 'w') as f:
      json.dump(data, f)
    os.chmod(tmp, 0o644)
    os.replace(tmp, path)
  except OSError:
    pass


def read_status(cfg):
  try:
    with open(status_path(cfg)) as f:
      return json.load(f)
  except (OSError, ValueError):
    return {}


def tracker_alive(st):
  '''Is a tracker of this project running now (its pid alive and its pass not over)?'''
  pid = st.get('pid')
  if not pid or st.get('state') not in ('waiting', 'pointing', 'tracking'):
    return False
  try:
    os.kill(int(pid), 0)
  except (OSError, ValueError):
    return False
  return now() <= float(st.get('end', 0)) + SETTLE


def log(msg, level='INFO'):
  # the projects' own log format (common.sh log), so the Live log colours and filters it
  sys.stderr.write('%s %s %s : %s\n' % (time.strftime('%d-%m-%Y %H:%M'), os.path.abspath(sys.argv[0]), level, msg))
  sys.stderr.flush()


# ---------------------------------------------------------------------------------------------
# commands

def cmd_status(cfg):
  st = read_status(cfg)
  out = {'enable': cfg.enable, 'host': cfg.host, 'port': cfg.port, 'park': list(cfg.park),
         'limits': {'az_min': cfg.az_min, 'az_max': cfg.az_max, 'el_max': cfg.el_max},
         'tracking': tracker_alive(st), 'last': st or None, 'connected': False}
  rot = Rotctld(cfg.host, cfg.port, timeout=3)
  try:
    raz, rel = rot.position()
    out['az'], out['el'] = from_rotator(cfg, raz, rel)
    out['raw'] = [raz, rel]
    out['connected'] = True
  except RotatorError as e:
    out['error'] = str(e)
  finally:
    rot.close()
  return out


def cmd_goto(cfg, az, el, force=False):
  if not (0 <= el <= 90) or not (-360 <= az <= 720):
    return {'ok': False, 'error': 'range'}
  if not force and tracker_alive(read_status(cfg)):
    return {'ok': False, 'error': 'tracking'}
  raz, rel = to_rotator(cfg, az, el)
  rot = Rotctld(cfg.host, cfg.port)
  try:
    rot.set_position(raz, rel)
  except RotatorError as e:
    return {'ok': False, 'error': 'rotctld', 'detail': str(e)}
  finally:
    rot.close()
  return {'ok': True, 'az': az % 360, 'el': el}


def cmd_stop(cfg):
  st = read_status(cfg)
  if tracker_alive(st) and stop_path(cfg):
    try:
      with open(stop_path(cfg), 'w') as f:
        f.write(str(st.get('start', '')))
    except OSError:
      pass
  rot = Rotctld(cfg.host, cfg.port)
  try:
    rot.stop()
  except RotatorError as e:
    return {'ok': False, 'error': 'rotctld', 'detail': str(e)}
  finally:
    rot.close()
  return {'ok': True}


def cmd_park(cfg, force=False):
  return cmd_goto(cfg, cfg.park[0], cfg.park[1], force)


def cmd_plan(cfg, hours=36):
  t = now()
  own = own_passes(cfg, t - 3600, t + hours * 3600, every=True)
  off = [dict(p, use='off') for p in own if not uses(cfg, p['sat'])]     # not in ROTATOR_SATS
  own = [p for p in own if uses(cfg, p['sat'])]
  peer, note = peer_plan(cfg)
  peer = [p for p in peer if p['end'] >= t - 3600 and p['start'] <= t + hours * 3600]
  passes = own + peer
  passes = sorted((decide(passes) if cfg.enable else passes) + off, key=lambda p: p['start'])
  return {'project': cfg.project, 'enable': cfg.enable, 'peer': cfg.peer, 'peer_note': note,
          'passes': passes}


def sleep_until(t, cfg, start):
  while now() < t:
    if stopped(cfg, start):
      return False
    time.sleep(min(1.0, max(0.05, t - now())))
  return True


def stopped(cfg, start):
  path = stop_path(cfg)
  if path and os.path.exists(path):
    try:
      with open(path) as f:
        mark = f.read().strip()
    except OSError:
      mark = ''
    if mark in ('', str(start)):
      return True
  return False


def cmd_track(cfg, tle_file, sat, start, end):
  '''Follow one pass (run by its `at` job, LEAD s before it starts).'''
  start, end = int(start), int(end)
  base = {'sat': sat, 'start': start, 'end': end, 'pid': os.getpid(), 'lead': cfg.lead}
  if not cfg.enable:
    return 0
  if not uses(cfg, sat):                       # taken off ROTATOR_SATS since it was scheduled
    log('%s does not use the rotator (rotator_sats)' % sat, 'INFO')
    return 0
  if now() > end:
    log('%s: the pass is over already' % sat, 'WARN')
    return 0
  own = own_passes(cfg, start - 3600, end + 3600)
  me = next((p for p in own if p['sat'] == sat and abs(p['start'] - start) <= 90), None)
  if me is None:                               # deleted from Admin > Passes, or rescheduled
    log('%s at %d is no longer scheduled: not following it' % (sat, start), 'INFO')
    return 0
  peer, note = peer_plan(cfg)
  if note:
    log(note, 'WARN')
  lost_to = winner(me, own + peer)
  if lost_to is not None:
    who = PROJECTS.get(lost_to['project'], lost_to['project'])
    log('%s: the rotator follows %s %s instead (%.0f° against %.0f°)'
        % (sat, who, lost_to['sat'], lost_to['max_elev'], me['max_elev']), 'INFO')
    write_status(cfg, dict(base, state='clash', by=lost_to))
    return 0
  body = sat_body(tle_file, sat)
  if body is None:
    log('no orbit for %s in %s' % (sat, tle_file), 'WARN')
    write_status(cfg, dict(base, state='error', why='no_orbit'))
    return 1
  path = stop_path(cfg)
  if path and os.path.exists(path):
    try:
      os.remove(path)
    except OSError:
      pass

  done = {'flag': False}

  def on_term(signum, frame):
    done['flag'] = True
  signal.signal(signal.SIGTERM, on_term)

  pts = pass_points(cfg, body, start, end)
  rot = Rotctld(cfg.host, cfg.port)
  now_az = None
  try:
    now_az = rot.position()[0]
  except RotatorError as e:
    log(str(e), 'WARN')
  mode, moves = plan_moves(pts, cfg, now_az)
  track = [[round(p[1], 1), round(p[2], 1)] for p in pts if (p[0] - start) % TRACK_POINTS < SAMPLE]
  base.update(mode=mode, track=track, max_elev=me['max_elev'])
  log('%s: following the pass from %s, %s mode, %d points'
      % (sat, time.strftime('%H:%M:%S', time.localtime(start - cfg.lead)), mode, len(moves)))

  state = {'sent': None, 'pos': None, 'err': None, 'polled': 0}

  def poll(phase, target):
    if now() - state['polled'] < POLL:
      return
    state['polled'] = now()
    try:
      raz, rel = rot.position()
      state['pos'] = from_rotator(cfg, raz, rel)
      state['err'] = None
    except RotatorError as e:
      if state['err'] is None:
        log(str(e), 'WARN')
      state['err'] = str(e)
    taz, tel = from_rotator(cfg, *target)
    data = dict(base, state=phase, taz=taz, tel=tel)
    if state['pos']:
      data['az'], data['el'] = state['pos']
    if state['err']:
      data['why'] = 'no_connection'
    write_status(cfg, data)

  def send(target, force=False):
    last = state['sent']
    if not force and last and abs(target[0] - last[0]) < cfg.tolerance and abs(target[1] - last[1]) < cfg.tolerance:
      return
    try:
      rot.set_position(*target)
      state['sent'] = target
    except RotatorError as e:
      if state['err'] is None:
        log(str(e), 'WARN')
      state['err'] = str(e)
      state['sent'] = None

  write_status(cfg, dict(base, state='waiting'))
  if not sleep_until(start - cfg.lead, cfg, start):
    write_status(cfg, dict(base, state='stopped'))
    return 0
  first = (moves[0][1], moves[0][2])
  send(first, force=True)
  while now() < start and not done['flag']:
    if stopped(cfg, start):
      write_status(cfg, dict(base, state='stopped'))
      return 0
    if state['sent'] is None:
      send(first, force=True)
    poll('pointing', first)
    time.sleep(STEP)
  while now() <= end and not done['flag']:
    if stopped(cfg, start):
      log('%s: stopped by hand' % sat)
      write_status(cfg, dict(base, state='stopped'))
      return 0
    target = at(moves, now())
    send(target)
    poll('tracking', target)
    time.sleep(STEP)

  # afterwards: park, unless this project's next pass for the rotator comes soon
  soon = [p for p in own_passes(cfg, end, end + PARK_GAP) if p['start'] > end + 1]
  if cfg.park_after and not soon:
    raz, rel = to_rotator(cfg, *cfg.park)
    send((raz, rel), force=True)
    write_status(cfg, dict(base, state='parked', az=cfg.park[0], el=cfg.park[1]))
    log('%s: pass over, parking at %g/%g' % (sat, cfg.park[0], cfg.park[1]))
  else:
    write_status(cfg, dict(base, state='done', **({'az': state['pos'][0], 'el': state['pos'][1]} if state['pos'] else {})))
    log('%s: pass over' % sat)
  rot.close()
  return 0


def main(argv):
  cfg = Config()
  if len(argv) < 2:
    sys.stderr.write(__doc__)
    return 2
  cmd = argv[1]
  try:
    if cmd == 'track' and len(argv) == 6:
      return cmd_track(cfg, argv[2], argv[3], argv[4], argv[5])
    if cmd == 'uses' and len(argv) == 3:
      print('yes' if uses(cfg, argv[2]) else 'no')
      return 0
    if cmd == 'status':
      out = cmd_status(cfg)
    elif cmd == 'goto' and len(argv) >= 3 and argv[2] == '-':     # the web panel: JSON on stdin
      req = json.loads(sys.stdin.read(4096) or '{}')
      out = cmd_goto(cfg, float(req.get('az')), float(req.get('el')))
    elif cmd == 'goto' and len(argv) >= 4:
      out = cmd_goto(cfg, float(argv[2]), float(argv[3]), '--force' in argv)
    elif cmd == 'stop':
      out = cmd_stop(cfg)
    elif cmd == 'park':
      out = cmd_park(cfg, '--force' in argv)
    elif cmd == 'plan':
      out = cmd_plan(cfg, float(argv[2]) if len(argv) > 2 else 36)
    else:
      sys.stderr.write(__doc__)
      return 2
  except (ValueError, TypeError):
    out = {'ok': False, 'error': 'bad_request'}
  print(json.dumps(out))
  return 0 if out.get('ok', True) else 1


if __name__ == '__main__':
  sys.exit(main(sys.argv))
