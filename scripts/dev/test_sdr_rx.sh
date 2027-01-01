#!/bin/bash
# Airspy and MiriSDR receivers (v1.26.0) without one: scripts/tools/sdr_rx.c is built against made-up drivers
# (fake_sdr/), its samples are measured, and a made-up station records a NO-44 pass with each.
# Run by check_syntax.sh; as root it runs as the user nobody.
set -u
repo="$(cd "$(dirname "$0")/../.." && pwd)"
for c in gcc sqlite3; do command -v $c >/dev/null || { echo "Airspy/MiriSDR tests: skipped (no $c)"; exit 0; }; done
if [ "$(id -u)" -eq 0 ]; then
  exec setpriv --reuid=nobody --regid=nogroup --clear-groups env PYTHONDONTWRITEBYTECODE=1 PATH="$PATH" bash "$0" "$@"
fi
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $1"; tail -30 "$t/log" 2>/dev/null; exit 1; }
mkdir -p "$t/bin" "$t/.ground-station"
for k in airspy mirisdr; do
  gcc -O3 -ffast-math -Wall -Wextra -Werror -D${k^^} -I"$repo/scripts/dev/fake_sdr" "$repo/scripts/tools/sdr_rx.c" \
    "$repo/scripts/dev/fake_sdr/fake_api.c" -o "$t/bin/rd1-$k-rx" -lm -lpthread || fail "sdr_rx.c doesn't build for $k"
done
export HOME="$t" FAKE_LOG="$t/set" AIRSPY_RX="$t/bin/rd1-airspy-rx" MIRISDR_RX="$t/bin/rd1-mirisdr-rx" SDRPLAY_RX="$t/none"
A=440464C8394A4B4F B=440464C8000000AA
export FAKE_AIRSPY="$A;$B" FAKE_MIRI="SDRplay RSP1A;Mirics MSi2500 default;Mirics MSi2500 default"

# --- the recorders --------------------------------------------------------------------------------
[ "$("$AIRSPY_RX" -l)" == "$(printf '%s Airspy\n%s Airspy' $A $B)" ] || fail "the Airspys: $("$AIRSPY_RX" -l)"
[ "$("$MIRISDR_RX" -l | cut -d' ' -f1 | tr '\n' ' ')" == "MSi2500 MSi2500.2 " ] || fail "the MiriSDRs: $("$MIRISDR_RX" -l)"
rec() { local p=$1; shift; : > "$t/set"; "$p" -s 2381400 -f 437560400 -n 1200000 "$@" - > "$t/iq" 2> "$t/err"; }
was() { grep -q "^$1 .*$2" "$t/set" || fail "$3: $(cat "$t/set" "$t/err")"; }
# tone HZ: the samples hold one carrier there, as loud as it was sent, and nothing else above -60 dB
tone() {
  python3 - "$t/iq" "$1" <<'P' || fail "the samples ($2)"
import sys
import numpy as np
d = np.fromfile(sys.argv[1], '<i2').astype(float) / 32768
assert len(d) == 2400000, len(d)
x = (d[0::2] + 1j * d[1::2])[4096:4096 + (1 << 20)]
w = np.blackman(len(x)); s = np.abs(np.fft.fft(x * w)) / w.sum(); f = np.fft.fftfreq(len(x), 1 / 2381400)
k = s.argmax(); near = np.abs(f - f[k]) < 50
print('  carrier %.1f Hz off, %.2f dB, the rest %.0f dB' % (f[k] - float(sys.argv[2]), 20 * np.log10(s[k] / .1), 20 * np.log10(s[~near].max() / s[k])))
sys.exit(int(abs(f[k] - float(sys.argv[2])) > 5 or abs(20 * np.log10(s[k] / .1)) > 1 or s[~near].max() > s[k] / 1000))
P
}
for hz in 264600 -1000000 1000000; do                    # the middle, and both edges of what a pass uses
  FAKE_HZ=$hz rec "$AIRSPY_RX" -S $B || fail "an Airspy R2: $(cat "$t/err")"; tone $hz "R2, $hz Hz"
