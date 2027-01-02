#!/bin/bash
#
# Purpose: Test the web panel on a development machine (not on the Pi).
#
#   1. Copies webpanel/ to a temporary folder and runs `composer install`.
#   2. Renders Config/Config.php from ansible/roles/webserver/templates/Config.php.j2
#      with config/settings.yml and ansible/group_vars/all.yml (strict: a missing
#      setting is an error). The admin login is switched off for the test.
#   3. Seeds a SQLite database from db_migrations/ with sample passes and captures,
#      writes a sample output.log and sample images, and copies sample orbits
#      from scripts/dev/fixtures/orbits.tle.
#   4. Checks that no page loads a script, style or font from another site, and that the
#      libraries in public/assets/lib are all there (scripts/dev/fetch_lib.sh).
#   5. Serves it with `php -S`, checks every page returns 200 with no PHP/Twig
#      errors, and takes screenshots in light and dark mode at 1000 px and 390 px.
#
# Requirements: php (sqlite3, mbstring, intl), composer, python3 with PyYAML and
#               Jinja2, and Chrome or Chromium. ImageMagick is optional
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
PAGES="/ /home /passes /passes?view=timeline /satellite /about /about#iss /about#changes /about#antennas /captures?page_no=1 /captures/listImages?pass_id=1 /captures/listImages?pass_id=2 /captures/listImages?pass_id=3 /captures/listImages?pass_id=HADES /daily /satellite/map /admin/passes /admin/captures?page_no=1 /admin/settings /admin/scan /admin/reception /admin/meter /admin/rotator /rotator/plan /rotator/live /stats /stats?days=7 /admin/analytics /admin/analytics?days=7 /admin/security /log"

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
for bin in php composer python3; do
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
  [ -n "${ROT_PID:-}" ] && kill "$ROT_PID" 2>/dev/null
  if [ "$KEEP" -eq 1 ]; then echo "Kept test copy: $WORK"; else rm -rf "$WORK"; fi
}
trap cleanup EXIT

# ---- web panel copy and PHP dependencies ----------------------------------------
say "Copying web panel to $WORK"
cp -r "$REPO/webpanel" "$WORK/wp"
cp "$REPO/VERSION" "$WORK/wp/VERSION"
cp "$REPO/CHANGELOG.md" "$WORK/wp/CHANGELOG.md"
(cd "$WORK/wp" && composer install -q --no-interaction) || fail "composer install failed"

# ---- the libraries are the site's own (v1.22.0) ---------------------------------
# no page may load a script, style, font or map from another site: when that one is down, this one
# loses its look. scripts/dev/fetch_lib.sh puts them in public/assets/lib.
python3 - "$REPO/webpanel" <<'PY' || fail "the pages' libraries"
import glob, os, re, sys
wp, bad = sys.argv[1], 0
def no(msg):
    global bad
    bad = 1
    print('  ' + msg)
pages = glob.glob(wp + '/App/**/*.html', recursive=True) + glob.glob(wp + '/public/*.html')
for f in pages + glob.glob(wp + '/public/assets/js/*.js'):
    s = open(f, encoding='utf-8').read()
    for m in re.findall(r'<script[^>]+src="(?:https?:)?//[^"]+|<link[^>]+stylesheet[^>]+href="(?:https?:)?//[^"]+|https?://(?:cdn\.|code\.jquery|use\.fontawesome|unpkg)[^\'"]+', s):
        no('%s loads from another site: %s' % (os.path.relpath(f, wp), m))
    for m in re.findall(r'/assets/lib/[A-Za-z0-9_./-]+', s):
        if not os.path.isfile(wp + '/public' + m):
            no('%s: %s is missing' % (os.path.relpath(f, wp), m))
css = wp + '/public/assets/lib/fontawesome-free/css/all.css'
for u in re.findall(r'url\(([^)]+\.woff2)\)', open(css).read()):
    if not os.path.isfile(os.path.join(os.path.dirname(css), u.strip('"\''))):
        no('font missing: ' + u)
sys.exit(bad)
PY

