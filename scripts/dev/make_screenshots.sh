#!/bin/bash
#
# Makes the sample screenshots in docs/assets/screenshots/ (shown in docs/webpanel_screenshots.md).
#
# Dev machine only (not the Pi). It builds a test copy of the web panel with
# scripts/dev/test_webpanel.sh, gives it real METEOR imagery decoded with SatDump from the
# verification tool's test CADU (falls back to the made-up images if SatDump is missing),
# adds a few days of passes, then drives Chrome with playwright-core to photograph every view.
#
# Usage: ./scripts/dev/make_screenshots.sh [-o DIR]
# Needs what test_webpanel.sh needs, plus Node.js; SatDump 1.2.3 and ImageMagick are optional.

set -u
PHP_PID=""
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$REPO/docs/assets/screenshots"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/rd1-webtest"
while getopts "o:" opt; do
  case $opt in o) OUT="$OPTARG" ;; *) echo "Usage: $0 [-o DIR]"; exit 1 ;; esac
done
say()  { echo -e "\033[1;34m==>\033[0m $*"; }
fail() { echo -e "\033[31mERROR:\033[0m $*" >&2; exit 1; }
command -v node >/dev/null || fail "Node.js is needed"
CHROME=""
for c in google-chrome google-chrome-stable chromium chromium-browser; do
  command -v $c >/dev/null && { CHROME=$(command -v $c); break; }
done
[ -n "$CHROME" ] || fail "Chrome or Chromium is not installed"

# ---- test copy ---------------------------------------------------------------------
say "Building a test copy of the web panel"
log=$("$REPO/scripts/dev/test_webpanel.sh" -k -p "/passes" -o "$(mktemp -d)" 2>&1) || { echo "$log"; fail "test_webpanel.sh failed"; }
WORK=$(echo "$log" | sed -n 's/^Kept test copy: //p' | tail -1)
[ -d "$WORK/wp" ] || fail "No test copy"
PORT=""
trap '[ -n "$PHP_PID" ] && kill $PHP_PID 2>/dev/null; rm -rf "$WORK"' EXIT
SRV="$WORK/srv"

# ---- real imagery from the test CADU -------------------------------------------------
IMG="$WORK/real"; mkdir -p "$IMG"
if command -v satdump >/dev/null; then
  say "Decoding the test CADU with SatDump"
  satdump meteor_m2-x_lrpt cadu "$REPO/scripts/tools/verification_tool/test_files/meteor-sample.cadu" \
    "$IMG/out" >"$IMG/satdump.log" 2>&1
  # SatDump's exit code isn't reliable: look for its output instead
  [ -f "$IMG/out/MSU-MR/msu_mr_rgb_AVHRR_221_False_Color_corrected.png" ] || echo "  (SatDump made no images - using the made-up ones)"
  # the channel images (natural colour enhanced, snow and ice, cloud phase, vegetation): the test
  # CADU sends channels 1, 2, 3 like M2-3 now
  python3 "$REPO/scripts/image_processors/channel_products.py" "$IMG/out/MSU-MR" | sed 's/^/  /'
fi

# ---- GIS maps from the test CADU (capitals map, daily maps, a time-lapse frame) --------
# The test CADU's orbit puts it over South America, so the GIS maps can come from another
# recording near the station: SHOT_GIS_CADU=/path/to/pass.cadu (kept outside the repo).
GIS="$IMG/gis"; mkdir -p "$GIS"
PROD="$IMG/out/MSU-MR/product.cbor"
if [ -n "${SHOT_GIS_CADU:-}" ] && [ -f "$SHOT_GIS_CADU" ]; then
  satdump meteor_m2-x_lrpt cadu "$SHOT_GIS_CADU" "$IMG/gisout" >"$IMG/gisout.log" 2>&1
  [ -f "$IMG/gisout/MSU-MR/product.cbor" ] && PROD="$IMG/gisout/MSU-MR/product.cbor"
