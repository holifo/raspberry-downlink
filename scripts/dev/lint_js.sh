#!/bin/bash
# Names the web panel's scripts use but nothing defines: node --check doesn't see them, and in the
# browser they stop the script (Raspberry-Downlink v1.12.0's live panel). The same file in all three
# projects; run by check_syntax.sh. Needs npm and the network the first time, else it is left out.
cd "$(dirname "$0")/../.." || exit 1
D="${XDG_CACHE_HOME:-$HOME/.cache}/station-lint"
command -v npm >/dev/null || { echo "undefined names: npm isn't installed, not checked"; exit 0; }
if [ ! -x "$D/node_modules/.bin/eslint" ]; then
  mkdir -p "$D" && (cd "$D" && npm init -y && npm install --no-audit --no-fund eslint@9 globals@16 eslint-plugin-html@8) >/dev/null 2>&1 ||
    { echo "undefined names: eslint could not be installed, not checked"; exit 0; }
fi
cat > "$D/eslint.config.mjs" <<'JS'
import globals from 'globals';
import html from 'eslint-plugin-html';
const own = {};
for (const n of ['L', 'd3', 'topojson', 'satellite', 'tr', '$', 'jQuery', 'RD1FS', 'SW1FS']) { own[n] = 'readonly'; }
export default [{ files: ['**/*.js', '**/*.html'], plugins: { html },
  languageOptions: { ecmaVersion: 2022, sourceType: 'script', globals: { ...globals.browser, ...globals.serviceworker, ...own } },
  rules: { 'no-undef': 'error' } }];
JS
rm -rf "$D/src" && mkdir "$D/src" || exit 1
cp -r webpanel/public/assets/js "$D/src/js"
cp webpanel/App/Static/*.html webpanel/public/*.js "$D/src/" 2>/dev/null
out=$(cd "$D" && node_modules/.bin/eslint src 2>&1) && { echo "undefined names in scripts: none"; exit 0; }
echo "$out" | grep -v '^$'
exit 1
