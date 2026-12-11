#!/bin/bash
#
# Purpose: Test the web panel on a development machine (not on the Pi).
#
#   1. Copies webpanel/ to a temporary folder and runs `composer install`.
#   2. Renders Config/Config.php from ansible/roles/webserver/templates/Config.php.j2
#      with config/settings.yml and ansible/group_vars/all.yml (strict: a missing
#      setting is an error). The admin login is switched off for the test.
#   3. Seeds a SQLite database from db_migrations/ with sample passes and captures,
#      writes a sample output.log and sample images, and copies the Meteor orbits
#      from scripts/dev/fixtures/meteor.tle.
#   4. Points the CDN links (Bootstrap, Font Awesome, jQuery, d3, topojson,
#      satellite.js, world-atlas) at local npm copies, because a sandbox or an
#      offline machine can't reach the CDNs.
#   5. Serves it with `php -S`, checks every page returns 200 with no PHP/Twig
#      errors, and takes screenshots in light and dark mode at 1000 px and 390 px.
#
# Requirements: php (sqlite3, mbstring, intl), composer, python3 with PyYAML and
#               Jinja2, npm, and Chrome or Chromium. ImageMagick is optional
#               (sample images).
#
# Usage:
#   ./scripts/dev/test_webpanel.sh [-o OUTPUT_DIR] [-k] [-p "/passes /log"]
#     -o  where to write screenshots (default: ./webpanel-test-output)
#     -k  keep the temporary web panel copy and print its path
#     -p  space-separated list of pages to test (default: all)
#
# Exit status: 0 when every page passes, 1 otherwise.

set -u

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${PWD}/webpanel-test-output"
KEEP=0
PAGES="/ /home /passes /passes?cat=amateur /satellite /satellite?cat=amateur /about /about?cat=amateur#iss /about#changes /about#antennas /about?cat=amateur#antennas /captures?page_no=1 /captures?cat=amateur /captures/listImages?pass_id=1 /captures/listImages?pass_id=2 /captures/listImages?pass_id=5 /captures/listImages?pass_id=245 /captures/listImages?pass_id=246 /daily /daily?cat=amateur /satellite/map /admin/passes /admin/captures?page_no=1 /admin/captures?show=amateur /admin/settings /admin/scan /admin/reception /admin/analytics /admin/analytics?days=7 /admin/security /log"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/rd1-webtest"

while getopts ":o:kp:" opt; do
  case $opt in
    o) OUT="$OPTARG" ;;
    k) KEEP=1 ;;
    p) PAGES="$OPTARG" ;;
    *) sed -n '2,32p' "$0"; exit 2 ;;
  esac
done

say()  { echo -e "\033[1;34m==>\033[0m $*"; }
fail() { echo -e "\033[1;31mERROR:\033[0m $*" >&2; exit 2; }

# ---- requirements -------------------------------------------------------------
for bin in php composer python3 npm; do
  command -v $bin >/dev/null || fail "$bin is not installed"
done
for ext in sqlite3 mbstring intl; do
  php -m | grep -qi "^$ext$" || fail "PHP extension '$ext' is missing"
done
python3 -c "import yaml, jinja2" 2>/dev/null || fail "python3 needs PyYAML and Jinja2 (pip install pyyaml jinja2)"
CHROME=""
for c in google-chrome google-chrome-stable chromium chromium-browser; do
  command -v $c >/dev/null && { CHROME=$c; break; }
done
[ -n "$CHROME" ] || fail "Chrome or Chromium is not installed"
HAVE_IM=0; command -v convert >/dev/null && HAVE_IM=1

WORK="$(mktemp -d /tmp/rd1-webtest.XXXXXX)"
cleanup() {
  [ -n "${PHP_PID:-}" ] && kill "$PHP_PID" 2>/dev/null
  if [ "$KEEP" -eq 1 ]; then echo "Kept test copy: $WORK"; else rm -rf "$WORK"; fi
}
trap cleanup EXIT

# ---- web panel copy and PHP dependencies ----------------------------------------
say "Copying web panel to $WORK"
cp -r "$REPO/webpanel" "$WORK/wp"
cp "$REPO/VERSION" "$WORK/wp/VERSION"
cp "$REPO/CHANGELOG.md" "$WORK/wp/CHANGELOG.md"
(cd "$WORK/wp" && composer install -q --no-interaction) || fail "composer install failed"

# ---- local copies of the CDN libraries (cached between runs) --------------------
say "Preparing local front-end libraries"
mkdir -p "$CACHE"
if [ ! -d "$CACHE/node_modules/world-atlas" ]; then
  (cd "$CACHE" && npm init -y >/dev/null 2>&1 &&
   npm install --silent bootstrap@4.6.0 @fortawesome/fontawesome-free@5.7.0 jquery@3.5.1 \
     d3@7.9.0 topojson-client@3.1.0 satellite.js@5.0.0 world-atlas@2) || fail "npm install failed"
fi
mkdir -p "$WORK/wp/public/vendor"
cp -r "$CACHE/node_modules/." "$WORK/wp/public/vendor/"

# ---- config, sample data, CDN rewrite ----------------------------------------------
say "Rendering Config.php and seeding sample data"
python3 - "$REPO" "$WORK" "$HAVE_IM" <<'PY' || fail "preparing the test copy failed"
import sys, os, re, json, glob, sqlite3, time, subprocess, shutil, yaml, jinja2
repo, work, have_im = sys.argv[1], sys.argv[2], sys.argv[3] == '1'
wp = os.path.join(work, 'wp')
srv = os.path.join(work, 'srv')

# settings + group vars, resolving the group vars' own templates
v = yaml.safe_load(open(os.path.join(repo, 'config/settings.yml')))
v.update(yaml.safe_load(open(os.path.join(repo, 'ansible/group_vars/all.yml'))))
v.update(target_user='tester', system_timezone={'stdout': 'Europe/Athens'},
         raspbian_version={'stdout': os.environ.get('TEST_CODENAME', 'bookworm')},
         system_architecture='arm64',
         # the sample data has ISS passes and a capture: show the ISS extra (off by default on a
         # station); TEST_ISS=0 tests it off
         iss_sstv=os.environ.get('TEST_ISS', '1') == '1')
env = jinja2.Environment(undefined=jinja2.StrictUndefined)
for _ in range(3):
    for k, val in list(v.items()):
        if isinstance(val, str) and '{{' in val:
            v[k] = env.from_string(val).render(**v)
v.update(db_file=os.path.join(work, 'panel.db'), images_output=os.path.join(srv, 'images'),
         audio_output=os.path.join(srv, 'audio'),
         animation_output=os.path.join(srv, 'videos/RollingAnimation.webm'),
         log_file=os.path.join(work, 'output.log'))
tpl = open(os.path.join(repo, 'ansible/roles/webserver/templates/Config.php.j2')).read()
cfg = env.from_string(tpl).render(**v).replace("const LOCK_ADMIN = 'true'", "const LOCK_ADMIN = 'false'")
# Admin > Settings runs scripts/settings_web.sh show from this repo, as the user running the test
# (no sudo when PHP already runs as the station user)
import getpass
cfg = cfg.replace("const STATION_USER = 'tester'", "const STATION_USER = '%s'" % getpass.getuser())
cfg = cfg.replace("const DOWNLINK_HOME = '%s'" % v['downlink_home'], "const DOWNLINK_HOME = '%s'" % repo)
os.makedirs(os.path.join(wp, 'Config'), exist_ok=True)
open(os.path.join(wp, 'Config/Config.php'), 'w').write(cfg)

# CDN links -> local copies
cdn = {
  'https://cdn.jsdelivr.net/npm/bootstrap@4.6.0/dist/css/bootstrap.min.css': '/vendor/bootstrap/dist/css/bootstrap.min.css',
  'https://use.fontawesome.com/releases/v5.7.0/css/all.css': '/vendor/@fortawesome/fontawesome-free/css/all.css',
  'https://code.jquery.com/jquery-3.5.1.slim.min.js': '/vendor/jquery/dist/jquery.slim.min.js',
  'https://cdn.jsdelivr.net/npm/bootstrap@4.6.0/dist/js/bootstrap.bundle.min.js': '/vendor/bootstrap/dist/js/bootstrap.bundle.min.js',
  'https://cdn.jsdelivr.net/npm/d3@7.9.0/dist/d3.min.js': '/vendor/d3/dist/d3.min.js',
  'https://cdn.jsdelivr.net/npm/topojson-client@3.1.0/dist/topojson-client.min.js': '/vendor/topojson-client/dist/topojson-client.min.js',
  'https://cdn.jsdelivr.net/npm/satellite.js@5.0.0/dist/satellite.min.js': '/vendor/satellite.js/dist/satellite.min.js',
  'https://cdn.jsdelivr.net/npm/world-atlas@2/countries-50m.json': '/vendor/world-atlas/countries-50m.json',
  'https://cdn.jsdelivr.net/npm/world-atlas@2/countries-110m.json': '/vendor/world-atlas/countries-110m.json',
}
for f in glob.glob(os.path.join(wp, 'App/Views/**/*.html'), recursive=True) + glob.glob(os.path.join(wp, 'App/Static/*.html')):
    s = open(f, encoding='utf-8').read(); o = s
    for a, b in cdn.items():
        s = s.replace(a, b)
    s = re.sub(r'\s+integrity="[^"]+"', '', s)
    if s != o:
        open(f, 'w', encoding='utf-8').write(s)