# ---- config, sample data -----------------------------------------------------------
say "Rendering Config.php and seeding sample data"
python3 - "$REPO" "$WORK" "$HAVE_IM" <<'PY' || fail "preparing the test copy failed"
import sys, os, re, json, glob, sqlite3, time, subprocess, shutil, yaml, jinja2
repo, work, have_im = sys.argv[1], sys.argv[2], sys.argv[3] == '1'
wp = os.path.join(work, 'wp')
srv = os.path.join(work, 'srv')

# settings + group vars, resolving the group vars' own templates
v = yaml.safe_load(open(os.path.join(repo, 'config/settings.yml')))
v.update(yaml.safe_load(open(os.path.join(repo, 'ansible/group_vars/all.yml'))))
# the antenna rotator on (Admin > Rotator, the live box; TEST_ROTATOR=0 leaves it off)
if os.environ.get('TEST_ROTATOR', '1') == '1':
    v['rotator_enable'] = True
v.update(target_user='tester', system_timezone={'stdout': 'Europe/Athens'},
         raspbian_version={'stdout': os.environ.get('TEST_CODENAME', 'bookworm')},
         system_architecture='arm64',
         # the sample data's satellites (TEST_ISS=0 leaves the ISS out)
         satellites=('ISS ' if os.environ.get('TEST_ISS', '1') == '1' else '') + 'MONITOR-4 NO-44 UMKA-1 SONATE-2')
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

# orbits for the live map (a fixed sample: the map propagates it to now)
shutil.copy(os.path.join(repo, 'scripts/dev/fixtures/orbits.tle'), os.path.join(wp, 'App/Static/orbits.tle'))

# database: schema from the migrations, then sample passes and captures
db = sqlite3.connect(v['db_file'])
for f in sorted(glob.glob(os.path.join(repo, 'db_migrations/*.sql'))):
    db.executescript(open(f).read())
now = int(time.time())
start = now - 3 * 3600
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
           'VALUES (?,?,1,3,2,30,1,0,0,0,0)', (iss_ps, 'ISS-sample'))
if have_im:
    for n, grad in ((1, 'gradient:navy-orange'), (2, 'gradient:darkgreen-skyblue')):
        img = os.path.join(srv, 'images', 'ISS-sample-SSTV_%d.jpg' % n)
        subprocess.run(['convert', '-size', '640x496', grad, '-gravity', 'north', '-fill', 'white',
                        '-pointsize', '36', '-annotate', '+0+20', 'ARISS SSTV %d/12' % n, img], check=False)
        for suffix in ('-SSTV_%d.jpg' % n,) + (('-website-thumbnail.jpg',) if n == 1 else ()):
            subprocess.run(['convert', img, '-resize', '300x', os.path.join(srv, 'images/thumb', 'ISS-sample' + suffix)], check=False)
    # its spectrogram and the SSTV channel's own picture (v1.27.0)
    for suffix, size in (('.png', '640x900'), ('-channel.jpg', '1198x900'), ('-ch-437.550.jpg', '1198x900')):
        for d in ('images', 'images/thumb'):
            subprocess.run(['convert', '-size', size, 'gradient:navy-teal', os.path.join(srv, d, 'ISS-sample-spectrogram' + suffix)], check=False)
# other amateur satellites (ham_sats): two coming passes, and a Monitor-4 pass with an SSTV picture
for k, (sat, s) in enumerate((('MONITOR-4', now + 3 * 3600 + 37), ('NO-44', now + 5 * 3600 + 641))):
    db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
               'pass_start_azimuth, direction, azimuth_at_max) VALUES (?,?,?,?,?,?,?,?)',
               (sat, s, s + 600, [47, 38][k], 1, [20, 300][k], 'Southbound', 100))
