#!/usr/bin/env python3
"""
Put right the Meteor captures that v2.8.0 saved as "no images" although they made images.

v2.8.0 moved the pictures into folders, but receive_meteor.sh still looked for them in the
images folder itself, so every good Meteor pass from then on was stored with decoded = 0, a
fail_reason on its scheduled pass and the spectrogram as its card picture. Their images are all
there. This finds those rows (sat_type < 3, decoded = 0, images next to the pass), and for each:
img_count and decoded = 1, the failure cleared, and the card thumbnail picked the way
receive_meteor.sh does (the day/night preference from the settings, then any corrected image).

v2.18.0: v2.17.0–v2.17.3 added three columns (migration 15) but the update script didn't apply
it, so on a station every Meteor capture from then on failed to get its row: its images are in
meteor/<SAT>/<date>/ but the site doesn't list it. Those passes get a row too (missing()).

Usage: repair_meteor_rows.py IMAGE_OUTPUT DB [SETTINGS.yml] [--dry-run]
Prints one line: "N capture(s) repaired" (or what it would do). Idempotent.
"""
import calendar
import glob
import os
import re
import shutil
import time
import sqlite3
import sys

FALLBACK_DAY = 'MSA_corrected AVHRR_221_False_Color_corrected Natural_Color_corrected MCIR_corrected'
FALLBACK_NIGHT = 'MCIR_corrected MSU-MR_Channel_4_corrected'


def prefs(settings):
  day, night = FALLBACK_DAY, FALLBACK_NIGHT
  if settings and os.path.exists(settings):
    try:
      import yaml
      s = yaml.safe_load(open(settings)) or {}
      day = s.get('meteor_daytime_thumbnail') or day
      night = s.get('meteor_nighttime_thumbnail') or night
    except Exception:
      pass
  return day.split(), night.split()


def settings_gain(settings):
  try:
    import yaml
    s = yaml.safe_load(open(settings)) or {}
    return float(s.get('meteor_m2_3_gain'))
  except Exception:
    return None


def images_of(base):
  return [p for p in glob.glob(glob.escape(base) + '-*.jpg')
          if '-polar-' not in p and '-spectrogram' not in p and not p.endswith('-website-thumbnail.jpg')]


def pick_thumb(out, rel, daylight, day, night):
  tbase = os.path.join(out, 'thumb', rel)
  for name in (day if daylight else night):
    t = '%s-%s.jpg' % (tbase, name)
    if os.path.exists(t):
      break
  else:
    ts = sorted(glob.glob(glob.escape(tbase) + '-*IR*_corrected.jpg')) + \
         sorted(glob.glob(glob.escape(tbase) + '-*_corrected.jpg'))
    t = ts[0] if ts else None
  if t:
    shutil.copyfile(t, tbase + '-website-thumbnail.jpg')


NAME = re.compile(r'^(METEOR-M2-\d)-(\d{8})-(\d{6})$')


def missing(con, out, settings, day, night, dry):
  """Meteor passes with images in meteor/<SAT>/<date>/ and no decoded_passes row: add one."""
  known = set(r[0] for r in con.execute("SELECT file_path FROM decoded_passes WHERE file_path IS NOT NULL"))
  known |= set(os.path.basename(k) for k in known)
  bases = set()
  for p in glob.glob(os.path.join(out, 'meteor', '*', '*', '*.jpg')):
    m = re.match(r'^(METEOR-M2-\d-\d{8}-\d{6})-', os.path.basename(p))
    if m:
      bases.add(os.path.join(os.path.dirname(p), m.group(1)))
  gain = settings_gain(settings) if settings else None
  added = 0
  for base in sorted(bases):
    rel = os.path.relpath(base, out)
    name = os.path.basename(base)
    if rel in known or name in known:
      continue
    imgs = images_of(base)
    if not imgs:
      continue
    m = NAME.match(name)
    t = calendar.timegm(time.strptime(m.group(2) + m.group(3), '%Y%m%d%H%M%S'))
    sat = m.group(1)[:-2] + ' ' + m.group(1)[-1]            # METEOR-M2-3 -> METEOR-M2 3
    row = con.execute("SELECT pass_start FROM predict_passes WHERE sat_name = ? AND ABS(pass_start - ?) < 900 "
                      "ORDER BY ABS(pass_start - ?) LIMIT 1", (sat, t, t)).fetchone()
    start = row[0] if row else t
    if con.execute("SELECT 1 FROM decoded_passes WHERE pass_start = ?", (start,)).fetchone():
      continue
    names = ' '.join(os.path.basename(i) for i in imgs)
    daylight = 1 if re.search(r'-(MSA|AVHRR_221|Natural_Colo|MSU-MR_Channel_[12]_)', names) else 0
    has = lambda suffix: 1 if os.path.exists(base + suffix) else 0
    added += 1
    if dry:
      continue
    pick_thumb(out, rel, daylight, day, night)
    con.execute("INSERT INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, decoded, "
                "has_spectrogram, has_polar_az_el, has_polar_direction, gain) VALUES (?,?,?,0,?,1,?,?,?,?)",
                (start, rel, daylight, len(imgs), has('-spectrogram.png'), has('-polar-azel.jpg'),
                 has('-polar-direction.png'), gain))
    con.execute("UPDATE predict_passes SET is_active = 0, fail_reason = NULL, fail_detail = NULL WHERE pass_start = ?",
                (start,))
  return added


def main():
  args = [a for a in sys.argv[1:] if not a.startswith('--')]
  dry = '--dry-run' in sys.argv
  if len(args) < 2:
    print(__doc__.strip().splitlines()[-3])
    return 2
  out, db = args[0], args[1]
  day, night = prefs(args[2] if len(args) > 2 else None)
  con = sqlite3.connect(db)
  rows = con.execute("SELECT id, pass_start, file_path, daylight_pass FROM decoded_passes "
                     "WHERE sat_type < 3 AND IFNULL(decoded, 1) = 0").fetchall()
  fixed = 0
  for rid, start, rel, daylight in rows:
    if not rel:
      continue
    base = os.path.join(out, rel)
    imgs = images_of(base)
    if not imgs:
      continue                                      # really no images: leave it as it is
    fixed += 1
    if dry:
      continue
    pick_thumb(out, rel, daylight, day, night)
    con.execute("UPDATE decoded_passes SET decoded = 1, img_count = ? WHERE id = ?", (len(imgs), rid))
    con.execute("UPDATE predict_passes SET fail_reason = NULL, fail_detail = NULL WHERE pass_start = ?", (start,))
  fixed += missing(con, out, args[2] if len(args) > 2 else None, day, night, dry)
  if not dry:
    con.commit()
  print('%d capture(s) %s' % (fixed, 'to repair' if dry else 'repaired'))
  return 0


if __name__ == '__main__':
  sys.exit(main())