# Meteor orbits for the live map (a fixed sample: the map propagates it to now)
shutil.copy(os.path.join(repo, 'scripts/dev/fixtures/meteor.tle'), os.path.join(wp, 'App/Static/meteor.tle'))

# database: schema from the migrations, then sample passes and captures
db = sqlite3.connect(v['db_file'])
for f in sorted(glob.glob(os.path.join(repo, 'db_migrations/*.sql'))):
    db.executescript(open(f).read())
now = int(time.time())
start = now - 3 * 3600
for i in range(10):
    sat = 'METEOR-M2 3' if i % 2 == 0 else 'METEOR-M2 4'
    s = start + i * 5400
    db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
               'pass_start_azimuth, direction, azimuth_at_max) VALUES (?,?,?,?,?,?,?,?)',
               (sat, s, s + 780, [34, 61, 22, 47, 18, 72, 29, 55, 40, 25][i], 1,
                [12, 190, 340, 165, 20, 200, 350, 170, 15, 185][i], ['Southbound', 'Northbound'][i % 2], [101, 260][i % 2]))
# why today's two finished passes gave nothing (receive_meteor.sh's pass_fail_reason)
db.execute("UPDATE predict_passes SET fail_reason = 'no_signal', fail_detail = '1.4|0|900' WHERE pass_start = ?", (start,))
db.execute("UPDATE predict_passes SET fail_reason = 'no_lock', fail_detail = '4.6|0|900' WHERE pass_start = ?", (start + 5400,))
# TEST_HEALTH=1: a third failed pass before them, so the Passes page shows the station warning
if os.environ.get('TEST_HEALTH') == '1':
    db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
               'pass_start_azimuth, direction, azimuth_at_max, fail_reason, fail_detail) VALUES (?,?,?,?,?,?,?,?,?,?)',
               ('METEOR-M2 4', start - 5400, start - 4620, 44, 1, 20, 'Northbound', 100, 'receiver', 'NULL|NULL|12'))
# ISS SSTV (iss_sstv): two coming ISS passes, and yesterday's pass with two SSTV pictures
for k, s in enumerate((now + 2 * 3600 + 1200, now + 26 * 3600)):
    db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
               'pass_start_azimuth, direction, azimuth_at_max) VALUES (?,?,?,?,?,?,?,?)',
               ('ISS', s, s + 600, [52, 31][k], 1, [240, 300][k], 'Northbound', 180))
os.makedirs(os.path.join(srv, 'images/thumb'), exist_ok=True)
iss_ps = now - 86400 - 5000
db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
           'pass_start_azimuth, direction, azimuth_at_max) VALUES (?,?,?,?,?,?,?,?)',
           ('ISS', iss_ps, iss_ps + 610, 63, 0, 250, 'Northbound', 170))
db.execute('INSERT INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, gain, '
           'has_spectrogram, has_pristine, has_polar_az_el, has_polar_direction, has_histogram) '
           'VALUES (?,?,1,3,2,30,0,0,0,0,0)', (iss_ps, 'ISS-sample'))
if have_im:
    for n, grad in ((1, 'gradient:navy-orange'), (2, 'gradient:darkgreen-skyblue')):
        img = os.path.join(srv, 'images', 'ISS-sample-SSTV_%d.jpg' % n)
        subprocess.run(['convert', '-size', '640x496', grad, '-gravity', 'north', '-fill', 'white',
                        '-pointsize', '36', '-annotate', '+0+20', 'ARISS SSTV %d/12' % n, img], check=False)
        for suffix in ('-SSTV_%d.jpg' % n,) + (('-website-thumbnail.jpg',) if n == 1 else ()):
            subprocess.run(['convert', img, '-resize', '300x', os.path.join(srv, 'images/thumb', 'ISS-sample' + suffix)], check=False)
# other amateur satellites (ham_sats): two coming passes, and a Monitor-4 pass with an SSTV picture
for k, (sat, s) in enumerate((('MONITOR-4', now + 3 * 3600 + 37), ('NO-44', now + 5 * 3600 + 641))):
    db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
               'pass_start_azimuth, direction, azimuth_at_max) VALUES (?,?,?,?,?,?,?,?)',
               (sat, s, s + 600, [47, 38][k], 1, [20, 300][k], 'Southbound', 100))
os.makedirs(os.path.join(srv, 'images', 'live'), exist_ok=True)   # status files (v2.8.0)
# schedule.sh's ham-sats.json (the enabled ones, for the Satellites tab's map and details)
subprocess.run(['python3', os.path.join(repo, 'scripts/tools/ham_sats.py'), 'json', 'MONITOR-4 NO-44 UMKA-1'],
               stdout=open(os.path.join(srv, 'images', 'live', 'ham-sats.json'), 'w'), check=False)
ham_ps = now - 86400 - 9013
db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
           'pass_start_azimuth, direction, azimuth_at_max) VALUES (?,?,?,?,?,?,?,?)',
           ('MONITOR-4', ham_ps, ham_ps + 590, 58, 0, 20, 'Southbound', 110))
db.execute('INSERT INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, gain, '
           'has_spectrogram, has_pristine, has_polar_az_el, has_polar_direction, has_histogram) '
           'VALUES (?,?,1,3,1,40,0,0,0,0,0)', (ham_ps, 'MONITOR-4-sample'))
if have_im:
    img = os.path.join(srv, 'images', 'MONITOR-4-sample-SSTV_1.jpg')
    subprocess.run(['convert', '-size', '320x240', 'plasma:pink-navy', '-gravity', 'north', '-fill', 'white',
                    '-pointsize', '22', '-annotate', '+0+12', 'RS57S Robot 36', img], check=False)
    for suffix in ('-SSTV_1.jpg', '-website-thumbnail.jpg'):
        subprocess.run(['convert', img, '-resize', '300x', os.path.join(srv, 'images/thumb', 'MONITOR-4-sample' + suffix)], check=False)
# ISS APRS (iss_aprs): a pass with stations heard through the ISS (drawn by the station's own
# aprs_pass.py), and an APRS pass being recorded now for the Satellites map's live layer.
# N0CALL is APRS's placeholder call sign.
aprs_hdr = ('chan,utime,isotime,source,heard,level,error,dti,name,symbol,latitude,longitude,speed,course,'
            'altitude,frequency,offset,tone,system,status,telemetry,comment')
aprs_st = [('N0CALL-7', 'RS0ISS', 38.25, 21.73, '/>', 'Mobile via ARISS'),
           ('N0CALL-9', 'RS0ISS', 41.01, 28.98, '/[', 'Hello from the bridge'),
           ('N0CALL-1', 'RS0ISS', 35.34, 25.13, '/-', 'QRV 145.825 sat'),
           ('N0CALL-5', 'RS0ISS', 32.89, 13.19, '/-', '73 de N0CALL'),
           ('N0CALL-3', 'RS0ISS', 39.62, 19.92, '/`', 'Portable, 5 W Arrow'),
           ('N0CALL-2', 'RS0ISS', None, None, '', 'ISS QSO? 73')]
def aprs_csv(path, t0, n):
    with open(path, 'w') as f:
        f.write(aprs_hdr + '\n')
        for j, (call, heard, la, lo, sym, cmt) in enumerate(aprs_st[:n]):
            for rep in range(1 + j % 2):
                t = t0 + 40 * j + 25 * rep
                f.write('0,%d,x,%s,%s,50(14/14),0,!,%s,%s,%s,%s,,,,,,,,,,"%s"\n' % (
                    t, call, heard, call, sym, '' if la is None else la, '' if lo is None else lo, cmt))
aprs_ps = now - 86400 - 20000
try:   # a real ISS pass over the sample station, so the map's track crosses the stations
    import ephem, datetime
    l = [x for x in open(os.path.join(wp, 'App/Static/meteor.tle')).read().split('\n') if x.strip()]
    k = [x.strip() for x in l].index('ISS')
    o = ephem.Observer(); o.lat, o.lon, o.horizon = '37.983810', '23.727539', '10'
    o.date = datetime.datetime.fromtimestamp(aprs_ps, datetime.timezone.utc).replace(tzinfo=None)
    for _ in range(12):
        p = o.next_pass(ephem.readtle('ISS', l[k + 1], l[k + 2]))
        if p[3] > 0.6:         # max elevation over ~35 degrees
            break
        o.date = p[4] + ephem.minute
    aprs_ps = int(ephem.Date(p[0]).datetime().replace(tzinfo=datetime.timezone.utc).timestamp())
    if aprs_ps > now - 3600:
        aprs_ps = now - 86400 - 20000
except Exception:
    pass
db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
           'pass_start_azimuth, direction, azimuth_at_max) VALUES (?,?,?,?,?,?,?,?)',
           ('ISS', aprs_ps, aprs_ps + 600, 48, 0, 290, 'Southbound', 200))