os.makedirs(os.path.join(srv, 'images', 'live'), exist_ok=True)   # status files (v2.8.0)
if os.environ.get('TEST_ROTATOR', '1') == '1':
    import math as _m
    _now = int(time.time())
    _track = [[round((200 + 160 * k / 40) % 360, 1), round(5 + 70 * _m.sin(_m.pi * k / 40), 1)] for k in range(41)]
    json.dump({'state': 'tracking', 'sat': 'ISS', 'project': 'downlink', 'start': _now - 240,
               'end': _now + 7200, 'lead': 60, 'mode': 'normal', 'max_elev': 75, 'track': _track,
               'az': 268.4, 'el': 61.2, 'taz': 270.1, 'tel': 62.0, 'updated': _now + 7200, 'pid': 0},
              open(os.path.join(srv, 'images', 'live', 'rotator.json'), 'w'))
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
# its USP data channel with telemetry (digital_decode.py's Telemetry.summary, v1.1.0); values made up
json.dump({'channels': [{'mhz': 436.08, 'proto': 'usp', 'frames': 42, 'pictures': [],
                         'morse': [{'start': 31.0, 'end': 79.0, 't': ham_ps + 31, 'offset_hz': 1994, 'wpm': 13, 'sure': 0.98,
                                    'text': 'RS15S RS15S VB83 IB0 IS0 TBP19 ID_ TMP22 TSP20 QS0'}],
                         'tlm': {'messages': 37, 'other': 0, 'calls': ['RS15S'], 'types': [
                             {'type': 'regular_common', 'title': 'Regular common', 'count': 14,
                              'desc': 'Common current and voltage telemetry', 'first': None, 'last': None,
                              'rows': [['Current, mA', 212, 186, 240], ['Voltage, mV', 7912, 7894, 7930],
                                       ['flags · Current invalid', 0], ['flags · Voltage invalid', 0]]},
                             {'type': 'regular_temperature', 'title': 'Regular temperature', 'count': 12,
                              'desc': 'Temperature telemetry', 'first': None, 'last': None,
                              'rows': [['Temperature #0', 18.4, 17.9, 18.6], ['Temperature #1', 21.1],
                                       ['flags · Temperature #1 invalid', 0], ['flags · Temperature #0 invalid', 0]]},
                             {'type': 'Info', 'title': 'Info', 'count': 11, 'desc': '', 'first': None, 'last': None,
                              'rows': [['Firmware version', '0x0105'], ['Board serial number', 3127],
                                       ['ADC reference value, mV', 3300]]}]}}]},
          open(os.path.join(srv, 'images', 'MONITOR-4-sample-digital.json'), 'w'))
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
    l = [x for x in open(os.path.join(wp, 'App/Static/orbits.tle')).read().split('\n') if x.strip()]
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
                    aprs_tmp, '', os.path.join(wp, 'App/Static/orbits.tle'), 'ISS', str(aprs_ps),
                    str(aprs_ps + 600), '37.983810', '23.727539',
                    os.path.join(srv, 'images', 'ISS-aprs-sample'), '437.825'], capture_output=True, text=True)
if r.returncode != 0:
    print('APRS sample not drawn:', r.stderr.strip()[-300:])
elif have_im:
    for src, dst in (('-aprs-map.png', '-aprs-map.png'), ('-aprs-map.png', '-website-thumbnail.jpg')):
        subprocess.run(['convert', os.path.join(srv, 'images', 'ISS-aprs-sample' + src), '-resize', '300x',
                        os.path.join(srv, 'images/thumb', 'ISS-aprs-sample' + dst)], check=False)
# ISS voice (receive_sat.sh): speech-like test sound through a simulated FM channel, cleaned by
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
    # the ISS's 2 m voice band beside it (receive_sat.sh's second band; TEST_LIVE_VOICE=0 leaves it out)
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
# what SatNOGS DB says about the satellites (scripts/sat_status.sh): TEST_SAT_STATUS=0 leaves it out
if os.environ.get('TEST_SAT_STATUS', '1') != '0':
    json.dump({'made': now - 86400, 'source': 'db.satnogs.org', 'sats': {
        'ISS': {'norad': 25544, 'status': 'alive', 'problems': []},
        'MONITOR-4': {'norad': 57182, 'status': 'alive', 'problems': [{'what': 'tx_off', 'mhz': 436.08, 'kind': 'sstv'}]},
        'NO-44': {'norad': 26931, 'status': 'alive', 'problems': [{'what': 'tx_unknown', 'mhz': 145.825, 'kind': 'aprs'}]}}},
              open(os.path.join(srv, 'images', 'live', 'sat-status.json'), 'w'))
