#!/bin/bash
#
# Purpose: Record the ISS's FM voice downlink (iss_voice_frequency, 145.800 MHz) during an ISS pass,
#          alongside the pass's own recording (SSTV or APRS) on a second RTL-SDR, and keep only the
#          stretches with someone talking, noise-filtered (image_processors/voice_clean.py).
#          Started by receive_iss.sh (iss_voice: true), which waits for it before it decides what
#          the pass keeps:
#
#   iss_voice.sh FILENAME_BASE EPOCH_START CAPTURE_TIME MAIN_SDR_INDEX
#
# Writes $IMAGE_OUTPUT/<base>-voice.m4a (cleaned), -voice-raw.m4a (the same stretches unfiltered,
# to compare), -voice.json (the stretches) and -voice.png (+ its thumbnail) when there was voice;
# nothing otherwise.
#
# Like the pass itself (receive_iss.sh), it records the whole band the dongle sees when rtl_sdr and
# scipy are there (v2.6.0): iq_fm.py demodulates the voice channel and keeps the spectra, so the
# Passes page's ISS panel shows this band live too (iss-live-voice-info.json + iss-live-voice.json,
# gone when this script ends) and the pass gets a 2 m spectrogram (<base>-spectrogram-2m.png, with
# -spectrogram-2m-full.jpg and -spectrogram-2m-channel.jpg). Without them: rtl_fm, audio only.
#
# Which RTL-SDR: the one the frequency's band uses (iss_sdr_for: with sdr_2m: meteor, 2 m goes to
# the Meteors' dongle and antenna). It must not be the one the pass itself records on. On the
# Meteors' dongle Meteor passes come first, as for every recording there: it waits for a running
# Meteor capture, ends 20 s before the next Meteor pass, and receive_meteor.sh stops it (its mark).
#
# v2.23.0: the 2 m band of every ISS pass, not only its voice: the same recording is decoded for
# SSTV (145.800, the 2 m SSTV events' frequency) and APRS (145.825, ISS_APRS_2M, from the whole-band
# recording). The pictures and packets go to $DOWNLINK_HOME/tmp/iss-2m-<base>/ (sstv.jsonl with
# sstv_decode.py's lines, aprs.csv and direwolf.out), which receive_iss.sh adds to the pass's own
# after it has waited for this script. The voice is kept only with iss_voice: true.

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

FILENAME_BASE=$1
EPOCH_START=$2
CAPTURE_TIME=$3
MAIN_SDR=$4
FREQ="${ISS_VOICE_FREQ}"
PASS_REL=$(pass_rel "$FILENAME_BASE")
IMAGE_FILE_BASE="${IMAGE_OUTPUT}/${PASS_REL}"
IMAGE_THUMB_BASE="${IMAGE_OUTPUT}/thumb/${PASS_REL}"
pass_dirs "$PASS_REL"
RATE=16000          # rtl_fm: audio up to 8 kHz: the hiss above the voice band tells whether a carrier is there

read -r SDR_INDEX SDR_MODE <<< "$(iss_sdr_for "$FREQ")"
if [ "$SDR_MODE" == "none" ] || [ -z "$SDR_INDEX" ]; then
  log "ISS voice not recorded: no RTL-SDR for ${FREQ} MHz" "INFO"
  exit 0
fi
GAIN_DB=$(sat_gain ISS-VOICE "$FREQ" "$SDR_INDEX")   # sat_gains ISS-VOICE=, the dongle's sdr_gains, the band's (2m), else iss_sstv_gain
HANDOFF="$DOWNLINK_HOME/tmp/iss-2m-${FILENAME_BASE}"
rm -rf "$HANDOFF"; mkdir -p "$HANDOFF"
if [ "$SDR_INDEX" == "$MAIN_SDR" ]; then
  log "ISS voice not recorded: ${FREQ} MHz would need RTL-SDR #${SDR_INDEX}, which records the pass itself (iss_voice needs a second one; see sdr_2m)" "INFO"
  exit 0
fi

if [ "$SDR_MODE" == "shared" ]; then
  for _ in $(seq 12); do meteor_sdr_busy || break; sleep 5; done
  if meteor_sdr_busy; then
    log "ISS voice not recorded: a Meteor capture is still using RTL-SDR #${SDR_INDEX}" "INFO"
    exit 0
  fi
  now=$(date +%s)
  next_meteor=$(satwx_next_meteor)      # Raspberry-SatWX's next Meteor pass on this dongle
  [ -n "$next_meteor" ] && [ "$next_meteor" -ge $((now + CAPTURE_TIME + 20)) ] && next_meteor=""
  if [ -n "$next_meteor" ]; then
    left=$(( next_meteor - now - 20 ))
    if [ "$left" -lt 60 ]; then
      log "ISS voice not recorded: a Meteor pass starts at $(date -d "@$next_meteor" +%H:%M:%S)" "INFO"
      exit 0
    fi
    [ "$left" -lt "$CAPTURE_TIME" ] && { log "ISS voice recording cut to ${left} s: a Meteor pass starts at $(date -d "@$next_meteor" +%H:%M:%S)" "INFO"; CAPTURE_TIME=$left; }
  fi
  band_scan_yield meteor
