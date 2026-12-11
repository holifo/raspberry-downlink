#!/bin/bash
#
# Purpose: Record an ISS pass on iss_sstv_frequency (437.550 or 145.800 MHz FM) and decode the SSTV
#          pictures (Robot 36, PD120, …) the ISS sends
#          during ARISS events (iss_sstv in settings.yml). Scheduled like the Meteor passes
#          (schedule_captures.sh), with the same arguments:
#
#   1. satellite name ("ISS")   2. file name base   3. TLE file   4. start (epoch)
#   5. capture time (s)         6. max elevation    7. direction  8. side of pass
#
# A pass with no pictures (most of the year) leaves nothing behind: its scheduled row is
# removed, so the site doesn't list it as a missed pass.
#
# APRS (iss_aprs): outside an SSTV event's dates (iss_sstv_dates; every pass when it is empty)
# it records the ISS's APRS digipeater (iss_aprs_frequency) instead and decodes it live with direwolf.
# The packets go to $STATUS_DIR/aprs-live.csv while the pass lasts (the Satellites map shows
# them), then to the pass's -aprs.json and -aprs-map.png (sat_type 4).
#
# The other amateur satellites (ham_sats, scripts/tools/ham_sats.py) record with this script too,
# on the same RTL-SDR, with their own frequencies: SSTV (sat_type 3) or APRS (sat_type 4) as
# ham_sats.py says for the pass's day, and since v2.12.0 their FM voice repeaters and pictures
# sent as data (SSDV, file transfers: digital_decode.py), the main downlink and every other one
# that fits in the recorded band at once (ham_sats.py plan). A pass with nothing decoded keeps its
# spectrogram (v1.57.0).

TIMER_START=$(date '+%s')

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

export SAT_NAME=$1
export FILENAME_BASE=$2
export TLE_FILE=$3
export EPOCH_START=$4
export CAPTURE_TIME=$5
export SAT_MAX_ELEVATION=$6
export PASS_DIRECTION=$7
export PASS_SIDE=$8

PASS_REL=$(pass_rel "$FILENAME_BASE")          # amateur/<SAT>/<date>/<base> (v2.8.0)
IMAGE_FILE_BASE="${IMAGE_OUTPUT}/${PASS_REL}"
IMAGE_THUMB_BASE="${IMAGE_OUTPUT}/thumb/${PASS_REL}"
pass_dirs "$PASS_REL"
SAT_AUDIO_DIR="${AMATEUR_AUDIO_OUTPUT}/${FILENAME_BASE%-*-*}"   # e.g. /srv/audio/amateur/ISS
AUDIO_FILE_BASE="${SAT_AUDIO_DIR}/${FILENAME_BASE}"
RATE=11025

