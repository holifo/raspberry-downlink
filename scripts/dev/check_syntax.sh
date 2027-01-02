#!/bin/bash
#
# Syntax checks for the whole repo (v2.17.0; GitHub Actions runs it, .github/workflows/checks.yml):
# bash -n on every shell script, php -l on the web panel, py_compile on the Python, node --check on
# the site's JavaScript, every JSON file parsed, and the settings against their schema.
#
#   scripts/dev/check_syntax.sh      prints the failures; exit 1 if there are any

cd "$(dirname "$0")/../.." || exit 1
bad=0
fail() { echo "FAIL $1"; bad=1; }
n=0
while IFS= read -r -d '' f; do n=$((n + 1)); bash -n "$f" 2>/dev/null || fail "bash -n $f"; done \
  < <(git ls-files -z '*.sh' ansible/roles/webserver/files/rd1-tls)
echo "shell: $n files"
n=0
while IFS= read -r -d '' f; do n=$((n + 1)); php -l "$f" >/dev/null 2>&1 || fail "php -l $f"; done \
  < <(git ls-files -z 'webpanel/*.php')
echo "php: $n files"
n=0
while IFS= read -r -d '' f; do n=$((n + 1)); python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])' "$f" 2>/dev/null || fail "python $f"; done \
  < <(git ls-files -z '*.py')
echo "python: $n files"
if command -v node >/dev/null; then
  n=0
  while IFS= read -r -d '' f; do n=$((n + 1)); node --check "$f" 2>/dev/null || fail "node --check $f"; done \
    < <(git ls-files -z 'webpanel/public/*.js' ':!webpanel/public/assets/lib')
  echo "javascript: $n files"
fi
n=0
while IFS= read -r -d '' f; do n=$((n + 1)); python3 -c 'import json, sys; json.load(open(sys.argv[1]))' "$f" 2>/dev/null || fail "json $f"; done \
  < <(git ls-files -z '*.json')
echo "json: $n files"
# every schema update must be in update_database.sh's list, or a station never gets it (migration
# 15 was missing in v2.17.0–v2.17.3: test_webpanel.sh applies them all, the Pi only the listed ones)
for f in db_migrations/[0-9]*.sql; do
  grep -q "\"$(basename "$f") " db_migrations/update_database.sh || fail "$(basename "$f") is not in db_migrations/update_database.sh"
done
python3 -I scripts/tools/validate_yaml.py config/settings.yml config/settings_schema.json >/dev/null || fail "config/settings.yml against the schema"
# the admin sign-in, and what the uninstall leaves for the sibling projects (v1.11.2)
if php -m 2>/dev/null | grep -q '^sqlite3$'; then php scripts/dev/test_security.php || fail "scripts/dev/test_security.php"; fi
scripts/dev/test_uninstall.sh || fail "scripts/dev/test_uninstall.sh"
python3 scripts/dev/test_shared.py || fail "scripts/dev/test_shared.py"
if command -v php >/dev/null; then python3 scripts/dev/test_recordings.py || fail "scripts/dev/test_recordings.py"; fi
python3 scripts/dev/test_machine.py || fail "scripts/dev/test_machine.py"
python3 scripts/dev/test_sat_status.py || fail "scripts/dev/test_sat_status.py"
python3 scripts/dev/test_interference.py || fail "scripts/dev/test_interference.py"
python3 scripts/dev/test_lang.py || fail "scripts/dev/test_lang.py"
scripts/dev/test_locale.sh || fail "scripts/dev/test_locale.sh"
scripts/dev/test_clock.sh || fail "scripts/dev/test_clock.sh"
scripts/dev/test_redecode.sh || fail "scripts/dev/test_redecode.sh"
scripts/dev/test_sdrplay.sh || fail "scripts/dev/test_sdrplay.sh"
scripts/dev/test_sdr_rx.sh || fail "scripts/dev/test_sdr_rx.sh"
scripts/dev/test_sstv_pass.sh || fail "scripts/dev/test_sstv_pass.sh"
scripts/dev/test_orbits.sh || fail "scripts/dev/test_orbits.sh"
scripts/dev/test_station_update.sh || fail "station-update"
scripts/dev/test_sudo_password.sh || fail "scripts/dev/test_sudo_password.sh"
python3 scripts/dev/test_rotator.py || fail "scripts/dev/test_rotator.py"
scripts/dev/lint_js.sh || fail "undefined names in scripts"
[ $bad -eq 0 ] && echo "All syntax checks passed"
exit $bad
