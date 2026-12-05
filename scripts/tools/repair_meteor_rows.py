#!/usr/bin/env python3
"""
Put right the Meteor captures that v2.8.0 saved as "no images" although they made images.

v2.8.0 moved the pictures into folders, but receive_meteor.sh still looked for them in the
images folder itself, so every good Meteor pass from then on was stored with decoded = 0, a
fail_reason on its scheduled pass and the spectrogram as its card picture. Their images are all
there. This finds those rows (sat_type < 3, decoded = 0, images next to the pass), and for each:
img_count and decoded = 1, the failure cleared, and the card thumbnail picked the way
receive_meteor.sh does (the day/night preference from the settings, then any corrected image).

Usage: repair_meteor_rows.py IMAGE_OUTPUT DB [SETTINGS.yml] [--dry-run]
Prints one line: "N capture(s) repaired" (or what it would do). Idempotent.
"""
import glob
import os
import shutil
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
    imgs = [p for p in glob.glob(glob.escape(base) + '-*.jpg')
            if '-polar-' not in p and '-spectrogram' not in p and not p.endswith('-website-thumbnail.jpg')]
    if not imgs:
      continue                                      # really no images: leave it as it is
    fixed += 1
    if dry:
      continue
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
    con.execute("UPDATE decoded_passes SET decoded = 1, img_count = ? WHERE id = ?", (len(imgs), rid))
    con.execute("UPDATE predict_passes SET fail_reason = NULL, fail_detail = NULL WHERE pass_start = ?", (start,))
  if not dry:
    con.commit()
  print('%d capture(s) %s' % (fixed, 'to repair' if dry else 'repaired'))
  return 0


if __name__ == '__main__':
  sys.exit(main())
