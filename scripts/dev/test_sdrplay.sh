#!/bin/bash
# SDRplay receivers (v1.25.0) without one: scripts/tools/sdrplay_rx.c is built against a made-up API
# (fake_sdrplay/), and a made-up station records a NO-44 pass with it, on an SDRplay of its own and on
# Raspberry-SatWX's. Run by check_syntax.sh; as root it runs as the user nobody.
set -u
repo="$(cd "$(dirname "$0")/../.." && pwd)"
for c in gcc sqlite3; do command -v $c >/dev/null || { echo "SDRplay tests: skipped (no $c)"; exit 0; }; done
if [ "$(id -u)" -eq 0 ]; then
  exec setpriv --reuid=nobody --regid=nogroup --clear-groups env PYTHONDONTWRITEBYTECODE=1 PATH="$PATH" bash "$0" "$@"
fi
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $1"; tail -30 "$t/log" 2>/dev/null; exit 1; }
rx="$t/bin/rd1-sdrplay-rx"; mkdir -p "$t/bin"
gcc -O2 -Wall -Wextra -Werror -I"$repo/scripts/dev/fake_sdrplay" "$repo/scripts/tools/sdrplay_rx.c" \
  "$repo/scripts/dev/fake_sdrplay/fake_api.c" -o "$rx" -lm -lpthread || fail "sdrplay_rx.c doesn't build"

# --- the recorder itself ------------------------------------------------------------------------
export FAKE_LOG="$t/set" FAKE_RSP="2103AAAA:255;1909BBBB:4;20DUO:3"
S="-s 2381400 -f 145560400 -n 2381400"
[ "$("$rx" -l)" == "$(printf '2103AAAA RSP1A\n1909BBBB RSPdx\n20DUO RSPduo')" ] || fail "the list: $("$rx" -l)"
run() { : > "$t/set"; "$rx" $S "$@" - > "$t/iq" 2> "$t/err"; }
was() { grep -q "^$1 .*$2" "$t/set" || fail "$3: $(cat "$t/set" "$t/err")"; }
run -S 2103AAAA -g 40 -T || fail "a plain recording: $(cat "$t/err")"
[ "$(stat -c %s "$t/iq")" -eq $((2381400 * 4)) ] || fail "its length: $(stat -c %s "$t/iq")"
was init "serial=2103AAAA tuner=1 fs=2381400 rf=145560400 bw=1536 gr=30 lna=0 agc=0 .*1abias=1" "its settings"
python3 - "$t/iq" <<'P' || fail "the samples"
import sys
import numpy as np
d = np.fromfile(sys.argv[1], '<i2').astype(float)
x = (d[0::2] + 1j * d[1::2])[:1 << 20]
f = np.fft.fftfreq(len(x), 1 / 2381400)[np.abs(np.fft.fft(x)).argmax()]
sys.exit(int(abs(f - 264600) > 5))
P
run -S 1909bbbb -g 5 -a B -T || fail "the RSPdx"
was init "serial=1909BBBB .*gr=59 lna=1 .*dxant=1 dxbias=1" "the RSPdx's socket, bias tee and low gain"
run -S 20DUO -a B -g 49.6 || fail "the RSPduo"
was init "serial=20DUO tuner=2 .*gr=20 lna=0" "the RSPduo's tuner B at the most gain"
run -S RSPdx -g 0 || fail "a receiver named by its model"
was init "serial=1909BBBB .*agc=2" "automatic gain"
run -S RSPdx.2 && fail "a second RSPdx that isn't there"
grep -q "No supported devices" "$t/err" || fail "its message: $(cat "$t/err")"
FAKE_RSP="2103AAAA:255" run -S RSP1A -p 10 || fail "the only receiver"
was init "rf=145558944" "the frequency correction"                      # 10 ppm fast: asked 1.456 kHz lower
FAKE_OVERLOAD=1 FAKE_REALTIME=1 run -S 2103AAAA -n 9525600 || fail "an overloaded recording"
was uninit "gr=42" "the gain after an overload"
FAKE_GONE=1000000 run -S 2103AAAA && fail "an unplugged receiver ended well"
grep -q "gone" "$t/err" || fail "its message: $(cat "$t/err")"
FAKE_NO_SERVICE=1 run && fail "no service, and no error"
: > "$t/set"; "$rx" -s 2381400 -f 145560400 -S 2103AAAA - 2>/dev/null > /dev/null & p=$!
sleep 0.5; kill $p; wait $p; was release "" "a stopped recording lets go of the receiver"
echo "SDRplay recorder: ok"