# local interference (interference.py, v1.22.0): TEST_INTERF=0 leaves it out
if os.environ.get('TEST_INTERF', '1') != '0':
    json.dump({'made': now, 'channels': {
        '%s %.3f' % (s, m): {'sat': s, 'mhz': m, 'band': '2m' if m < 300 else '70cm', 'kind': k,
                             'seen': [[now - 90000, db - 2, line], [now - 50000, db, line], [now - 7000, db + 1.5, line]]}
        for s, m, k, db, line in (('ISS', 145.825, 'aprs', 24.0, 145.8191), ('NO-44', 145.825, 'aprs', 23.0, 145.8191),
                                  ('ISS', 145.8, 'sstv', 8.0, 145.7962), ('UMKA-1', 437.625, 'sstv', 2.0, 437.62))}},
              open(os.path.join(srv, 'images', 'live', 'interference.json'), 'w'))
    json.dump({'band': '2m', 'state': 'ended', 'why': 'time', 't': now - 600}, open(os.path.join(srv, 'images', 'live', 'noise-meter.json'), 'w'))
# TEST_SDRS=1: two RTL-SDRs (schedule.sh's sdr.json), the Meteors and 2 m on the Blog V4, 70 cm on the
# other; the dev machine has neither on USB, so the card shows them as missing
if os.environ.get('TEST_SDRS') == '1':
    json.dump([{'index': 0, 'maker': 'Realtek', 'model': 'RTL2838UHIDIR', 'serial': '10000001', 'role': '70cm'},
               {'index': 1, 'maker': 'RTLSDRBlog', 'model': 'Blog V4', 'serial': '00000004', 'role': 'meteor+2m'}],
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
# weather captures left from before the split (v1.0.0), on a station that kept them: only
# Admin > Captures lists them (marked Weather), to delete
for i in range(6):
    fp = 'METEOR-M2-%d-sample%d' % (3 + i % 2, i)
    ps = now - 86400 * (i + 1)
    db.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
               'pass_start_azimuth, direction, azimuth_at_max) VALUES (?,?,?,?,?,?,?,?)',
               ('METEOR-M2 %d' % (3 + i % 2), ps, ps + 780, 30 + 7 * i, 0, 15, 'Northbound', 100))
    db.execute('INSERT INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, gain, '
               'has_spectrogram, has_pristine, has_polar_az_el, has_polar_direction, has_histogram) '
               'VALUES (?,?,?,?,?,?,0,0,0,0,0)', (ps, fp, i % 2, 0, 3, 48))
    if have_im:
        subprocess.run(['convert', '-size', '300x300', 'plasma:' + ('steelblue-white' if i % 2 else 'navy-gray'),
                        os.path.join(srv, 'images/thumb', fp + '-website-thumbnail.jpg')], check=False)

# every pass keeps its page (v1.57.0): a month of history for the Captures overview (TEST_HISTORY=0 leaves the month out). Passes that gave nothing show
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
    if not decoded:
        spectro_thumb(fp)
if os.environ.get('TEST_HISTORY', '1') == '1':
    for day in range(7, 30):
        for k in range(rnd.randint(4, 9)):
            ps = now - day * 86400 + 1700 + k * 4100 + rnd.randint(0, 600)
            sat = rnd.choice(['ISS', 'MONITOR-4', 'UMKA-1', 'NO-44', 'SAKHACUBE'])
            st = 4 if sat in ('NO-44',) or (sat == 'ISS' and rnd.random() < .7) else 3
            hit = rnd.random() < (0.35 if sat == 'ISS' else 0.12)
            history_pass(sat, ps, rnd.randint(15, 80), hit, None, st, rnd.randint(1, 9) if hit else 0)
    # yesterday: a few amateur passes with nothing decoded, kept with their spectrogram
    for k, sat in enumerate(('UMKA-1', 'SAKHACUBE', 'NO-44', 'MONITOR-3')):
        history_pass(sat, now - 86400 - 30000 + k * 3000, 20 + 9 * k, False, None, 4 if sat == 'NO-44' else 3, 0)