db.execute('INSERT INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, gain, '
           'has_spectrogram, has_pristine, has_polar_az_el, has_polar_direction, has_histogram) '
           'VALUES (?,?,1,4,?,30,0,0,0,0,0)', (aprs_ps, 'ISS-aprs-sample', len(aprs_st)))
aprs_tmp = os.path.join(work, 'aprs-sample.csv')
aprs_csv(aprs_tmp, aprs_ps + 60, len(aprs_st))
r = subprocess.run([sys.executable, '-I', os.path.join(repo, 'scripts/image_processors/aprs_pass.py'),
                    aprs_tmp, '', os.path.join(wp, 'App/Static/meteor.tle'), 'ISS', str(aprs_ps),
                    str(aprs_ps + 600), '37.983810', '23.727539',
                    os.path.join(srv, 'images', 'ISS-aprs-sample'), '437.825'], capture_output=True, text=True)
if r.returncode != 0:
    print('APRS sample not drawn:', r.stderr.strip()[-300:])
elif have_im:
    for src, dst in (('-aprs-map.png', '-aprs-map.png'), ('-aprs-map.png', '-website-thumbnail.jpg')):
        subprocess.run(['convert', os.path.join(srv, 'images', 'ISS-aprs-sample' + src), '-resize', '300x',
                        os.path.join(srv, 'images/thumb', 'ISS-aprs-sample' + dst)], check=False)
# ISS voice (iss_voice.sh): speech-like test sound through a simulated FM channel, cleaned by
# the station's own voice_clean.py, on the APRS sample pass (TEST_VOICE=0 leaves it out)
if os.environ.get('TEST_VOICE', '1') == '1':
    vraw = os.path.join(work, 'voice-sample.raw')
    r = subprocess.run([sys.executable, '-I', os.path.join(repo, 'scripts/dev/fake_voice_pass.py'), vraw, '120',
                        '15:babble:14:12', '50:babble:22:20', '90:tone:12'], capture_output=True, text=True)
    if r.returncode == 0:
        r = subprocess.run([sys.executable, '-I', os.path.join(repo, 'scripts/image_processors/voice_clean.py'),
                            vraw, '16000', str(aprs_ps + 60), os.path.join(srv, 'images', 'ISS-aprs-sample-voice'),
                            '--freq', '145.8', '--sat', 'ISS'], capture_output=True, text=True)
    if r.returncode != 0:
        print('Voice sample not made:', r.stderr.strip()[-300:])
    elif have_im and os.path.exists(os.path.join(srv, 'images', 'ISS-aprs-sample-voice.png')):
        subprocess.run(['convert', os.path.join(srv, 'images', 'ISS-aprs-sample-voice.png'), '-resize', '300x',
                        os.path.join(srv, 'images/thumb', 'ISS-aprs-sample-voice.png')], check=False)
    # and the cross-band repeater (437.800, from the whole-band recording)
    r = subprocess.run([sys.executable, '-I', os.path.join(repo, 'scripts/dev/fake_voice_pass.py'), vraw, '100',
                        '10:babble:9:16', '40:babble:12:11'], capture_output=True, text=True)
    if r.returncode == 0:
        subprocess.run([sys.executable, '-I', os.path.join(repo, 'scripts/image_processors/voice_clean.py'),
                        vraw, '16000', str(aprs_ps + 120), os.path.join(srv, 'images', 'ISS-aprs-sample-repeater'),
                        '--freq', '437.8', '--sat', 'ISS', '--label', 'ISS repeater'], capture_output=True, text=True)
        if have_im and os.path.exists(os.path.join(srv, 'images', 'ISS-aprs-sample-repeater.png')):
            subprocess.run(['convert', os.path.join(srv, 'images', 'ISS-aprs-sample-repeater.png'), '-resize', '300x',
                            os.path.join(srv, 'images/thumb', 'ISS-aprs-sample-repeater.png')], check=False)
json.dump({'base': 'ISS-live', 'start': now - 200, 'end': now + 400, 'frequency': '437.825'},
          open(os.path.join(srv, 'images', 'live', 'aprs-live.json'), 'w'))
aprs_csv(os.path.join(srv, 'images', 'live', 'aprs-live.csv'), now - 180, 5)
# TEST_LIVE_METEOR=1: a Meteor pass being recorded now, with its live picture (live_preview.sh),
# so the live decode panel shows the picture box (SatDump's /api is absent: "Waiting for SatDump")
if os.environ.get('TEST_LIVE_METEOR') == '1':
    db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
               'pass_start_azimuth, direction, azimuth_at_max) VALUES (?,?,?,?,?,?,?,?)',
               ('METEOR-M2 4', now - 240, now + 540, 61, 1, 190, 'Southbound', 100))
    json.dump({'sat': 'METEOR-M2 4', 'start': now - 230, 'end': now + 530, 'samplerate': 1024000,
               'frequency': 137.9, 'max_elev': 61, 'port': 9, 'preview': True},
              open(os.path.join(srv, 'images', 'live', 'live.json'), 'w'))
    pic = os.environ.get('TEST_LIVE_PICTURE', '')
    if pic and os.path.isfile(pic):
        shutil.copy(pic, os.path.join(srv, 'images', 'live', 'live-preview.jpg'))
    elif have_im:
        subprocess.run(['convert', '-size', '480x620', 'plasma:gray20-white', '-colorspace', 'Gray',
                        os.path.join(srv, 'images', 'live', 'live-preview.jpg')], check=False)
    json.dump({'start': now - 230, 'made': now - 20, 'channel': 2, 'lines': 1640},
              open(os.path.join(srv, 'images', 'live', 'live-preview.json'), 'w'))
# TEST_LIVE_ISS=aprs|sstv: an ISS pass on its own RTL-SDR being recorded now, for the live ISS
# panel (iss-live-info.json from receive_iss.sh, iss-live.json from iq_fm.py; 't' is set ahead so
# the panel counts it as fresh however long the screenshots take)
lis = os.environ.get('TEST_LIVE_ISS', '')
live_sat = os.environ.get('TEST_LIVE_SAT', 'ISS')      # or another amateur satellite, e.g. MONITOR-4
if lis in ('aprs', 'sstv'):
    import math, random
    db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
               'pass_start_azimuth, direction, azimuth_at_max) VALUES (?,?,?,?,?,?,?,?)',
               (live_sat, now - 200, now + 400, 52, 1, 250, 'Southbound', 180))
    f = 437.825 if lis == 'aprs' else 437.550
    json.dump({'sat': live_sat, 'mode': lis.upper(), 'start': now - 200, 'end': now + 400, 'frequency': f, 'max_elev': '52',
               'center_hz': f * 1e6 - 264600, 'rate': 2381400, 'zoom_span': 44100,
               # TEST_LIVE_LITE=1: an rtl_fm recording (a 2 m satellite on the Meteors' dongle), no spectra
               'spectra': os.environ.get('TEST_LIVE_LITE') != '1',
               'doppler': [[t, round(9800 * math.cos(math.pi * (t - now + 200) / 600))] for t in range(now - 200, now + 401, 5)]},
              open(os.path.join(srv, 'images', 'live', 'iss-live-info.json'), 'w'))
    dop = 9800 * math.cos(math.pi * 200 / 600)
    wide = [round(-62 + random.gauss(0, 1.2), 1) for _ in range(512)]
    k = int(256 + (264600 + dop) / 2381400 * 512)
    for j in range(k - 1, k + 2): wide[j] = -38.0
    wide[100] = -45.0
    zoom = [round(-70 + random.gauss(0, 1.5), 1) for _ in range(256)]
    kz = int(128 + dop / 44100 * 256)
    for j in range(kz - 3, kz + 4): zoom[j] = -48.0 + random.gauss(0, 1)
    audio = [round(-40 + random.gauss(0, 2) + (25 if lis == 'sstv' and 1450 < i * 3000 / 139 < 2350 else 0)
                   + (30 if lis == 'sstv' and abs(i * 3000 / 139 - 1200) < 25 else 0), 1) for i in range(140)]
    json.dump({'t': now + 3600, 'wide': wide, 'zoom': zoom, 'audio': audio, 'level': 21.4},
              open(os.path.join(srv, 'images', 'live', 'iss-live.json'), 'w'))
    # the ISS's 2 m voice band beside it (iss_voice.sh's whole-band recording, v2.6.0; TEST_LIVE_VOICE=0 leaves it out)
    if live_sat == 'ISS' and os.environ.get('TEST_LIVE_VOICE', '1') != '0':
        json.dump({'band': '2m', 'mode': 'Voice', 'start': now - 200, 'end': now + 400, 'frequency': 145.8,
                   'center_hz': 145.8e6 - 264600, 'rate': 2381400, 'zoom_span': 44100, 'pid': 1,
                   'doppler': [[t, round(3300 * math.cos(math.pi * (t - now + 200) / 600))] for t in range(now - 200, now + 401, 5)]},
                  open(os.path.join(srv, 'images', 'live', 'iss-live-voice-info.json'), 'w'))
        vd = 3300 * math.cos(math.pi * 200 / 600)
        vw = [round(-60 + random.gauss(0, 1.2), 1) for _ in range(512)]
        kv = int(256 + (264600 + vd) / 2381400 * 512)
        for j in range(kv - 1, kv + 2): vw[j] = -40.0
        vz = [round(-68 + random.gauss(0, 1.5), 1) for _ in range(256)]
        kvz = int(128 + vd / 44100 * 256)
        for j in range(kvz - 20, kvz + 21): vz[j] = -50.0 + random.gauss(0, 2)
        json.dump({'t': now + 3600, 'wide': vw, 'zoom': vz, 'audio': [], 'level': 16.2},
                  open(os.path.join(srv, 'images', 'live', 'iss-live-voice.json'), 'w'))
    # SSTV: live_sstv.sh's picture, two thirds of a Robot 36 picture received so far
    if lis == 'sstv' and have_im:
        subprocess.run(['convert', '-size', '320x160', 'plasma:steelblue-orange', '-size', '320x80', 'xc:black',
                        '-append', '-resize', '480x', os.path.join(srv, 'images', 'live', 'iss-live-sstv.jpg')], check=False)
        json.dump({'start': now - 200, 'made': now - 10, 'mode': 'Robot36', 'rows': 160, 'complete': False},
                  open(os.path.join(srv, 'images', 'live', 'iss-live-sstv.json'), 'w'))