# --- which receiver a band takes ------------------------------------------------------------------
export HOME="$t" SDRPLAY_RX="$rx"
mkdir -p "$t/.ground-station"
L="python3 $repo/scripts/tools/rtlsdr_list.py"
is() { [ "$1" == "$2" ] || fail "$3: '$1', not '$2'"; }
RTL="Realtek|RTL2838|00000001" RSP="SDRplay|RSP1A|2103AAAA"
export RD1_FAKE_RTLSDR="$RSP"
is "$($L kind 0)" sdrplay "its kind"
is "$($L band 70cm "" "" 0 none)" "0 dedicated" "the only receiver is an SDRplay"
RD1_FAKE_RTLSDR="$RTL;$RSP"
is "$($L band 2m "" "" 0 none)" "0 dedicated" "2 m stays on the RTL-SDR unless told"
is "$($L band 2m "" 2103AAAA 0 none)" "1 dedicated" "2 m on the SDRplay when told"
is "$($L satwx)" "" "no Raspberry-SatWX"
printf 'RECEIVER_TYPE=sdrplay\nUSE_DEVICE_STRING=false\n' > "$t/.raspberry-satwx.conf"
is "$($L satwx)" 2103AAAA "Raspberry-SatWX's SDRplay"
RD1_FAKE_RTLSDR="$RSP"
is "$($L band 70cm "" "" "$($L satwx)" rtlsdr)" "0 shared" "the only receiver is Raspberry-SatWX's SDRplay"
rm "$t/.raspberry-satwx.conf"
echo "SDRplay choice: ok"

# --- a pass ---------------------------------------------------------------------------------------
for c in direwolf gen_packets rtl_sdr_or_stub; do
  [ "$c" == rtl_sdr_or_stub ] && { command -v rtl_sdr >/dev/null || { printf '#!/bin/sh\nexit 1\n' > "$t/bin/rtl_sdr"; chmod +x "$t/bin/rtl_sdr"; }; continue; }
  command -v $c >/dev/null || { echo "SDRplay pass: skipped (no $c)"; exit 0; }
