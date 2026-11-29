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
# Which RTL-SDR: the one the frequency's band uses (iss_sdr_for: with sdr_2m: meteor, 2 m goes to
# the Meteors' dongle and antenna). It must not be the one the pass itself records on. On the
# Meteors' dongle Meteor passes come first, as for every recording there: it waits for a running
# Meteor capture, ends 20 s before the next Meteor pass, and receive_meteor.sh stops it (its mark).

. "$HOME/.raspberry-lrpt.conf"
. "$LRPT_HOME/scripts/common.sh"

FILENAME_BASE=$1
EPOCH_START=$2
CAPTURE_TIME=$3
MAIN_SDR=$4
FREQ="${ISS_VOICE_FREQ}"
IMAGE_FILE_BASE="${IMAGE_OUTPUT}/${FILENAME_BASE}"
IMAGE_THUMB_BASE="${IMAGE_OUTPUT}/thumb/${FILENAME_BASE}"
RATE=16000          # audio up to 8 kHz: the hiss above the voice band tells whether a carrier is there

read -r SDR_INDEX SDR_MODE <<< "$(iss_sdr_for "$FREQ")"
if [ "$SDR_MODE" == "none" ] || [ -z "$SDR_INDEX" ]; then
  log "ISS voice not recorded: no RTL-SDR for ${FREQ} MHz" "INFO"
  exit 0
fi
if [ "$SDR_INDEX" == "$MAIN_SDR" ]; then
  log "ISS voice not recorded: ${FREQ} MHz would need RTL-SDR #${SDR_INDEX}, which records the pass itself (iss_voice needs a second one; see sdr_2m)" "INFO"
  exit 0
fi

if [ "$SDR_MODE" == "shared" ]; then
  for _ in $(seq 12); do pgrep -f "$METEOR_RUNNING" >/dev/null || break; sleep 5; done
  if pgrep -f "$METEOR_RUNNING" >/dev/null; then
    log "ISS voice not recorded: a Meteor capture is still using RTL-SDR #${SDR_INDEX}" "INFO"
    exit 0
  fi
  now=$(date +%s)
  next_meteor=$($SQLITE3 "$DB_FILE" "SELECT MIN(pass_start) FROM predict_passes WHERE is_active = 1
                 AND sat_name LIKE 'METEOR%' AND pass_end > $now AND pass_start < $((now + CAPTURE_TIME + 20));" 2>/dev/null)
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

WORK_DIR=$(work_dir "iss-voice-${FILENAME_BASE}")
MARK="${ISS_SDR_MARK}-$$"
echo "$SDR_INDEX $SDR_MODE" > "$MARK"
trap 'cd "$LRPT_HOME"; rm -rf "$WORK_DIR"; rm -f "$MARK"' EXIT
RAW="$WORK_DIR/voice.raw"

dev_args="-d $SDR_INDEX"
ppm_args=""
bias_args=""
if [ "$SDR_MODE" == "shared" ]; then
  [ -n "$METEOR_M2_3_FREQ_OFFSET" ] && [ "$METEOR_M2_3_FREQ_OFFSET" != "0" ] && ppm_args="-p $METEOR_M2_3_FREQ_OFFSET"
  [ "$METEOR_M2_3_ENABLE_BIAS_TEE" == "-T" ] && bias_args="-T"
else
  [ "$ISS_BIAS_TEE" == "true" ] && bias_args="-T"
fi
# the receiver's bandwidth: an FM voice channel (±5 kHz deviation) plus the Doppler shift, ±3.5 kHz
# on 2 m and ±10 kHz on 70 cm
SPAN=32000
is_2m "$FREQ" || SPAN=48000

start=$(date +%s)
log "Recording ISS voice ${FREQ} MHz FM on RTL-SDR #${SDR_INDEX} for ${CAPTURE_TIME} s" "INFO"
timeout "$CAPTURE_TIME" $RTL_FM -f "${FREQ}M" -M fm -s $SPAN -r $RATE -g "$ISS_SSTV_GAIN" -E dc \
  $dev_args $ppm_args $bias_args - > "$RAW" 2>> "$LRPT_LOG"
size=$(stat -c %s "$RAW" 2>/dev/null || echo 0)
if [ "$size" -lt $((RATE * 2 * 5)) ]; then
  log "ISS voice: the RTL-SDR gave no audio (${size} bytes)" "WARN"
  exit 0
fi

read -r n secs < <(nice -n 10 python3 "$IMAGE_PROC_DIR/voice_clean.py" "$RAW" $RATE "$start" "${IMAGE_FILE_BASE}-voice" \
                   --freq "$FREQ" --sat ISS 2>> "$LRPT_LOG" | tail -1)
if [ "${n:-0}" -gt 0 ] 2>/dev/null; then
  [ -f "${IMAGE_FILE_BASE}-voice.png" ] &&
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-voice.png" "${IMAGE_THUMB_BASE}-voice.png" >> "$LRPT_LOG" 2>&1
  log "ISS voice heard: ${n} stretch(es), ${secs} s, noise-filtered and kept" "INFO"
else
  log "ISS voice: nobody talking in this pass" "INFO"
fi
exit 0
