#!/bin/bash
# An ISS pass with a picture through receive_sat.sh, from the dongle's samples on (v1.27.0): the picture is sent
# on 437.550 with the ISS's Doppler, 2 kHz off. The signal is found and framed in that channel's own picture, the SSTV
# is decoded around it, and the recording kept is the re-centred one. Run by check_syntax.sh; about a minute.
set -u
repo="$(cd "$(dirname "$0")/../.." && pwd)"
for c in sqlite3 convert sox; do command -v $c >/dev/null || { [ $c == sox ] || { echo "SSTV pass: skipped (no $c)"; exit 0; }; }; done
python3 -c 'import scipy, ephem, matplotlib, PIL' 2>/dev/null || { echo "SSTV pass: skipped (a Python module is missing)"; exit 0; }
if [ "$(id -u)" -eq 0 ]; then
  exec setpriv --reuid=nobody --regid=nogroup --clear-groups env PYTHONDONTWRITEBYTECODE=1 PATH="$PATH" bash "$0" "$@"
fi
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $1"; tail -40 "$t/log" 2>/dev/null; exit 1; }
export HOME="$t"
mkdir -p "$t/bin" "$t/.ground-station" "$t/dl/tmp" "$t/img/live" "$t/audio"
cp -r "$repo/scripts" "$repo/config" "$t/dl/"
for f in $(ls "$repo"/db_migrations/*.sql | sort -V); do sqlite3 "$t/db" < "$f" 2>/dev/null; done
cat > "$t/.raspberry-downlink.conf" <<C
export DOWNLINK_HOME=$t/dl IMAGE_OUTPUT=$t/img AMATEUR_AUDIO_OUTPUT=$t/audio DB_FILE=$t/db DOWNLINK_LOG=$t/log
export LOG_LEVEL=DEBUG KEEP_RECORDINGS=5 LAT=36 LON=28 SATELLITES="ISS" DEFAULT_GAIN=40 STORAGE=ssd MIN_ELEVATION=20 TLE_FILE=
C
# the dongle: noise, and from the 5th second the picture of fixtures/iss-robot36-2027.wav in FM, in real time
cat > "$t/bin/rtl_sdr" <<'P'
#!/usr/bin/env python3
import os, sys, time
import numpy as np
from scipy.io import wavfile
repo = os.environ['REPO']
sys.path.insert(0, repo + '/scripts/image_processors')
import spectrogram
arg = lambda k: sys.argv[sys.argv.index(k) + 1]
fs, centre, n = int(arg('-s')), int(arg('-f')), int(arg('-n')) // 2381400
r, x = wavfile.read(repo + '/scripts/dev/fixtures/iss-robot36-2027.wav')
x = np.concatenate((np.zeros(0), x[int(13.9 * r):int(54 * r)].astype(float)))
x = np.clip(x / 2600, -1.3, 1.3)
t0 = time.time()
ts = np.arange(t0 - 10, t0 + n + 20, 5.0)
dop = spectrogram.doppler(repo + '/scripts/dev/fixtures/orbits.tle', 'ISS', '36', '28', ts, 437.55e6)
rng, ph = np.random.default_rng(1), 0.0
hiss = rng.normal(0, 5.1, (fs, 2)).astype(np.float32)
for i in range(n):
    if i == 2:                            # the note of the running pass, for the web panels' links (v1.30.0)
        os.system('cat "$HOME"/.ground-station/recording/downlink-*.json > "$HOME/note.json"')
    k = np.arange(fs) / fs
    iq = np.roll(hiss, int(rng.integers(fs)), 0)
    s = (i - 5 + k) * r
    on = (s >= 0) & (s < len(x) - 1)
    if on.any():
        f = 437.55e6 - centre + np.interp(t0 + i + k, ts, dop) + 2000 + 3500 * np.interp(s, np.arange(len(x)), x)
        p = ph + 2 * np.pi * np.cumsum(f) / fs
        ph = float(p[-1] % (2 * np.pi))
        a = (5.1 * np.sqrt(2) * 10 ** (14 / 20) * np.sqrt(12000 / fs) * on).astype(np.float32)
        iq[:, 0] += a * np.cos(p)
        iq[:, 1] += a * np.sin(p)
    sys.stdout.buffer.write(np.clip(iq + 127.5, 0, 255).astype(np.uint8).tobytes())
    sys.stdout.flush()
    time.sleep(max(0, t0 + i + 1 - time.time()))
P
chmod +x "$t/bin/rtl_sdr"
export REPO="$repo" PATH="$t/bin:$PATH" RD1_FAKE_RTLSDR="Realtek|RTL2838|00000001"
start=$(date +%s); base="ISS-$(date -u -d "@$start" +%Y%m%d-%H%M%S)"
sqlite3 "$t/db" "INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active) VALUES ('ISS', $start, $((start + 50)), 50, 1);"
"$t/dl/scripts/receive_sat.sh" ISS "$base" "$repo/scripts/dev/fixtures/orbits.tle" "$start" 50 50 Northbound E > "$t/out" 2>&1
[ -n "${SHOW_LOG:-}" ] && cat "$t/log"
python3 - "$t/note.json" "$start" <<'N' || fail "the note of the running pass"
import json, sys
n, start = json.load(open(sys.argv[1])), int(sys.argv[2])
assert (n['sat'], n['start'], n['end'], n['elev'], n['serials'], n['path']) == ('ISS', start, start + 50, 50, ['00000001'], '/passes#live'), n
N
[ -z "$(ls "$t/.ground-station/recording")" ] || fail "the note of the pass was left behind"
img=$(dirname "$(find "$t/img/amateur" -name "$base-spectrogram.png")")
grep -qE "SSTV 437.550 MHz: a signal from .* \+(1\.[7-9]|2\.[0-3]) kHz from where it was expected" "$t/log" || fail "the signal was not found where it was sent"
[ -s "$img/$base-SSTV_1.jpg" ] || fail "no picture"
[ -s "$img/$base-SSTV_2.jpg" ] && fail "two pictures from one"
for f in ch-437.550 ch-437.800 channel full; do [ -s "$img/$base-spectrogram-$f.jpg" ] || fail "no -spectrogram-$f.jpg"; done
[ -s "${img/$t\/img/$t/img/thumb}/$base-spectrogram-ch-437.550.jpg" ] || fail "no small picture of the channel"
grep -q "437.550 MHz: signal " "$t/log" || fail "the signal is not framed"
grep -q "437.800 MHz: no signal found" "$t/log" || fail "a signal on the repeater, where none was sent"
[ -z "$(find "$t/dl/tmp" "$t/audio" -name '*.cs16')" ] || fail "the samples were left behind"
grep -qE "were lost|Traceback" "$t/log" && fail "the log"
[ -n "${KEEP_OUT:-}" ] && cp "$img/$base"-*.jpg "$img/$base"-*.png "$KEEP_OUT"/
echo "SSTV pass, signal found and decoded around: ok"
