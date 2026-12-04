#!/usr/bin/env python3
"""Put the station's files where they belong (v2.8.0, docs/folders.md).

  sort_files.py IMAGE_OUTPUT DB_FILE [--dry-run]

Run by step 5 of install_and_upgrade.sh, after the database migrations; it does nothing once
everything has moved, so it can run again at any time. Before v2.8.0 every pass's pictures lay
in one folder. Now:

  IMAGE_OUTPUT/meteor/<SAT>/<YYYY-MM-DD>/<base>-*      Meteor passes (thumb/meteor/… the same)
  IMAGE_OUTPUT/amateur/<SAT>/<YYYY-MM-DD>/<base>-*     the ISS and the amateur satellites
  IMAGE_OUTPUT/daily/meteor/  (+ thumb/, timelapse/, frames/)   the weather daily maps
  IMAGE_OUTPUT/daily/amateur/                          the amateur daily maps (unchanged)
  IMAGE_OUTPUT/live/                                   status files the web panel reads

decoded_passes.file_path gets the new relative path (<meteor|amateur>/<SAT>/<date>/<base>),
so the web panel, which adds it to the images folder, finds the files as before. Only names
like <SAT>-YYYYmmdd-HHMMSS are moved; anything else is left where it is. Prints one summary line.
"""

import os
import re
import shutil
import sqlite3
import sys

BASE_RE = re.compile(r'^(?P<sat>.+)-(?P<d>\d{8})-(?P<t>\d{6})$')
FILE_RE = re.compile(r'^(?P<base>.+-\d{8}-\d{6})-.+$')       # <base>-<what>.<ext>
STATUS = re.compile(r'^(live\.json|live-preview\.(jpg|json)|iss-live[\w-]*\.(json|jpg)|aprs-live\.(json|csv)|'
                    r'sdr\.json|iss-sdr\.json|ham-sats\.json|update\.json)$')
DAY_RE = re.compile(r'^\d{4}-\d{2}-\d{2}')


def pass_rel(base):
  """meteor/<SAT>/<YYYY-MM-DD>/<base> for a Meteor pass, amateur/<SAT>/… otherwise; None when the
  name isn't <SAT>-YYYYmmdd-HHMMSS (same rule as pass_rel in common.sh)."""
  m = BASE_RE.match(base)
  if not m:
    return None
  d = m.group('d')
  cat = 'meteor' if m.group('sat').startswith('METEOR') else 'amateur'
  return '%s/%s/%s-%s-%s/%s' % (cat, m.group('sat'), d[:4], d[4:6], d[6:], base)


class Mover:
  def __init__(self, dry):
    self.dry, self.n = dry, 0

  def move(self, src, dst):
    if not os.path.exists(src) or os.path.exists(dst):
      return
    self.n += 1
    if self.dry:
      print('  %s -> %s' % (src, dst))
      return
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    shutil.move(src, dst)

  def merge(self, src, dst):
    """every file of folder src into folder dst, then src removed when empty"""
    if not os.path.isdir(src):
      return
    for name in sorted(os.listdir(src)):
      s = os.path.join(src, name)
      if os.path.isdir(s):
        self.merge(s, os.path.join(dst, name))
      else:
        self.move(s, os.path.join(dst, name))
    if not self.dry:
      try:
        os.rmdir(src)
      except OSError:
        pass


def main():
  args = [a for a in sys.argv[1:] if not a.startswith('--')]
  dry = '--dry-run' in sys.argv
  if len(args) != 2:
    sys.exit(__doc__)
  out, db = args
  mv = Mover(dry)
  rows = 0

  # 1. every capture's pictures, thumbnails, voice and APRS files, and its database row
  bases = {}
  if os.path.isfile(db):
    con = sqlite3.connect(db)
    for pid, fp in con.execute('SELECT id, file_path FROM decoded_passes'):
      fp = fp or ''
      if '/' not in fp and pass_rel(fp):
        bases.setdefault(fp, []).append(pid)
  else:
    con = None
  # files with no row (a deleted capture, an interrupted pass) go to their folder too
  for folder in (out, os.path.join(out, 'thumb')):
    if os.path.isdir(folder):
      for name in os.listdir(folder):
        m = FILE_RE.match(name)
        if m and pass_rel(m.group('base')) and os.path.isfile(os.path.join(folder, name)):
          bases.setdefault(m.group('base'), [])
  for base, ids in sorted(bases.items()):
    rel = pass_rel(base)
    for src_dir, dst_dir in ((out, out), (os.path.join(out, 'thumb'), os.path.join(out, 'thumb'))):
      if not os.path.isdir(src_dir):
        continue
      for name in os.listdir(src_dir):
        if name.startswith(base + '-') and os.path.isfile(os.path.join(src_dir, name)):
          mv.move(os.path.join(src_dir, name), os.path.join(dst_dir, os.path.dirname(rel), name))
    if ids and con is not None and not dry:
      con.executemany('UPDATE decoded_passes SET file_path = ? WHERE id = ?', [(rel, i) for i in ids])
      rows += len(ids)
  if con is not None:
    con.commit()
    con.close()

  # 2. the weather daily maps into daily/meteor (the amateur ones are in daily/amateur already)
  daily, dm = os.path.join(out, 'daily'), os.path.join(out, 'daily', 'meteor')
  if os.path.isdir(daily):
    for name in os.listdir(daily):
      if DAY_RE.match(name) and os.path.isfile(os.path.join(daily, name)):
        mv.move(os.path.join(daily, name), os.path.join(dm, name))
    mv.merge(os.path.join(daily, 'thumb'), os.path.join(dm, 'thumb'))
    mv.merge(os.path.join(daily, 'timelapse'), os.path.join(dm, 'timelapse'))
  mv.merge(os.path.join(out, 'animation', 'frames'), os.path.join(dm, 'frames'))
  if not dry and os.path.isdir(os.path.join(out, 'animation')):
    try:
      os.rmdir(os.path.join(out, 'animation'))
    except OSError:
      pass

  # 3. the status files into live/
  if os.path.isdir(out):
    for name in os.listdir(out):
      if STATUS.match(name) and os.path.isfile(os.path.join(out, name)):
        mv.move(os.path.join(out, name), os.path.join(out, 'live', name))

  print('%d file(s) moved, %d capture(s) updated%s' % (mv.n, rows, ' (dry run)' if dry else ''))


if __name__ == '__main__':
  main()
