#!/bin/bash
#
# Makes the sample screenshots in docs/assets/screenshots/ (shown in docs/webpanel_screenshots.md).
#
# Dev machine only (not the Pi). It builds a test copy of the web panel with
# scripts/dev/test_webpanel.sh
# with an ISS pass being recorded (TEST_LIVE_ISS=aprs), then drives Chrome with playwright-core to
# photograph every view. (The weather satellites' screenshots are Raspberry-SatWX's.)
#
# Usage: ./scripts/dev/make_screenshots.sh [-o DIR]
# Needs what test_webpanel.sh needs, plus Node.js.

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
log=$(TEST_LIVE_ISS=aprs "$REPO/scripts/dev/test_webpanel.sh" -k -p "/passes" -o "$(mktemp -d)" 2>&1) || { echo "$log"; fail "test_webpanel.sh failed"; }
WORK=$(echo "$log" | sed -n 's/^Kept test copy: //p' | tail -1)
[ -d "$WORK/wp" ] || fail "No test copy"
PORT=""
ROT_PID=""
trap '[ -n "$PHP_PID" ] && kill $PHP_PID 2>/dev/null; [ -n "$ROT_PID" ] && kill $ROT_PID 2>/dev/null; rm -rf "$WORK"' EXIT
SRV="$WORK/srv"

# ---- serve ---------------------------------------------------------------------------
PORT=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
# the same environment as test_webpanel.sh's server, so the Admin pages find the scans and self-test
# Admin > Rotator: Hamlib's dummy rotator, pointing somewhere, for some of the satellites
ROT_PORT=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
if command -v rotctld >/dev/null; then
  rotctld -m 1 -T 127.0.0.1 -t "$ROT_PORT" >/dev/null 2>&1 & ROT_PID=$!
  sleep 1
  ROTATOR_HOST=127.0.0.1 ROTATOR_PORT="$ROT_PORT" python3 "$REPO/scripts/tools/rotator.py" goto 268 61 --force >/dev/null
fi
(cd "$WORK/wp" && ROTATOR_HOST=127.0.0.1 ROTATOR_PORT="$ROT_PORT" ROTATOR_ENABLE=true ROTATOR_SATS="ISS NO-44" SCAN_DIR="$WORK/srv/scans" DB_FILE="$WORK/panel.db" IMAGE_OUTPUT="$WORK/srv/images" \
  RD1_FAKE_RTLSDR="Realtek|RTL2838UHIDIR|00000001;RTLSDRBlog|Blog V4|00000002" \
  exec php -d date.timezone=Europe/Athens -S "127.0.0.1:$PORT" -t public router.php >"$WORK/php.log" 2>&1) &
PHP_PID=$!
sleep 1

