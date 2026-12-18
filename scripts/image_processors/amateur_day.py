#!/usr/bin/env python3
'''
The amateur satellites' daily map (v2.1.0): one map per (local) day with the ground track of every
ISS and other amateur satellite pass the station recorded that day, the APRS stations heard on them
and the station itself, plus a list of the passes (SSTV pictures, APRS stations, voice).
The Daily map page shows it in the Amateur half of the site.

  amateur_day.py DB IMAGE_OUTPUT TLE_DIR LAT LON DATE      (DATE = YYYY-MM-DD, local time)
  amateur_day.py DB IMAGE_OUTPUT TLE_DIR LAT LON --all     (every day with amateur captures)

Writes IMAGE_OUTPUT/daily/amateur/DATE.png, thumb/DATE.jpg and DATE.json. A day with no amateur
capture left gets its files removed. The tracks come from the APRS file of the pass when it has
one, else from tmp/sats.tle (tmp/iss.tle / tmp/ham.tle before v1.5.0) (fine for recent days; the TLE is a few days old at most).
Prints one line per day drawn.
'''

import datetime
import glob
import json
import os
import sqlite3
import sys
from math import asin, cos, degrees, radians, sin, sqrt

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import polar_plot as pp
import aprs_pass as ap
import matplotlib.patheffects as pe
from PIL import Image


def day_bounds(date):
  '''Epoch seconds of local midnight at the start of DATE and of the next day.'''
  d = datetime.datetime.strptime(date, '%Y-%m-%d')
  a = d.astimezone()                     # naive = local time
  b = (d + datetime.timedelta(days=1)).astimezone()
  return int(a.timestamp()), int(b.timestamp())


def rows_for(db, t0, t1):
  q = '''SELECT d.id, d.pass_start, d.file_path, d.sat_type, d.img_count, COALESCE(d.decoded, 1),
                p.sat_name, p.pass_end, p.max_elev
           FROM decoded_passes d LEFT JOIN predict_passes p ON p.pass_start = d.pass_start
          WHERE d.sat_type >= 3 AND d.pass_start >= ? AND d.pass_start < ?
          ORDER BY d.pass_start'''
  return db.execute(q, (t0, t1)).fetchall()


def sat_of(base, name):
  if name:
    return name
  parts = os.path.basename(base).rsplit('-', 2)   # [amateur/<SAT>/<date>/]<SAT>-YYYYmmdd-HHMMSS
  return parts[0] if len(parts) == 3 else base


def pass_info(row, out, tle_dir, lat, lon):
  pid, start, base, sat_type, img_count, decoded, name, end, max_elev = row
  sat = sat_of(base, name)
  end = int(end) if end else int(start) + 600
  info = {'id': pid, 'sat': sat, 'start': int(start), 'end': end, 'max_elev': max_elev,
          'kind': 'aprs' if sat_type == 4 else 'sstv', 'decoded': bool(decoded),
          'pictures': [], 'stations': [], 'voice': any(os.path.exists(os.path.join(out, base + s))
                                                       for s in ('-voice.json', '-repeater.json'))}
  track = []
  if sat_type == 4:
    try:
      with open(os.path.join(out, base + '-aprs.json')) as f:
        a = json.load(f)
      track = a.get('track') or []
      info['stations'] = [{'call': s.get('call'), 'lat': s.get('lat'), 'lon': s.get('lon')}
                          for s in a.get('stations', [])]
    except (OSError, ValueError):
      pass
  else:
    pics = sorted(glob.glob(os.path.join(out, base + '-SSTV_*.jpg')),
                  key=lambda p: int(p.rsplit('_', 1)[1].split('.')[0]) if p.rsplit('_', 1)[1].split('.')[0].isdigit() else 0)
    for p in pics:
      n = os.path.relpath(p, out)            # amateur/<SAT>/<date>/<file> since v2.8.0
      th = os.path.join(out, 'thumb', n)
      info['pictures'].append({'image': n, 'thumb': n if os.path.exists(th) else None})
  if not track:
    tle = os.path.join(tle_dir, 'sats.tle')
    if not os.path.isfile(tle):                       # before v1.5.0
        tle = os.path.join(tle_dir, 'iss.tle' if sat == 'ISS' else 'ham.tle')
    try:
      track = ap.ground_track(tle, sat, int(start), end, step=10)
    except Exception:
      track = []
  return info, track