# the update check's result (scripts/update_check.sh): TEST_UPDATE=ok (default) | update | install |
# error | off | none (no file)
ust = os.environ.get('TEST_UPDATE', 'ok')
if ust != 'none':
    ver = open(os.path.join(repo, 'VERSION')).read().strip()
    nxt = ver.rsplit('.', 1)[0] + '.' + str(int(ver.rsplit('.', 1)[1]) + 1)
    json.dump({'status': ust, 'installed': ver, 'repo': nxt if ust == 'install' else ver,
               'latest': '' if ust in ('off', 'error') else (nxt if ust in ('update', 'install') else ver),
               'behind': 4 if ust == 'update' else 0, 'dirty': 0,
               'releases': 'https://github.com/holifo/raspberry-downlink/releases', 'checked': now - 3600,
               'error': 'fatal: unable to access the repository: Could not resolve host: github.com' if ust == 'error' else ''},
              open(os.path.join(srv, 'images', 'live', 'update.json'), 'w'))
# the Home tab's space weather (scripts/space_weather.sh): TEST_KP=<value> (default 3.33), none = no file
kp = os.environ.get('TEST_KP', '3.33')
if kp != 'none':
    json.dump({'kp': float(kp), 'kp_time': now - 5400, 'max24': max(float(kp), 4.0), 'forecast': 5.33,
               'made': now - 600, 'source': 'NOAA SWPC'},
              open(os.path.join(srv, 'images', 'live', 'space.json'), 'w'))
# TEST_SDRS=1: two RTL-SDRs (schedule.sh's sdr.json), the Meteors on the Blog V4, the ISS on the
# other; the dev machine has neither on USB, so the card shows them as missing
if os.environ.get('TEST_SDRS') == '1':
    json.dump([{'index': 0, 'maker': 'Realtek', 'model': 'RTL2838UHIDIR', 'serial': '10000001', 'role': 'iss'},
               {'index': 1, 'maker': 'RTLSDRBlog', 'model': 'Blog V4', 'serial': '00000004', 'role': 'meteor'}],
              open(os.path.join(srv, 'images', 'live', 'sdr.json'), 'w'))
# a station photo for the About page (scripts/station_photo.sh) with TEST_STATION_PHOTO=1, or
# TEST_STATION_PHOTO=file to use a real picture
sp = os.environ.get('TEST_STATION_PHOTO', '')
if sp:
    from PIL import Image, ImageDraw
    os.makedirs(os.path.join(srv, 'images', 'station'), exist_ok=True)
    out = os.path.join(srv, 'images', 'station', 'photo.jpg')
    if os.path.isfile(sp):
        im = Image.open(sp).convert('RGB'); im.thumbnail((1600, 1600)); im.save(out, quality=85)
    else:
        w, h = 1200, 800
        im = Image.new('RGB', (w, h)); d = ImageDraw.Draw(im)
        for y in range(h):   # evening sky
            t = y / h; d.line([(0, y), (w, y)], fill=(int(30 + 200 * t), int(60 + 90 * t), int(140 - 40 * t)))
        d.rectangle([0, 620, w, h], fill=(40, 46, 38))
        d.rectangle([592, 300, 608, 640], fill=(70, 70, 70))          # mast
        for k in range(6):                                            # a QFH-ish helix
            y = 200 + k * 18; d.arc([560, y, 640, y + 40], 0, 180, fill=(220, 220, 220), width=4)
        im.save(out, quality=85)
    json.dump({'caption': 'QFH antenna on the roof (test picture)', 'made': now},
              open(os.path.join(srv, 'images', 'station', 'photo.json'), 'w'))
for i in range(6):
    fp = 'METEOR-M2-%d-sample%d' % (3 + i % 2, i)
    ps = now - 86400 * (i + 1)
    # the capture lists join decoded_passes to predict_passes on pass_start
    db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
               'pass_start_azimuth, direction, azimuth_at_max) VALUES (?,?,?,?,?,?,?,?)',
               ('METEOR-M2 %d' % (3 + i % 2), ps, ps + 780, 30 + 7 * i, 0, 15, 'Northbound', 100))
    db.execute('INSERT INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, gain, '
               'has_spectrogram, has_pristine, has_polar_az_el, has_polar_direction, has_histogram, '
               'quality, snr_peak, snr_avg, locked_s) '
               'VALUES (?,?,?,?,?,?,?,0,?,?,0,?,?,?,?)', (ps, fp, i % 2, 0, 3, 48, int(i == 0), int(i == 0), int(i == 0),
               [86, 64, 91, 35, 72, 58][i], [9.8, 7.1, 10.4, 4.2, 8.3, 6.6][i], [6.2, 4.9, 7.0, 3.1, 5.5, 4.4][i],
               [612, 455, 640, 210, 520, 401][i]))
    if have_im:
        for suffix in ('-website-thumbnail.jpg', '-MSA_corrected.jpg', '-MCIR_corrected.jpg',
                       '-AVHRR_221_False_Color_corrected.jpg', '-3.9_um_Shortwave_IR_(Calibrated)_corrected.jpg'):
            for d in ('images', 'images/thumb'):
                subprocess.run(['convert', '-size', '300x300',
                                'plasma:' + ('steelblue-white' if i % 2 else 'navy-gray'),
                                os.path.join(srv, d, fp + suffix)], check=False)
    # the first capture also gets a kept recording and the pass graphs, drawn by the station's own script
    if i == 0:
        os.makedirs(os.path.join(srv, 'audio/meteor'), exist_ok=True)
        open(os.path.join(srv, 'audio/meteor', fp + '.cadu'), 'wb').write(os.urandom(3 * 1048576))
        tle = os.path.join(wp, 'App/Static/meteor.tle')
        g0, g1 = now - 1800, now - 600
        try:   # use a real pass over the station when ephem is available
            import ephem, datetime
            l = open(tle).read().split('\n')
            o = ephem.Observer(); o.lat, o.lon, o.horizon = '37.983810', '23.727539', '0'
            o.date = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None) - datetime.timedelta(hours=12)
            best = None
            for _ in range(8):
                p = o.next_pass(ephem.readtle(*l[:3]))
                if best is None or p[3] > best[3]: best = p
                o.date = p[4] + ephem.minute
            g0 = int(ephem.Date(best[0]).datetime().replace(tzinfo=datetime.timezone.utc).timestamp())
            g1 = int(ephem.Date(best[4]).datetime().replace(tzinfo=datetime.timezone.utc).timestamp())
        except Exception:
            pass
        for kind, suffix in (('azel', '-polar-azel.jpg'), ('direction', '-polar-direction.png')):
            out = os.path.join(srv, 'images', fp + suffix)
            r = subprocess.run([sys.executable, '-I', os.path.join(repo, 'scripts/image_processors/polar_plot.py'),
                                'METEOR-M2 3', tle, str(g0), str(g1), '37.983810', '23.727539',
                                '15', 'Southbound', out, kind], capture_output=True, text=True)
            if r.returncode == 0 and have_im:
                subprocess.run(['convert', out, '-resize', '300x', os.path.join(srv, 'images/thumb', fp + suffix)])
            elif r.returncode:
                print('  (pass graph skipped: %s)' % (r.stderr.strip().splitlines() or ['error'])[-1])
        # spectrogram from a made-up pass (signal rising and setting, Doppler drift, decoder lock)
        import numpy as np
        rng = np.random.default_rng(3); fs = 1.024e6; nb = 4096; T = 2 * max(60, g1 - g0)   # a row every 0.5 s
        fr = (np.arange(nb) - nb / 2) * fs / nb
        x = np.arange(T) / T; amp = np.sin(np.pi * x) ** 1.5
        fft = (-50 + rng.normal(0, 1.2, (T, nb)) + (amp * 16)[:, None]
               * np.exp(-((fr[None, :] - (3200 * np.cos(np.pi * x))[:, None]) / 48e3) ** 8)).astype(np.float32)
        snr = np.maximum(0, amp * 11 + rng.normal(0, 0.4, T)); lock = (snr > 3.5).astype(int)
        npz = os.path.join(work, 'spectro.npz')
        np.savez_compressed(npz, t=g0 + np.arange(T) * 0.5, fft=fft, snr=snr, freq=np.zeros(T), ber=np.zeros(T),
                            vlock=lock, dlock=lock, samplerate=fs)
        out = os.path.join(srv, 'images', fp + '-spectrogram.png')
        r = subprocess.run([sys.executable, '-I', os.path.join(repo, 'scripts/image_processors/spectrogram.py'), 'render',
                            npz, out, 'METEOR-M2 3', tle, '37.983810', '23.727539', '15'], capture_output=True, text=True)
        if r.returncode == 0 and have_im:
            subprocess.run(['convert', out, '-resize', '300x', os.path.join(srv, 'images/thumb', fp + '-spectrogram.png')])
            full = out[:-4] + '-full.jpg'
            if os.path.exists(full):
                subprocess.run(['convert', full, '-resize', '300x220!', os.path.join(srv, 'images/thumb', fp + '-spectrogram-full.jpg')])
        elif r.returncode:
            print('  (spectrogram skipped: %s)' % (r.stderr.strip().splitlines() or ['error'])[-1])