# what each pass records (pass_plan.py, v2.13.0; per band since v1.5.0), from a small station conf
# and two fake RTL-SDRs like the owner's: Raspberry-SatWX's Meteors on #0 (its serial 1), which
# the 2 m band borrows, 70 cm on #1
plan_conf = os.path.join(work, 'plan.conf')
open(plan_conf, 'w').write("DEFAULT_GAIN=40\nSDR_70CM_DEVICE='2'\nSDR_2M_DEVICE='meteor'\nSDR_GAINS='70cm=30'\n"
    "SATELLITES='ISS MONITOR-4 NO-44 UMKA-1'\n")
penv = dict(os.environ, RD1_CONF=plan_conf, RD1_FAKE_RTLSDR='Realtek|RTL2838UHIDIR|00000001;RTLSDRBlog|Blog V4|00000002',
            USE_DEVICE_STRING='true', RECEIVER_TYPE='rtlsdr', METEOR_M2_3_SDR_DEVICE_ID='1')
sat_sdr = {}
for sat_name, ps in db.execute("SELECT sat_name, pass_start FROM predict_passes WHERE sat_name NOT LIKE 'METEOR%'").fetchall():
    if sat_name == 'UMKA-1' and ps % 2:
        continue                     # some passes without a plan (scheduled before v2.13.0)
    r = subprocess.run(['python3', os.path.join(repo, 'scripts/tools/pass_plan.py'), sat_name, str(ps),
                        'true', 'false'], capture_output=True, text=True, env=penv)
    try:
        sat_sdr[sat_name] = {'index': json.loads(r.stdout)['sdr']['index']}
    except (ValueError, KeyError):
        pass
    if r.stdout.strip() not in ('', '{}'):
        db.execute('UPDATE predict_passes SET plan = ? WHERE pass_start = ?', (r.stdout.strip(), ps))
# each satellite's main-band dongle (schedule.sh's sat-sdr.json): passes compete per dongle
os.makedirs(os.path.join(srv, 'images', 'live'), exist_ok=True)
json.dump({'sats': sat_sdr, 'made': int(time.time())}, open(os.path.join(srv, 'images', 'live', 'sat-sdr.json'), 'w'))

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
# Admin > Reception (v2.17.0): a self-test and a gain sweep, TEST_RECEPTION=0 leaves them out
if os.environ.get('TEST_RECEPTION', '1') == '1':
    import math, random
    rnd = random.Random(7)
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
# likes of the pictures (v1.11.0): the MONITOR-4 sample's SSTV picture and the ISS sample's
if os.environ.get('TEST_LIKES', '1') == '1':
    for pid, img, n in ((2, '-SSTV_1.jpg', 7), (1, '-SSTV_1.jpg', 3)):
        for k in range(n):
            db.execute('INSERT OR IGNORE INTO image_likes (pass_id, image, liker, ip, ts) VALUES (?,?,?,?,?)',
                       (pid, img, 'test-liker-%d' % k, 'test-ip', now - k * 3600))