def colour(sat):
  return pp.SAT_COLOURS.get(sat, pp.HAM_C)


RANGE = 27       # degrees of great circle: what a satellite at 400-800 km can be seen from


def near(lat, lon, la, lo):
  '''Great-circle distance in degrees.'''
  h = sin(radians(la - lat) / 2) ** 2 + cos(radians(lat)) * cos(radians(la)) * sin(radians(lo - lon) / 2) ** 2
  return degrees(2 * asin(sqrt(min(1, h))))


def clip(track, lat, lon):
  '''The part of a ground track within the station's reception range (an old orbit or a pass
  given the wrong one would otherwise stretch the map over half the world).'''
  return [p for p in track if near(lat, lon, p[1], p[0]) <= RANGE]


def draw(png, date, passes, tracks, lat, lon):
  # the station's reception range, plus any APRS station heard further out
  pts = [(lon - RANGE / max(cos(radians(lat)), 0.3), lat - RANGE * 0.8), (lon + RANGE / max(cos(radians(lat)), 0.3), lat + RANGE * 0.8)]
  for p in passes:
    pts += [(s['lon'], s['lat']) for s in p['stations'] if s['lat'] is not None]
  xs, ys = [p[0] for p in pts], [p[1] for p in pts]
  w, e = min(xs) - 2, max(xs) + 2
  s, n = max(min(ys) - 2, -85), min(max(ys) + 2, 85)
  aspect = 1 / max(cos(radians((s + n) / 2)), 0.2)
  want = 11 / 6.6
  if (e - w) / ((n - s) * aspect) < want:
    pad = ((n - s) * aspect * want - (e - w)) / 2
    w, e = w - pad, e + pad
  else:
    pad = ((e - w) / want / aspect - (n - s)) / 2
    s, n = max(s - pad, -85), min(n + pad, 85)

  fig, is_png = pp.new_figure(png, 11, 8)
  day = datetime.datetime.strptime(date, '%Y-%m-%d')
  pics = sum(len(p['pictures']) for p in passes)
  calls = {st['call'] for p in passes for st in p['stations']}
  fig.text(0.04, 0.965, 'Amateur satellites', fontsize=17, fontweight='bold', color='#a78bfa', va='top')
  fig.text(0.96, 0.965, day.strftime('%a %d/%m/%Y'), fontsize=12, color=pp.DIM, va='top', ha='right')
  bits = ['{} pass{}'.format(len(passes), '' if len(passes) == 1 else 'es')]
  if pics:
    bits.append('{} SSTV picture{}'.format(pics, '' if pics == 1 else 's'))
  if calls:
    bits.append('{} APRS station{}'.format(len(calls), '' if len(calls) == 1 else 's'))
  if any(p['voice'] for p in passes):
    bits.append('voice')
  fig.text(0.04, 0.918, '  ·  '.join(bits), fontsize=11, color=pp.TEXT, va='top')

  ax = fig.add_axes([0.04, 0.075, 0.92, 0.80])
  ax.set_facecolor(pp.PANEL)
  for sp in ax.spines.values():
    sp.set_color('#2a3a50')
  for xs_, ys_ in ap.coastlines((w - 1, s - 1, e + 1, n + 1)):
    ax.plot(xs_, ys_, color='#4a6382', linewidth=0.6)
  halo = [pe.withStroke(linewidth=3, foreground=pp.PANEL)]
  seen = set()
  for p in passes:
    for st in p['stations']:
      if st['lat'] is None or st['call'] in seen:
        continue
      seen.add(st['call'])
      ax.plot(st['lon'], st['lat'], 'o', color='#9fd3ff', markersize=4.5, markeredgecolor=pp.PANEL,
              markeredgewidth=0.8, zorder=3)
      ax.text(st['lon'], st['lat'], ' ' + st['call'], color=pp.DIM, fontsize=7, va='bottom',
              path_effects=halo, zorder=3)
  for p, t in zip(passes, tracks):
    if len(t) < 2:
      continue
    c = colour(p['sat'])
    tx, ty = [q[0] for q in t], [q[1] for q in t]
    ax.plot(tx, ty, color=c, linewidth=2.2 if p['decoded'] else 1.3, alpha=0.95 if p['decoded'] else 0.55,
            linestyle='-' if p['decoded'] else (0, (4, 3)), zorder=4)
    ax.annotate('', xy=(tx[-1], ty[-1]), xytext=(tx[-2], ty[-2]),
                arrowprops=dict(arrowstyle='-|>', color=c, lw=1.8), zorder=4)
    # label where the pass came closest to the station
    k = min(range(len(t)), key=lambda i: (tx[i] - lon) ** 2 + (ty[i] - lat) ** 2)
    ax.text(tx[k], ty[k], ' {} {} '.format(p['sat'], pp.local(p['start']).strftime('%H:%M')),
            color=c, fontsize=8.5, fontweight='bold', ha='left', va='center', path_effects=halo, zorder=5)
  ax.plot(lon, lat, marker='*', color=pp.LOS_C, markersize=14, markeredgecolor=pp.PANEL, zorder=6)
  ax.set_xlim(w, e)
  ax.set_ylim(s, n)
  ax.set_aspect(aspect)
  ax.tick_params(labelsize=8)
  ax.grid(color=pp.GRID, linewidth=0.5)
  fig.text(0.5, 0.02, 'Ground tracks of the day\'s passes (dashed: nothing decoded)  ·  ★ this station  ·  '
           'dots: APRS stations heard', fontsize=8.5, color=pp.RING_TXT, ha='center', va='bottom')
  pp.save(fig, png, is_png)