fi
IP="$REPO/scripts/image_processors"
if [ -f "$PROD" ]; then
  say "Drawing GIS maps from the test CADU"
  QLAT=37.98; QLON=23.73                                  # the public settings' station (Athens)
  proj() {  # COMPOSITE W N SCALE WIDTH HEIGHT OUT
    satdump project -layer --type product --file "$PROD" --composite "$1" -target --type equirec \
      --offset_x "$2" --offset_y "$3" --scalar_x "$4" --scalar_y "-$4" --width "$5" --height "$6" \
      --file "$7" >>"$GIS/log" 2>&1
  }
  lon0=$(awk -v l=$QLON 'BEGIN{print l-35}'); lat0=$(awk -v l=$QLAT 'BEGIN{print l+25}')
  lon1=$(awk -v l=$lon0 'BEGIN{print l+70}'); lat1=$(awk -v l=$lat0 'BEGIN{print l-50}')
  for kind in day:MSA night:MCIR; do
    proj "${kind#*:}" "$lon0" "$lat0" 0.025 2800 2000 "$GIS/${kind%%:*}-plain.png"
    [ -s "$GIS/${kind%%:*}-plain.png" ] || continue
    python3 "$IP/blend_layers.py" "$GIS/${kind%%:*}-blend.png" - - "$GIS/${kind%%:*}-plain.png" >>"$GIS/log" 2>&1
    python3 "$IP/gis_map.py" "$GIS/${kind%%:*}-blend.png" "$GIS/${kind%%:*}.jpg" \
      --bounds "$lon0" "$lat0" "$lon1" "$lat1" --qth $QLAT $QLON >>"$GIS/log" 2>&1
  done
  [ -s "$GIS/day.jpg" ] && cp "$GIS/day.jpg" "$GIS/capitals.jpg"
  proj MSA 19 42 0.01 1100 800 "$GIS/frame-plain.png"
  [ -s "$GIS/frame-plain.png" ] && python3 "$IP/gis_map.py" "$GIS/frame-plain.png" "$GIS/frame.jpg" \
    --bounds 19 42 30 34 --qth $QLAT $QLON --extent box --km-per-px 1 >>"$GIS/log" 2>&1
  ls "$GIS"/*.jpg >/dev/null 2>&1 || echo "  (no GIS maps drawn - see $GIS/log)"
fi

say "Sample data"
python3 - "$WORK" "$IMG/out/MSU-MR" "$GIS" <<'EOF'
import os, sys, glob, sqlite3, time, json, shutil
work, real, gis = sys.argv[1], sys.argv[2], sys.argv[3]
srv = os.path.join(work, 'srv')
db = sqlite3.connect(os.path.join(work, 'panel.db'))
now = int(time.time())

# two more days of passes, so the collapsed days show
for d in (1, 2):
    for k, (sat, el, az, dr) in enumerate([('METEOR-M2 3', 65, 20, 'Southbound'), ('METEOR-M2 4', 31, 190, 'Northbound'),
                                           ('METEOR-M2 3', 18, 340, 'Southbound'), ('METEOR-M2 4', 74, 170, 'Northbound')]):
        ps = now + 86400 * d + k * 5400 - 30000
        db.execute('INSERT OR IGNORE INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, '
                   'pass_start_azimuth, direction, azimuth_at_max) VALUES (?,?,?,?,1,?,?,100)',
                   (sat, ps, ps + 780, el, az, dr))
db.commit()

try:
    from PIL import Image
except ImportError:
    sys.exit(0)

# the daily maps and time-lapse posters in the GIS look (map_projection gis)
daily = os.path.join(srv, 'images/daily/meteor')
for js in glob.glob(os.path.join(daily, '*.json')):
    day = os.path.basename(js)[:-5]
    info = json.load(open(js))
    for kind in ('day', 'night'):
        g = os.path.join(gis, kind + '.jpg')
        if os.path.isfile(g):
            shutil.copy(g, os.path.join(daily, '%s-%s.jpg' % (day, kind)))
            t = Image.open(g); t.thumbnail((700, 2000)); t.save(os.path.join(daily, 'thumb', '%s-%s.jpg' % (day, kind)), quality=85)
            info['size'] = list(Image.open(g).size)
    if os.path.isfile(os.path.join(gis, 'day.jpg')):
        info['projection'] = 'gis'
        info['composites'] = {'day': {'name': 'MSA', 'channels': [1], 'wavelengths': '0.6 µm over a map'},
                              'night': {'name': 'MCIR', 'channels': [4], 'wavelengths': '3.8 µm over a map'}}
    json.dump(info, open(js, 'w'))
fr = os.path.join(gis, 'frame.jpg')
for js in glob.glob(os.path.join(daily, 'timelapse', '*.json')):
    if os.path.isfile(fr):
        t = Image.open(fr); t.thumbnail((640, 640)); t.save(js[:-5] + '.jpg', quality=85)
        info = json.load(open(js)); info['projection'] = 'gis'; info['composite'] = 'MSA / MCIR'
        json.dump(info, open(js, 'w'))
src = {'AVHRR_221_False_Color_corrected': 'msu_mr_rgb_AVHRR_221_False_Color_corrected.png',
       'AVHRR_3a21_False_Color_corrected': 'msu_mr_rgb_AVHRR_3a21_False_Color_corrected.png'}
if not all(os.path.isfile(os.path.join(real, f)) for f in src.values()):
    sys.exit(0)
# the test CADU's first and last rows are noisy: keep the clean middle of the pass
pics = {}
for name, f in src.items():
    im = Image.open(os.path.join(real, f)).convert('RGB')
    w, h = im.size
    pics[name] = im.crop((0, int(h * 0.06), w, int(h * 0.80)))
for name in ('Natural_Colour_Enhanced_corrected', 'Snow_and_Ice_corrected', 'Cloud_Phase_corrected',
             'Vegetation_NDVI_corrected'):
    f = os.path.join(real, 'msu_mr_rgb_%s.png' % name)
    if os.path.isfile(f):
        im = Image.open(f).convert('RGB')
        w, h = im.size
        pics[name] = im.crop((0, 0, w, int(h * 0.80)))     # the legend is at the top
ch = Image.open(os.path.join(real, 'MSU-MR-2.png')).convert('RGB')
w, h = ch.size
pics['MSU-MR_channel_2'] = ch.crop((0, int(h * 0.06), w, int(h * 0.80)))
if os.path.isfile(os.path.join(gis, 'capitals.jpg')):
    pics['Capitals_map_projected'] = Image.open(os.path.join(gis, 'capitals.jpg')).convert('RGB')
caps = [r[0] for r in db.execute('SELECT file_path FROM decoded_passes WHERE sat_type < 3 ORDER BY pass_start DESC')]
for i, fp in enumerate(caps):
    for old in glob.glob(os.path.join(srv, 'images', fp + '-*.jpg')) + glob.glob(os.path.join(srv, 'images/thumb', fp + '-*.jpg')):
        if 'polar' not in old:
            os.remove(old)
    os.makedirs(os.path.dirname(os.path.join(srv, 'images', fp)), exist_ok=True)
    os.makedirs(os.path.dirname(os.path.join(srv, 'images/thumb', fp)), exist_ok=True)
    for name, im in pics.items():
        im.save(os.path.join(srv, 'images', '%s-%s.jpg' % (fp, name)), quality=85)
        t = im.copy(); t.thumbnail((300, 600)); t.save(os.path.join(srv, 'images/thumb', '%s-%s.jpg' % (fp, name)), quality=85)
    # thumbnails differ a little from card to card
    base = pics['AVHRR_221_False_Color_corrected' if i % 2 == 0 else 'AVHRR_3a21_False_Color_corrected']
    bw, bh = base.size
    top = int(bh * (0.1 + 0.12 * (i % 4)))
    t = base.crop((0, top, bw, top + bw)); t.thumbnail((300, 300))
    t.save(os.path.join(srv, 'images/thumb', fp + '-website-thumbnail.jpg'), quality=85)
    db.execute('UPDATE decoded_passes SET img_count = ? WHERE file_path = ?', (len(pics), fp))
db.commit()
EOF

# ---- serve ---------------------------------------------------------------------------
PORT=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
# the same environment as test_webpanel.sh's server, so the Admin pages find the scans and self-test
(cd "$WORK/wp" && SCAN_DIR="$WORK/srv/scans" DB_FILE="$WORK/panel.db" IMAGE_OUTPUT="$WORK/srv/images" \
  RD1_FAKE_RTLSDR="Realtek|RTL2838UHIDIR|00000001;RTLSDRBlog|Blog V4|00000002" \
  exec php -d date.timezone=Europe/Athens -S "127.0.0.1:$PORT" -t public router.php >"$WORK/php.log" 2>&1) &
PHP_PID=$!
sleep 1

# ---- photograph ------------------------------------------------------------------------
[ -d "$CACHE/node_modules/playwright-core" ] || (cd "$CACHE" && npm install --silent playwright-core) || fail "npm install playwright-core failed"
mkdir -p "$OUT"
rm -f "$OUT"/*.jpg
say "Taking screenshots into ${OUT#$REPO/}"
# the newest Meteor capture (the sample data's ISS captures come first)
METEOR_ID=$(sqlite3 "$WORK/panel.db" "SELECT d.id FROM decoded_passes d LEFT JOIN predict_passes p ON p.pass_start = d.pass_start
  WHERE d.sat_type < 3 AND IFNULL(d.decoded, 1) = 1 AND p.fail_reason IS NULL ORDER BY d.pass_start DESC LIMIT 1" 2>/dev/null)
# the live decode shot: a pass being recorded now (its row), the picture from the newest capture
LIVE_PIC=$(find "$SRV/images" -path "*/thumb" -prune -o -name "*-MSU-MR_channel_2.jpg" -print 2>/dev/null | head -1)
NODE_PATH="$CACHE/node_modules" node - "http://127.0.0.1:$PORT" "$OUT" "$CHROME" "${METEOR_ID:-3}" "$WORK/panel.db" "$LIVE_PIC" <<'EOF'
const { chromium } = require('playwright-core');
const { execFileSync } = require('child_process');
const [base, out, exe, METEOR_ID, DB, LIVE_PIC] = process.argv.slice(2);
(async () => {
  const browser = await chromium.launch({ executablePath: exe, args: ['--no-sandbox'] });
  async function page(opts) {
    const ctx = await browser.newContext({ viewport: opts.viewport || { width: 1280, height: 860 },
      deviceScaleFactor: opts.scale || 1, colorScheme: opts.theme || 'dark', isMobile: !!opts.mobile, hasTouch: !!opts.mobile });
    if (opts.lang) { await ctx.addCookies([{ name: 'rd1-lang', value: opts.lang, url: base }]); }
    await ctx.addInitScript(t => { try { localStorage.setItem('rd1-theme', t); } catch (e) {} }, opts.theme || 'dark');
    const p = await ctx.newPage();
    if (opts.live) {   // SatDump's /api isn't there: a locked pass, as the panel would get it
      const t0 = Math.floor(Date.now() / 1000);
      await p.route('**/passes/live', r => {
        const fft = Array.from({ length: 256 }, (_, i) => {
          const x = (i - 128) / 48, hump = Math.abs(x) < 1 ? 11 * Math.sqrt(1 - x * x) : 0;
          return -64 + hump + (Math.random() - 0.5) * 2.2; });
        r.fulfill({ contentType: 'application/json', body: JSON.stringify({ live: true, time: Math.floor(Date.now() / 1000),
          sat: 'METEOR-M2 4', start: t0 - 300, end: t0 + 480, frequency: 137.9, samplerate: 1024000, max_elev: 61,
          preview_on: true, snr: 9.4 + Math.random(), peak_snr: 11.8, freq: -1250, ber: 0.11, viterbi_lock: true,
          deframer_lock: true, rs_avg: 3, timeout_left: 480, span: 320000, fft,
          preview: LIVE_PIC ? '/live-shot.jpg' : undefined, preview_channel: 2, preview_lines: 1480 }) });
      });
      if (LIVE_PIC) { await p.route('**/live-shot.jpg', r => r.fulfill({ path: LIVE_PIC, contentType: 'image/jpeg' })); }
    }
    if (opts.stats) {   // a healthy station for the Home tab (the dev machine has no SDR on USB)
      await p.route('**/log/stats', r => r.fulfill({ contentType: 'application/json', body: JSON.stringify({
        sdrs: [{ name: 'RTL-SDR Blog V4', serial: '00000001', present: true }, { name: 'Realtek RTL2838', serial: '00000002', present: true }],
        temp: 49.5, disk_used: 41e9, disk_total: 117e9, uptime: 3 * 86400 + 5 * 3600, capturing: false }) }));
    }
    await p.goto(base + opts.url);
    await p.waitForTimeout(opts.wait || 2500);
    if (opts.before) { await opts.before(p); }
    await p.screenshot({ path: `${out}/${opts.name}.jpg`, type: 'jpeg', quality: 82, fullPage: !!opts.full });
    console.log('  ' + opts.name);
    await ctx.close();
  }
  const map = async p => { await p.evaluate(() => document.querySelector('.pass-list').scrollIntoView()); };
  await page({ name: 'home', url: '/', viewport: { width: 1280, height: 1000 }, stats: true });
  await page({ name: 'home-phone', url: '/', viewport: { width: 390, height: 844 }, scale: 2, mobile: true, stats: true });
  await page({ name: 'passes-dark', url: '/passes' });
  await page({ name: 'passes-light', url: '/passes', theme: 'light' });
  await page({ name: 'passes-days', url: '/passes', before: async p => { await p.evaluate(() => window.scrollTo(0, document.querySelector('.pass-list').getBoundingClientRect().top + window.scrollY - 80)); await p.waitForTimeout(300); } });
  await page({ name: 'passes-greek', url: '/passes', lang: 'gr' });
  await page({ name: 'language-menu', url: '/passes', before: async p => { await p.click('#lang-btn'); await p.waitForTimeout(400); } });
  await page({ name: 'passes-amateur', url: '/passes?cat=amateur' });
  await page({ name: 'captures-amateur', url: '/captures?cat=amateur' });
  {   // a Meteor pass recorded right now, so the live decode panel opens
    const now = Math.floor(Date.now() / 1000);
    execFileSync('sqlite3', [DB, `INSERT OR REPLACE INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active,
      pass_start_azimuth, direction, azimuth_at_max) VALUES ('METEOR-M2 4', ${now - 300}, ${now + 480}, 61, 1, 190, 'Southbound', 100)`]);
    await page({ name: 'live-decode', url: '/passes', live: true, wait: 9000, before: async p => {
      await p.evaluate(() => { const c = document.getElementById('live-card'); if (c) window.scrollTo(0, c.getBoundingClientRect().top + window.scrollY - 130); });
      await p.waitForTimeout(500); } });
    execFileSync('sqlite3', [DB, `DELETE FROM predict_passes WHERE pass_start = ${now - 300}`]);
  }
  await page({ name: 'passes-phone', url: '/passes', viewport: { width: 390, height: 844 }, scale: 2, mobile: true });
  await page({ name: 'satellites', url: '/satellite', viewport: { width: 1680, height: 900 }, wait: 4000, before: async p => {
    await p.click('.sat-pass >> nth=1'); await p.waitForTimeout(1200); } });
  await page({ name: 'satellites-phone', url: '/satellite', viewport: { width: 390, height: 844 }, scale: 2, mobile: true, wait: 4000 });
  await page({ name: 'map-fullscreen', url: '/satellite', before: async p => {
    await p.frameLocator('#meteor-map-frame').locator('#fullscreen').click(); await p.waitForTimeout(1500); } });
  await page({ name: 'captures', url: '/captures?page_no=1' });
  await page({ name: 'capture', url: '/captures/listImages?pass_id=' + METEOR_ID, full: true });
  await page({ name: 'image-viewer', url: '/captures/listImages?pass_id=' + METEOR_ID, before: async p => {
    await p.click('.cap-card >> nth=0'); await p.waitForTimeout(1200);
    await p.click('.iv [data-z="in"]'); await p.waitForTimeout(500); } });
  await page({ name: 'iss-aprs', url: '/captures/listImages?pass_id=3', full: true });
  await page({ name: 'meteor', url: '/about', viewport: { width: 1280, height: 1100 } });
  await page({ name: 'daily', url: '/daily', viewport: { width: 1400, height: 900 } });
  await page({ name: 'live-log', url: '/log', wait: 4000 });
  await page({ name: 'live-log-light', url: '/log', theme: 'light', wait: 4000 });
  await page({ name: 'admin-passes', url: '/admin/passes' });
  await page({ name: 'admin-captures', url: '/admin/captures?page_no=1' });
  await page({ name: 'admin-settings', url: '/admin/settings#receiver', viewport: { width: 1280, height: 900 } });
  await page({ name: 'admin-reception', url: '/admin/reception', viewport: { width: 1280, height: 1000 }, before: async p => {
    await p.evaluate(() => { const s = document.getElementById('sweep'); if (s) window.scrollTo(0, s.getBoundingClientRect().top + window.scrollY - 140); });
    await p.waitForTimeout(300); } });
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
EOF
echo "Done: $(ls "$OUT"/*.jpg | wc -l) screenshots, $(du -sh "$OUT" | cut -f1)"
