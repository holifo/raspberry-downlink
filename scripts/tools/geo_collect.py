#!/usr/bin/env python3
"""Geostationary pictures (v2.21.0, docs/geostationary.md): from SatDump's live output to captures.

  geo_collect.py collect      take every finished picture set out of SatDump's output folders,
                              save it as a capture and prune old ones (scripts/geo_collect.sh,
                              cron every 10 minutes)
  geo_collect.py status PORT OUT KEY=VALUE…
                              ask SatDump's HTTP server (127.0.0.1:PORT/api) for the signal and
                              write OUT (JSON: the KEY=VALUE pairs plus snr, lock, ber, made);
                              receive_geo.sh runs it every 30 s

Settings come from the environment (the shell settings file): IMAGE_OUTPUT, DB_FILE,
DOWNLINK_HOME, GEO_SAT, GEO_INTERVAL (minutes between kept sets, 0 = all), GEO_KEEP_DAYS, LAT, LON,
ALT. GEO_SETTLE (seconds, default 900) is how long a set must be unchanged before it counts as
finished: SatDump writes a full disk's channels over several minutes and its composites after.

SatDump 1.2.3 writes the pictures in two ways:
  IMAGES/<satellite>/[<region>/]<YYYY-MM-DD_HH-MM-SS>/<short>_<channel>_<YYYYmmddTHHMMSSZ>.png
      plus composites (msu_gs_rgb_Natural_Color.png …) and product.cbor   (Elektro, GK-2A, GOES)
  IMAGES/[<type>/]<name with a YYYYmmddHHMMSS time>.png                   (FY-4)
Each set becomes <IMAGE_OUTPUT>/geo/<SAT>/<YYYY-MM-DD>/<SAT>-<YYYYmmdd-HHMMSS>-<name>.jpg (+
thumb/…), a card thumbnail and a decoded_passes row with sat_type 2 and its own sat_name, so the
Captures page lists it with the weather satellites. Everything else SatDump writes (LRIT files,
unknown images, EMWIN text, …) is deleted after an hour.
"""
import calendar
import json
import math
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import time
import urllib.request

SAT_TYPE = 2
SET_DIR = re.compile(r'^(\d{4})-(\d{2})-(\d{2})_(\d{2})-(\d{2})-(\d{2})$')
FLAT_TIME = re.compile(r'(20\d{2})(\d{2})(\d{2})[T_]?(\d{2})(\d{2})(\d{2})?')
CHANNEL = re.compile(r'^[A-Za-z0-9]+_(.+?)_\d{8}T\d{6}Z(?:_\d+)?$')
IMG_EXT = ('.png', '.jpg', '.jpeg', '.tif', '.tiff', '.gif')
MAX_PX = int(os.environ.get('GEO_MAX_PX', '4096'))
THUMB = 300
JUNK_AGE = 3600


def log(msg, level='INFO'):
    print('{} geo_collect.py {} : Geostationary: {}'.format(time.strftime('%d-%m-%Y %H:%M'), level, msg), flush=True)


def env(k, d=''):
    return os.environ.get(k, d)


def clean_name(stem):
    m = CHANNEL.match(stem)
    if m:
        name = 'Channel_' + m.group(1)
    elif re.search(r'_C(\d{2})$', stem):          # FY-4: …_4000M_C12
        name = 'Channel_%d' % int(re.search(r'_C(\d{2})$', stem).group(1))
    elif '_rgb_' in stem:
        name = stem.split('_rgb_', 1)[1]
    else:
        name = FLAT_TIME.sub('', stem).strip('_-. ') or stem
    name = name.replace('µ', 'u').replace(' ', '_')
    return re.sub(r'[^A-Za-z0-9._-]', '', name)[:80] or 'image'


def card_rank(name):
    low = name.lower()
    for i, key in enumerate(('natural', '321', '221', 'false_color', 'colour', 'color', 'fc')):
        if key in low:
            return (i, name)
    m = re.match(r'channel_(\d+)', low)
    return (20 + int(m.group(1)) if m else 50, name)