# every pass keeps its page (v1.57.0): today's two failed Meteor passes, and a month of history
# for the Captures overview (TEST_HISTORY=0 leaves the month out). Passes that gave nothing show
# a spectrogram-like thumbnail.
import random
rnd = random.Random(7)
def spectro_thumb(fp):
    if have_im:
        t = os.path.join(srv, 'images/thumb', fp + '-website-thumbnail.jpg')
        if not os.path.exists(spectro_thumb.master):
            subprocess.run(['convert', '-size', '300x200', 'xc:#0b1220', '-fill', '#1d3a6b', '-draw', 'rectangle 140,0 160,200',
                            '-attenuate', '0.6', '+noise', 'Gaussian', '-blur', '0x1', spectro_thumb.master], check=False)
        shutil.copy(spectro_thumb.master, t)
spectro_thumb.master = os.path.join(work, 'spectro-thumb.jpg')
def history_pass(sat, ps, elev, decoded, quality=None, sat_type=0, img_count=0, fp=None, fail=None):
    # a real station's name (<SAT>-YYYYmmdd-HHMMSS), so sort_files.py moves them like on a Pi (v2.8.0)
    fp = fp or '%s-%s' % (sat.replace(' ', '-'), time.strftime('%Y%m%d-%H%M%S', time.gmtime(ps)))
    db.execute('INSERT OR IGNORE INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
               'pass_start_azimuth, direction, azimuth_at_max, fail_reason) VALUES (?,?,?,?,?,?,?,?,?)',
               (sat, ps, ps + 700, elev, 0, 20, ['Southbound', 'Northbound'][ps % 2], 110, fail))
    db.execute('INSERT INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, decoded, gain, '
               'has_spectrogram, has_pristine, has_polar_az_el, has_polar_direction, has_histogram, quality) '
               'VALUES (?,?,?,?,?,?,40,1,0,0,0,0,?)', (ps, fp, int((ps // 3600) % 24 in range(6, 18)), sat_type, img_count,
                                                     int(decoded), quality))
    if decoded:
        src = os.path.join(srv, 'images/thumb', 'METEOR-M2-3-sample0-website-thumbnail.jpg')
        if have_im and sat_type == 0 and os.path.exists(src):
            shutil.copy(os.path.join(srv, 'images/thumb', 'METEOR-M2-3-sample0-website-thumbnail.jpg'),
                        os.path.join(srv, 'images/thumb', fp + '-website-thumbnail.jpg'))
    else:
        spectro_thumb(fp)
for ps, q in ((start, 3), (start + 5400, 12)):
    db.execute("INSERT INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, decoded, gain, "
               "has_spectrogram, has_pristine, has_polar_az_el, has_polar_direction, has_histogram, quality) "
               "VALUES (?,?,1,0,0,0,40,1,0,0,0,0,?)", (ps, 'METEOR-failed-%d' % ps, q))
    spectro_thumb('METEOR-failed-%d' % ps)
# a night pass that sent only daylight channels (v2.10.0): decoded but black, shown with a moon
dk = start - 2700
db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, pass_start_azimuth, '
           "direction, azimuth_at_max, fail_reason, fail_detail) VALUES (?,?,?,?,1,?,?,?,'daylight_only','11.2|540|900')",
           ('METEOR-M2 3', dk, dk + 780, 38, 200, 'Northbound', 260))
db.execute("INSERT INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, decoded, gain, "
           "has_spectrogram, has_pristine, has_polar_az_el, has_polar_direction, has_histogram, quality) "
           "VALUES (?,?,0,0,0,0,40,1,0,0,0,0,86)", (dk, 'METEOR-dark-%d' % dk))
spectro_thumb('METEOR-dark-%d' % dk)
db.execute("UPDATE decoded_passes SET channels = '123' WHERE file_path = ?", ('METEOR-dark-%d' % dk,))
# the channels each sample Meteor pass sent (v2.11.0): M2-3 1, 2, 3 now, M2-4 1, 2, 4
db.execute("UPDATE decoded_passes SET channels = '123' WHERE file_path LIKE 'METEOR-M2-3-sample%'")
db.execute("UPDATE decoded_passes SET channels = '124' WHERE file_path LIKE 'METEOR-M2-4-sample%'")
if os.environ.get('TEST_HISTORY', '1') == '1':
    for day in range(7, 30):
        for k in range(rnd.randint(3, 6)):
            ps = now - day * 86400 + k * 5800 + rnd.randint(0, 900)
            q = rnd.choice([0, 5, 18, 35, 52, 64, 71, 78, 84, 90, 93])
            history_pass('METEOR-M2 %d' % (3 + k % 2), ps, rnd.randint(16, 85), q >= 30, q,
                         fail=None if q >= 30 else rnd.choice(['no_signal', 'no_lock', 'too_short']))
        for k in range(rnd.randint(4, 9)):
            ps = now - day * 86400 + 1700 + k * 4100 + rnd.randint(0, 600)
            sat = rnd.choice(['ISS', 'MONITOR-4', 'UMKA-1', 'NO-44', 'SAKHACUBE'])
            st = 4 if sat in ('NO-44',) or (sat == 'ISS' and rnd.random() < .7) else 3
            hit = rnd.random() < (0.35 if sat == 'ISS' else 0.12)
            history_pass(sat, ps, rnd.randint(15, 80), hit, None, st, rnd.randint(1, 9) if hit else 0)
    # yesterday: a few amateur passes with nothing decoded, kept with their spectrogram
    for k, sat in enumerate(('UMKA-1', 'SAKHACUBE', 'NO-44', 'MONITOR-3')):
        history_pass(sat, now - 86400 - 30000 + k * 3000, 20 + 9 * k, False, None, 4 if sat == 'NO-44' else 3, 0)
# what each pass records (pass_plan.py, v2.13.0), from a small station conf and two fake
# RTL-SDRs like the owner's: Meteors on #0, the amateur satellites on #1 (2 m ones on #0, shared)
plan_conf = os.path.join(work, 'plan.conf')
open(plan_conf, 'w').write('RECEIVER_TYPE=rtlsdr\nMETEOR_M2_3_GAIN=49.6\nMETEOR_M2_4_GAIN=49.6\n'
    'ISS_SSTV_GAIN=40\nISS_APRS=true\nISS_APRS_FREQ=437.825\nISS_SSTV_FREQ=437.55\n'
    "ISS_SSTV_DATES=''\nISS_VOICE=true\nISS_VOICE_FREQ=145.8\nISS_REPEATER_FREQ=437.8\n"
    "HAM_SATS='MONITOR-4 NO-44 UMKA-1'\n")
penv = dict(os.environ, RD1_CONF=plan_conf, RD1_FAKE_RTLSDR='Realtek|RTL2838UHIDIR|00000001;RTLSDRBlog|Blog V4|00000002')
for sat_name, ps in db.execute('SELECT sat_name, pass_start FROM predict_passes').fetchall():
    if sat_name == 'METEOR-M2 4' and ps % 2:
        continue                     # some passes without a plan (scheduled before v2.13.0)
    two = sat_name.startswith('METEOR') or sat_name == 'NO-44'
    penv['PLAN_SHARED'] = 'true' if sat_name == 'NO-44' else 'false'
    r = subprocess.run(['python3', os.path.join(repo, 'scripts/tools/pass_plan.py'), sat_name, str(ps),
                        '0' if two else '1', 'true', 'false'], capture_output=True, text=True, env=penv)
    if r.stdout.strip() not in ('', '{}'):
        db.execute('UPDATE predict_passes SET plan = ? WHERE pass_start = ?', (r.stdout.strip(), ps))

# last, so the ids above stay as they were: a HADES-SA pass with an SSDV picture sent as data (digital_decode.py, v2.12.0)
hades_ps = now - 86400 - 5011
db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
           'pass_start_azimuth, direction, azimuth_at_max) VALUES (?,?,?,?,?,?,?,?)',
           ('HADES-SA', hades_ps, hades_ps + 610, 64, 0, 200, 'Northbound', 290))
