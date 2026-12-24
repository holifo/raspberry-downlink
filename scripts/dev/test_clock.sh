#!/bin/bash
# clock_behind / wait_for_clock (scripts/common.sh): a clock behind the station's own files
# (just booted, not yet set from the network) is noticed, a right one passes. Run by check_syntax.sh.
set -u
here="$(cd "$(dirname "$0")/../.." && pwd)"
eval "$(sed -n '/^clock_behind() {/,/^}/p;/^clock_unset() {/,/^}/p;/^wait_for_clock() {/,/^}/p' "$here/scripts/common.sh")"
log() { echo "log: $1 [$2]"; }
sleep() { SLEPT=$((${SLEPT:-0} + $1)); [ "${SYNC_AFTER:-}" ] && [ "$SLEPT" -ge "$SYNC_AFTER" ] && NTP=yes; :; }    # don't wait in the test
cut() { echo "${UP:-999999}"; }      # the uptime
timedatectl() { echo "${NTP:-yes}"; }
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
# just booted a night behind: the files are not ahead, only the time isn't set yet (public issue #12)
UP=40 NTP=no
clock_behind && fail "the files are not ahead"
clock_unset || fail "a boot without network time not seen"
SLEPT=0 SYNC_AFTER=30
wait_for_clock >"$t/out" || fail "wait_for_clock refused after the time was set"
[ "$SLEPT" -eq 30 ] || fail "waited $SLEPT s, not until the time was set at 30 s"
grep -q "right again" "$t/out" || fail "the end of the wait not logged: $(cat "$t/out")"
NTP=no SLEPT=0 SYNC_AFTER=""
wait_for_clock 30 >"$t/out" || fail "a station without network must still schedule"
[ "$SLEPT" -eq 30 ] && grep -q WARN "$t/out" || fail "no network: waited $SLEPT s, $(cat "$t/out")"
UP=7200
clock_unset && fail "hours after the boot it must not wait"
echo "clock tests: passed"