# ---- photograph ------------------------------------------------------------------------
[ -d "$CACHE/node_modules/playwright-core" ] || (mkdir -p "$CACHE" && cd "$CACHE" && npm install --silent playwright-core) || fail "npm install playwright-core failed"
mkdir -p "$OUT"
rm -f "$OUT"/*.jpg
say "Taking screenshots into ${OUT#$REPO/}"
NODE_PATH="$CACHE/node_modules" node - "http://127.0.0.1:$PORT" "$OUT" "$CHROME" <<'EOF'
const { chromium } = require('playwright-core');
const [base, out, exe] = process.argv.slice(2);
(async () => {
  const browser = await chromium.launch({ executablePath: exe, args: ['--no-sandbox'] });
  async function page(opts) {
    const ctx = await browser.newContext({ viewport: opts.viewport || { width: 1280, height: 860 },
      deviceScaleFactor: opts.scale || 1, colorScheme: opts.theme || 'dark', isMobile: !!opts.mobile, hasTouch: !!opts.mobile });
    if (opts.lang) { await ctx.addCookies([{ name: 'rd1-lang', value: opts.lang, url: base }]); }
    await ctx.addInitScript(t => { try { localStorage.setItem('rd1-theme', t); } catch (e) {} }, opts.theme || 'dark');
    const p = await ctx.newPage();
    if (opts.stats) {   // a healthy station for the Home tab (the dev machine has no SDR on USB)
      await p.route('**/log/stats', r => r.fulfill({ contentType: 'application/json', body: JSON.stringify({
        sdrs: [{ name: 'RTL-SDR Blog V4', serial: '00000001', present: true }, { name: 'Realtek RTL2838', serial: '00000002', present: true }],
        temp: 49.5, disk_used: 41e9, disk_total: 117e9, uptime: 3 * 86400 + 5 * 3600, capturing: false }) }));
    }
    await p.goto(base + opts.url);
    await p.waitForTimeout(opts.wait || 2500);
    await p.addStyleTag({ content: '#redecode { display: none !important; }' });   // the admin's button: show what visitors see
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
  await page({ name: 'passes-timeline', url: '/passes?view=timeline', before: async p => { await p.evaluate(() => window.scrollTo(0, document.querySelector('#pass-tl').getBoundingClientRect().top + window.scrollY - 130)); await p.waitForTimeout(500); } });
  await page({ name: 'passes-greek', url: '/passes', lang: 'gr' });
  await page({ name: 'language-menu', url: '/passes', before: async p => { await p.click('#lang-btn'); await p.waitForTimeout(400); } });
  await page({ name: 'live-iss', url: '/passes', wait: 6000, before: async p => {
    await p.evaluate(() => { const c = document.getElementById('iss-card'); if (c) window.scrollTo(0, c.getBoundingClientRect().top + window.scrollY - 130); });
    await p.waitForTimeout(500); } });
  await page({ name: 'passes-phone', url: '/passes', viewport: { width: 390, height: 844 }, scale: 2, mobile: true });
  await page({ name: 'satellites', url: '/satellite', viewport: { width: 1680, height: 900 }, wait: 4000, before: async p => {
    await p.click('.sat-pass >> nth=1'); await p.waitForTimeout(1200); } });
  await page({ name: 'satellites-phone', url: '/satellite', viewport: { width: 390, height: 844 }, scale: 2, mobile: true, wait: 4000 });
  await page({ name: 'map-fullscreen', url: '/satellite', before: async p => {
    await p.frameLocator('#sat-map-frame').locator('#fullscreen').click(); await p.waitForTimeout(1500); } });
  await page({ name: 'captures', url: '/captures?page_no=1' });
  await page({ name: 'capture', url: '/captures/listImages?pass_id=2', full: true });
  await page({ name: 'image-viewer', url: '/captures/listImages?pass_id=2', before: async p => {
    await p.click('.cap-card >> nth=0'); await p.waitForTimeout(1200);
    await p.click('.iv [data-z="in"]'); await p.waitForTimeout(500); } });
  await page({ name: 'iss-aprs', url: '/captures/listImages?pass_id=3', full: true });
  await page({ name: 'about-iss', url: '/about#iss', viewport: { width: 1280, height: 1100 } });
  await page({ name: 'about-antennas', url: '/about#antennas', viewport: { width: 1280, height: 1100 }, wait: 6000 });
  await page({ name: 'statistics', url: '/stats', viewport: { width: 1280, height: 1000 } });
  await page({ name: 'daily', url: '/daily', viewport: { width: 1400, height: 900 }, wait: 3000, before: async p => {
    // the sample APRS pass of the ISS is a day or two back: open its day and pick it
    for (let i = 0; i < 3; i++) {
      const row = await p.$('.dm-row.st-decoded');
      if (row && /ISS/.test(await row.innerText())) { await row.click(); await p.waitForTimeout(1500); return; }
      await p.click('a.dm-arrow[href*="date="]'); await p.waitForLoadState('load'); await p.waitForTimeout(2500);
    } } });
  await page({ name: 'live-log', url: '/log', wait: 4000 });
  await page({ name: 'live-log-light', url: '/log', theme: 'light', wait: 4000 });
  await page({ name: 'admin-passes', url: '/admin/passes' });
  await page({ name: 'admin-captures', url: '/admin/captures?page_no=1' });
  await page({ name: 'admin-settings', url: '/admin/settings#amateur', viewport: { width: 1280, height: 900 } });
  await page({ name: 'admin-rotator', url: '/admin/rotator', viewport: { width: 1280, height: 900 }, wait: 4000 });
  await page({ name: 'admin-reception', url: '/admin/reception', viewport: { width: 1280, height: 1000 }, before: async p => {
    await p.evaluate(() => { const s = document.getElementById('sweep'); if (s) window.scrollTo(0, s.getBoundingClientRect().top + window.scrollY - 140); });
    await p.waitForTimeout(300); } });
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
EOF
echo "Done: $(ls "$OUT"/*.jpg | wc -l) screenshots, $(du -sh "$OUT" | cut -f1)"
