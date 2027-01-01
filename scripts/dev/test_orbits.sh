#!/bin/bash
# Orbits predict can't use (v1.25.1): CelesTrak refuses, the TLE API answers with an ISS set worked out ahead
# (marked C, dated days in the future), and the next source must be taken. Then schedule.sh on a made-up
# station with such a file left by v1.25.0, and the log's reason when predict gives nothing.
# PREDICT_BIN=/path/to/predict uses a real one. Run by check_syntax.sh; as root it runs as nobody.
set -u
repo="$(cd "$(dirname "$0")/../.." && pwd)"
command -v sqlite3 >/dev/null || { echo "orbit tests: skipped (no sqlite3)"; exit 0; }
if [ "$(id -u)" -eq 0 ]; then
  exec setpriv --reuid=nobody --regid=nogroup --clear-groups env PYTHONDONTWRITEBYTECODE=1 PATH="$PATH" bash "$0" "$@"
fi
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $1"; tail -25 "$t/log" 2>/dev/null; exit 1; }
export HOME="$t" USER="${USER:-nobody}"
mkdir -p "$t/bin" "$t/py" "$t/dl/tmp" "$t/img/live" "$t/.predict"; cp -r "$repo/scripts" "$t/dl/"
printf 'test\n 52.5\n 1.9\n 100\n' > "$t/.predict/predict.qth"
# a good ISS set of today and the TLE API's kind, with right checksums
python3 - "$t" <<'P'
import sys, time
def line(s): return s + str(sum(int(c) if c.isdigit() else c == '-' for c in s) % 10)
def tle(mark, ahead):
    g = time.gmtime(time.time() + ahead * 86400)
    return (line('1 25544%s 98067A   %02d%03d.25208333  .00006481  00000-0  12103-3 0  999' % (mark, g.tm_year % 100, g.tm_yday)),
            line('2 25544  51.6329  38.9552 0006358 190.6818 169.4037 15.5009301260248'))
t = sys.argv[1]
open(t + '/good', 'w').write('\n'.join(tle('U', -1)) + '\n'); open(t + '/ahead', 'w').write('\n'.join(tle('C', 11)) + '\n')
P
cat > "$t/py/sitecustomize.py" <<'P'
import io, json, os, urllib.request
def answer(req, timeout=None):
    url, home = getattr(req, 'full_url', req), os.environ['HOME']
    if 'ivanstanojevic' in url:
        a, b = open(home + '/ahead').read().split('\n')[:2]
        return io.BytesIO(json.dumps({'satelliteId': 25544, 'line1': a, 'line2': b}).encode())
    if 'amsat' in url and not os.path.exists(home + '/offline'):
        return io.BytesIO(('ISS\n' + open(home + '/good').read()).encode())
    raise OSError('made-up: no connection')
urllib.request.urlopen = answer
P
export PYTHONPATH="$t/py"
printf '#!/bin/sh\nexit 8\n' > "$t/bin/wget"                                # CelesTrak refuses
printf '#!/bin/sh\ncat >/dev/null\necho "job 5 at now" >&2\n' > "$t/bin/at"
printf '#!/bin/sh\nexit 0\n' | tee "$t/bin/atq" "$t/bin/atrm" > "$t/bin/getent"
cat > "$t/bin/predict" <<'P'
#!/usr/bin/env python3
# like predict -t FILE -p NAME START: nothing for a set that is not marked U
import sys
l = open(sys.argv[2]).read().split('\n'); n, s = sys.argv[4], int(sys.argv[5])
if n in l and l[l.index(n) + 1][7:8] == 'U':
    s += 3600
    for k, el in ((0, 0), (300, 45), (600, 0)): print('%d Fri 01Jan27 12:%02d:00 %4d  120  1  1  1  1  1 N 0' % (s + k, k // 60, el))
P
chmod +x "$t"/bin/*; export PATH="$t/bin:$PATH" PREDICT="${PREDICT_BIN:-$t/bin/predict}"
export RD1_FAKE_RTLSDR="Realtek|RTL2838|00000001"
for f in $(ls "$repo"/db_migrations/*.sql | sort -V); do sqlite3 "$t/db" < "$f" 2>/dev/null; done
cat > "$t/.raspberry-downlink.conf" <<C
export DOWNLINK_HOME=$t/dl IMAGE_OUTPUT=$t/img AMATEUR_AUDIO_OUTPUT=$t/audio DB_FILE=$t/db DOWNLINK_LOG=$t/log WEB_HOME=$t/web
export LOG_LEVEL=DEBUG LAT=52.5 LON=-1.9 SATELLITES="ISS" DEFAULT_GAIN=40 MIN_ELEVATION=10 DAYS_TO_SCHEDULE_PASSES=2 SELECT_BEST_OVERLAPPING_PASSES=false
C
n() { sqlite3 "$t/db" "SELECT COUNT(*) FROM predict_passes WHERE sat_name = 'ISS';"; }
tle="$t/dl/tmp/sats.tle"

{ echo ISS; cat "$t/ahead"; } > "$tle"                                       # what v1.25.0 left
"$t/dl/scripts/schedule.sh" -x > "$t/out" 2>&1
grep -q '^1 25544U' "$tle" || fail "the unusable orbit stays"
grep -q "ISS orbit from AMSAT" "$t/log" || fail "the next source was not asked"
[ "$(n)" -ge 1 ] || fail "no pass scheduled"

{ echo ISS; cat "$t/ahead"; } > "$tle"; touch "$t/offline"; : > "$t/log"      # no source has a good one
"$t/dl/scripts/schedule.sh" -x -t > "$t/out" 2>&1
grep -q "No orbit for ISS anywhere" "$t/log" || fail "nothing said when no source has an orbit"

run() { : > "$t/log"; "$t/dl/scripts/schedule_captures.sh" ISS receive_sat.sh "$tle" "$(date +%s)" "$(($(date +%s) + 86400))" > "$t/out" 2>&1; }
{ echo ISS; cat "$t/ahead"; } > "$tle"; run
grep -q "can't be used: not a measured orbit (marked C)" "$t/log" || fail "the reason: an unusable orbit"
{ echo ISS; cat "$t/good"; } > "$tle"
printf '#!/bin/sh\necho "predict: error while loading shared libraries: libncurses.so.5" >&2\nexit 127\n' > "$t/bin/broken"; chmod +x "$t/bin/broken"
PREDICT="$t/bin/broken" run
grep -q "doesn't run here: predict: error while loading shared libraries" "$t/log" || fail "the reason: predict doesn't start"
PREDICT=/bin/true run
grep -q "finds no pass of ISS" "$t/log" || fail "the reason: no pass"
echo "orbit tests: passed"