def sun_up(epoch, lon):
    """Is the sun above the horizon under the satellite (0° N, lon)?"""
    d = epoch / 86400.0 - 10957.5                     # days since 2000-01-01 12:00 UTC
    g = math.radians((357.529 + 0.98560028 * d) % 360)
    q = (280.459 + 0.98564736 * d) % 360
    lam = math.radians(q + 1.915 * math.sin(g) + 0.020 * math.sin(2 * g))
    eps = math.radians(23.439 - 0.00000036 * d)
    dec = math.asin(math.sin(eps) * math.sin(lam))
    ra = math.degrees(math.atan2(math.cos(eps) * math.sin(lam), math.cos(lam)))
    gmst = (18.697374558 + 24.06570982441908 * d) % 24 * 15
    ha = math.radians(gmst + lon - ra)
    return math.asin(math.cos(dec) * math.cos(ha)) > 0


def find_sets(work, sat_hint):
    """[(sat, epoch, [files])] of every picture set in one SatDump output folder."""
    images = os.path.join(work, 'IMAGES')
    sets, flat = [], {}
    if not os.path.isdir(images):
        return sets
    for root, dirs, files in os.walk(images):
        rel = os.path.relpath(root, images)
        if rel == 'Unknown' or rel.startswith('Unknown' + os.sep):
            dirs[:] = []
            continue
        m = SET_DIR.match(os.path.basename(root))
        pics = [os.path.join(root, f) for f in files if f.lower().endswith(IMG_EXT)]
        if m:
            dirs[:] = []
            parts = rel.split(os.sep)
            sat = (parts[0] if len(parts) > 1 else sat_hint).upper().replace(' ', '-')
            ep = calendar.timegm(time.strptime(''.join(m.groups()), '%Y%m%d%H%M%S'))
            sets.append((sat, ep, sorted(pics), root))
            continue
        for p in pics:
            t = FLAT_TIME.search(os.path.basename(p))
            if not t:
                continue
            g = [x or '00' for x in t.groups()]
            try:
                ep = calendar.timegm(time.strptime(''.join(g), '%Y%m%d%H%M%S'))
            except ValueError:
                continue
            flat.setdefault(ep, []).append(p)
    for ep, pics in flat.items():
        sets.append((sat_hint, ep, sorted(pics), None))
    return sets


def newest(files, folder):
    ts = [os.path.getmtime(f) for f in files if os.path.exists(f)]
    if folder and os.path.isdir(folder):
        ts += [os.path.getmtime(os.path.join(folder, f)) for f in os.listdir(folder)]
    return max(ts) if ts else 0


def to_jpg(src, dst, quality=88):
    from PIL import Image
    Image.MAX_IMAGE_PIXELS = None
    with Image.open(src) as im:
        im.draft('RGB', (MAX_PX, MAX_PX))
        if im.mode in ('I;16', 'I;16B', 'I;16L', 'I'):
            im = im.convert('I').point(lambda v: v * (1 / 256.0)).convert('L')
        elif im.mode not in ('L', 'RGB'):
            im = im.convert('RGBA') if 'A' in im.mode or im.mode == 'P' else im.convert('RGB')
            if im.mode == 'RGBA':
                bg = Image.new('RGB', im.size, (0, 0, 0))
                bg.paste(im, mask=im.split()[3])
                im = bg
        if max(im.size) > MAX_PX:
            im.thumbnail((MAX_PX, MAX_PX), Image.LANCZOS)
        # an empty picture (a channel the satellite didn't send yet): not kept
        lo, hi = im.convert('L').resize((64, 64)).getextrema()
        if hi - lo < 4:
            return None
        im.save(dst, 'JPEG', quality=quality, optimize=True, progressive=True)
        th = im.copy()
        th.thumbnail((THUMB, THUMB * 4), Image.LANCZOS)
        return th


def last_kept(db, sat):
    row = db.execute('SELECT MAX(pass_start) FROM decoded_passes WHERE sat_type = ? AND sat_name = ?',
                     (SAT_TYPE, sat)).fetchone()
    return row[0] or 0


def free_start(db, ep):
    """A pass_start no other capture or pass has (the pages join on it)."""
    while db.execute('SELECT 1 FROM decoded_passes WHERE pass_start = ? UNION '
                     'SELECT 1 FROM predict_passes WHERE pass_start = ?', (ep, ep)).fetchone():
        ep += 1
    return ep