db.execute('INSERT INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, gain, '
           'has_spectrogram, has_pristine, has_polar_az_el, has_polar_direction, has_histogram) '
           'VALUES (?,?,1,3,1,40,0,0,0,0,0)', (hades_ps, 'HADES-SA-sample'))
json.dump({'channels': [{'mhz': 436.875, 'proto': 'genesis', 'frames': 31,
                         'pictures': [{'n': 1, 'what': 'SSDV image 3 (31 packets)'}]}]},
          open(os.path.join(srv, 'images', 'HADES-SA-sample-digital.json'), 'w'))
if have_im:
    img = os.path.join(srv, 'images', 'HADES-SA-sample-DIGI_1.jpg')
    subprocess.run(['convert', '-size', '320x240', 'gradient:skyblue-navy', '-gravity', 'north', '-fill', 'white',
                    '-pointsize', '22', '-annotate', '+0+12', 'SO-127 SSDV', img], check=False)
    for suffix in ('-DIGI_1.jpg', '-website-thumbnail.jpg'):
        subprocess.run(['convert', img, '-resize', '300x', os.path.join(srv, 'images/thumb', 'HADES-SA-sample' + suffix)], check=False)
# the geostationary dish (v2.21.0): a fake SatDump output tree of ELEKTRO-L5 LRIT (three full disks
# today, channels and a Natural Color composite) through the station's own geo_collect.py, and the
# receiver's state file; TEST_GEO=0 leaves it out. The first set is capture 246.
# (three full disks over the last few hours)
if os.environ.get('TEST_GEO', '1') == '1':
    try:
        import numpy as np
        from PIL import Image
        db.commit()
        gh = os.path.join(work, 'geo-home')
        y, x = np.mgrid[0:600, 0:600]
        r2 = (x - 300) ** 2 + (y - 300) ** 2
        disk = r2 < 285 ** 2
        swirl = (np.sin(x / 23.0) * np.cos(y / 31.0) + np.sin((x + y) / 47.0)) * 0.5 + 0.5
        for k in range(3):
            ts = now - now % 1800 - (3 - k) * 5400
            tsd = time.strftime('%Y-%m-%d_%H-%M-%S', time.gmtime(ts))
            tsx = time.strftime('%Y%m%dT%H%M%SZ', time.gmtime(ts))
            d = os.path.join(gh, 'tmp', 'geo', 'ELEKTRO-L5-lrit', 'IMAGES', 'ELEKTRO-L5', tsd)
            os.makedirs(d, exist_ok=True)
            for ch in (1, 2, 3, 9, 10):
                a = (disk * np.clip(swirl * (0.6 + 0.08 * ch) + 0.15 * np.sin(r2 / (9000.0 + 900 * ch)), 0, 1) * 235).astype('uint8')
                Image.fromarray(a).save(os.path.join(d, 'L5_%d_%s.png' % (ch, tsx)))
            cloud = np.clip((swirl - 0.45) * 2.2, 0, 1)
            land = ((np.sin(x / 70.0 + 1) + np.cos(y / 55.0)) > 0.9).astype(float)
            base = np.dstack([25 + land * 95, 60 + land * 80, 120 - land * 60])
            rgb = (disk[..., None] * (base * (1 - cloud[..., None]) + 235 * cloud[..., None])).astype('uint8')
            Image.fromarray(rgb).save(os.path.join(d, 'msu_gs_rgb_Natural_Color.png'))
            old = now - 3600
            for f in os.listdir(d):
                os.utime(os.path.join(d, f), (old, old))
            os.utime(d, (old, old))
        genv = dict(os.environ, IMAGE_OUTPUT=os.path.join(srv, 'images'), DB_FILE=v['db_file'], DOWNLINK_HOME=gh,
                    GEO_SAT='ELEKTRO-L5', GEO_INTERVAL='0', GEO_KEEP_DAYS='7', LAT='37.98', LON='23.73', ALT='100')
        r = subprocess.run(['python3', os.path.join(repo, 'scripts/tools/geo_collect.py'), 'collect'],
                           capture_output=True, text=True, env=genv)
        print('  geostationary: ' + (r.stdout.strip().splitlines() or [r.stderr.strip()[-200:]])[-1])
        sys.path.insert(0, os.path.join(repo, 'scripts/tools'))
        import geo_sats
        gaz, gel = geo_sats.look('ELEKTRO-L5', 37.98, 23.73, 100)
        json.dump({'state': 'receiving', 'sat': 'ELEKTRO-L5', 'lon': 76.0, 'mode': 'lrit', 'mhz': 1691.0, 'rate': 1024000,
                   'receiver': 'rtlsdr', 'start': now - 7200, 'az': gaz, 'el': gel, 'gain': 40, 'snr': 6.4,
                   'lock': True, 'ber': 0.012, 'api': True, 'made': now + 3600},
                  open(os.path.join(srv, 'images', 'live', 'geo.json'), 'w'))
    except ImportError as e:
        print('  (geostationary sample skipped: %s)' % e)
# Admin > Reception (v2.17.0): a frequency error, gains and a track across the sky for the Meteor
# passes (a dongle about 2.5 ppm fast, worse to the south-west), TEST_RECEPTION=0 leaves them out
if os.environ.get('TEST_RECEPTION', '1') == '1':
    import math, random
    rnd = random.Random(7)
    rows = db.execute('SELECT id, pass_start FROM decoded_passes WHERE sat_type < 3 ORDER BY pass_start').fetchall()
    for k, (cid, ps) in enumerate(rows):
        az0 = rnd.choice([10, 35, 160, 200, 230, 340]); top = rnd.randint(18, 85)
        sky = []
        for m in range(0, 80):
            f = m / 79.0
            el = int(top * math.sin(math.pi * f)); az = int(az0 + 170 * f) % 360
            south_west = 190 <= az <= 260
            lock = 0 if el < (25 if south_west else 9) else min(100, 40 + 2 * el)
            sky.append([az, el, lock, max(0, int(el / 6 + rnd.uniform(-1, 1)))])
        db.execute('UPDATE decoded_passes SET freq_offset = ?, ppm = 0, gain = ?, sky = ? WHERE id = ?',
                   (int(345 + rnd.gauss(0, 40)), [40, 44, 48][k % 3], json.dumps(sky, separators=(',', ':')), cid))
    json.dump({'running': False, 'pid': 1, 'started': now - 300, 'made': now - 280, 'devices': [
        {'index': 0, 'serial': '00000001', 'name': 'RTL2838UHIDIR', 'role': 'meteor', 'gain': '30', 'samples': 24000000,
         'expected': 24000000, 'noise_dbfs': -42.1, 'clip_pct': 0.0, 'level_dbfs': -28.4, 'peaks': [[137.1, 14.2]],
         'centre_mhz': 137.5, 'result': 'ok', 'notes': []},
        {'index': 1, 'serial': '00000002', 'name': 'Blog V4', 'role': 'iss', 'gain': '40', 'samples': 23990000,
         'expected': 24000000, 'noise_dbfs': -35.0, 'clip_pct': 1.2, 'level_dbfs': -6.1, 'peaks': [[436.8, 38.0], [435.6, 18.5]],
         'centre_mhz': 436.5, 'result': 'warn', 'notes': ['clipping', 'strong_signal']}],
        # a gain sweep (v2.23.0): an LNA'd Meteor dongle and a plain 70 cm one
        'sweep': {'running': False, 'pid': 1, 'started': now - 200, 'made': now - 120, 'line': 'meteor=25.4 amateur=42.1', 'devices': [
            {'index': i, 'serial': '0000000%d' % (i + 1), 'role': role, 'name': name, 'centre_mhz': mhz, 'now': now_g,
             'result': 'ok', 'best': best, 'best_rise': rise, 'notes': notes,
             'steps': [dict(gain=g, noise=round(-42.7 + 10 * math.log10(1 + (ext * 10 ** (g / 20)) ** 2 / 0.36), 1),
                            level=round(-42.5 + 10 * math.log10(1 + (ext * 10 ** (g / 20)) ** 2 / 0.36) + 4, 1), clip=0.0,
                            peaks=1, top=30, rise=round(10 * math.log10(1 + (ext * 10 ** (g / 20)) ** 2 / 0.36), 1),
                            over=(ext > 0.05 and g >= 48))
                       for g in [0.9, 7.7, 14.4, 20.7, 25.4, 29.7, 33.8, 37.2, 40.2, 42.1, 44.5, 48.0, 49.6]]}
            for i, role, name, mhz, now_g, ext, best, rise, notes in
            [(0, 'meteor+iss', 'Blog V4', 137.5, '49.6', 0.08, 25.4, 7.7, ['overload_high']),
             (1, 'iss', 'RTL2838UHIDIR', 436.5, '30', 0.01, 42.1, 6.7, [])]]}},
        open(os.path.join(srv, 'images', 'live', 'selftest.json'), 'w'))
