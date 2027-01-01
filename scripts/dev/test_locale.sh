#!/bin/bash
# Numbers and dates on a system with a decimal comma (v1.21.0; after Boubik's test in public pull request 19):
# common.sh's start gives the programs a decimal point and English dates, whatever the language is set by.
# Needs localedef and the Czech locale's source (package locales), else it is skipped. Run by check_syntax.sh.
set -u
here="$(cd "$(dirname "$0")/../.." && pwd)"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
localedef -i cs_CZ -f UTF-8 "$t/cs_CZ.UTF-8" 2>/dev/null
[ -d "$t/cs_CZ.UTF-8" ] || { echo "locale: skipped (no Czech locale to make: package locales)"; exit 0; }
export LOCPATH="$t"
{ sed -n '/^if \[ -n "${LC_ALL:-}" \]/,/^export LC_NUMERIC/p;/^sat_gain() {$/,/^}$/p;/^is_2m() /p' "$here/scripts/common.sh"
  sed -n '/^hz() /p' "$here/scripts/receive_sat.sh"; } > "$t/f.sh"
[ "$(LC_ALL=cs_CZ.UTF-8 locale decimal_point)" == "," ] || { echo "locale: skipped (the Czech locale doesn't load)"; exit 0; }
for how in LC_ALL LANG LC_NUMERIC; do
  out=$(env -u LC_ALL -u LANG -u LC_NUMERIC "$how=cs_CZ.UTF-8" bash -c '. "$1"; DEFAULT_GAIN=49.6 SAT_GAINS="2m=28.0"
    echo "$(sat_gain ISS 437.825) $(sat_gain NO-44 145.825) $(hz 437.825) $(date -d 2027-01-02 +%b) $(printf %.1f 1.5)"' _ "$t/f.sh")
  [ "$out" == "49.6 28 437825000 Jan 1.5" ] || fail "$how=cs_CZ.UTF-8: $out"
done
echo "locale: numbers and dates right with Czech formats"