# Admin > Reception > Frequency and recordings cut short (v1.9.0)
if os.environ.get('TEST_RECEPTION', '1') == '1':
    for i, (sat, band, serial, mhz, off, applied) in enumerate([
            ('ISS', '70cm', '00000002', 437.825, 2210, 0), ('GEOSCAN-5', '70cm', '00000002', 436.2, 1920, 0),
            ('UMKA-1', '70cm', '00000002', 437.625, 2390, 0), ('NO-44', '2m', '00000001', 145.825, -310, 0),
            ('ISS', '70cm', '00000002', 437.825, 40, -5)]):
        db.execute('INSERT INTO freq_checks (ts, sat_name, band, serial, mhz, offset_hz, snr, applied_ppm, ideal_ppm) '
                   'VALUES (?,?,?,?,?,?,?,?,?)', (now - (5 - i) * 20000, sat, band, serial, mhz, off, 2.4, applied,
                                                   round(applied - off / mhz, 2)))
    db.execute('INSERT INTO rec_stops (ts, pass_start, sat_name, band, serial, planned, got, reason, detail, resumed) '
               'VALUES (?,?,?,?,?,?,?,?,?,?)', (now - 50000, now - 50045, 'NO-44', '2m', '00000001', 540, 45,
                                               'satwx', 'Meteor pass METEOR-M2 4', 0))
    db.execute('INSERT INTO rec_stops (ts, pass_start, sat_name, band, serial, planned, got, reason, detail, resumed) '
               'VALUES (?,?,?,?,?,?,?,?,?,?)', (now - 9000, now - 9120, 'ISS', '70cm', '00000002', 600, 120,
                                               'usb_gone', 'cb transfer status: 5', 1))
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
    for back, pid, sigs in ((7200, '2m', [(145.8e6, 12e3, 18), (145.825e6, 8e3, 12)]), (3 * 86400, '70cm', [(437.8e6, 8e3, 22), (437.825e6, 6e3, 14)])):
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

# sample log for Admin > Live log
open(v['log_file'], 'w').write(
  '11-11-2026 18:01 %s/scripts/schedule.sh INFO : Downloading new TLE files from source\n'
  '11-11-2026 18:40 %s/scripts/receive_iss.sh INFO : Starting capture of ISS\n'
  '11-11-2026 18:40 %s/scripts/receive_iss.sh DEBUG : Gain 40, bias tee off\n'
  '11-11-2026 18:41 %s/scripts/receive_iss.sh INFO : APRS heard SV1ABC-7 via RS0ISS · 37.9 23.7\n'
  '11-11-2026 18:47 %s/scripts/receive_iss.sh WARN : Weak signal during part of the pass\n'
  '11-11-2026 18:51 %s/scripts/receive_iss.sh ERROR : Example error line\n' % ((v['downlink_home'],) * 6))
PY

# ---- the folders of a v2.8.0 station: sort what was seeded flat (pictures per satellite and day,
# status files into live/), as step 5 of the install does
python3 "$REPO/scripts/tools/sort_files.py" "$WORK/srv/images" "$WORK/panel.db" | sed 's/^/  sorted: /'

# the amateur satellites' daily maps (scripts/amateur_day.sh, v2.1.0) from the sample ISS and
# amateur captures; their tracks from the test copy's orbits
mkdir -p "$WORK/tle"
awk '/^(ISS|MONITOR-4|NO-44|SONATE-2|UMKA-1)$/{n=3} n-->0' "$REPO/scripts/dev/fixtures/orbits.tle" > "$WORK/tle/sats.tle"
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
if (\$u !== '/' && is_file(__DIR__ . '/public' . \$u)) return false;
\$_SERVER['REQUEST_SCHEME'] = 'http';
# like nginx on the Pi (try_files … /index.php): the page gets no query string in \$_GET, only in
# REQUEST_URI (v2.0.1: reading \$_GET did nothing on the Pi)
if (\$_SERVER['REQUEST_METHOD'] === 'GET') { \$_GET = []; }
chdir(__DIR__ . '/public');
require __DIR__ . '/public/index.php';
PHP

# ---- serve ---------------------------------------------------------------------
PORT=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
# Admin > Rotator talks to Hamlib's dummy rotator when rotctld is installed (else it shows "no answer")
ROT_PORT=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
if command -v rotctld >/dev/null; then rotctld -m 1 -T 127.0.0.1 -t "$ROT_PORT" >/dev/null 2>&1 & ROT_PID=$!; fi
# band_scan.sh status (Admin > Band scan) runs without sudo here: give it the test copy's paths
(cd "$WORK/wp" && ROTATOR_HOST=127.0.0.1 ROTATOR_PORT="$ROT_PORT" ROTATOR_ENABLE=true SCAN_DIR="$WORK/srv/scans" DB_FILE="$WORK/panel.db" IMAGE_OUTPUT="$WORK/srv/images" \
  RD1_FAKE_RTLSDR="Realtek|RTL2838UHIDIR|00000001;RTLSDRBlog|Blog V4|00000002" \
  php -d date.timezone=Europe/Athens -S "127.0.0.1:$PORT" -t public router.php >"$WORK/php.log" 2>&1) &