done
python3 -c 'import scipy, ephem' 2>/dev/null || { echo "SDRplay pass: skipped (no scipy or ephem)"; exit 0; }
export PATH="$t/bin:$PATH"
mkdir -p "$t/dl/tmp" "$t/img/live" "$t/audio"
cp -r "$repo/scripts" "$repo/config" "$t/dl/"
for f in $(ls "$repo"/db_migrations/*.sql | sort -V); do sqlite3 "$t/db" < "$f" 2>/dev/null; done
cat > "$t/.raspberry-downlink.conf" <<C
export DOWNLINK_HOME=$t/dl IMAGE_OUTPUT=$t/img AMATEUR_AUDIO_OUTPUT=$t/audio DB_FILE=$t/db DOWNLINK_LOG=$t/log
export LOG_LEVEL=DEBUG KEEP_RECORDINGS=5 LAT=36 LON=28 SATELLITES="NO-44" DEFAULT_GAIN=40 STORAGE=ssd MIN_ELEVATION=20 TLE_FILE=
SDRPLAY_ANTENNAS="2m=B"
C
: > "$t/none.tle"
gen_packets -r 22050 -n 8 -o "$t/p.wav" >/dev/null 2>&1; tail -c +45 "$t/p.wav" > "$t/p.raw"
export FAKE_AUDIO="$t/p.raw" FAKE_REALTIME=1
pass() {          # pass SECONDS: a NO-44 pass now
  while [ "$(date +%s)" == "${start:-}" ]; do sleep 0.1; done       # a start of its own in the database
  start=$(date +%s); base="NO-44-$(date -u -d "@$start" +%Y%m%d-%H%M%S)"
  sqlite3 "$t/db" "INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active) VALUES ('NO-44', $start, $((start + $1)), 50, 1);"
  : > "$t/log"; : > "$t/set"
  "$t/dl/scripts/receive_sat.sh" NO-44 "$base" "$t/none.tle" "$start" "$1" 50 Northbound E > "$t/out" 2>&1
}
pass 14
grep -q "on SDRplay #0: APRS 145.825 MHz" "$t/log" || fail "the pass was not recorded on the SDRplay"
was init "fs=2381400 rf=145560400 .*gr=30" "the pass's settings"
n=$(sqlite3 "$t/db" "SELECT stations FROM decoded_passes WHERE pass_start = $start;")
[ "${n:-0}" -ge 1 ] || fail "no packet of the pass was decoded ($n)"
grep -qiE "samples were lost|stopped .* before the end" "$t/log" && fail "the recording had gaps"
# Raspberry-SatWX's SDRplay: its Meteor pass in 85 s comes first
printf 'RECEIVER_TYPE=sdrplay\n' > "$t/.raspberry-satwx.conf"
printf '{"passes": [{"sat": "METEOR-M2-4", "start": %s, "end": %s}]}' $(($(date +%s) + 60)) $(($(date +%s) + 600)) > "$t/.ground-station/satwx-passes.json"
pass 300
grep -q "a Meteor pass starts at .* on SDRplay #0" "$t/log" || fail "Raspberry-SatWX's pass doesn't come first"
[ -s "$t/set" ] && fail "it took Raspberry-SatWX's receiver"
rm "$t/.ground-station/satwx-passes.json"
pass 12
grep -q "records on SDRplay #0 (2 m, shared with Raspberry-SatWX" "$t/log" || fail "not shared with Raspberry-SatWX"
was release "" "the shared receiver is free again"
ls "$t/.ground-station/holds/" 2>/dev/null | grep -q . && fail "the hold on the shared receiver stays"
# the same pass on an RTL-SDR: its recorder gives unsigned 8-bit I/Q (made here from the made-up SDRplay's)
rm "$t/.raspberry-satwx.conf"
cat > "$t/bin/rtl_sdr" <<'R'
#!/bin/bash
echo "$*" > "$HOME/rtl-args"
exec python3 -c '
import subprocess, sys
import numpy as np
n = sys.argv[sys.argv.index("-n") + 1]
p = subprocess.Popen([sys.argv[1], "-s", "2381400", "-f", "145560400", "-S", "2103AAAA", "-n", n, "-"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
while True:
    b = p.stdout.read(1 << 18)
    if not b: break
    sys.stdout.buffer.write((np.frombuffer(b, "<i2") / 64 + 127.5).clip(0, 255).astype("u1").tobytes())
' "$SDRPLAY_RX" "$@"
R
chmod +x "$t/bin/rtl_sdr"; export RD1_FAKE_RTLSDR="$RTL"
pass 12
grep -q "on RTL-SDR #0: APRS 145.825 MHz" "$t/log" || fail "the pass was not recorded on the RTL-SDR"
grep -q -- "-f 145560400 .*-g 40" "$t/rtl-args" || fail "rtl_sdr's options: $(cat "$t/rtl-args")"
n=$(sqlite3 "$t/db" "SELECT stations FROM decoded_passes WHERE pass_start = $start;")
[ "${n:-0}" -ge 1 ] || fail "no packet of the RTL-SDR's pass was decoded ($n)"
export RD1_FAKE_RTLSDR="$RSP"; cp /dev/null "$t/.raspberry-satwx.conf"
[ -n "${SHOW_LOG:-}" ] && cat "$t/log" "$t/set"

# --- the self-test and the interference meter read its 16-bit samples -----------------------------
set -a; . "$t/.raspberry-downlink.conf"; set +a
rm "$t/.raspberry-satwx.conf"
unset FAKE_AUDIO FAKE_REALTIME
st="$t/img/live/selftest.json"; m="$t/img/live/noise-meter.json"
python3 "$t/dl/scripts/tools/selftest.py" run > "$t/self" 2>&1
python3 - "$st" <<'P' || fail "the self-test: $(cat "$t/self" "$st")"
import json, sys
d = json.load(open(sys.argv[1]))["devices"][0]
sys.exit(0 if d["samples"] == d["expected"] and abs(d["level_dbfs"] + 20.8) < 1 else 1)
P
echo '{"band": "2m"}' | python3 "$t/dl/scripts/tools/noise_meter.py" start > "$t/meter" || fail "the meter: $(cat "$t/meter")"
for _ in $(seq 40); do sleep 0.3; grep -qs '"state": "on"' "$m" && break; done
grep -qs '"state": "on"' "$m" || fail "the interference meter: $(cat "$t/meter" "$m")"
python3 "$t/dl/scripts/tools/noise_meter.py" stop > /dev/null
echo "SDRplay pass, self-test and interference meter: ok"