done
was init "$B fs=2500000 rf=437560400 gain=17 agc=0 bias=0" "the R2's settings"
FAKE_RATES="6000000 3000000" rec "$AIRSPY_RX" -S $A -g 49.6 -T -p 10 || fail "an Airspy Mini"; tone 264600 Mini
was init "$A fs=3000000 rf=437556024 gain=21 agc=0 bias=1" "the Mini's settings"
was close "bias=0" "its bias tee stays on"
rec "$AIRSPY_RX" -g 0 || fail "an Airspy with automatic gain"; was init "agc=1" "automatic gain"
rec "$MIRISDR_RX" -S MSi2500.2 || fail "a MiriSDR: $(cat "$t/err")"; tone 264600 MiriSDR
was init "#2 fs=2381400 rf=437560400 gain=72 .*bw=1536000" "the second MiriSDR, not the SDRplay"
rec "$MIRISDR_RX" -S MSi2500.3 && fail "a third MiriSDR that isn't there"
grep -q "No supported devices" "$t/err" || fail "its message: $(cat "$t/err")"
FAKE_AIRSPY="" rec "$AIRSPY_RX" && fail "no Airspy, and no error"
for p in "$AIRSPY_RX" "$MIRISDR_RX"; do
  FAKE_GONE=500000 rec "$p" && fail "an unplugged receiver ended well ($p)"
  grep -q "gone" "$t/err" || fail "its message: $(cat "$t/err")"
  : > "$t/set"; "$p" -s 2381400 -f 437560400 - 2>/dev/null > /dev/null & i=$!
  sleep 0.4; kill $i; wait $i; was close "" "a stopped recording lets go of the receiver"
done
echo "Airspy and MiriSDR recorders: ok"