else
  band_scan_yield iss
fi
sdr_wait_free "$SDR_INDEX" "ISS 2 m band" || { log "ISS 2 m band not recorded: RTL-SDR #${SDR_INDEX} is in use by another program" "WARN"; exit 0; }

WORK_DIR=$(work_dir "iss-voice-${FILENAME_BASE}")
MARK="${ISS_SDR_MARK}-$$"
echo "$SDR_INDEX $SDR_MODE" > "$MARK"
[ "$SDR_MODE" == "shared" ] && shared_hold "$SDR_INDEX"   # Raspberry-SatWX stops it for a Meteor pass
trap 'cd "$DOWNLINK_HOME"; rm -rf "$WORK_DIR"; rm -f "$MARK" "$SHARED_DIR/holds/$$"' EXIT
RAW="$WORK_DIR/voice.raw"

dev_args="-d $SDR_INDEX"
ppm_args=""
bias_args=""
if [ "$SDR_MODE" == "shared" ]; then
  :   # Raspberry-SatWX's dongle: its own settings (ppm, bias tee) are Raspberry-SatWX's
else
  [ "$ISS_BIAS_TEE" == "true" ] && bias_args="-T"
fi
# the receiver's bandwidth: an FM voice channel (±5 kHz deviation) plus the Doppler shift, ±3.5 kHz
# on 2 m and ±10 kHz on 70 cm
SPAN=32000
is_2m "$FREQ" || SPAN=48000

WIDE=false
if command -v rtl_sdr >/dev/null && python3 -c 'import scipy' 2>/dev/null; then
  WIDE=true
  RATE=22050        # iq_fm.py's audio
fi
SPEC_NPZ="$WORK_DIR/voice-spectrum.npz"
LIVE_INFO="${STATUS_DIR}/iss-live-voice-info.json"
LIVE_SPEC="${STATUS_DIR}/iss-live-voice.json"
start=$(date +%s)
# remove the live files only while they are still this recording's
drop_live() {
  grep -q "\"start\": ${start}[,}]" "$LIVE_INFO" 2>/dev/null && rm -f "$LIVE_INFO" "$LIVE_SPEC"
  return 0
}
trap 'cd "$DOWNLINK_HOME"; rm -rf "$WORK_DIR"; rm -f "$MARK" "$SHARED_DIR/holds/$$"; drop_live' EXIT

if [ "$WIDE" == "true" ]; then
  target=$(awk -v f="$FREQ" 'BEGIN { printf "%.0f", f * 1e6 }')
  center=$((target - 264600))                          # the voice frequency 264.6 kHz above centre
  # the live panel's second band: times, frequency and the expected Doppler every 5 s
  APRS_ARGS=""
  if [ "${ISS_APRS:-false}" == "true" ]; then
    APRS_ARGS="--extra $(awk -v f="$ISS_APRS_2M" 'BEGIN { printf "%.0f", f * 1e6 }'):$WORK_DIR/aprs2m.raw"
  fi
  python3 - "$TLE_FILE" "$LAT" "$LON" "$start" "$CAPTURE_TIME" "$FREQ" "$center" "$$" "$LIVE_INFO" "$IMAGE_PROC_DIR" \
      "Voice · SSTV$([ -n "$APRS_ARGS" ] && echo " · APRS")" <<'PY' 2>> "$DOWNLINK_LOG"
import json, os, sys
tle, lat, lon, start, cap, mhz, center, pid, out, proc, mode = sys.argv[1:]
sys.path.insert(0, proc)
import spectrogram
start, cap, target = int(start), int(cap), float(mhz) * 1e6
times = list(range(start, start + cap + 1, 5))
dop = spectrogram.doppler(tle, 'ISS', lat, lon, times, target)
info = {'band': '2m', 'mode': mode, 'start': start, 'end': start + cap, 'frequency': float(mhz),
        'center_hz': int(center), 'rate': 2381400, 'zoom_span': 44100, 'pid': int(pid),
        'doppler': [[t, round(float(d))] for t, d in zip(times, dop)] if dop is not None else []}
