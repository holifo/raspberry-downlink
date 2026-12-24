#!/bin/bash
# clock_behind / wait_for_clock (scripts/common.sh): a clock behind the station's own files
# (just booted, not yet set from the network) is noticed, a right one passes. Run by check_syntax.sh.
set -u
here="$(cd "$(dirname "$0")/../.." && pwd)"
eval "$(sed -n '/^clock_behind() {/,/^}/p;/^wait_for_clock() {/,/^}/p' "$here/scripts/common.sh")"
log() { echo "log: $1 [$2]"; }
sleep() { :; }                      # don't wait in the test
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
touch "$t/log" "$t/db"
DOWNLINK_LOG="$t/log" DB_FILE="$t/db"
clock_behind && fail "a file written now counts as ahead"
touch -d "@$(( $(date +%s) + 86400 * 11 ))" "$t/db"          # the files are 11 days ahead of the clock
b=$(clock_behind) || fail "11 days behind not seen"
[ "$b" -gt 900000 ] || fail "seconds behind: $b"
clock_behind "$t/log" && fail "only the log given: not behind"
out=$(wait_for_clock 30) && fail "wait_for_clock passed with the clock behind"
echo "$out" | grep -q "ERROR" || fail "no error logged: $out"
touch "$t/db"
wait_for_clock 30 >/dev/null || fail "wait_for_clock refused a right clock"
echo "clock tests: passed"