# --- which receiver a band takes ------------------------------------------------------------------
L="python3 $repo/scripts/tools/rtlsdr_list.py"
is() { [ "$1" == "$2" ] || fail "$3: '$1', not '$2'"; }
RTL="Realtek|RTL2838|00000001" AIR="Airspy|Airspy|$A" MIRI="MiriSDR|MSi2500|MSi2500"
export RD1_FAKE_RTLSDR="$AIR;$MIRI"
is "$($L kind 0) $($L kind 1)" "airspy mirisdr" "their kinds"
is "$($L band 70cm "" "" 0 none)" "0 dedicated" "70 cm without an RTL-SDR"
is "$($L band 2m "" "" 0 none)" "1 dedicated" "2 m without an RTL-SDR"
is "$($L band 2m "" "$A" 0 none)" "0 dedicated" "an Airspy by its serial"
RD1_FAKE_RTLSDR="$RTL;$AIR"; is "$($L band 2m "" "" 0 none)" "0 dedicated" "an RTL-SDR comes first"
RD1_FAKE_RTLSDR="$AIR;Airspy|Airspy|$B"
printf 'RECEIVER_TYPE=airspy_r2\nUSE_DEVICE_STRING=true\nMETEOR_M2_3_SDR_DEVICE_ID=%s\n' $((16#$B)) > "$t/.raspberry-satwx.conf"
is "$($L satwx)" "$B" "Raspberry-SatWX's Airspy, by the decimal serial number SatDump uses"
is "$($L band 70cm "" "" "$($L satwx)" rtlsdr)" "0 dedicated" "the other Airspy is free"
printf 'RECEIVER_TYPE=rtlsdr\nHRPT_SATS="METOP-B"\nHRPT_RECEIVER=airspy_r2\n' > "$t/.raspberry-satwx.conf"
RD1_FAKE_RTLSDR="$AIR"; is "$($L band 70cm "" "" 0 none)" "- none" "the dish's Airspy is left alone"
printf 'RECEIVER_TYPE=airspy_r2\n' > "$t/.raspberry-satwx.conf"
is "$($L band 70cm "" "" "$($L satwx)" rtlsdr)" "0 shared" "Raspberry-SatWX's Airspy is shared"
rm "$t/.raspberry-satwx.conf"
echo "Airspy and MiriSDR choice: ok"

# --- a pass with each -----------------------------------------------------------------------------
for c in direwolf gen_packets; do command -v $c >/dev/null || { echo "Airspy/MiriSDR pass: skipped (no $c)"; exit 0; }; done
python3 -c 'import scipy, ephem' 2>/dev/null || { echo "Airspy/MiriSDR pass: skipped (no scipy or ephem)"; exit 0; }
command -v rtl_sdr >/dev/null || { printf '#!/bin/sh\nexit 1\n' > "$t/bin/rtl_sdr"; chmod +x "$t/bin/rtl_sdr"; }
export PATH="$t/bin:$PATH"
mkdir -p "$t/dl/tmp" "$t/img/live" "$t/audio"
cp -r "$repo/scripts" "$repo/config" "$t/dl/"
for f in $(ls "$repo"/db_migrations/*.sql | sort -V); do sqlite3 "$t/db" < "$f" 2>/dev/null; done
cat > "$t/.raspberry-downlink.conf" <<C
export DOWNLINK_HOME=$t/dl IMAGE_OUTPUT=$t/img AMATEUR_AUDIO_OUTPUT=$t/audio DB_FILE=$t/db DOWNLINK_LOG=$t/log
export LOG_LEVEL=DEBUG KEEP_RECORDINGS=5 LAT=36 LON=28 SATELLITES="NO-44" DEFAULT_GAIN=40 STORAGE=ssd MIN_ELEVATION=20 TLE_FILE=
C
: > "$t/none.tle"
gen_packets -r 22050 -n 8 -o "$t/p.wav" >/dev/null 2>&1; tail -c +45 "$t/p.wav" > "$t/p.raw"
export FAKE_AUDIO="$t/p.raw" FAKE_REALTIME=1
pass() {          # pass NAME DONGLE SETTINGS: 12 s of NO-44 now
  while [ "$(date +%s)" == "${start:-}" ]; do sleep 0.1; done
  start=$(date +%s)
  sqlite3 "$t/db" "INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active) VALUES ('NO-44', $start, $((start + 12)), 50, 1);"
  : > "$t/log"; : > "$t/set"
  RD1_FAKE_RTLSDR="$2" "$t/dl/scripts/receive_sat.sh" NO-44 "NO-44-$(date -u -d "@$start" +%Y%m%d-%H%M%S)" "$t/none.tle" "$start" 12 50 Northbound E > "$t/out" 2>&1
  grep -q "on $1 #0: APRS 145.825 MHz" "$t/log" || fail "the pass was not recorded on the $1"
  was init "$3" "the pass's settings"
  n=$(sqlite3 "$t/db" "SELECT stations FROM decoded_passes WHERE pass_start = $start;")
  [ "${n:-0}" -ge 1 ] || fail "no packet of the pass was decoded with the $1 ($n)"
  grep -qiE "samples were lost|stopped .* before the end" "$t/log" && fail "the $1's recording had gaps"
  [ -n "${SHOW_LOG:-}" ] && cat "$t/log"
  return 0
}
pass Airspy "$AIR" "fs=2500000 rf=145560400 gain=17"
pass MiriSDR "$MIRI" "fs=2381400 rf=145560400 gain=72"

# --- the self-test reads its 16-bit samples -------------------------------------------------------
set -a; . "$t/.raspberry-downlink.conf"; set +a
unset FAKE_AUDIO FAKE_REALTIME
RD1_FAKE_RTLSDR="$AIR" python3 "$t/dl/scripts/tools/selftest.py" run > "$t/self" 2>&1
python3 - "$t/img/live/selftest.json" <<'P' || fail "the self-test: $(cat "$t/self" "$t/img/live/selftest.json")"
import json, sys
d = json.load(open(sys.argv[1]))["devices"][0]
sys.exit(0 if d["samples"] == d["expected"] and abs(d["level_dbfs"] + 20) < 1 else 1)
P
echo "Airspy and MiriSDR passes, self-test: ok"