PHP_PID=$!
for _ in $(seq 1 50); do curl -s -o /dev/null "http://127.0.0.1:$PORT/passes" && break; sleep 0.1; done

# ---- check pages and take screenshots ---------------------------------------------
mkdir -p "$OUT"
FAILED=0
say "Checking pages on http://127.0.0.1:$PORT"
# the HADES-SA sample is seeded last: its id depends on how many captures came before it
hades=$(python3 -c 'import sqlite3,sys; r=sqlite3.connect(sys.argv[1]).execute("SELECT id FROM decoded_passes WHERE file_path LIKE \"%HADES-SA-sample\" LIMIT 1").fetchone(); print(r[0] if r else "")' "$WORK/panel.db" 2>/dev/null)
PAGES=${PAGES//pass_id=HADES/pass_id=${hades:-1}}
# the foot of the page links to the admin panel, and /admin alone goes there (v1.30.0)
to=$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' "http://127.0.0.1:$PORT/admin")
if [ "$to" == "302 http://127.0.0.1:$PORT/admin/passes" ] && curl -s "http://127.0.0.1:$PORT/" | grep -q 'class="footer-admin" href="/admin/passes"'; then
  printf "  \033[32mPASS\033[0m  %-36s (link and redirect)\n" "/admin"
else
  printf "  \033[31mFAIL\033[0m  %-36s %s\n" "/admin" "$to, or no link on the main page"
  FAILED=1
fi
# Admin opens with the station's status (v1.30.0): four tiles, in the page's language
if [ "$(curl -s "http://127.0.0.1:$PORT/admin/passes" | grep -c 'class="as-tile as-')" == 4 ]; then
  printf "  \033[32mPASS\033[0m  %-36s (status strip)\n" "/admin/passes"
else
  printf "  \033[31mFAIL\033[0m  %-36s no status strip\n" "/admin/passes"
  FAILED=1
fi
# pages that aren't there answer 404 with the site's own page (v1.21.0)
for page in /nonsense /home/nonsense /home/__construct "/captures/listImages?pass_id=999999" "/captures/listImages?pass_id=abc" /captures/listImages; do
  code=$(curl -s -o "$WORK/page.html" -w '%{http_code}' "http://127.0.0.1:$PORT$page")
  if [ "$code" == "404" ] && grep -q 'page-title' "$WORK/page.html" && ! grep -qiE '<b>(Warning|Notice|Deprecated|Fatal)' "$WORK/page.html"; then
    printf "  \033[32mPASS\033[0m  %-36s (404)\n" "$page"
  else
    printf "  \033[31mFAIL\033[0m  %-36s HTTP %s, a 404 page expected\n" "$page" "$code"
    FAILED=1
  fi
done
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

# script errors in a real browser (a page can render and still have a script that throws)
python3 "$REPO/scripts/dev/js_errors.py" "http://127.0.0.1:$PORT" "$CHROME" $PAGES
case $? in
  0) say "No script errors" ;;
  2) say "Script check skipped (needs the playwright Python package and a browser it can start)" ;;
  *) FAILED=1 ;;
esac

if grep -q -i -E "PHP (Fatal|Warning|Parse)" "$WORK/php.log"; then
  echo "PHP server log errors:"; grep -i -E "PHP (Fatal|Warning|Parse)" "$WORK/php.log" | head -5
  FAILED=1
fi

say "Screenshots: $OUT ($(ls "$OUT"/*.png 2>/dev/null | wc -l) files)"
[ "$FAILED" -eq 0 ] && say "All pages passed" || echo -e "\033[1;31mSome pages failed\033[0m"
exit $FAILED