# the ISS, or another amateur satellite: its frequencies and what this pass records
HAM=false
SSTV_FREQ="$ISS_FREQ"
APRS_FREQ="$ISS_APRS_FREQ"
LABEL="ISS"
if [ "$SAT_NAME" != "ISS" ]; then
  HAM=true
  LABEL="$SAT_NAME"
  HAM_MODE=$(python3 "$SCRIPTS_DIR/tools/ham_sats.py" mode "$SAT_NAME" "$EPOCH_START" "$HAM_SATS" 2>/dev/null)
  SSTV_FREQ=$(python3 "$SCRIPTS_DIR/tools/ham_sats.py" freq "$SAT_NAME" sstv 2>/dev/null)
  APRS_FREQ=$(python3 "$SCRIPTS_DIR/tools/ham_sats.py" freq "$SAT_NAME" aprs 2>/dev/null)
  # the pass's main downlink and the others recorded with it: "kind mhz proto satyaml" a line,
  # the main one first (v2.12.0)
  HAM_PLAN=$(python3 "$SCRIPTS_DIR/tools/ham_sats.py" plan "$SAT_NAME" "$EPOCH_START" "$HAM_SATS" 2>/dev/null |
             python3 -c 'import json, sys
p = json.load(sys.stdin)
for d in ([p["main"]] if p["main"] else []) + p["extras"]:
    print(d["kind"], "%.3f" % d["mhz"], d.get("proto") or "-", d.get("grsat") or "-")' 2>/dev/null)
  if [ -z "$HAM_MODE" ] || [ "$HAM_MODE" == "skip" ]; then
    log "${LABEL} pass skipped: ham_sats no longer asks for it" "INFO"
    $SQLITE3 "$DB_FILE" "DELETE FROM predict_passes WHERE pass_start = $EPOCH_START AND sat_name = '$SAT_NAME';" >> "$DOWNLINK_LOG" 2>&1
    exit 0
  fi
fi
# pass_skipped REASON: a pass that could not be recorded keeps its row with the reason, which the
# Passes page shows on its ✗ (fail_text in Passes/index.html)
pass_skipped() {
  $SQLITE3 "$DB_FILE" "UPDATE predict_passes SET fail_reason = '$1', is_active = 0 WHERE pass_start = $EPOCH_START AND sat_name = '$SAT_NAME';" >> "$DOWNLINK_LOG" 2>&1
}
# forget_pass: a pass with nothing to show leaves nothing behind (its row and any files)
forget_pass() {
  $SQLITE3 "$DB_FILE" "DELETE FROM predict_passes WHERE pass_start = $EPOCH_START AND sat_name = '$SAT_NAME';" >> "$DOWNLINK_LOG" 2>&1
  rm -f "${IMAGE_FILE_BASE}"-* "${IMAGE_THUMB_BASE}"-*
}

# SSTV during an event, APRS the rest of the time (iss_aprs); another satellite: as ham_sats says
mode=sstv
if [ "$HAM" == "true" ]; then
  mode=$HAM_MODE
elif [ "${ISS_APRS}" == "true" ]; then
  read -r ev_from ev_to <<< "${ISS_SSTV_DATES}"
  pass_day=$(date -d "@$EPOCH_START" +%F)
  if [ -z "$ev_from" ] || [[ "$pass_day" < "$ev_from" || "$pass_day" > "$ev_to" ]]; then mode=aprs; fi
fi
# v2.23.0: an ISS pass with the whole-band recording (rtl_sdr and scipy) takes all its downlinks at
# once on both bands, whatever the date: on 70 cm (this script) SSTV 437.550, APRS 437.825 and the
# cross-band repeater 437.800; on 2 m (iss_voice.sh, on the 2 m dongle) voice and SSTV 145.800 and
# APRS 145.825. The recording is tuned for APRS (its audio decoded live, as before), SSTV and the
# repeater are channels of the same recording.
if [ "$SAT_NAME" == "ISS" ] && command -v rtl_sdr >/dev/null && python3 -c 'import scipy' 2>/dev/null; then
  mode=all
  APRS_FREQ=$ISS_APRS_70
  SSTV_FREQ=$ISS_SSTV_70
fi
REC_FREQ=$SSTV_FREQ
[ "$mode" == "aprs" ] || [ "$mode" == "all" ] && REC_FREQ=$APRS_FREQ
[ "$mode" == "voice" ] || [ "$mode" == "digital" ] && REC_FREQ=$(head -1 <<< "$HAM_PLAN" | cut -d' ' -f2)

# which RTL-SDR (iss_sdr_device; sdr_2m sends 2 m to the Meteors' one): the ISS's own dongle
# records alongside the Meteors; the Meteors' one (a station with one RTL-SDR, or a 2 m pass with
# sdr_2m: meteor) is shared, and then Meteor passes come first
read -r SDR_INDEX SDR_MODE <<< "$(iss_sdr_for "$REC_FREQ")"
GAIN_DB=$(sat_gain "$SAT_NAME" "$REC_FREQ" "$SDR_INDEX")   # sat_gains entry, the dongle's sdr_gains, its band's, else iss_sstv_gain
if [ "$SDR_MODE" == "none" ]; then
  log "${LABEL} pass skipped: no RTL-SDR found (it records with rtl_fm)" "WARN"
  pass_skipped no_sdr
  exit 0
fi
log "${LABEL} records on RTL-SDR #${SDR_INDEX} ($([ "$SDR_MODE" == dedicated ] && echo "its own, alongside the Meteors" || echo "shared with the Meteors, which come first"))" "INFO"

if [ "$SDR_MODE" == "shared" ]; then
  # a Meteor pass that is still being decoded keeps the SDR busy: wait up to a minute, then give up
  for _ in $(seq 12); do meteor_sdr_busy || break; sleep 5; done
  if meteor_sdr_busy; then
    log "${LABEL} pass skipped: a Meteor capture is still using the SDR" "WARN"
    pass_skipped sdr_busy
    exit 0
  fi

  # Meteor has priority: stop recording 20 s before the next scheduled Meteor pass starts
  now=$(date +%s)
  next_meteor=$(satwx_next_meteor)      # Raspberry-SatWX's next Meteor pass on this dongle
  [ -n "$next_meteor" ] && [ "$next_meteor" -ge $((now + CAPTURE_TIME + 20)) ] && next_meteor=""
  if [ -n "$next_meteor" ]; then
    left=$(( next_meteor - now - 20 ))
    if [ "$left" -lt 60 ]; then
      log "${LABEL} pass skipped: a Meteor pass starts at $(date -d "@$next_meteor" +%H:%M:%S)" "INFO"
      $SQLITE3 "$DB_FILE" "DELETE FROM predict_passes WHERE pass_start = $EPOCH_START AND sat_name = '$SAT_NAME';" >> "$DOWNLINK_LOG" 2>&1
      exit 0
    fi
    [ "$left" -lt "$CAPTURE_TIME" ] && { log "${LABEL} recording cut to ${left} s: a Meteor pass starts at $(date -d "@$next_meteor" +%H:%M:%S)" "INFO"; CAPTURE_TIME=$left; }
  fi
fi

# a band scan (Admin > Band scan) on this dongle stops
if [ "$SDR_MODE" == "shared" ]; then band_scan_yield meteor; else band_scan_yield iss; fi
# another program holding the dongle (v2.23.3: the owner's UMKA-1 pass of 10/12 recorded 0 s,
# "usb_claim_interface error -6"): wait for it to let go, and say who it was
if ! sdr_wait_free "$SDR_INDEX" "$LABEL"; then
  log "${LABEL} pass skipped: its RTL-SDR #${SDR_INDEX} is in use by another program (see above)" "WARN"
  pass_skipped sdr_busy
  exit 0
fi
WORK_DIR=$(work_dir "iss-${FILENAME_BASE}")
trap 'cd "$DOWNLINK_HOME"; rm -rf "$WORK_DIR"; rm -f "$MARK" "$SHARED_DIR/holds/$$"' EXIT
# Raspberry-SatWX's Meteor pass stops a shared recording only (holds/<pid>). One mark per recording: a 2 m pass on the
# Meteors' dongle (sdr_2m) can run alongside a 70 cm one on the ISS's.
MARK="${ISS_SDR_MARK}-$$"
echo "$SDR_INDEX $SDR_MODE" > "$MARK"
[ "$SDR_MODE" == "shared" ] && shared_hold "$SDR_INDEX"   # Raspberry-SatWX stops it for a Meteor pass
RAW="$WORK_DIR/pass.raw"

# rtl_fm options: the chosen dongle with the ISS gain; a shared dongle keeps the Meteors' ppm and
# bias tee, the ISS's own one uses iss_bias_tee
dev_args="-d $SDR_INDEX"
ppm_args=""
bias_args=""
if [ "$SDR_MODE" == "shared" ]; then
  :   # Raspberry-SatWX's dongle: its own settings (ppm, bias tee) are Raspberry-SatWX's
else
  [ "$ISS_BIAS_TEE" == "true" ] && bias_args="-T"
fi

# Every pass records the whole band the dongle sees (2.38 MS/s) with rtl_sdr: iq_fm.py demodulates
# the satellite's frequency on the way (audio at 22 050 Hz) and keeps a spectrum a second for the
# pass's spectrogram and the live panel. On the Meteors' dongle (a 2 m satellite with sdr_2m, or
# one RTL-SDR for everything) too since v1.55.0: receive_meteor.sh stops rtl_sdr there like it
# stopped rtl_fm. Without rtl_sdr or scipy it falls back to the plain rtl_fm recording.
WIDE=false
SPEC_NPZ="$WORK_DIR/iss-spectrum.npz"
if command -v rtl_sdr >/dev/null && python3 -c 'import scipy' 2>/dev/null; then
  WIDE=true
  RATE=22050
fi
# the Passes page's live panel (PassesController::issliveAction, assets/js/iss_live.js):
# iss-live-info.json (mode, times, frequencies, the expected Doppler every 5 s, this script's pid
# and its spectra file) from here, iss-live-<pid>.json (the spectra, once a second) from iq_fm.py;
# both go when the script ends. Two passes at once (a 2 m one on the Meteors' dongle and a 70 cm
# one on the ISS's): the panel shows the one that started first, the ISS always.
ISS_LIVE="${STATUS_DIR}/iss-live-$$.json"
ISS_LIVE_INFO="${STATUS_DIR}/iss-live-info.json"
LIVE_START=""
LIVE_SPECTRA=true
if [ "$WIDE" != "true" ]; then        # rtl_fm: no spectra; the map, APRS list and SSTV picture still
  ISS_LIVE=""
  LIVE_SPECTRA=false
fi
other_pid=$(sed -n 's/.*"pid": *\([0-9]*\).*/\1/p' "$ISS_LIVE_INFO" 2>/dev/null)
other_end=$(sed -n 's/.*"end": *\([0-9]*\).*/\1/p' "$ISS_LIVE_INFO" 2>/dev/null)
# v2.23.0: only while the other pass is still recording: a pass that has finished recording but is
# still decoding kept the panel before, so a satellite starting meanwhile showed up as that pass
# (often the ISS) for minutes
if [ "$SAT_NAME" != "ISS" ] && [ -n "$other_pid" ] && [ "$other_pid" != "$$" ] && kill -0 "$other_pid" 2>/dev/null &&
   [ -n "$other_end" ] && [ "$other_end" -ge "$(date +%s)" ]; then
  ISS_LIVE="" ISS_LIVE_INFO=""        # another pass has the panel
fi
iss_live_info() {     # MODE MHZ
  [ -n "$ISS_LIVE_INFO" ] || return 0
  LIVE_START=$(date +%s)
  python3 - "$1" "$2" "$TLE_FILE" "$SAT_NAME" "$LAT" "$LON" "$LIVE_START" "$CAPTURE_TIME" "$SAT_MAX_ELEVATION" \
      "$ISS_LIVE_INFO" "$IMAGE_PROC_DIR" "$(python3 "$SCRIPTS_DIR/tools/ham_sats.py" sstv_mode "$SAT_NAME" 2>/dev/null)" \
      "$LIVE_SPECTRA" "$$" "$(basename "${ISS_LIVE:-none}")" <<'PY' 2>> "$DOWNLINK_LOG"
import json, os, sys
mode, mhz, tle, sat, lat, lon, start, cap, maxel, out, proc, sstv_mode, spectra, pid, live_file = sys.argv[1:]
sys.path.insert(0, proc)
import spectrogram
start, cap, target = int(start), int(cap), float(mhz) * 1e6
times = list(range(start, start + cap + 1, 5))
dop = spectrogram.doppler(tle, sat, lat, lon, times, target)
info = {'sat': sat, 'sstv_mode': sstv_mode, 'mode': mode, 'start': start, 'end': start + cap, 'frequency': float(mhz), 'max_elev': maxel,
        'center_hz': target - 264600, 'rate': 2381400, 'zoom_span': 44100, 'spectra': spectra == 'true', 'pid': int(pid), 'live_file': live_file,
        'doppler': [[t, round(float(d))] for t, d in zip(times, dop)] if dop is not None else []}
json.dump(info, open(out + '.tmp', 'w'))
os.replace(out + '.tmp', out)
PY
}
# remove the panel's files only while they are still this pass's (a wide recording that started
# on the other dongle meanwhile has written its own)
drop_live() {
  rm -f "${STATUS_DIR}/iss-live-$$.json"           # iq_fm.py's spectra: this pass's own file
  [ -n "$ISS_LIVE_INFO" ] && [ -n "$LIVE_START" ] || return 0
  if grep -q "\"start\": ${LIVE_START}[,}]" "$ISS_LIVE_INFO" 2>/dev/null; then
    rm -f "$ISS_LIVE_INFO" "$ISS_LIVE" $ISS_LIVE_SSTV
  fi
}
# live_sstv.sh's picture of an SSTV pass (iss-live-sstv.jpg/.json), for the same panel
ISS_LIVE_SSTV="${STATUS_DIR}/iss-live-sstv.jpg ${STATUS_DIR}/iss-live-sstv.json"
[ -n "$ISS_LIVE_INFO" ] || ISS_LIVE_SSTV=""
live_sstv_pid=""
trap '[ -n "$live_sstv_pid" ] && kill "$live_sstv_pid" 2>/dev/null; [ -n "$voice_pid" ] && kill "$voice_pid" 2>/dev/null; cd "$DOWNLINK_HOME"; rm -rf "$WORK_DIR"; rm -f "$MARK" "$SHARED_DIR/holds/$$"; drop_live' EXIT

# iss_audio MHZ RATE: FM audio of the pass on stdout (signed 16-bit mono)
iss_audio() {
  local mhz=$1 rate=$2
  if [ "$WIDE" == "true" ]; then
    local target center
    target=$(awk -v f="$mhz" 'BEGIN { printf "%.0f", f * 1e6 }')
    center=$((target - 264600))                          # the ISS frequency 264.6 kHz above centre
    timeout $((CAPTURE_TIME + 10)) rtl_sdr -s 2381400 -f "$center" -g "$GAIN_DB" \
      -n $((2381400 * CAPTURE_TIME)) $dev_args $ppm_args $bias_args - 2>> "$DOWNLINK_LOG" |
      python3 "$IMAGE_PROC_DIR/iq_fm.py" "$SPEC_NPZ" "$center" "$target" "$ISS_LIVE" $REP_ARGS $EXTRA_ARGS 2>> "$DOWNLINK_LOG"
  else
    # rtl_fm prints "Tuned to" a frequency 252 kHz higher: it tunes the dongle to one side (a
    # quarter of its 1.008 MS/s) to keep the DC spike off the signal, and still listens on $mhz
    log "rtl_fm listens on ${mhz} MHz (its \"Tuned to\" line shows $(awk -v f="$mhz" 'BEGIN { printf "%.3f", f + 0.252 }') MHz: the dongle is tuned 252 kHz to the side, away from its DC spike)" "INFO" > /dev/null   # stdout is the audio
    timeout "$CAPTURE_TIME" $RTL_FM -f "${mhz}M" -M fm -s 48000 -r "$rate" -g "$GAIN_DB" -E dc \
      $dev_args $ppm_args $bias_args - 2>> "$DOWNLINK_LOG"
  fi
}
# nothing_recorded BYTES (v2.23.3): a recording that came back empty (the RTL-SDR could not be
# opened, or stopped at once) is a pass not recorded, shown with its reason, not decoded
nothing_recorded() {
  [ "${1:-0}" -gt 1000 ] && return 0
  local why=""
  grep -q "usb_claim_interface error" <(tail -c 20000 "$DOWNLINK_LOG" 2>/dev/null) && why=" (it was in use by another program)"
  log "${LABEL}: nothing was recorded: RTL-SDR #${SDR_INDEX} could not be opened${why}" "WARN"
  pass_skipped sdr_busy
  exit 0
}
# iss_spectrogram MODE: draw the pass's spectrogram (wide recording only); sets has_spectrogram
has_spectrogram=0
iss_spectrogram() {
  [ -s "$SPEC_NPZ" ] || return 1
  python3 "$IMAGE_PROC_DIR/spectrogram.py" render-iq "$SPEC_NPZ" "${IMAGE_FILE_BASE}-spectrogram.png" \
    "$SAT_NAME" "$TLE_FILE" "$LAT" "$LON" "$ISS_SSTV_MIN_ELEV" "$1" >> "$DOWNLINK_LOG" 2>&1 || return 1
  "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-spectrogram.png" "${IMAGE_THUMB_BASE}-spectrogram.png" >> "$DOWNLINK_LOG" 2>&1
  spectro_thumbs "${IMAGE_FILE_BASE}" "${IMAGE_THUMB_BASE}"
  has_spectrogram=1
  log "Spectrogram of the whole band saved (with full-resolution pictures)" "INFO"
}

# The ISS's voice (iss_voice) on a second RTL-SDR, at the same time: iss_voice.sh keeps only the
# stretches with someone talking, noise-filtered. Waited for (voice_wait) before the pass decides
# what it keeps: a pass with voice stays on the site even when nothing else was decoded.
voice_pid=""
VOICE=0
if [ "$SAT_NAME" == "ISS" ] && { [ "${ISS_VOICE:-false}" == "true" ] || [ "$mode" == "all" ]; }; then
  "$DOWNLINK_HOME/scripts/iss_voice.sh" "$FILENAME_BASE" "$EPOCH_START" "$CAPTURE_TIME" "$SDR_INDEX" > /dev/null 2>> "$DOWNLINK_LOG" &
  voice_pid=$!
fi
# The cross-band repeater (iss_repeater_frequency, 437.800: radio amateurs talking through the ISS)
# needs no dongle of its own: the whole-band recording (WIDE) has it, and iq_fm.py demodulates it
# into REP_RAW beside the pass's own frequency; repeater_clean keeps the talking, like iss_voice.sh.
REP_RAW="$WORK_DIR/repeater.raw"
REP_ARGS=""
REC_START=$(date +%s)
if [ "$SAT_NAME" == "ISS" ] && [ "${ISS_VOICE:-false}" == "true" ] && [ "$WIDE" == "true" ] &&
   awk -v f="${ISS_REPEATER_FREQ:-0}" 'BEGIN { exit !(f > 0) }'; then
  REP_ARGS="--extra $(awk -v f="$ISS_REPEATER_FREQ" 'BEGIN { printf "%.0f", f * 1e6 }'):$REP_RAW"
  log "The ISS's cross-band repeater (${ISS_REPEATER_FREQ} MHz) is taken from the same recording" "INFO"
fi
# The satellite's other downlinks in the band (ham_sats.py plan, v2.12.0): FM voice as audio
# (--extra, noise-filtered after the pass like the ISS's voice) and pictures sent as data as
# complex samples (--iq, decoded after the pass by digital_decode.py). Only from the whole-band
# recording; a main downlink that is voice or data is taken the same way.
EXTRA_ARGS=""
EXTRA_LIST=()          # "kind file mhz proto satyaml"
DOPPLER_JSON="$WORK_DIR/doppler.json"
if [ "$HAM" == "true" ] && [ -n "$HAM_PLAN" ]; then
  i=0
  while read -r kind mhz proto grsat; do
    i=$((i + 1))
    [ "$i" -eq 1 ] && [ "$kind" != "voice" ] && [ "$kind" != "digital" ] && continue   # the main one: stdout
    [ "$i" -eq 1 ] && [ "$kind" == "voice" ] && continue                               # stdout is its audio
    if [ "$WIDE" != "true" ]; then
      log "${LABEL}: its ${kind} downlink on ${mhz} MHz needs the whole-band recording (rtl_sdr and scipy), left out" "WARN"
      continue
    fi
    if [ "$kind" == "digital" ] && [ "$proto" != "genesis" ] && ! command -v gr_satellites > /dev/null; then
      log "${LABEL}: its pictures on ${mhz} MHz (${proto}) need gr-satellites (ham_digital: true and the install), left out" "INFO"
      continue
    fi
    hz=$(awk -v f="$mhz" 'BEGIN { printf "%.0f", f * 1e6 }')
    if [ "$kind" == "voice" ]; then
      f="$WORK_DIR/x${i}-voice.raw"
      EXTRA_ARGS="$EXTRA_ARGS --extra ${hz}:${f}"
    elif [ "$kind" == "digital" ]; then
      f="$WORK_DIR/x${i}-iq.cs16"
      EXTRA_ARGS="$EXTRA_ARGS --iq ${hz}:${f}"
    else
      continue
    fi
    EXTRA_LIST+=("$kind $f $mhz $proto $grsat")
    log "${LABEL}: ${kind} on ${mhz} MHz recorded in the same pass$([ "$kind" == digital ] && echo " (${proto}, decoded after the pass)")" "INFO"
  done <<< "$HAM_PLAN"
  if [ -n "$EXTRA_ARGS" ]; then
    # the Doppler shift through the pass, so the data channels follow the satellite
    python3 - "$TLE_FILE" "$SAT_NAME" "$LAT" "$LON" "$EPOCH_START" "$CAPTURE_TIME" "$REC_FREQ" "$DOPPLER_JSON" "$IMAGE_PROC_DIR" <<'PY' 2>> "$DOWNLINK_LOG"
import json, sys
tle, sat, lat, lon, start, cap, mhz, out, proc = sys.argv[1:]
sys.path.insert(0, proc)
import spectrogram
start, cap = int(start), int(cap)
times = list(range(start - 60, start + cap + 120, 5))
d = spectrogram.doppler(tle, sat, lat, lon, times, float(mhz) * 1e6)
json.dump([[t, round(float(x), 1)] for t, x in zip(times, d)] if d is not None else [], open(out, 'w'))
PY
    [ -s "$DOPPLER_JSON" ] && EXTRA_ARGS="$EXTRA_ARGS --doppler $DOPPLER_JSON"
  fi
fi
# extras_decode: after the recording, the voice and data channels: sets DIGI (pictures from data)
DIGI=0
extras_decode() {
  local e kind f mhz proto grsat out n line kss tm
  for e in "${EXTRA_LIST[@]}"; do
    read -r kind f mhz proto grsat <<< "$e"
    [ -s "$f" ] || continue
    if [ "$kind" == "voice" ]; then
      voice_channel "$f" "$mhz"
    elif [ "$kind" == "digital" ]; then
      log "${LABEL}: decoding the data on ${mhz} MHz (${proto})" "INFO"
      kss=""
      if [ "${KEEP_RECORDINGS:-0}" -gt 0 ]; then
        mkdir -p "$SAT_AUDIO_DIR"
        kss="${AUDIO_FILE_BASE}-${mhz}.kss"
      fi
      out=$(nice -n 15 ionice -c 3 python3 "$IMAGE_PROC_DIR/digital_decode.py" "$f" 44100 "$proto" "$grsat" \
              "$WORK_DIR/digi-${mhz}" $([ -n "$kss" ] && echo "--kiss $kss") 2>> "$DOWNLINK_LOG")
      while read -r line; do
        case "$line" in
          *'"file"'*)
            DIGI=$((DIGI + 1))
            local src what
            src=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["file"])' "$line")
            what=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["what"])' "$line")
            $CONVERT "$src" -quality 95 "${IMAGE_FILE_BASE}-DIGI_${DIGI}.jpg" >> "$DOWNLINK_LOG" 2>&1 &&
              "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-DIGI_${DIGI}.jpg" "${IMAGE_THUMB_BASE}-DIGI_${DIGI}.jpg" >> "$DOWNLINK_LOG" 2>&1
            log "${LABEL}: picture ${DIGI} from data on ${mhz} MHz: ${what}" "INFO" ;;
          *'"frames"'*)
            n=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["frames"])' "$line")
            tm=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1]).get("tlm", 0))' "$line")
            log "${LABEL}: ${n} data frame(s) decoded on ${mhz} MHz$([ "${tm:-0}" -gt 0 ] && echo ", ${tm} telemetry message(s)")" "INFO"
            [ -n "$kss" ] && [ -f "$kss" ] && ls -1t "${SAT_AUDIO_DIR}"/*.kss "${SAT_AUDIO_DIR}"/*.ssdv 2>/dev/null | tail -n +$((KEEP_RECORDINGS + 1)) | xargs -r rm -f
            DIGI_FRAMES=$(( ${DIGI_FRAMES:-0} + n ))
            DIGI_TLM=$(( ${DIGI_TLM:-0} + ${tm:-0} )) ;;
        esac
      done <<< "$out"
      # the pass's list of data pictures and frames, for its page
      [ -f "$WORK_DIR/digi-${mhz}-digital.json" ] && python3 - "$WORK_DIR/digi-${mhz}-digital.json" "${IMAGE_FILE_BASE}-digital.json" "$mhz" "$DIGI" <<'PY' 2>> "$DOWNLINK_LOG"
import json, os, sys
src, dst, mhz, total = sys.argv[1:]
d = json.load(open(src))
have = json.load(open(dst)) if os.path.isfile(dst) else {'channels': []}
first = int(total) - d['pictures'] + 1
ch = {'mhz': float(mhz), 'proto': d['proto'], 'frames': d['frames'],
      'pictures': [{'n': first + i, 'what': p['what']} for i, p in enumerate(d['list'])]}
for k in ('kinds', 'baud', 'tlm'):    # genesis: packets by kind, the baud rate; usp/geoscan: telemetry
    if d.get(k):
        ch[k] = d[k]
have['channels'].append(ch)
json.dump(have, open(dst, 'w'))
PY
    fi
    rm -f "$f"
  done
  [ "$DIGI" -gt 0 ] && log "${LABEL}: ${DIGI} picture(s) from data" "INFO"
  return 0
}
# voice_channel RAW MHZ: an FM repeater's channel, the talking kept (voice_clean.py, like the ISS)
voice_channel() {
  local n secs nv
  if [ "${KEEP_RECORDINGS:-0}" -gt 0 ]; then
    mkdir -p "$SAT_AUDIO_DIR"
    $SOX -t raw -r 22050 -e signed -b 16 -c 1 "$1" "${AUDIO_FILE_BASE}-voice.wav" >> "$DOWNLINK_LOG" 2>&1
  fi
  read -r n secs nv < <(nice -n 10 python3 "$IMAGE_PROC_DIR/voice_clean.py" "$1" 22050 "$REC_START" \
                     "${IMAGE_FILE_BASE}-voice" --freq "$2" --sat "$SAT_NAME" --label "${LABEL} FM repeater" 2>> "$DOWNLINK_LOG" | tail -1)
  if [ "${n:-0}" -gt 0 ] 2>/dev/null; then
    [ -f "${IMAGE_FILE_BASE}-voice.png" ] &&
      "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-voice.png" "${IMAGE_THUMB_BASE}-voice.png" >> "$DOWNLINK_LOG" 2>&1
    log "${LABEL} FM repeater (${2} MHz): ${n} stretch(es) kept, ${secs} s (${nv:-0} with speech)" "INFO"
  else
    log "${LABEL} FM repeater (${2} MHz): nobody heard on it in this pass" "INFO"
  fi
}
repeater_clean() {
  [ -s "$REP_RAW" ] || return 0
  local n secs nv
  # v2.7.1: the repeater channel's audio is kept too (keep_recordings, in its own folder), so a pass
  # can be listened to or decoded again when the filter missed something
  if [ "${KEEP_RECORDINGS:-0}" -gt 0 ]; then
    mkdir -p "${SAT_AUDIO_DIR}/repeater"
    $SOX -t raw -r 22050 -e signed -b 16 -c 1 "$REP_RAW" "${SAT_AUDIO_DIR}/repeater/${FILENAME_BASE}.wav" >> "$DOWNLINK_LOG" 2>&1 &&
      log "Repeater channel kept as ${SAT_AUDIO_DIR}/repeater/${FILENAME_BASE}.wav" "INFO"
    ls -1t "${SAT_AUDIO_DIR}/repeater/"*.wav 2>/dev/null | tail -n +$((KEEP_RECORDINGS + 1)) | xargs -r rm -f
  fi
  read -r n secs nv < <(nice -n 10 python3 "$IMAGE_PROC_DIR/voice_clean.py" "$REP_RAW" 22050 "$REC_START" \
                     "${IMAGE_FILE_BASE}-repeater" --freq "$ISS_REPEATER_FREQ" --sat ISS --label "ISS repeater" 2>> "$DOWNLINK_LOG" | tail -1)
  if [ "${n:-0}" -gt 0 ] 2>/dev/null; then
    [ -f "${IMAGE_FILE_BASE}-repeater.png" ] &&
      "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-repeater.png" "${IMAGE_THUMB_BASE}-repeater.png" >> "$DOWNLINK_LOG" 2>&1
    log "ISS repeater: ${n} stretch(es) kept, ${secs} s (${nv:-0} with speech, noise-filtered; the others as heard)" "INFO"
  else
    log "ISS repeater: no signal on it in this pass" "INFO"
  fi
  rm -f "$REP_RAW"
}
voice_wait() {
  [ -n "$voice_pid" ] && wait "$voice_pid" 2>/dev/null
  voice_pid=""
  repeater_clean
  extras_decode
  { [ -s "${IMAGE_FILE_BASE}-voice.json" ] || [ -s "${IMAGE_FILE_BASE}-repeater.json" ]; } && VOICE=1
  VOICE_PNG=""
  for v in voice repeater; do
    [ -f "${IMAGE_FILE_BASE}-${v}.png" ] && { VOICE_PNG="${IMAGE_FILE_BASE}-${v}.png"; break; }
  done
  return 0
}

# sstv_add BAND: sstv_decode.py's lines on stdin to the pass's pictures, numbered on from N_SSTV
N_SSTV=0
sstv_add() {
  local line png info
  while read -r line; do
    [ -n "$line" ] || continue
    png=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["file"])' "$line" 2>/dev/null)
    [ -f "$png" ] || continue
    info=$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d["mode"], d["rows"], "rows", "complete" if d["complete"] else "partial")' "$line")
    N_SSTV=$((N_SSTV + 1))
    $CONVERT "$png" -quality 95 "${IMAGE_FILE_BASE}-SSTV_${N_SSTV}.jpg" >> "$DOWNLINK_LOG" 2>&1
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-SSTV_${N_SSTV}.jpg" "${IMAGE_THUMB_BASE}-SSTV_${N_SSTV}.jpg" >> "$DOWNLINK_LOG" 2>&1
    log "SSTV picture ${N_SSTV} (${1}): ${info}" "INFO"
  done
}

# The ISS on both bands at once (v2.23.0, mode all): 70 cm here, 2 m in iss_voice.sh
if [ "$mode" == "all" ]; then
  LIVE_JSON="${STATUS_DIR}/aprs-live.json"
  LIVE_CSV="${STATUS_DIR}/aprs-live.csv"
  if [ -f "$LIVE_JSON" ] && pgrep -f "$ISS_RUNNING" | grep -vqx "$$"; then
    LIVE_JSON="$WORK_DIR/aprs-live.json" LIVE_CSV="$WORK_DIR/aprs-live.csv"
  fi
  HANDOFF="$DOWNLINK_HOME/tmp/iss-2m-${FILENAME_BASE}"
  trap '[ -n "$live_sstv_pid" ] && kill "$live_sstv_pid" 2>/dev/null; [ -n "$voice_pid" ] && kill "$voice_pid" 2>/dev/null; pkill -f "tail -n [+]1 -F --pid=$$ $LIVE_CSV" 2>/dev/null; cd "$DOWNLINK_HOME"; rm -rf "$WORK_DIR" "$HANDOFF"; rm -f "$LIVE_JSON" "$LIVE_CSV" "$MARK" "$SHARED_DIR/holds/$$"; drop_live' EXIT
  ARATE=22050
  SSTV_RAW="$WORK_DIR/sstv.raw"
  : > "$SSTV_RAW"
  EXTRA_ARGS="$EXTRA_ARGS --extra $(awk -v f="$SSTV_FREQ" 'BEGIN { printf "%.0f", f * 1e6 }'):$SSTV_RAW"
  APRS_ON=false
  [ "${ISS_APRS:-true}" == "true" ] && APRS_ON=true
  what="APRS ${APRS_FREQ}, SSTV ${SSTV_FREQ}$([ -n "$REP_ARGS" ] && echo ", repeater ${ISS_REPEATER_FREQ}") MHz"
  log "Recording the ISS on 70 cm for ${CAPTURE_TIME} s: ${what} (max elevation ${SAT_MAX_ELEVATION}°, gain ${GAIN_DB} dB)" "INFO"
  iss_live_info "$([ "$APRS_ON" == true ] && echo "APRS · SSTV" || echo "SSTV")" "$APRS_FREQ"
  if [ -n "$ISS_LIVE_INFO" ] && [ -f "$ISS_LIVE_INFO" ]; then     # the live SSTV picture, from its channel
    rm -f $ISS_LIVE_SSTV
    "$DOWNLINK_HOME/scripts/live_sstv.sh" "$SSTV_RAW" "$ARATE" \
      "$(sed -n 's/.*"start": *\([0-9]*\).*/\1/p' "$ISS_LIVE_INFO")" >> "$DOWNLINK_LOG" 2>&1 &
    live_sstv_pid=$!
  fi
  rm -f "$LIVE_CSV"
  REC_START=$(date +%s)
  if [ "$APRS_ON" == "true" ]; then
    printf 'ADEVICE stdin null\nCHANNEL 0\nMODEM 1200\n' > "$WORK_DIR/direwolf.conf"
    printf '{"base":"%s","sat":"%s","start":%s,"end":%s,"frequency":%s}\n' "$FILENAME_BASE" "$SAT_NAME" "$(date +%s)" \
      "$(( $(date +%s) + CAPTURE_TIME ))" "$APRS_FREQ" > "$LIVE_JSON"
    ( tail -n +1 -F --pid=$$ "$LIVE_CSV" 2>/dev/null | python3 -u "$IMAGE_PROC_DIR/aprs_pass.py" --follow 2>/dev/null |
        while IFS= read -r heard; do log "APRS heard $heard" "INFO"; done ) &
    iss_audio "$APRS_FREQ" $ARATE | tee "$RAW" | \
      direwolf -c "$WORK_DIR/direwolf.conf" -r $ARATE -b 16 -n 1 -t 0 -a 0 -q hd -L "$LIVE_CSV" - \
      > "$WORK_DIR/direwolf.out" 2>&1
    sleep 1
    pkill -f "tail -n [+]1 -F --pid=$$ $LIVE_CSV" 2>/dev/null
    rm -f "$LIVE_JSON"
  else
    iss_audio "$APRS_FREQ" $ARATE > /dev/null
  fi
  [ -n "$live_sstv_pid" ] && { kill "$live_sstv_pid" 2>/dev/null; wait "$live_sstv_pid" 2>/dev/null; live_sstv_pid=""; }
  voice_wait                                  # the 2 m band too (iss_voice.sh), and the repeater
  [ -s "$SPEC_NPZ" ] || log "${LABEL}: nothing was recorded on 70 cm: RTL-SDR #${SDR_INDEX} could not be opened (the 2 m band is kept if it has anything)" "WARN"

  # SSTV: 70 cm, then the 2 m pictures iss_voice.sh decoded
  log "Decoding SSTV (70 cm)" "INFO"
  [ -s "$SSTV_RAW" ] && sstv_add "70 cm" < <(python3 "$IMAGE_PROC_DIR/sstv_decode.py" "$SSTV_RAW" "$WORK_DIR/sstv" --rate $ARATE 2>> "$DOWNLINK_LOG")
  [ -s "$HANDOFF/sstv.jsonl" ] && sstv_add "2 m" < "$HANDOFF/sstv.jsonl"
  n=$N_SSTV
  # APRS: both bands' packets in one list and map
  stations=0
  if [ "$APRS_ON" == "true" ]; then
    cat "$LIVE_CSV" > "$WORK_DIR/aprs-all.csv" 2>/dev/null
    [ -s "$HANDOFF/aprs.csv" ] && tail -n +2 "$HANDOFF/aprs.csv" >> "$WORK_DIR/aprs-all.csv"
    [ -s "$WORK_DIR/aprs-all.csv" ] || [ ! -s "$HANDOFF/aprs.csv" ] || cp "$HANDOFF/aprs.csv" "$WORK_DIR/aprs-all.csv"
    cat "$WORK_DIR/direwolf.out" "$HANDOFF/direwolf.out" > "$WORK_DIR/direwolf-all.out" 2>/dev/null
    stations=$(python3 "$IMAGE_PROC_DIR/aprs_pass.py" "$WORK_DIR/aprs-all.csv" "$WORK_DIR/direwolf-all.out" "$TLE_FILE" "$SAT_NAME" \
               "$EPOCH_START" $((EPOCH_START + CAPTURE_TIME)) "$LAT" "$LON" "$IMAGE_FILE_BASE" "$APRS_FREQ" 2>> "$DOWNLINK_LOG" | tail -1)
    [[ "$stations" =~ ^[0-9]+$ ]] || stations=0
    packets=$(grep -c '^\[' "$WORK_DIR/direwolf-all.out" 2>/dev/null)
    if [ "$stations" -gt 0 ]; then
      log "APRS: ${stations} station(s), ${packets:-?} packet(s) heard through the ISS (both bands)" "INFO"
      "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-aprs-map.png" "${IMAGE_THUMB_BASE}-aprs-map.png" >> "$DOWNLINK_LOG" 2>&1
    else
      log "No APRS packets heard in this ISS pass" "INFO"
      rm -f "${IMAGE_FILE_BASE}-aprs-map.png" "${IMAGE_FILE_BASE}-aprs.json"
    fi
  fi
  iss_spectrogram "$([ "$APRS_ON" == true ] && echo "APRS · SSTV · repeater" || echo "SSTV · repeater")"
  [ "$n" -eq 0 ] && log "No SSTV pictures in this ISS pass (no event, or too weak)" "INFO"
  if [ "$n" -eq 0 ] && [ "$stations" -eq 0 ] && [ "$VOICE" -eq 0 ] && [ "$has_spectrogram" -eq 0 ]; then
    forget_pass
    exit 0
  fi
  # the card's picture: SSTV, else the APRS map, else the voice, else the spectrogram
  if [ "$n" -gt 0 ]; then
    cp "${IMAGE_THUMB_BASE}-SSTV_1.jpg" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg"
  elif [ "$stations" -gt 0 ]; then
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-aprs-map.png" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg" >> "$DOWNLINK_LOG" 2>&1
  elif [ -n "$VOICE_PNG" ]; then
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "$VOICE_PNG" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg" >> "$DOWNLINK_LOG" 2>&1
  else
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-spectrogram.png" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg" >> "$DOWNLINK_LOG" 2>&1
  fi
  # the recordings: the SSTV channel (.wav) and the APRS one (-aprs.wav), for decoding again later
  if [ "${KEEP_RECORDINGS:-0}" -gt 0 ]; then
    mkdir -p "$SAT_AUDIO_DIR"
    $SOX -t raw -r $ARATE -e signed -b 16 -c 1 "$SSTV_RAW" "${AUDIO_FILE_BASE}.wav" >> "$DOWNLINK_LOG" 2>&1
    [ -s "$RAW" ] && $SOX -t raw -r $ARATE -e signed -b 16 -c 1 "$RAW" "${AUDIO_FILE_BASE}-aprs.wav" >> "$DOWNLINK_LOG" 2>&1
    log "Recordings kept in ${SAT_AUDIO_DIR}" "INFO"
    ls -1t "${SAT_AUDIO_DIR}"/*.wav 2>/dev/null | tail -n +$((KEEP_RECORDINGS * 2 + 1)) | xargs -r rm -f
  fi
  polar_direction=0
  if [[ "${PRODUCE_POLAR_DIRECTION}" == "true" ]]; then
    python3 "$IMAGE_PROC_DIR/polar_plot.py" "$SAT_NAME" "$TLE_FILE" "$EPOCH_START" $((EPOCH_START + CAPTURE_TIME)) \
      "$LAT" "$LON" "$ISS_SSTV_MIN_ELEV" "$PASS_DIRECTION" "${IMAGE_FILE_BASE}-polar-direction.png" direction >> "$DOWNLINK_LOG" 2>&1 &&
      "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-polar-direction.png" "${IMAGE_THUMB_BASE}-polar-direction.png" >> "$DOWNLINK_LOG" 2>&1 &&
      polar_direction=1
  fi
  daylight=0
  [ "$(python3 "$SCRIPTS_DIR/tools/sun.py" $((EPOCH_START + CAPTURE_TIME / 2)))" -gt "${METEOR_M2_3_SUN_MIN_ELEV:-0}" ] && daylight=1
  # sat_type 3 (pictures) unless only APRS was heard (4); img_count the pictures (4: the stations),
  # stations the APRS stations either way
  if [ "$n" -eq 0 ] && [ "$stations" -gt 0 ]; then st=4; cnt=$stations; else st=3; cnt=$n; fi
  $SQLITE3 "$DB_FILE" "INSERT OR REPLACE INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, stations, decoded, has_spectrogram, has_polar_az_el, has_polar_direction, gain) \
                       VALUES ($EPOCH_START, \"$PASS_REL\", $daylight, $st, $cnt, $stations, $(( n + stations > 0 )), $has_spectrogram, 0, $polar_direction, $GAIN_DB);" >> "$DOWNLINK_LOG" 2>&1
  pass_id=$($SQLITE3 "$DB_FILE" "SELECT id FROM decoded_passes WHERE pass_start = $EPOCH_START;")
  $SQLITE3 "$DB_FILE" "UPDATE predict_passes SET is_active = 0 WHERE pass_start = $EPOCH_START;" >> "$DOWNLINK_LOG" 2>&1
  log "ISS pass added to the site: ${n} SSTV picture(s), ${stations} APRS station(s)$([ "$VOICE" -eq 1 ] && echo ", with voice")" "INFO"
  amateur_day_later "$EPOCH_START"
  if [ "$n" -gt 0 ]; then
    discord_pass "$PASS_REL" "$daylight" "$SAT_NAME" "$EPOCH_START" "$SAT_MAX_ELEVATION" "$PASS_DIRECTION" "$CAPTURE_TIME" "$pass_id" || true
  elif [ "$stations" -gt 0 ]; then
    discord_pass "$PASS_REL" "$daylight" "${SAT_NAME}-APRS" "$EPOCH_START" "$SAT_MAX_ELEVATION" "$PASS_DIRECTION" "$CAPTURE_TIME" "$pass_id" || true
  fi
  log "Total processing time: $(date -ud "@$(( $(date +%s) - TIMER_START ))" +'%H:%M.%S')" "INFO"
  exit 0
fi

if [ "$mode" == "aprs" ]; then
  LIVE_JSON="${STATUS_DIR}/aprs-live.json"
  LIVE_CSV="${STATUS_DIR}/aprs-live.csv"
  if [ -f "$LIVE_JSON" ] && pgrep -f "$ISS_RUNNING" | grep -vqx "$$"; then
    # another APRS pass is live on the other dongle (sdr_2m): this one keeps its packets to itself
    LIVE_JSON="$WORK_DIR/aprs-live.json" LIVE_CSV="$WORK_DIR/aprs-live.csv"
  fi
  trap '[ -n "$voice_pid" ] && kill "$voice_pid" 2>/dev/null; pkill -f "tail -n [+]1 -F --pid=$$ $LIVE_CSV" 2>/dev/null; cd "$DOWNLINK_HOME"; rm -rf "$WORK_DIR"; rm -f "$LIVE_JSON" "$LIVE_CSV" "$MARK" "$SHARED_DIR/holds/$$"; drop_live' EXIT
  ARATE=22050
  printf 'ADEVICE stdin null\nCHANNEL 0\nMODEM 1200\n' > "$WORK_DIR/direwolf.conf"
  rm -f "$LIVE_CSV"
  printf '{"base":"%s","sat":"%s","start":%s,"end":%s,"frequency":%s}\n' "$FILENAME_BASE" "$SAT_NAME" "$(date +%s)" \
    "$(( $(date +%s) + CAPTURE_TIME ))" "$APRS_FREQ" > "$LIVE_JSON"
  log "Recording ${LABEL} APRS ${APRS_FREQ} MHz for ${CAPTURE_TIME} s (max elevation ${SAT_MAX_ELEVATION}°), decoding live" "INFO"
  # one log line per packet as Dire Wolf decodes it (the Live log follows the pass too)
  # --pid: tail (and with it the whole follower) ends when this script does, whatever happens
  ( tail -n +1 -F --pid=$$ "$LIVE_CSV" 2>/dev/null | python3 -u "$IMAGE_PROC_DIR/aprs_pass.py" --follow 2>/dev/null |
      while IFS= read -r heard; do log "APRS heard $heard" "INFO"; done ) &
  iss_live_info APRS "$APRS_FREQ"
  REC_START=$(date +%s)
  iss_audio "$APRS_FREQ" $ARATE | tee "$RAW" | \
    direwolf -c "$WORK_DIR/direwolf.conf" -r $ARATE -b 16 -n 1 -t 0 -a 0 -q hd -L "$LIVE_CSV" - \
    > "$WORK_DIR/direwolf.out" 2>&1
  sleep 1                                   # let the last packet reach the log
  # [+]: a bare + is a pattern character for pkill, so "tail -n +1" never matched (v1.37.3)
  pkill -f "tail -n [+]1 -F --pid=$$ $LIVE_CSV" 2>/dev/null
  rm -f "$LIVE_JSON"
  voice_wait
  nothing_recorded "$(stat -c %s "$RAW" 2>/dev/null || echo 0)"

  stations=$(python3 "$IMAGE_PROC_DIR/aprs_pass.py" "$LIVE_CSV" "$WORK_DIR/direwolf.out" "$TLE_FILE" "$SAT_NAME" \
             "$EPOCH_START" $((EPOCH_START + CAPTURE_TIME)) "$LAT" "$LON" "$IMAGE_FILE_BASE" "$APRS_FREQ" 2>> "$DOWNLINK_LOG" | tail -1)
  packets=$(grep -c '^\[' "$WORK_DIR/direwolf.out" 2>/dev/null)
  iss_spectrogram "APRS"
  if [ "${stations:-0}" -eq 0 ] 2>/dev/null || [ -z "$stations" ]; then
    stations=0
    log "No APRS packets heard in this ${LABEL} pass" "INFO"
    if [ "$VOICE" -eq 0 ] && [ "$has_spectrogram" -eq 0 ]; then
      forget_pass
      exit 0
    fi
    # the pass stays on the site with its voice, else its spectrogram
    if [ -n "$VOICE_PNG" ]; then
      "$IMAGE_PROC_DIR/thumbnail.sh" 300 "$VOICE_PNG" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg" >> "$DOWNLINK_LOG" 2>&1
    else
      "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-spectrogram.png" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg" >> "$DOWNLINK_LOG" 2>&1
    fi
  else
    log "APRS: ${stations} station(s), ${packets:-?} packet(s) heard through ${LABEL}" "INFO"
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-aprs-map.png" "${IMAGE_THUMB_BASE}-aprs-map.png" >> "$DOWNLINK_LOG" 2>&1
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-aprs-map.png" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg" >> "$DOWNLINK_LOG" 2>&1
  fi

  if [ "${KEEP_RECORDINGS:-0}" -gt 0 ]; then
    mkdir -p "$SAT_AUDIO_DIR"
    $SOX -t raw -r $ARATE -e signed -b 16 -c 1 "$RAW" "${AUDIO_FILE_BASE}.wav" >> "$DOWNLINK_LOG" 2>&1 &&
      log "Recording kept as ${AUDIO_FILE_BASE}.wav ($(du -h "${AUDIO_FILE_BASE}.wav" | cut -f1))" "INFO"
    ls -1t "${SAT_AUDIO_DIR}"/*.wav 2>/dev/null | tail -n +$((KEEP_RECORDINGS + 1)) | xargs -r rm -f
  fi

  daylight=0
  [ "$(python3 "$SCRIPTS_DIR/tools/sun.py" $((EPOCH_START + CAPTURE_TIME / 2)))" -gt "${METEOR_M2_3_SUN_MIN_ELEV:-0}" ] && daylight=1
  # sat_type 4 = APRS (the ISS or another amateur satellite); img_count = stations heard
  $SQLITE3 "$DB_FILE" "INSERT OR REPLACE INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, decoded, has_spectrogram, has_polar_az_el, has_polar_direction, gain) \
                       VALUES ($EPOCH_START, \"$PASS_REL\", $daylight, 4, $stations, $(( stations > 0 )), $has_spectrogram, 0, 0, $GAIN_DB);" >> "$DOWNLINK_LOG" 2>&1
  pass_id=$($SQLITE3 "$DB_FILE" "SELECT id FROM decoded_passes WHERE pass_start = $EPOCH_START;")
  $SQLITE3 "$DB_FILE" "UPDATE predict_passes SET is_active = 0 WHERE pass_start = $EPOCH_START;" >> "$DOWNLINK_LOG" 2>&1
  log "${LABEL} APRS pass added to the site (${stations} station(s)$([ "$VOICE" -eq 1 ] && echo ", with voice"))" "INFO"
  amateur_day_later "$EPOCH_START"
  [ "$stations" -gt 0 ] && { discord_pass "$PASS_REL" "$daylight" "${SAT_NAME}-APRS" "$EPOCH_START" "$SAT_MAX_ELEVATION" \
               "$PASS_DIRECTION" "$CAPTURE_TIME" "$pass_id" || true; }
  log "Total processing time: $(date -ud "@$(( $(date +%s) - TIMER_START ))" +'%H:%M.%S')" "INFO"
  exit 0
fi

# A satellite whose main downlink this pass is an FM voice repeater or data (pictures sent as
# SSDV or file transfers), v2.12.0: record, then the same after-pass steps as its other downlinks
if [ "$mode" == "voice" ] || [ "$mode" == "digital" ]; then
  what=$([ "$mode" == voice ] && echo "FM repeater" || echo "data")
  log "Recording ${LABEL} ${REC_FREQ} MHz (${what}) for ${CAPTURE_TIME} s (max elevation ${SAT_MAX_ELEVATION}°, gain ${GAIN_DB} dB)" "INFO"
  if [ "$WIDE" != "true" ] && [ "$mode" == "digital" ]; then
    log "${LABEL} pass skipped: its data downlink needs the whole-band recording (rtl_sdr and python3-scipy)" "WARN"
    pass_skipped no_sdr
    exit 0
  fi
  if [ "$mode" == "digital" ] && [ ${#EXTRA_LIST[@]} -eq 0 ]; then
    log "${LABEL} pass skipped: nothing on it this station can decode (see above)" "INFO"
    forget_pass
    exit 0
  fi
  iss_live_info "$([ "$mode" == voice ] && echo Voice || echo Data)" "$REC_FREQ"
  REC_START=$(date +%s)
  if [ "$mode" == "voice" ]; then
    iss_audio "$REC_FREQ" $RATE > "$RAW"
  else
    iss_audio "$REC_FREQ" $RATE > /dev/null
  fi
  voice_wait
  if [ "$mode" == "voice" ]; then nothing_recorded "$(stat -c %s "$RAW" 2>/dev/null || echo 0)"
  elif [ "$WIDE" == "true" ]; then nothing_recorded "$(stat -c %s "$SPEC_NPZ" 2>/dev/null || echo 0)"; fi
  [ "$mode" == "voice" ] && [ -s "$RAW" ] && voice_channel "$RAW" "$REC_FREQ"
  { [ -s "${IMAGE_FILE_BASE}-voice.json" ]; } && VOICE=1
  iss_spectrogram "$([ "$mode" == voice ] && echo "FM voice" || echo "Data")"
  if [ "$DIGI" -eq 0 ] && [ "${DIGI_TLM:-0}" -eq 0 ] && [ "$VOICE" -eq 0 ] && [ "$has_spectrogram" -eq 0 ]; then
    log "Nothing decoded in this ${LABEL} pass" "INFO"
    forget_pass
    exit 0
  fi
  if [ "$DIGI" -gt 0 ]; then
    cp "${IMAGE_THUMB_BASE}-DIGI_1.jpg" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg"
  elif [ -f "${IMAGE_FILE_BASE}-voice.png" ]; then
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-voice.png" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg" >> "$DOWNLINK_LOG" 2>&1
  else
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-spectrogram.png" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg" >> "$DOWNLINK_LOG" 2>&1
  fi
  polar_direction=0
  if [[ "${PRODUCE_POLAR_DIRECTION}" == "true" ]]; then
    python3 "$IMAGE_PROC_DIR/polar_plot.py" "$SAT_NAME" "$TLE_FILE" "$EPOCH_START" $((EPOCH_START + CAPTURE_TIME)) \
      "$LAT" "$LON" "$ISS_SSTV_MIN_ELEV" "$PASS_DIRECTION" "${IMAGE_FILE_BASE}-polar-direction.png" direction >> "$DOWNLINK_LOG" 2>&1 &&
      "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-polar-direction.png" "${IMAGE_THUMB_BASE}-polar-direction.png" >> "$DOWNLINK_LOG" 2>&1 &&
      polar_direction=1
  fi
  daylight=0
  [ "$(python3 "$SCRIPTS_DIR/tools/sun.py" $((EPOCH_START + CAPTURE_TIME / 2)))" -gt "${METEOR_M2_3_SUN_MIN_ELEV:-0}" ] && daylight=1
  # sat_type 3: pictures (here from data) or voice, like an SSTV pass
  $SQLITE3 "$DB_FILE" "INSERT OR REPLACE INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, decoded, has_spectrogram, has_polar_az_el, has_polar_direction, gain) \
                       VALUES ($EPOCH_START, \"$PASS_REL\", $daylight, 3, $DIGI, $(( DIGI > 0 || VOICE > 0 || ${DIGI_TLM:-0} > 0 )), $has_spectrogram, 0, $polar_direction, $GAIN_DB);" >> "$DOWNLINK_LOG" 2>&1
  pass_id=$($SQLITE3 "$DB_FILE" "SELECT id FROM decoded_passes WHERE pass_start = $EPOCH_START;")
  $SQLITE3 "$DB_FILE" "UPDATE predict_passes SET is_active = 0 WHERE pass_start = $EPOCH_START;" >> "$DOWNLINK_LOG" 2>&1
  log "${LABEL} pass added to the site: ${DIGI} picture(s) from data$([ "${DIGI_TLM:-0}" -gt 0 ] && echo ", ${DIGI_TLM} telemetry message(s)")$([ "$VOICE" -eq 1 ] && echo ", with voice")" "INFO"
  amateur_day_later "$EPOCH_START"
  [ "$DIGI" -gt 0 ] && { discord_pass "$PASS_REL" "$daylight" "$SAT_NAME" "$EPOCH_START" "$SAT_MAX_ELEVATION" \
               "$PASS_DIRECTION" "$CAPTURE_TIME" "$pass_id" || true; }
  log "Total processing time: $(date -ud "@$(( $(date +%s) - TIMER_START ))" +'%H:%M.%S')" "INFO"
  exit 0
fi

log "Recording ${LABEL} ${SSTV_FREQ} MHz FM for ${CAPTURE_TIME} s (max elevation ${SAT_MAX_ELEVATION}°)" "INFO"
# 48 kHz: room for the FM signal plus the Doppler shift (±3.5 kHz on 2 m, ±10 kHz on 70 cm); audio 11025 Hz
iss_live_info SSTV "$SSTV_FREQ"
[ -n "$ISS_LIVE_INFO" ] && rm -f $ISS_LIVE_SSTV
if [ -n "$ISS_LIVE_INFO" ] && [ -f "$ISS_LIVE_INFO" ]; then     # this pass has the live panel: a live picture for it
  : > "$RAW"
  "$DOWNLINK_HOME/scripts/live_sstv.sh" "$RAW" "$RATE" \
    "$(sed -n 's/.*"start": *\([0-9]*\).*/\1/p' "$ISS_LIVE_INFO")" >> "$DOWNLINK_LOG" 2>&1 &
  live_sstv_pid=$!