def save_set(db, sat, ep, files, out, look):
    rel_dir = 'geo/{}/{}'.format(sat, time.strftime('%Y-%m-%d', time.gmtime(ep)))
    start = free_start(db, ep)
    base = '{}-{}'.format(sat, time.strftime('%Y%m%d-%H%M%S', time.gmtime(start)))
    os.makedirs(os.path.join(out, rel_dir), exist_ok=True)
    os.makedirs(os.path.join(out, 'thumb', rel_dir), exist_ok=True)
    kept, used = [], set()
    for f in files:
        name = clean_name(os.path.splitext(os.path.basename(f))[0])
        while name in used:
            name += '_2'
        used.add(name)
        dst = os.path.join(out, rel_dir, '{}-{}.jpg'.format(base, name))
        try:
            th = to_jpg(f, dst)
        except Exception as e:                    # a broken or half-written file
            log('{} not converted: {}'.format(os.path.basename(f), e), 'WARN')
            continue
        if th is None:
            continue
        th.save(os.path.join(out, 'thumb', rel_dir, '{}-{}.jpg'.format(base, name)), 'JPEG', quality=82)
        kept.append(name)
    if not kept:
        return 0
    card = sorted(kept, key=card_rank)[0]
    shutil.copyfile(os.path.join(out, 'thumb', rel_dir, '{}-{}.jpg'.format(base, card)),
                    os.path.join(out, 'thumb', rel_dir, base + '-website-thumbnail.jpg'))
    lon = look.get('lon', 0.0)
    db.execute('INSERT INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, '
               'decoded, has_spectrogram, has_polar_az_el, has_polar_direction, sat_name, elev) '
               'VALUES (?, ?, ?, ?, ?, 1, 0, 0, 0, ?, ?)',
               (start, rel_dir + '/' + base, 1 if sun_up(ep, lon) else 0, SAT_TYPE, len(kept), sat,
                look.get('el')))
    db.commit()
    log('{} {} UTC: {} picture(s) kept as {}'.format(sat, time.strftime('%d/%m %H:%M', time.gmtime(ep)),
                                                    len(kept), base))
    return len(kept)


def remove(paths):
    for p in paths:
        try:
            if os.path.isdir(p) and not os.path.islink(p):
                shutil.rmtree(p, ignore_errors=True)
            elif os.path.exists(p):
                os.remove(p)
        except OSError:
            pass


def prune_empty(top):
    for root, dirs, files in os.walk(top, topdown=False):
        if root != top and not os.listdir(root):
            try:
                os.rmdir(root)
            except OSError:
                pass


def junk(work, now):
    """SatDump's other output (LRIT files, unknown images, text): deleted after an hour."""
    for root, dirs, files in os.walk(work):
        rel = os.path.relpath(root, work)
        if rel == 'IMAGES' or (rel.startswith('IMAGES' + os.sep) and not rel.startswith(os.path.join('IMAGES', 'Unknown'))):
            continue
        for f in files:
            p = os.path.join(root, f)
            if rel == '.' and f.endswith('.log'):
                continue
            try:
                if now - os.path.getmtime(p) > JUNK_AGE:
                    os.remove(p)
            except OSError:
                pass


def prune_old(db, out, days):
    if days <= 0:
        return
    cut = time.time() - days * 86400
    rows = db.execute('SELECT id, file_path FROM decoded_passes WHERE sat_type = ? AND pass_start < ?',
                      (SAT_TYPE, cut)).fetchall()
    for pid, fp in rows:
        if not fp or '..' in fp or not fp.startswith('geo/'):
            continue
        base = os.path.basename(fp)
        for folder in (os.path.join(out, os.path.dirname(fp)), os.path.join(out, 'thumb', os.path.dirname(fp))):
            if os.path.isdir(folder):
                remove([os.path.join(folder, f) for f in os.listdir(folder) if f.startswith(base + '-')])
        db.execute('DELETE FROM decoded_passes WHERE id = ?', (pid,))
    if rows:
        db.commit()
        log('{} picture set(s) older than {} days deleted'.format(len(rows), days))
    for top in (os.path.join(out, 'geo'), os.path.join(out, 'thumb', 'geo')):
        if os.path.isdir(top):
            prune_empty(top)