# Admin > Security (v2.20.0): wrong sign-ins and bans, TEST_SECURITY=0 leaves them out
if os.environ.get('TEST_SECURITY', '1') == '1':
    for i, (ip, user) in enumerate([('203.0.113.7', 'admin'), ('203.0.113.7', 'root'), ('198.51.100.20', 'admin'),
                                    ('192.168.1.23', 'admni'), ('8.8.8.8', 'test')]):
        db.execute('INSERT INTO login_fails (ts, ip, user, counted) VALUES (?,?,?,0)', (now - i * 900, ip, user))
    db.execute('INSERT INTO bans (ip, until, strikes, last, reason) VALUES (?,?,?,?,?)', ('203.0.113.7', now + 21600, 2, now - 600, '10 wrong sign-ins'))
    db.execute('INSERT INTO bans (ip, until, strikes, last, reason) VALUES (?,?,?,?,?)', ('198.51.100.20', now - 3600, 1, now - 86400, '10 wrong sign-ins'))
# Admin > Analytics (v2.18.0): a month of page views, TEST_ANALYTICS=0 leaves them out
if os.environ.get('TEST_ANALYTICS', '1') == '1':
    import random, time as _t
    rnd = random.Random(11)
    paths = ['/', '/', '/', '/passes', '/passes', '/captures', '/captures', '/daily', '/satellite', '/about', '/log',
             '/captures/listImages?pass_id=1', '/captures/listImages?pass_id=2']
    refs = [None] * 8 + ['google.com', 'reddit.com', 'github.com', 'discord.com']
    for d in range(30, -1, -1):
        day = _t.strftime('%Y-%m-%d', _t.localtime(now - d * 86400))
        for vi in range(rnd.randint(2, 6 + (30 - d) // 4)):
            vis = '%016x' % rnd.getrandbits(64)
            dev = rnd.choice(['desktop', 'phone', 'phone', 'tablet'])
            br = rnd.choice(['Chrome', 'Chrome', 'Safari', 'Firefox', 'Edge'])
            lang = rnd.choice(['en', 'en', 'gr', 'de', 'fr'])
            lan = 1 if vi == 0 else 0
            cc = None if lan else rnd.choice(['GR', 'GR', 'GR', 'DE', 'US', 'GB', 'IT', 'FR', 'NL', 'CY', 'AE', 'AU', 'BR', None])
            hour = rnd.choice([7, 8, 9, 12, 13, 18, 19, 20, 21, 22])
            for _ in range(rnd.randint(1, 5)):
                db.execute('INSERT INTO page_views (ts, day, hour, path, cat, visitor, device, browser, lang, referrer, lan, country) '
                           'VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
                           (now - d * 86400, day, hour, rnd.choice(paths), None, vis, dev, br, lang, rnd.choice(refs), lan, cc))
# Home tab alerts and backup (scripts/alerts.sh, scripts/backup.sh): TEST_ALERTS=1
if os.environ.get('TEST_ALERTS') == '1':
    json.dump({'made': now - 60, 'alerts': [{'key': 'hot', 'since': now - 900, 'text': 'The Pi is hot: 81 °C (it slows down from 80 °C).'}]},
              open(os.path.join(srv, 'images', 'live', 'alerts.json'), 'w'))
    json.dump({'made': now - 3 * 3600, 'ok': False, 'text': '/media/usb is not there (is the USB stick or share mounted?)',
               'file': '', 'size': 0, 'dir': '/media/usb'}, open(os.path.join(srv, 'images', 'live', 'backup.json'), 'w'))
db.commit()

# band scans (Admin > Band scan): two finished scans drawn from made-up rtl_power sweeps
try:
    import importlib.util, random, math
    spec = importlib.util.spec_from_file_location('band_scan', os.path.join(repo, 'scripts/tools/band_scan.py'))
    bs = importlib.util.module_from_spec(spec); spec.loader.exec_module(bs)
    scans = os.path.join(srv, 'scans')
    os.makedirs(scans, exist_ok=True)
    rnd = random.Random(5)
    for back, pid, sigs in ((7200, 'meteor', [(137.9e6, 60e3, 18)]), (3 * 86400, '70cm', [(437.8e6, 8e3, 22), (437.825e6, 6e3, 14)])):
        p = bs.preset(pid)
        sid = time.strftime('%Y%m%d-%H%M%S', time.localtime(now - back)) + '-' + pid
        csv = os.path.join(scans, sid + '.csv')
        with open(csv, 'w') as f:
            for k in range(120):
                ts = time.strftime('%Y-%m-%d, %H:%M:%S', time.localtime(now - back + k * 5))
                lo = p['start'] * 1e6
                while lo < p['stop'] * 1e6 - 1:
                    hi = min(lo + 2e6, p['stop'] * 1e6)
                    vals = []
                    for j in range(int((hi - lo) / p['bin'])):
                        fr = lo + (j + 0.5) * p['bin']
                        db = -40 + rnd.gauss(0, 1.5)
                        for sf, w, amp in sigs:
                            if abs(fr - sf) < w:
                                db = max(db, -40 + amp * (1 - abs(fr - sf) / w) * (0.6 + 0.4 * math.sin(k / 15)) + rnd.gauss(0, 1))
                        vals.append('%.2f' % db)
                    f.write('%s, %d, %d, %.2f, 1000, %s\n' % (ts, lo, hi, p['bin'], ', '.join(vals)))
                    lo = hi
        info = {'id': sid, 'preset': pid, 'name': p['name'], 'start_mhz': p['start'], 'stop_mhz': p['stop'], 'minutes': 10,
                'device': 1, 'serial': '00000002', 'model': 'Blog V4', 'role': 'iss', 'gain': '40', 'started': int(now - back),
                'ends': int(now - back + 600), 'stopped_early': False}
        info.update(bs.render(csv, os.path.join(scans, sid), p, info))
        os.remove(csv)
        json.dump(info, open(os.path.join(scans, sid + '.json'), 'w'))
except Exception as e:
    print('  (band scans skipped: %s)' % e)

# daily maps (scripts/daily_map.sh): two days of day and night maps over the sample captures
daily = os.path.join(srv, 'images/daily/meteor')
os.makedirs(os.path.join(daily, 'thumb'), exist_ok=True)
for back in (1, 2):
    day = time.strftime('%Y-%m-%d', time.localtime(now - 86400 * back))
    caps = ['METEOR-M2-%d-sample%d' % (3 + j % 2, j) for j in range(6)]
    json.dump({'date': day, 'day': caps[1::2], 'night': caps[0::2], 'bounds': [-6.9, 61.1, 63.1, 11.1],
               'size': [2800, 2000], 'deg_per_px': 0.025, 'made': now - 86400 * back + 3600,
               'composites': {'day': {'name': 'AVHRR 221', 'channels': [2, 2, 1], 'wavelengths': '0.8, 0.8, 0.6 µm'},
                              'night': {'name': '3.9 µm Shortwave IR', 'channels': [4], 'wavelengths': '3.8 µm, inverted'}},
               'projection': 'equal_earth', 'decoder': 'SatDump v1.2.3'},
              open(os.path.join(daily, day + '.json'), 'w'))
    if have_im:
        for kind, fill in (('day', 'steelblue-white'), ('night', 'gray20-gray80')):
            out = os.path.join(daily, '%s-%s.jpg' % (day, kind))
            subprocess.run(['convert', '-size', '1400x1000', 'plasma:' + fill, out], check=False)
            subprocess.run(['convert', out, '-resize', '700x', os.path.join(daily, 'thumb', os.path.basename(out))], check=False)

# time-lapse (scripts/animation.sh): one per daily-map day, a few made-up frames over Greece
tl = os.path.join(daily, 'timelapse')
os.makedirs(tl, exist_ok=True)
if have_im and shutil.which('ffmpeg'):
    tmpf = os.path.join(tl, 'frames')
    os.makedirs(tmpf, exist_ok=True)
    for j, fill in enumerate(('gray10-gray70', 'gray20-gray80', 'gray15-gray90')):
        subprocess.run(['convert', '-size', '1100x1030', 'plasma:' + fill, os.path.join(tmpf, '%04d.jpg' % j)], check=False)
    for back in (1, 2):
        day = time.strftime('%Y-%m-%d', time.localtime(now - 86400 * back))
        for ext, codec in (('webm', ['-c:v', 'libvpx-vp9', '-deadline', 'realtime', '-cpu-used', '8']),
                           ('mp4', ['-c:v', 'libx264', '-preset', 'veryfast'])):
            subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', '-framerate', '2', '-i', os.path.join(tmpf, '%04d.jpg')]
                           + codec + ['-pix_fmt', 'yuv420p', os.path.join(tl, day + '.' + ext)], check=False)
        subprocess.run(['convert', os.path.join(tmpf, '0002.jpg'), '-resize', '640x640>', os.path.join(tl, day + '.jpg')], check=False)
        start = int(time.mktime(time.strptime(day, '%Y-%m-%d')))
        json.dump({'date': day, 'bounds': [19, 42, 30, 34], 'size': [1100, 1030], 'made': now - 600,
                   'projection': 'equal_earth', 'composite': '3.9 µm Shortwave IR',
                   'passes': [time.strftime('METEOR-M2-3-%Y%m%d-%H%M%S', time.gmtime(start + 3600 * h)) for h in (2, 9, 13, 21)]},
                  open(os.path.join(tl, day + '.json'), 'w'))
    shutil.rmtree(tmpf)

# sample log for Admin > Live log
open(v['log_file'], 'w').write(
  '11-11-2026 18:01 %s/scripts/schedule.sh INFO : Downloading new TLE files from source\n'
  '11-11-2026 18:40 %s/scripts/receive_meteor.sh INFO : Starting capture of METEOR-M2 3\n'
  '11-11-2026 18:40 %s/scripts/receive_meteor.sh DEBUG : Gain 48, bias tee off\n'
  '\x1b[32m[18:40:05 - 11/11/2026] (I) Loading pipelines from /usr/share/satdump/pipelines\x1b[m\n'
  '\x1b[36m[18:40:06 - 11/11/2026] (D) Starting meteor_m2-x_lrpt\x1b[m\n'
  '\x1b[33m\x1b[1m[18:52:41 - 11/11/2026] (W) Viterbi lost lock\x1b[m\n'
  '\x1b[31m\x1b[1m[18:54:02 - 11/11/2026] (E) Error loading plugin librtlsdr_sdr_support.so\x1b[m\n'
  '11-11-2026 18:53 %s/scripts/receive_meteor.sh WARN : Low SNR during part of the pass\n'
  '11-11-2026 18:55 %s/scripts/receive_meteor.sh ERROR : Example error line\n' % ((v['downlink_home'],) * 5))
PY

# ---- the folders of a v2.8.0 station: sort what was seeded flat (pictures per satellite and day,
# daily maps into daily/meteor, status files into live/), as step 5 of the install does
python3 "$REPO/scripts/tools/sort_files.py" "$WORK/srv/images" "$WORK/panel.db" | sed 's/^/  sorted: /'

# the amateur satellites' daily maps (scripts/amateur_day.sh, v2.1.0) from the sample ISS and
# amateur captures; their tracks from the test copy's orbits
mkdir -p "$WORK/tle"
awk '/^ISS$/{n=3} n-->0' "$REPO/scripts/dev/fixtures/meteor.tle" > "$WORK/tle/iss.tle"
awk '/^(MONITOR-4|NO-44|SONATE-2|UMKA-1)$/{n=3} n-->0' "$REPO/scripts/dev/fixtures/meteor.tle" > "$WORK/tle/ham.tle"
python3 "$REPO/scripts/image_processors/amateur_day.py" "$WORK/panel.db" "$WORK/srv/images" "$WORK/tle" 37.98 23.73 --all \
  || echo "  (amateur daily maps not drawn: needs ephem, matplotlib and Pillow)"

# router: /images/... from the sample folder, everything else through index.php
cat > "$WORK/wp/router.php" <<PHP
<?php
\$u = parse_url(\$_SERVER['REQUEST_URI'], PHP_URL_PATH);
if (preg_match('#/images/(.*)\$#', \$u, \$m)) {
  \$f = '$WORK/srv/images/' . \$m[1];
  \$types = array('png' => 'image/png', 'webm' => 'video/webm', 'mp4' => 'video/mp4', 'json' => 'application/json');
  if (is_file(\$f)) { header('Content-Type: ' . (\$types[pathinfo(\$f, PATHINFO_EXTENSION)] ?? 'image/jpeg')); readfile(\$f); return true; }
  http_response_code(404); return true;
}
if (preg_match('#/videos/(.*)\$#', \$u, \$m)) {
  \$f = '$WORK/srv/videos/' . basename(\$m[1]);
  \$types = array('webm' => 'video/webm', 'mp4' => 'video/mp4', 'jpg' => 'image/jpeg');
  if (is_file(\$f)) { header('Content-Type: ' . (\$types[pathinfo(\$f, PATHINFO_EXTENSION)] ?? 'application/octet-stream')); readfile(\$f); return true; }
  http_response_code(404); return true;
}
if (preg_match('#^/recordings/amateur/([^/]+)/([^/]+)\$#', \$u, \$m)) {
  \$f = '$WORK/srv/audio/amateur/' . basename(urldecode(\$m[1])) . '/' . basename(urldecode(\$m[2]));
  if (is_file(\$f)) { header('Content-Type: application/octet-stream'); header('Content-Disposition: attachment'); readfile(\$f); return true; }
  http_response_code(404); return true;
}
if (preg_match('#^/recordings/(.*)\$#', \$u, \$m)) {
  \$f = '$WORK/srv/audio/meteor/' . basename(urldecode(\$m[1]));
  if (is_file(\$f)) { header('Content-Type: application/octet-stream'); header('Content-Disposition: attachment'); readfile(\$f); return true; }
  http_response_code(404); return true;
}
if (\$u !== '/' && is_file(__DIR__ . '/public' . \$u)) return false;
\$_SERVER['REQUEST_SCHEME'] = 'http';
# like nginx on the Pi (try_files … /index.php): the page gets no query string in \$_GET, only in
# REQUEST_URI (v2.0.1: Lib\\Cat read \$_GET and ?cat= did nothing on the Pi)
if (\$_SERVER['REQUEST_METHOD'] === 'GET') { \$_GET = []; }
chdir(__DIR__ . '/public');
require __DIR__ . '/public/index.php';
PHP

# ---- serve ---------------------------------------------------------------------
PORT=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
# band_scan.sh status (Admin > Band scan) runs without sudo here: give it the test copy's paths
(cd "$WORK/wp" && SCAN_DIR="$WORK/srv/scans" DB_FILE="$WORK/panel.db" IMAGE_OUTPUT="$WORK/srv/images" \
  RD1_FAKE_RTLSDR="Realtek|RTL2838UHIDIR|00000001;RTLSDRBlog|Blog V4|00000002" \
  php -d date.timezone=Europe/Athens -S "127.0.0.1:$PORT" -t public router.php >"$WORK/php.log" 2>&1) &
PHP_PID=$!
for _ in $(seq 1 50); do curl -s -o /dev/null "http://127.0.0.1:$PORT/passes" && break; sleep 0.1; done

# ---- check pages and take screenshots ---------------------------------------------
mkdir -p "$OUT"
FAILED=0
say "Checking pages on http://127.0.0.1:$PORT"
for page in $PAGES; do
  code=$(curl -s -o "$WORK/page.html" -w '%{http_code}' "http://127.0.0.1:$PORT$page")
  # PHP writes "<b>Deprecated</b>:", so the tags go before the search
  errors=$(sed 's/<[^>]*>//g' "$WORK/page.html" | grep -c -i -E 'Fatal error|(Warning|Notice|Deprecated): .* on line [0-9]+|Twig\\Error|Uncaught|404 - ')
  if [ "$code" == "200" ] && [ "$errors" -eq 0 ]; then
    printf "  \033[32mPASS\033[0m  %-36s\n" "$page"
  else
    printf "  \033[31mFAIL\033[0m  %-36s HTTP %s, %s error line(s)\n" "$page" "$code" "$errors"
    sed 's/<[^>]*>//g' "$WORK/page.html" | grep -i -m3 -E 'Fatal error|(Warning|Notice|Deprecated): .* on line [0-9]+|Twig\\Error|Uncaught' | sed 's/^/        /'
    FAILED=1
  fi
  name=$(echo "$page" | sed 's#^/##; s#[/?=&\#]#_#g'); [ -z "$name" ] && name=root
  for width in 1000 390; do
    "$CHROME" --headless=new --no-sandbox --disable-gpu --hide-scrollbars --virtual-time-budget=6000 \
      --window-size=$width,1100 --screenshot="$OUT/${name}_${width}_light.png" \
      "http://127.0.0.1:$PORT$page" >/dev/null 2>&1
    "$CHROME" --headless=new --no-sandbox --disable-gpu --hide-scrollbars --virtual-time-budget=6000 \
      --force-dark-mode --blink-settings=preferredColorScheme=0 \
      --window-size=$width,1100 --screenshot="$OUT/${name}_${width}_dark.png" \
      "http://127.0.0.1:$PORT$page" >/dev/null 2>&1
  done
done

# /meteor (the old Sat info tab) must send old links to /about
loc=$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' "http://127.0.0.1:$PORT/meteor")
if [ "$loc" == "301 http://127.0.0.1:$PORT/about" ]; then
  printf "  \033[32mPASS\033[0m  %-36s\n" "/meteor -> /about"
else
  printf "  \033[31mFAIL\033[0m  %-36s %s\n" "/meteor -> /about" "$loc"; FAILED=1
fi

if grep -q -i -E "PHP (Fatal|Warning|Parse)" "$WORK/php.log"; then
  echo "PHP server log errors:"; grep -i -E "PHP (Fatal|Warning|Parse)" "$WORK/php.log" | head -5
  FAILED=1
fi

say "Screenshots: $OUT ($(ls "$OUT"/*.png 2>/dev/null | wc -l) files)"
[ "$FAILED" -eq 0 ] && say "All pages passed" || echo -e "\033[1;31mSome pages failed\033[0m"
exit $FAILED