fi
REC_START=$(date +%s)
iss_audio "$SSTV_FREQ" $RATE > "$RAW"
[ -n "$live_sstv_pid" ] && { kill "$live_sstv_pid" 2>/dev/null; wait "$live_sstv_pid" 2>/dev/null; live_sstv_pid=""; }
voice_wait
size=$(stat -c %s "$RAW" 2>/dev/null || echo 0)
log "Recorded $((size / 2 / RATE)) s of audio" "INFO"
nothing_recorded "$size"

log "Decoding SSTV" "INFO"
decoded=$(python3 "$IMAGE_PROC_DIR/sstv_decode.py" "$RAW" "$WORK_DIR/sstv" --rate $RATE 2>> "$DOWNLINK_LOG")
n=0
while read -r line; do
  [ -n "$line" ] || continue
  png=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["file"])' "$line")
  info=$(python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(d["mode"], d["rows"], "rows", "complete" if d["complete"] else "partial")' "$line")
  n=$((n + 1))
  $CONVERT "$png" -quality 95 "${IMAGE_FILE_BASE}-SSTV_${n}.jpg" >> "$DOWNLINK_LOG" 2>&1
  "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-SSTV_${n}.jpg" "${IMAGE_THUMB_BASE}-SSTV_${n}.jpg" >> "$DOWNLINK_LOG" 2>&1
  log "SSTV picture ${n}: ${info}" "INFO"
done <<< "$decoded"

iss_spectrogram "SSTV"
if [ "$n" -eq 0 ] && [ "$DIGI" -gt 0 ]; then
  log "No SSTV pictures in this ${LABEL} pass, ${DIGI} from data" "INFO"
  cp "${IMAGE_THUMB_BASE}-DIGI_1.jpg" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg"
elif [ "$n" -eq 0 ]; then
  log "No SSTV pictures in this ${LABEL} pass (no event, or too weak)" "INFO"
  if [ "$VOICE" -eq 0 ] && [ "$has_spectrogram" -eq 0 ]; then
    forget_pass
    exit 0
  fi
  # the pass stays on the site with its voice, else its spectrogram
  if [ -n "$VOICE_PNG" ]; then
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "$VOICE_PNG" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg" >> "$DOWNLINK_LOG" 2>&1
  else
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-spectrogram.png" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg" >> "$DOWNLINK_LOG" 2>&1
  fi
else
  cp "${IMAGE_THUMB_BASE}-SSTV_1.jpg" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg"
fi

# the recording, for decoding again later (the same keep_recordings count as the Meteor frames)
if [ "${KEEP_RECORDINGS:-0}" -gt 0 ]; then
  mkdir -p "$SAT_AUDIO_DIR"
  $SOX -t raw -r $RATE -e signed -b 16 -c 1 "$RAW" "${AUDIO_FILE_BASE}.wav" >> "$DOWNLINK_LOG" 2>&1 &&
    log "Recording kept as ${AUDIO_FILE_BASE}.wav ($(du -h "${AUDIO_FILE_BASE}.wav" | cut -f1))" "INFO"
  ls -1t "${SAT_AUDIO_DIR}"/*.wav 2>/dev/null | tail -n +$((KEEP_RECORDINGS + 1)) | xargs -r rm -f
fi

polar_direction=0
if [[ "${PRODUCE_POLAR_DIRECTION}" == "true" ]]; then
  python3 "$IMAGE_PROC_DIR/polar_plot.py" "$SAT_NAME" "$TLE_FILE" "$EPOCH_START" $((EPOCH_START + CAPTURE_TIME)) \
    "$LAT" "$LON" "$ISS_SSTV_MIN_ELEV" "$PASS_DIRECTION" "${IMAGE_FILE_BASE}-polar-direction.png" direction >> "$DOWNLINK_LOG" 2>&1 &&
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-polar-direction.png" "${IMAGE_THUMB_BASE}-polar-direction.png" >> "$DOWNLINK_LOG" 2>&1 &&
    polar_direction=1
fi

daylight=0
[ "$(python3 "$SCRIPTS_DIR/tools/sun.py" $((EPOCH_START + CAPTURE_TIME / 2)))" -gt "${METEOR_M2_3_SUN_MIN_ELEV:-0}" ] && daylight=1

# sat_type 3 = SSTV, of the ISS or another amateur satellite (0 = Meteor)
$SQLITE3 "$DB_FILE" "INSERT OR REPLACE INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, decoded, has_spectrogram, has_polar_az_el, has_polar_direction, gain) \
                     VALUES ($EPOCH_START, \"$PASS_REL\", $daylight, 3, $((n + DIGI)), $(( n + DIGI > 0 || ${DIGI_TLM:-0} > 0 )), $has_spectrogram, 0, $polar_direction, $GAIN_DB);" >> "$DOWNLINK_LOG" 2>&1
pass_id=$($SQLITE3 "$DB_FILE" "SELECT id FROM decoded_passes WHERE pass_start = $EPOCH_START;")
$SQLITE3 "$DB_FILE" "UPDATE predict_passes SET is_active = 0 WHERE pass_start = $EPOCH_START;" >> "$DOWNLINK_LOG" 2>&1
log "${LABEL} pass added to the site with ${n} SSTV picture(s)$([ "$DIGI" -gt 0 ] && echo ", ${DIGI} from data")$([ "$has_spectrogram" -eq 1 ] && echo " and its spectrogram")$([ "$VOICE" -eq 1 ] && echo ", with voice")" "INFO"
amateur_day_later "$EPOCH_START"

[ $((n + DIGI)) -gt 0 ] && { discord_pass "$PASS_REL" "$daylight" "$SAT_NAME" "$EPOCH_START" "$SAT_MAX_ELEVATION" \
             "$PASS_DIRECTION" "$CAPTURE_TIME" "$pass_id" || true; }

log "Total processing time: $(date -ud "@$(( $(date +%s) - TIMER_START ))" +'%H:%M.%S')" "INFO"