def collect():
    home = env('DOWNLINK_HOME', os.path.expanduser('~/raspberry-downlink'))
    out = env('IMAGE_OUTPUT', '/srv/images')
    work_top = env('GEO_WORK', os.path.join(home, 'tmp', 'geo'))
    sat_on = env('GEO_SAT').strip().upper()
    settle = int(env('GEO_SETTLE', '900'))
    interval = int(float(env('GEO_INTERVAL', '60') or 0)) * 60
    days = int(float(env('GEO_KEEP_DAYS', '7') or 0))
    now = time.time()
    db = sqlite3.connect(env('DB_FILE', os.path.join(home, 'db', 'panel.db')), timeout=30)
    looks = {}
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import geo_sats
    try:
        st = (float(env('LAT', '0')), float(env('LON', '0')), float(env('ALT', '0')))
    except ValueError:
        st = (0.0, 0.0, 0.0)
    if os.path.isdir(work_top):
        for sub in sorted(os.listdir(work_top)):
            work = os.path.join(work_top, sub)
            if not os.path.isdir(work):
                continue
            hint = sub.rsplit('-', 1)[0].upper() if sub.lower().endswith(('-lrit', '-hrit')) else sub.upper()
            for sat, ep, files, folder in sorted(find_sets(work, hint), key=lambda x: x[1]):
                if now - newest(files, folder) < settle:
                    continue                          # SatDump may still be writing it
                if sat not in looks:
                    if sat in geo_sats.SATS:
                        az, el = geo_sats.look(sat, *st)
                        looks[sat] = {'lon': geo_sats.SATS[sat][0], 'el': int(round(el))}
                    else:
                        looks[sat] = {}
                last = last_kept(db, sat)
                if files and ep > last and (interval <= 0 or ep - last >= interval):
                    save_set(db, sat, ep, files, out, looks[sat])
                remove(files + ([folder] if folder else []))
            junk(work, now)
            images = os.path.join(work, 'IMAGES')
            if os.path.isdir(images):
                prune_empty(images)
            # the output of a satellite or mode no longer received: gone after a day
            if sub.rsplit('-', 1)[0].upper() != sat_on and now - newest([], work) > 86400:
                remove([work])
    prune_old(db, out, days)
    db.close()
    return 0


def find(d, key):
    """Every value of KEY anywhere in SatDump's /api answer."""
    if isinstance(d, dict):
        for k, v in d.items():
            if k == key and not isinstance(v, (dict, list)):
                yield v
            else:
                yield from find(v, key)
    elif isinstance(d, list):
        for v in d:
            yield from find(v, key)


def status(port, out, pairs):
    info = {}
    for p in pairs:
        k, _, v = p.partition('=')
        info[k] = int(v) if re.fullmatch(r'-?\d+', v) else (float(v) if re.fullmatch(r'-?\d+\.\d+', v) else v)
    try:
        with urllib.request.urlopen('http://127.0.0.1:{}/api'.format(port), timeout=3) as r:
            api = json.loads(r.read().decode('utf-8', 'replace'))
        snr = [float(v) for v in find(api, 'snr') if isinstance(v, (int, float))]
        lock = [v for k in ('deframer_lock', 'lock_state', 'sync') for v in find(api, k)]
        ber = [float(v) for v in find(api, 'viterbi_ber') if isinstance(v, (int, float))]
        info['snr'] = round(max(snr), 1) if snr else None
        info['lock'] = any(bool(v) for v in lock)
        info['ber'] = round(min(ber), 3) if ber else None
        info['api'] = True
    except Exception:
        info['api'] = False
    # the newest picture set kept (geo_collect.py collect)
    info['made'] = int(time.time())
    tmp = out + '.tmp'
    with open(tmp, 'w') as f:
        json.dump(info, f)
    os.replace(tmp, out)
    return 0


def main(a):
    if a[:1] == ['collect']:
        return collect()
    if len(a) >= 3 and a[0] == 'status':
        return status(int(a[1]), a[2], a[3:])
    print(__doc__.split('\n\n')[1], file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