json.dump(info, open(out + '.tmp', 'w'))
os.replace(out + '.tmp', out)
PY
  log "Recording the ISS's 2 m band on RTL-SDR #${SDR_INDEX} for ${CAPTURE_TIME} s: ${FREQ} MHz voice and SSTV$([ -n "$APRS_ARGS" ] && echo ", ${ISS_APRS_2M} MHz APRS") (whole band, gain ${GAIN_DB} dB, live on the Passes page)" "INFO"
  timeout $((CAPTURE_TIME + 10)) rtl_sdr -s 2381400 -f "$center" -g "$GAIN_DB" \
    -n $((2381400 * CAPTURE_TIME)) $dev_args $ppm_args $bias_args - 2>> "$DOWNLINK_LOG" |
    python3 "$IMAGE_PROC_DIR/iq_fm.py" "$SPEC_NPZ" "$center" "$target" "$LIVE_SPEC" $APRS_ARGS > "$RAW" 2>> "$DOWNLINK_LOG"
  drop_live
  # the 2 m band's spectrogram for the pass's page (kept whatever was heard)
  if [ -s "$SPEC_NPZ" ] && nice -n 10 python3 "$IMAGE_PROC_DIR/spectrogram.py" render-iq "$SPEC_NPZ" \
       "${IMAGE_FILE_BASE}-spectrogram-2m.png" ISS "$TLE_FILE" "$LAT" "$LON" "$ISS_SSTV_MIN_ELEV" "2 m: voice · SSTV · APRS" >> "$DOWNLINK_LOG" 2>&1; then
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-spectrogram-2m.png" "${IMAGE_THUMB_BASE}-spectrogram-2m.png" >> "$DOWNLINK_LOG" 2>&1
    [ -f "${IMAGE_FILE_BASE}-spectrogram-2m-full.jpg" ] && $CONVERT "${IMAGE_FILE_BASE}-spectrogram-2m-full.jpg" -resize '300x220!' -strip -interlace Line \
      "${IMAGE_THUMB_BASE}-spectrogram-2m-full.jpg" >> "$DOWNLINK_LOG" 2>&1
    [ -f "${IMAGE_FILE_BASE}-spectrogram-2m-channel.jpg" ] && $CONVERT "${IMAGE_FILE_BASE}-spectrogram-2m-channel.jpg" -thumbnail 300x -strip -interlace Line \
      "${IMAGE_THUMB_BASE}-spectrogram-2m-channel.jpg" >> "$DOWNLINK_LOG" 2>&1
    log "Spectrogram of the 2 m band saved" "INFO"
  fi
else
  log "Recording ISS voice ${FREQ} MHz FM on RTL-SDR #${SDR_INDEX} for ${CAPTURE_TIME} s" "INFO"
  timeout "$CAPTURE_TIME" $RTL_FM -f "${FREQ}M" -M fm -s $SPAN -r $RATE -g "$GAIN_DB" -E dc \
    $dev_args $ppm_args $bias_args - > "$RAW" 2>> "$DOWNLINK_LOG"
fi
size=$(stat -c %s "$RAW" 2>/dev/null || echo 0)
if [ "$size" -lt $((RATE * 2 * 5)) ]; then
  log "ISS voice: the RTL-SDR gave no audio (${size} bytes)" "WARN"
  exit 0
fi

# SSTV on 145.800 (the 2 m events' frequency): pictures handed to receive_iss.sh
log "ISS 2 m: decoding SSTV" "INFO"
nice -n 10 python3 "$IMAGE_PROC_DIR/sstv_decode.py" "$RAW" "$HANDOFF/sstv" --rate $RATE > "$HANDOFF/sstv.jsonl" 2>> "$DOWNLINK_LOG"
# APRS on 145.825, from the whole-band recording
if [ -s "$WORK_DIR/aprs2m.raw" ]; then
  printf 'ADEVICE stdin null\nCHANNEL 0\nMODEM 1200\n' > "$WORK_DIR/direwolf.conf"
  direwolf -c "$WORK_DIR/direwolf.conf" -r 22050 -b 16 -n 1 -t 0 -a 0 -q hd -L "$HANDOFF/aprs.csv" - \
    < "$WORK_DIR/aprs2m.raw" > "$HANDOFF/direwolf.out" 2>&1
  log "ISS 2 m APRS (${ISS_APRS_2M} MHz): $(grep -c '^\[' "$HANDOFF/direwolf.out" 2>/dev/null) packet(s)" "INFO"
fi
if [ "${ISS_VOICE:-false}" != "true" ]; then
  exit 0
fi

read -r n secs nv < <(nice -n 10 python3 "$IMAGE_PROC_DIR/voice_clean.py" "$RAW" $RATE "$start" "${IMAGE_FILE_BASE}-voice" \
                   --freq "$FREQ" --sat ISS 2>> "$DOWNLINK_LOG" | tail -1)
if [ "${n:-0}" -gt 0 ] 2>/dev/null; then
  [ -f "${IMAGE_FILE_BASE}-voice.png" ] &&
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-voice.png" "${IMAGE_THUMB_BASE}-voice.png" >> "$DOWNLINK_LOG" 2>&1
  log "ISS voice heard: ${n} stretch(es) kept, ${secs} s (${nv:-0} with speech, noise-filtered; the others as heard)" "INFO"
else
  log "ISS voice: no signal on 145.800 in this pass" "INFO"
fi
exit 0