def do_day(db, out, tle_dir, lat, lon, date):
  folder = os.path.join(out, 'daily', 'amateur')
  files = [os.path.join(folder, date + '.png'), os.path.join(folder, 'thumb', date + '.jpg'),
           os.path.join(folder, date + '.json')]
  t0, t1 = day_bounds(date)
  rows = rows_for(db, t0, t1)
  if not rows:
    for f in files:
      if os.path.exists(f):
        os.remove(f)
    return False
  os.makedirs(os.path.join(folder, 'thumb'), exist_ok=True)
  passes, tracks = [], []
  for r in rows:
    info, track = pass_info(r, out, tle_dir, lat, lon)
    t = clip(track, lat, lon)
    # the track as drawn, for the Daily map page's live map (v1.6.0): [lon, lat] every 10 s
    info['track'] = [[round(q[0], 3), round(q[1], 3)] for q in t]
    passes.append(info)
    tracks.append(t)
  tmp = files[0] + '.tmp.png'
  draw(tmp, date, passes, tracks, lat, lon)
  os.replace(tmp, files[0])
  im = Image.open(files[0]).convert('RGB')
  im.thumbnail((600, 600))
  im.save(files[1] + '.tmp', 'JPEG', quality=85)
  os.replace(files[1] + '.tmp', files[1])
  data = {'date': date, 'made': int(datetime.datetime.now().timestamp()), 'passes': passes,
          'pictures': sum(len(p['pictures']) for p in passes),
          'stations': len({st['call'] for p in passes for st in p['stations']}),
          'voice': sum(1 for p in passes if p['voice'])}
  with open(files[2] + '.tmp', 'w') as f:
    json.dump(data, f)
  os.replace(files[2] + '.tmp', files[2])
  for f in files:
    try:
      os.chmod(f, 0o644)
    except OSError:
      pass
  return True


def main():
  if len(sys.argv) != 7:
    print(__doc__)
    sys.exit(1)
  dbf, out, tle_dir = sys.argv[1:4]
  lat, lon = float(sys.argv[4]), float(sys.argv[5])
  db = sqlite3.connect(dbf)
  if sys.argv[6] == '--all':
    starts = [r[0] for r in db.execute('SELECT pass_start FROM decoded_passes WHERE sat_type >= 3')]
    dates = sorted({pp.local(s).strftime('%Y-%m-%d') for s in starts})
  else:
    dates = [sys.argv[6]]
  for d in dates:
    if do_day(db, out, tle_dir, lat, lon, d):
      print('Amateur daily map drawn for ' + d)


if __name__ == '__main__':
  main()
