#!/bin/bash
#
# Purpose: Record a satellite's pass and decode everything it sends (v1.5.0; the ISS is a satellite
#          like the others). Scheduled by schedule_captures.sh, with these arguments:
#
#   1. satellite name ("ISS", "NO-44", …)   2. file name base   3. TLE file   4. start (epoch)
#   5. capture time (s)   6. max elevation   7. direction   8. side of pass
#
# Every downlink of the satellite (scripts/tools/ham_sats.py) is recorded, on both bands at once
# when it has both: one whole-band recording (rtl_sdr, 2.38 MHz, iq_fm.py) per band on that band's
# RTL-SDR (sdr_70cm_device, sdr_2m_device, or the satellite's own in sat_sdrs), tuned for the band's
# anchor downlink, with the band's other downlinks taken as channels of the same recording:
#
#   sstv     SSTV pictures (sstv_decode.py)            -SSTV_n.jpg
#   aprs     APRS packets (Dire Wolf; the main band's live, on the Satellites map and the Passes
#            page)                                      -aprs.json, -aprs-map.png
#   voice    FM voice, the talking kept (voice_clean.py)   -voice.*, -repeater.*
#   digital  pictures sent as data (digital_decode.py)  -DIGI_n.jpg, -digital.json
#
# The main band (the band of the satellite's first APRS, else SSTV, …) is recorded here; the other
# band at the same time in the background, when it has its own RTL-SDR. A band on Raspberry-SatWX's
# Meteor dongle ("meteor") is shared: a Meteor pass comes first (holds/, common.sh). A pass's main
# band takes its dongle from another pass's second band. Without rtl_sdr or python3-scipy only the
# main band's anchor is recorded (rtl_fm).
#
# A pass with nothing decoded keeps its spectrogram (v1.57.0); a pass with no recording at all
# leaves nothing behind.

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
RATE=22050                                     # the FM audio of every channel
LABEL="$SAT_NAME"
TOOLS="$SCRIPTS_DIR/tools"

# pass_skipped REASON: a pass that could not be recorded keeps its row with the reason, which the
# Passes page shows on its ✗ (fail_text in Passes/index.html)
pass_skipped() {
  $SQLITE3 "$DB_FILE" "UPDATE predict_passes SET fail_reason = '$1', is_active = 0 WHERE pass_start = $EPOCH_START AND sat_name = '$SAT_NAME';" >> "$DOWNLINK_LOG" 2>&1
}
# forget_pass: a pass with nothing to show leaves nothing behind (its row and any files)
forget_pass() {
  $SQLITE3 "$DB_FILE" "DELETE FROM predict_passes WHERE pass_start = $EPOCH_START AND sat_name = '$SAT_NAME';" >> "$DOWNLINK_LOG" 2>&1
  rm -f "${IMAGE_FILE_BASE}"-* "${IMAGE_THUMB_BASE}"-* "${AUDIO_FILE_BASE}"-*.cs16
}

if [ "$(python3 "$TOOLS/ham_sats.py" active "$SAT_NAME" "$EPOCH_START" "$SATELLITES" 2>/dev/null)" != "yes" ]; then
  log "${LABEL} pass skipped: the setting satellites no longer asks for it" "INFO"
  forget_pass
  exit 0
fi
read -r MAIN_BAND OTHER_BAND <<< "$(python3 "$TOOLS/ham_sats.py" bands "$SAT_NAME" 2>/dev/null)"
if [ -z "$MAIN_BAND" ]; then
  log "${LABEL} pass skipped: not in the satellite catalogue (scripts/tools/ham_sats.py)" "WARN"
  forget_pass
  exit 0
fi

WIDE=false
command -v rtl_sdr >/dev/null && python3 -c 'import scipy' 2>/dev/null && WIDE=true
[ "$WIDE" == "true" ] || OTHER_BAND=""          # rtl_fm: the main band's anchor only

declare -A B_IDX B_KIND B_NAME B_MODE B_GAIN B_TIME B_BIAS B_CH B_SERIAL B_PPM B_PPM_FROM
WORK_DIR=$(work_dir "sat-${FILENAME_BASE}")
live_sstv_pid=""
second_pid=""
LIVE_JSON="" LIVE_CSV=""
cleanup() {
  [ -n "$live_sstv_pid" ] && kill "$live_sstv_pid" 2>/dev/null
  [ -n "$second_pid" ] && kill "$second_pid" 2>/dev/null
  [ -n "$LIVE_CSV" ] && pkill -f "tail -n [+]1 -F --pid=$$ $LIVE_CSV" 2>/dev/null
  cd "$DOWNLINK_HOME" || true
  rm -rf "$WORK_DIR"
  rm -f "${SAT_SDR_MARK}-$$-"* "$SHARED_DIR/holds/$$"
  [ -n "$LIVE_JSON" ] && [ "$LIVE_JSON" == "${STATUS_DIR}/aprs-live.json" ] && rm -f "$LIVE_JSON" "$LIVE_CSV"
  drop_live
  recording_done
}
trap cleanup EXIT

# prepare_band BAND ROLE: choose and free the band's RTL-SDR (B_IDX, B_MODE, B_GAIN, B_TIME,
# B_BIAS); returns 1 when the band can't be recorded. ROLE main skips the whole pass then.
prepare_band() {
  local band=$1 role=$2 idx mode anchor_mhz now next left who pid i
  read -r idx mode <<< "$(band_sdr "$band" "$SAT_NAME")"
  PREP_WHY=sdr_busy
  if [ "$mode" == "none" ] || [ "$idx" == "-" ]; then
    PREP_WHY=no_sdr
    log "${LABEL}: no receiver for its $(band_label "$band") downlinks" "WARN"
    return 1
  fi
  B_KIND[$band]=$(sdr_kind "$idx")
  B_NAME[$band]=$(sdr_name "${B_KIND[$band]}")
  if [ "${B_KIND[$band]}" != "rtlsdr" ] && [ "$WIDE" != "true" ]; then
    log "${LABEL}: ${B_NAME[$band]} #${idx} needs python3-scipy to record (run ./install_and_upgrade.sh)" "WARN"
    return 1
  fi
  if [ "$role" == "second" ] && [ "$idx" == "${B_IDX[$MAIN_BAND]}" ]; then
    log "${LABEL}: its $(band_label "$band") downlinks need a second receiver (sdr_${band}_device; both bands are on #${idx}), left out" "INFO"
    return 1
  fi
  B_TIME[$band]=$CAPTURE_TIME
  if [ "$mode" == "shared" ]; then
    # Raspberry-SatWX's Meteor dongle: a Meteor pass still being recorded keeps it busy (a minute at
    # most), and the recording ends 20 s before its next Meteor pass
    for _ in $(seq 12); do meteor_sdr_busy || break; sleep 5; done
    if meteor_sdr_busy; then
      log "${LABEL} $(band_label "$band"): a Meteor capture is still using ${B_NAME[$band]} #${idx}" "WARN"
      return 1
    fi
    now=$(date +%s)
    next=$(satwx_next_meteor)
    if [ -n "$next" ] && [ "$next" -lt $((now + CAPTURE_TIME + 20)) ]; then
      left=$(( next - now - 20 ))
      if [ "$left" -lt 60 ]; then
        log "${LABEL} $(band_label "$band"): a Meteor pass starts at $(date -d "@$next" +%H:%M:%S) on ${B_NAME[$band]} #${idx}" "INFO"
        return 1
      fi
      log "${LABEL} $(band_label "$band") cut to ${left} s: a Meteor pass starts at $(date -d "@$next" +%H:%M:%S)" "INFO"
      B_TIME[$band]=$left
    fi
  fi
  # a pass's main band comes before another pass's second band on the same dongle
  if [ "$role" == "main" ]; then
    for m in "${SAT_SDR_MARK}"-*; do
      [ -f "$m" ] || continue
      read -r i _ who < "$m"
      pid=$(basename "$m" | sed -E 's/^sat-sdr-([0-9]+)-.*/\1/')
      if [ "$i" == "$idx" ] && [ "$who" == "second" ] && [ "$pid" != "$$" ]; then
        log "${LABEL}: ${B_NAME[$band]} #${idx} is recording another pass's second band - stopping that" "INFO"
        pkill -f "$(sdr_users "$idx")" 2>/dev/null
        sleep 2
      fi
    done
  fi
  band_scan_yield "$idx"
  if ! sdr_wait_free "$idx" "${LABEL} $(band_label "$band")"; then
    return 1
  fi
  if [ "${B_KIND[$band]}" == "sdrplay" ] && ! sdrplay_ready "$LABEL $(band_label "$band")"; then
    PREP_WHY=no_sdr
    return 1
  fi
  echo "$idx $mode $role" > "${SAT_SDR_MARK}-$$-${band}"
  [ "$mode" == "shared" ] && shared_hold "$idx"      # Raspberry-SatWX stops it for a Meteor pass
  B_IDX[$band]=$idx
  B_MODE[$band]=$mode
  # its frequency correction (v1.9.0): sdr_ppm, else learned from the passes it heard (ppm.py)
  B_SERIAL[$band]=$(python3 "$TOOLS/rtlsdr_list.py" at "$idx" 2>/dev/null)
  read -r "B_PPM[$band]" "B_PPM_FROM[$band]" <<< "$(ppm_tool for "${B_SERIAL[$band]}" "$band")"
  [[ "${B_PPM[$band]}" =~ ^-?[0-9]+$ ]] || B_PPM[$band]=0
  B_CH[$band]=$(python3 "$TOOLS/ham_sats.py" channels "$SAT_NAME" "$band")
  anchor_mhz=$(head -1 <<< "${B_CH[$band]}" | cut -d' ' -f2)
  B_GAIN[$band]=$(sat_gain "$SAT_NAME" "$anchor_mhz" "$idx")
  B_BIAS[$band]=""
  if [ "$mode" != "shared" ]; then                 # a borrowed dongle keeps Raspberry-SatWX's settings
    { [ "$band" == "2m" ] && [ "${BIAS_TEE_2M:-false}" == "true" ]; } && B_BIAS[$band]="-T"
    { [ "$band" == "70cm" ] && [ "${BIAS_TEE_70CM:-false}" == "true" ]; } && B_BIAS[$band]="-T"
  fi
  return 0
}

hz() { awk -v f="$1" 'BEGIN { printf "%.0f", f * 1e6 }'; }
ch_file() { echo "$WORK_DIR/$1/ch-$2.raw"; }       # BAND MHZ: a channel's FM audio
iq_file() { echo "$WORK_DIR/$1/iq-$2.cs16"; }      # BAND MHZ: a data channel's samples

# The Passes page's live panel (PassesController::issliveAction, assets/js/iss_live.js): the main
# band's iss-live-info.json and iss-live-<pid>.json (spectra once a second, from iq_fm.py), the
# second band's iss-live-voice-info.json and iss-live-voice.json; all go when the pass ends. Two
# passes at once: the panel shows the one that started first, while it records.
ISS_LIVE_INFO="${STATUS_DIR}/iss-live-info.json"
ISS_LIVE="${STATUS_DIR}/iss-live-$$.json"
LIVE2_INFO="${STATUS_DIR}/iss-live-voice-info.json"
LIVE2="${STATUS_DIR}/iss-live-voice.json"
LIVE_START=""
other_pid=$(sed -n 's/.*"pid": *\([0-9]*\).*/\1/p' "$ISS_LIVE_INFO" 2>/dev/null)
other_end=$(sed -n 's/.*"end": *\([0-9]*\).*/\1/p' "$ISS_LIVE_INFO" 2>/dev/null)
if [ -n "$other_pid" ] && [ "$other_pid" != "$$" ] && kill -0 "$other_pid" 2>/dev/null &&
   [ -n "$other_end" ] && [ "$other_end" -ge "$(date +%s)" ]; then
  ISS_LIVE_INFO="" ISS_LIVE="" LIVE2_INFO="" LIVE2=""        # another pass has the panel
fi
[ "$WIDE" == "true" ] || ISS_LIVE=""
ISS_LIVE_SSTV="${STATUS_DIR}/iss-live-sstv.jpg ${STATUS_DIR}/iss-live-sstv.json"
[ -n "$ISS_LIVE_INFO" ] || ISS_LIVE_SSTV=""

# live_info OUT BAND MODE MHZ LIVE_FILE SECONDS: the panel's description of a band's recording
live_info() {
  [ -n "$1" ] || return 0
  [ -n "$LIVE_START" ] || LIVE_START=$(date +%s)
  python3 - "$1" "$2" "$3" "$4" "$TLE_FILE" "$SAT_NAME" "$LAT" "$LON" "$LIVE_START" "$6" "$SAT_MAX_ELEVATION" \
      "$IMAGE_PROC_DIR" "$(python3 "$TOOLS/ham_sats.py" sstv_mode "$SAT_NAME" 2>/dev/null)" \
      "$WIDE" "$$" "$(basename "${5:-none}")" <<'PY' 2>> "$DOWNLINK_LOG"
import json, os, sys
out, band, mode, mhz, tle, sat, lat, lon, start, cap, maxel, proc, sstv_mode, spectra, pid, live_file = sys.argv[1:]
sys.path.insert(0, proc)
import spectrogram
start, cap, target = int(start), int(cap), float(mhz) * 1e6
times = list(range(start, start + cap + 1, 5))
dop = spectrogram.doppler(tle, sat, lat, lon, times, target)
info = {'sat': sat, 'band': band, 'sstv_mode': sstv_mode, 'mode': mode, 'start': start, 'end': start + cap,
        'frequency': float(mhz), 'max_elev': maxel, 'center_hz': target - 264600, 'rate': 2381400,
        'zoom_span': 44100, 'spectra': spectra == 'true', 'pid': int(pid), 'live_file': live_file,
        'doppler': [[t, round(float(d))] for t, d in zip(times, dop)] if dop is not None else []}
json.dump(info, open(out + '.tmp', 'w'))
os.replace(out + '.tmp', out)
PY
}
# remove the panel's files only while they are still this pass's
drop_live() {
  rm -f "${STATUS_DIR}/iss-live-$$.json"
  [ -n "$ISS_LIVE_INFO" ] && [ -n "$LIVE_START" ] || return 0
  if grep -q "\"start\": ${LIVE_START}[,}]" "$ISS_LIVE_INFO" 2>/dev/null; then
    rm -f "$ISS_LIVE_INFO" $ISS_LIVE_SSTV
  fi
  if grep -q "\"start\": ${LIVE_START}[,}]" "$LIVE2_INFO" 2>/dev/null; then
    rm -f "$LIVE2_INFO" "$LIVE2"
  fi
}

# mode_text BAND: "APRS · SSTV · voice" for the live panel and the spectrogram's title
mode_text() {
  awk '{ k = ($1 == "aprs" ? "APRS" : ($1 == "sstv" ? "SSTV" : ($1 == "voice" ? "voice" : "data")))
         if (!(k in seen)) { seen[k] = 1; out = out (out == "" ? "" : " · ") k } } END { print out }' <<< "${B_CH[$1]}"
}

# follows BAND KIND MHZ: an SSTV channel that iq_fm.py should keep on the satellite and narrow (v1.19.0);
# not one that also carries voice (145.800), whose cleaning expects the full width
follows() { [ "$2" == "sstv" ] && ! grep -q "^voice $3 " <<< "${B_CH[$1]}"; }

# follow_args BAND MHZ: iq_fm.py's arguments for it. The channel's samples are kept until the pass is decoded
# (v1.27.0): signal_find.py finds the signal's true place in them and demodulates it again there
tap_file() { echo "$WORK_DIR/$1/tap-$2.cs16"; }
follow_args() { echo " --follow $(hz "$2") --tap $(hz "$2"):$(tap_file "$1" "$2")"; }

# record_band BAND LIVE_INFO LIVE_FILE: record the band; the anchor's FM audio goes to stdout
# (also written to its channel file by the caller), the other channels to their files. Nothing
# else may write to stdout here.
record_band() {
  local band=$1 info=$2 live=$3 idx=${B_IDX[$1]} secs=${B_TIME[$1]} gain=${B_GAIN[$1]} bias=${B_BIAS[$1]}
  local kind mhz proto grsat vf args="" anchor="" akind="" seen=" " center target dop=""
  mkdir -p "$WORK_DIR/$band"
  while read -r kind mhz proto grsat vf; do
    [ -n "$kind" ] || continue
    # steady lines of local interference taken out of the APRS channels (v1.21.0)
    [ "$kind" == "aprs" ] && args="$args --notch $(hz "$mhz")"
    if [ -z "$anchor" ]; then anchor=$mhz; akind=$kind; seen="$seen$mhz "
      follows "$band" "$kind" "$mhz" && { args="$args$(follow_args "$band" "$mhz")"; dop=1; }
      continue
    fi
    if [ "$kind" == "digital" ]; then
      if [ "$proto" != "genesis" ] && ! command -v gr_satellites > /dev/null; then
        log "${LABEL}: its pictures on ${mhz} MHz (${proto}) need gr-satellites (ham_digital: true and the install), left out" "INFO" > /dev/null
        continue
      fi
      args="$args --iq $(hz "$mhz"):$(iq_file "$band" "$mhz")"
      dop=1
    elif [[ "$seen" != *" $mhz "* ]]; then          # one audio channel per frequency (145.800: SSTV and voice)
      args="$args --extra $(hz "$mhz"):$(ch_file "$band" "$mhz")"
      seen="$seen$mhz "
    fi
    # SSTV channels follow the satellite's Doppler, narrower (v1.19.0)
    follows "$band" "$kind" "$mhz" && { args="$args$(follow_args "$band" "$mhz")"; dop=1; }
  done <<< "${B_CH[$band]}"
  if [ "$akind" == "digital" ]; then             # a data anchor: its samples, no audio
    args="$args --iq $(hz "$anchor"):$(iq_file "$band" "$anchor")"
    dop=1
  fi
  target=$(hz "$anchor")
  center=$((target - 264600))                    # the anchor 264.6 kHz above the tuned centre
  if [ -n "$dop" ]; then
    # the Doppler shift through the pass, so the data and SSTV channels follow the satellite
    python3 - "$TLE_FILE" "$SAT_NAME" "$LAT" "$LON" "$EPOCH_START" "$CAPTURE_TIME" "$anchor" "$WORK_DIR/$band/doppler.json" "$IMAGE_PROC_DIR" <<'PY' 2>> "$DOWNLINK_LOG"
import json, sys
tle, sat, lat, lon, start, cap, mhz, out, proc = sys.argv[1:]
sys.path.insert(0, proc)
import spectrogram
start, cap = int(start), int(cap)
times = list(range(start - 60, start + cap + 120, 5))
d = spectrogram.doppler(tle, sat, lat, lon, times, float(mhz) * 1e6)
json.dump([[t, round(float(x), 1)] for t, x in zip(times, d)] if d is not None else [], open(out, 'w'))
PY
    [ -s "$WORK_DIR/$band/doppler.json" ] && args="$args --doppler $WORK_DIR/$band/doppler.json"
  fi
  live_info "$info" "$band" "$(mode_text "$band")" "$anchor" "$live" "$secs"
  local ppm=${B_PPM[$band]:-0} p_args="" t_end part=1 started stopped left gap=0 log_at pargs npz stop why detail i
  [ "$ppm" != "0" ] && p_args="-p $ppm"
  # (stdout is the audio pipe here: the log lines go to the log file only)
  log "Recording ${LABEL} on $(band_label "$band") for ${secs} s on ${B_NAME[$band]} #${idx}: $(cut -d' ' -f1,2 <<< "${B_CH[$band]}" | awk '{ printf "%s%s %s", (NR > 1 ? ", " : ""), toupper($1), $2 } END { print " MHz" }') (max elevation ${SAT_MAX_ELEVATION}°, gain ${gain} dB$([ "$ppm" != 0 ] && echo ", ${ppm} ppm ${B_PPM_FROM[$band]}")$([ "${B_MODE[$band]}" == shared ] && echo ", Raspberry-SatWX's dongle"))" "INFO" > /dev/null
  # A recording that ends early (v1.9.0) is logged with why, and the rest of the pass is recorded
  # (up to 3 parts): the parts' files are joined with silence for the gap, so times still match
  t_end=$(( $(date +%s) + secs ))
  while :; do
    started=$(date +%s)
    left=$(( t_end - started ))
    log_at=$(stat -c %s "$DOWNLINK_LOG" 2>/dev/null || echo 0)
    if [ "$part" -eq 1 ]; then
      pargs=$args npz="$WORK_DIR/$band/spectrum.npz"
    else
      pargs=$(sed -E "s/(\.raw|\.cs16)( |$)/\1.part${part}\2/g" <<< "$args") npz="$WORK_DIR/$band/spectrum.part${part}.npz"
    fi
    if [ "${B_KIND[$band]}" != "rtlsdr" ]; then
      # shellcheck disable=SC2086
      timeout $((left + 10)) "$(sdr_recorder "${B_KIND[$band]}")" -s 2381400 -f "$center" -g "$gain" $p_args -n $((2381400 * left)) -d "$idx" \
          -S "${B_SERIAL[$band]}" -a "$(sdrplay_antenna "$band")" $bias - 2>> "$DOWNLINK_LOG" |
        python3 "$IMAGE_PROC_DIR/iq_fm.py" "$npz" "$center" "$target" $live $pargs --s16 2>> "$DOWNLINK_LOG"
    elif [ "$WIDE" == "true" ]; then
      # shellcheck disable=SC2086
      timeout $((left + 10)) rtl_sdr -s 2381400 -f "$center" -g "$gain" $p_args -n $((2381400 * left)) -d "$idx" $bias - 2>> "$DOWNLINK_LOG" |
        python3 "$IMAGE_PROC_DIR/iq_fm.py" "$npz" "$center" "$target" $live $pargs 2>> "$DOWNLINK_LOG"
    else
      # rtl_fm prints "Tuned to" a frequency 252 kHz higher: it tunes to one side of the signal to
      # keep the DC spike off it, and still listens on the frequency given
      # shellcheck disable=SC2086
      timeout "$left" $RTL_FM -f "${anchor}M" -M fm -s 48000 -r $RATE -g "$gain" $p_args -E dc -d "$idx" $bias - 2>> "$DOWNLINK_LOG"
    fi
    stopped=$(date +%s)
    [ "$part" -gt 1 ] && merge_part "$band" "$part" "$gap"
    left=$(( t_end - stopped ))
    [ "$left" -le 30 ] && break
    stop=$(stop_reason "$band" "$idx" "$started" "$log_at")
    why=${stop%%|*} detail=${stop#*|}
    log "${LABEL} $(band_label "$band"): the recording on ${B_NAME[$band]} #${idx} stopped $(( stopped - started )) s into part ${part}, ${left} s before the end: ${detail}" "WARN" > /dev/null
    rec_stop "$band" "$secs" "$(( secs - left ))" "$why" "$detail"
    case "$why" in satwx|other_pass) break ;; esac
    { [ "$part" -ge 3 ] || [ "$left" -lt 40 ]; } && break
    if [ "$why" == "usb_gone" ]; then           # back on USB, maybe at another index
      i=""
      for _ in $(seq 10); do
        i=$(python3 "$TOOLS/rtlsdr_list.py" index "${B_SERIAL[$band]}" 2>/dev/null)
        [ -n "$i" ] && break
        sleep 3
      done
      if [ -z "$i" ]; then
        log "${LABEL} $(band_label "$band"): ${B_NAME[$band]} ${B_SERIAL[$band]} did not come back" "WARN" > /dev/null
        break
      fi
      idx=$i
      sed -i -E "s/^[0-9]+ /${idx} /" "${SAT_SDR_MARK}-$$-${band}" 2>/dev/null
    else
      sleep 3
    fi
    left=$(( t_end - $(date +%s) ))
    [ "$left" -lt 30 ] && break
    gap=$(( $(date +%s) - stopped ))
    gap_noise "$gap"                              # the anchor's audio keeps its timing
    part=$((part + 1))
    $SQLITE3 "$DB_FILE" "UPDATE rec_stops SET resumed = 1 WHERE id = (SELECT max(id) FROM rec_stops WHERE pass_start = $EPOCH_START);" >> "$DOWNLINK_LOG" 2>&1
    log "${LABEL} $(band_label "$band"): recording the rest of the pass (${left} s, part ${part})" "INFO" > /dev/null
  done
}

# stop_reason BAND INDEX STARTED LOG_OFFSET: why a band's recording ended early, "reason|detail":
# satwx (Raspberry-SatWX took its dongle for a Meteor pass), other_pass (another pass's main band
# took it), usb_gone (the dongle left USB), sdr_error (rtl_sdr said so in the log), unknown
stop_reason() {
  local band=$1 idx=$2 started=$3 at=$4 m i who pid line rec=rtl_sdr
  [ "${B_KIND[$band]}" != rtlsdr ] && rec=${B_KIND[$band]}_rx
  if [ "${B_MODE[$band]}" == "shared" ]; then
    if meteor_sdr_busy || [ -f "$SHARED_DIR/satwx-live.json" ] ||
       python3 -c 'import json,sys,time
d=json.load(open(sys.argv[1])); t=int(sys.argv[2])
sys.exit(0 if any(t - 120 <= p.get("start", 0) <= time.time() + 120 for p in d.get("passes", [])) else 1)' \
         "$SHARED_DIR/satwx-passes.json" "$started" 2>/dev/null; then
      echo "satwx|Raspberry-SatWX took it for a Meteor pass"
      return
    fi
  fi
  for m in "${SAT_SDR_MARK}"-*; do
    [ -f "$m" ] || continue
    read -r i _ who < "$m"
    pid=$(basename "$m" | sed -E 's/^sat-sdr-([0-9]+)-.*/\1/')
    if [ "$i" == "$idx" ] && [ "$who" == "main" ] && [ "$pid" != "$$" ]; then
      echo "other_pass|another pass needed it for its main band"
      return
    fi
  done
  if [ -n "${B_SERIAL[$band]}" ] && [ -z "$(python3 "$TOOLS/rtlsdr_list.py" index "${B_SERIAL[$band]}" 2>/dev/null)" ]; then
    echo "usb_gone|${B_NAME[$band]} ${B_SERIAL[$band]} is no longer on USB (cable, power or hub)"
    return
  fi
  line=$(tail -c +$((at + 1)) "$DOWNLINK_LOG" 2>/dev/null | grep -aE 'cb transfer status|Failed to submit|usb_claim_interface|Short read|async returned|LIBUSB_ERROR|Failed to open|No supported devices|Signal caught|does not answer' | tail -1 | tr -d "'\"" | cut -c1-160)
  if [ -n "$line" ]; then
    echo "sdr_error|${rec}: ${line#"$rec: "}"
    return
  fi
  echo "unknown|${rec} ended without saying why"
}

# rec_stop BAND PLANNED GOT REASON DETAIL: keep a recording that ended early (Admin > Reception, /stats)
rec_stop() {
  local d=${5//\'/}
  $SQLITE3 "$DB_FILE" "INSERT INTO rec_stops (ts, pass_start, sat_name, band, serial, planned, got, reason, detail) VALUES ($(date +%s), $EPOCH_START, '$SAT_NAME', '$1', '${B_SERIAL[$1]}', $2, $3, '$4', '${d:0:200}');" >> "$DOWNLINK_LOG" 2>&1
}

# gap_noise SECONDS: FM audio of no signal (the discriminator's noise, like rtl_fm's with nothing
# there) on stdout, for the gap between two parts of a recording: silence would look like a carrier
gap_noise() {
  python3 -c 'import sys, numpy as np
sys.stdout.buffer.write(np.clip(np.random.default_rng().normal(0, 9000, int(sys.argv[1]) * int(sys.argv[2])), -32767, 32767).astype("<i2").tobytes())' "$1" "$RATE"
}

# merge_part BAND PART GAP: join part PART's channel files and spectra onto the first part's,
# with GAP seconds of no signal between (noise for FM audio, zeros for data channels' samples)
merge_part() {
  python3 - "$WORK_DIR/$1" "$2" "$3" "$RATE" <<'MERGE' 2>> "$DOWNLINK_LOG"
import glob, os, sys
import numpy as np
d, part, gap, rate = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
suffix = '.part' + part


def noise(n):
    return np.clip(np.random.default_rng().normal(0, 9000, n), -32767, 32767).astype('<i2').tobytes()


for f in glob.glob(os.path.join(d, '*' + suffix)):
    base = f[:-len(suffix)]
    per_s = rate * 2 if base.endswith('.raw') else 44100 * 4       # s16 audio, complex int16 IQ
    with open(base, 'ab') as o:
        if base.endswith('.raw'):        # FM audio with no signal is noise, not silence
            o.write(noise(gap * rate))
        else:
            o.write(b'\0' * (gap * per_s))
        with open(f, 'rb') as i:
            while True:
                b = i.read(1 << 20)
                if not b:
                    break
                o.write(b)
    os.remove(f)
p, first = os.path.join(d, 'spectrum' + suffix + '.npz'), os.path.join(d, 'spectrum.npz')
if os.path.isfile(p):
    if os.path.isfile(first):
        a, b = dict(np.load(first)), dict(np.load(p))
        for k in ('t', 'fft', 'zt', 'zoom'):
            if k in a and k in b:
                a[k] = np.concatenate((a[k], b[k]))
        np.savez_compressed(first, **a)
        os.remove(p)
    else:
        os.replace(p, first)
MERGE
}

# --- the dongles -------------------------------------------------------------------------------
if ! prepare_band "$MAIN_BAND" main; then
  log "${LABEL} pass skipped: its $(band_label "$MAIN_BAND") receiver can't be used (see above)" "WARN"
  pass_skipped "$PREP_WHY"
  exit 0
fi
log "${LABEL} records on ${B_NAME[$MAIN_BAND]} #${B_IDX[$MAIN_BAND]} ($(band_label "$MAIN_BAND")$([ "${B_MODE[$MAIN_BAND]}" == shared ] && echo ", shared with Raspberry-SatWX's Meteors, which come first"))" "INFO"
if [ -n "$OTHER_BAND" ] && ! prepare_band "$OTHER_BAND" second; then
  OTHER_BAND=""
fi
ANCHOR_KIND=$(head -1 <<< "${B_CH[$MAIN_BAND]}" | cut -d' ' -f1)
ANCHOR_MHZ=$(head -1 <<< "${B_CH[$MAIN_BAND]}" | cut -d' ' -f2)
MAIN_RAW=$(ch_file "$MAIN_BAND" "$ANCHOR_MHZ")
mkdir -p "$WORK_DIR/$MAIN_BAND"
: > "$MAIN_RAW"

# --- recording ---------------------------------------------------------------------------------
REC_START=$(date +%s)
LIVE_START=$REC_START
# the web panels (this one and Raspberry-SatWX's) link to the running pass (Lib\Recordings)
recording_note "$SAT_NAME" "$EPOCH_START" $((EPOCH_START + CAPTURE_TIME)) "$SAT_MAX_ELEVATION" \
  "${B_SERIAL[$MAIN_BAND]}${OTHER_BAND:+ ${B_SERIAL[$OTHER_BAND]}}" "/passes#live"
if [ -n "$OTHER_BAND" ]; then
  mkdir -p "$WORK_DIR/$OTHER_BAND"
  ( record_band "$OTHER_BAND" "$LIVE2_INFO" "$LIVE2" > "$(ch_file "$OTHER_BAND" "$(head -1 <<< "${B_CH[$OTHER_BAND]}" | cut -d' ' -f2)")"
    touch "$WORK_DIR/$OTHER_BAND/done" ) &
  second_pid=$!
fi
# the live SSTV picture, from the main band's SSTV channel
sstv_main=$(awk '$1 == "sstv" { print $2; exit }' <<< "${B_CH[$MAIN_BAND]}")
if [ -n "$sstv_main" ] && [ -n "$ISS_LIVE_INFO" ]; then
  sf=$(ch_file "$MAIN_BAND" "$sstv_main"); : > "$sf"
  rm -f $ISS_LIVE_SSTV
  "$DOWNLINK_HOME/scripts/live_sstv.sh" "$sf" "$RATE" "$LIVE_START" >> "$DOWNLINK_LOG" 2>&1 &
  live_sstv_pid=$!
fi
if [ "$ANCHOR_KIND" == "aprs" ]; then
  # APRS decoded live: the Satellites map and the Live log show the stations as they are heard
  LIVE_JSON="${STATUS_DIR}/aprs-live.json"
  LIVE_CSV="${STATUS_DIR}/aprs-live.csv"
  if [ -f "$LIVE_JSON" ] && pgrep -f "$SAT_RUNNING" | grep -vqx "$$"; then
    LIVE_JSON="$WORK_DIR/aprs-live.json" LIVE_CSV="$WORK_DIR/aprs-live.csv"   # another pass is live
  fi
  rm -f "$LIVE_CSV"
  printf 'ADEVICE stdin null\nCHANNEL 0\nMODEM 1200\n' > "$WORK_DIR/direwolf.conf"
  printf '{"base":"%s","sat":"%s","start":%s,"end":%s,"frequency":%s}\n' "$FILENAME_BASE" "$SAT_NAME" "$(date +%s)" \
    "$(( $(date +%s) + ${B_TIME[$MAIN_BAND]} ))" "$ANCHOR_MHZ" > "$LIVE_JSON"
  ( tail -n +1 -F --pid=$$ "$LIVE_CSV" 2>/dev/null | python3 -u "$IMAGE_PROC_DIR/aprs_pass.py" --follow 2>/dev/null |
      while IFS= read -r heard; do log "APRS heard $heard" "INFO"; done ) &
  record_band "$MAIN_BAND" "$ISS_LIVE_INFO" "$ISS_LIVE" | tee "$MAIN_RAW" |
    direwolf -c "$WORK_DIR/direwolf.conf" -r $RATE -b 16 -n 1 -t 0 -a 0 -q hd -L "$LIVE_CSV" - \
    > "$WORK_DIR/$MAIN_BAND/direwolf-$ANCHOR_MHZ.out" 2>&1
  sleep 1                                       # the last packet into the log
  pkill -f "tail -n [+]1 -F --pid=$$ $LIVE_CSV" 2>/dev/null
  [ -s "$LIVE_CSV" ] && cp "$LIVE_CSV" "$WORK_DIR/$MAIN_BAND/aprs-$ANCHOR_MHZ.csv"
  [ "$LIVE_JSON" == "${STATUS_DIR}/aprs-live.json" ] && rm -f "$LIVE_JSON"
else
  record_band "$MAIN_BAND" "$ISS_LIVE_INFO" "$ISS_LIVE" > "$MAIN_RAW"
fi
[ -n "$live_sstv_pid" ] && { kill "$live_sstv_pid" 2>/dev/null; wait "$live_sstv_pid" 2>/dev/null; live_sstv_pid=""; }
rm -f "${SAT_SDR_MARK}-$$-${MAIN_BAND}"
if [ -n "$second_pid" ]; then
  wait "$second_pid" 2>/dev/null
  second_pid=""
  rm -f "${SAT_SDR_MARK}-$$-${OTHER_BAND}"
fi
shared_unhold
drop_live
recording_done
recorded=$(stat -c %s "$MAIN_RAW" 2>/dev/null || echo 0)
[ -s "$WORK_DIR/$MAIN_BAND/spectrum.npz" ] && recorded=$((recorded + 100000))
other_recorded=0
[ -n "$OTHER_BAND" ] && [ -s "$WORK_DIR/$OTHER_BAND/spectrum.npz" ] && other_recorded=1
if [ "$recorded" -le 1000 ] && [ "$other_recorded" -eq 0 ]; then
  why=""
  grep -q "usb_claim_interface error" <(tail -c 20000 "$DOWNLINK_LOG" 2>/dev/null) && why=" (it was in use by another program)"
  log "${LABEL}: nothing was recorded: ${B_NAME[$MAIN_BAND]} #${B_IDX[$MAIN_BAND]} could not be opened${why}" "WARN"
  pass_skipped sdr_busy
  exit 0
fi
log "Recorded ${LABEL}: $(( (recorded > 100000 ? recorded - 100000 : recorded) / 2 / RATE )) s of the $(band_label "$MAIN_BAND") anchor's audio$([ "$other_recorded" -eq 1 ] && echo ", and the $(band_label "$OTHER_BAND") band")" "INFO"

# --- decoding ----------------------------------------------------------------------------------
N_SSTV=0
DIGI=0
DIGI_FRAMES=0
DIGI_TLM=0
VOICE=0
VOICE_PNG=""
has_spectrogram=0
APRS_ALL="$WORK_DIR/aprs-all.csv"
DW_ALL="$WORK_DIR/direwolf-all.out"
: > "$DW_ALL"
APRS_MHZ=""

# band_spectrogram BAND: the band's spectrogram (the main band's is the card: -spectrogram.png,
# the other band's -spectrogram-<band>.png), kept whatever was heard
band_spectrogram() {
  local band=$1 npz="$WORK_DIR/$1/spectrum.npz" suffix="" kind mhz name iq chans=()
  [ -s "$npz" ] || return 1
  [ "$band" != "$MAIN_BAND" ] && suffix="-$band"
  while read -r kind mhz _ _ name; do
    case "$kind" in
      sstv) name=SSTV iq=$(tap_file "$band" "$mhz") ;;
      digital) name=data iq=$(iq_file "$band" "$mhz") ;;
      aprs) name=APRS iq="" ;;
      voice) name=${name:-voice} iq="" ;;
      *) continue ;;
    esac
    chans+=("$mhz=$name=$iq")
  done <<< "${B_CH[$band]}"
  nice -n 10 python3 "$IMAGE_PROC_DIR/spectrogram.py" render-iq "$npz" "${IMAGE_FILE_BASE}-spectrogram${suffix}.png" \
    "$SAT_NAME" "$TLE_FILE" "$LAT" "$LON" "${MIN_ELEVATION:-20}" "$(band_label "$band"): $(mode_text "$band")" "${chans[@]}" >> "$DOWNLINK_LOG" 2>&1 || return 1
  "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-spectrogram${suffix}.png" "${IMAGE_THUMB_BASE}-spectrogram${suffix}.png" >> "$DOWNLINK_LOG" 2>&1
  spectro_thumbs "${IMAGE_FILE_BASE}" "${IMAGE_THUMB_BASE}" "${suffix#-}"
  [ -z "$suffix" ] && has_spectrogram=1
  log "Spectrogram of the $(band_label "$band") band saved (with full-resolution pictures)" "INFO"
}

# sstv_tune BAND MHZ AUDIO: the SSTV channel demodulated again around the signal found in it (v1.27.0);
# nothing found: the audio stays as it was recorded
sstv_tune() {
  local tap out line
  tap=$(tap_file "$1" "$2")
  [ -s "$tap" ] || return 0
  out=$(nice -n 10 python3 "$IMAGE_PROC_DIR/signal_find.py" tune "$tap" "$3" 2>> "$DOWNLINK_LOG")
  rm -f "$tap"
  while read -r line; do [ -n "$line" ] && log "${LABEL} SSTV ${2} MHz: ${line}" "INFO"; done < <(
    python3 -c 'import json, sys, time
try:
    import numpy as np
    began = float(np.load(sys.argv[3])["t"][0])            # when the first sample came
except (OSError, KeyError, ValueError, IndexError):
    began = float(sys.argv[2])
for s in json.loads(sys.argv[1] or "{}").get("signals", []):
    a, b = (time.strftime("%H:%M:%S", time.localtime(began + s[k])) for k in ("start", "end"))
    print("a signal from %s to %s, %+.1f kHz from where it was expected: decoded around it" % (a, b, s["offset_hz"] / 1e3))' \
      "$out" "$REC_START" "$WORK_DIR/$1/spectrum.npz" 2>> "$DOWNLINK_LOG")
}

. "$SCRIPTS_DIR/sstv_add.sh"            # sstv_add (shared with redecode.sh)

# voice_channel RAW MHZ FILE: FM voice, the talking kept (voice_clean.py); FILE voice or repeater
voice_channel() {
  local n secs nv what
  what=$([ "$3" == repeater ] && echo "repeater" || echo "FM voice")
  read -r n secs nv < <(nice -n 10 python3 "$IMAGE_PROC_DIR/voice_clean.py" "$1" $RATE "$REC_START" \
                     "${IMAGE_FILE_BASE}-$3" --freq "$2" --sat "$SAT_NAME" --label "${LABEL} ${what}" 2>> "$DOWNLINK_LOG" | tail -1)
  if [ "${n:-0}" -gt 0 ] 2>/dev/null; then
    [ -f "${IMAGE_FILE_BASE}-$3.png" ] &&
      "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-$3.png" "${IMAGE_THUMB_BASE}-$3.png" >> "$DOWNLINK_LOG" 2>&1
    log "${LABEL} ${what} (${2} MHz): ${n} stretch(es) kept, ${secs} s (${nv:-0} with speech, noise-filtered; the others as heard)" "INFO"
    VOICE=1
    [ -n "$VOICE_PNG" ] || VOICE_PNG="${IMAGE_FILE_BASE}-$3.png"
  else
    log "${LABEL} ${what} (${2} MHz): nobody heard on it in this pass" "INFO"
  fi
}

. "$SCRIPTS_DIR/digital_channel.sh"     # digital_channel (shared with redecode.sh)

# freq_check BAND: where the satellite's signal sat in the band's anchor channel (freq_offset.py),
# kept per RTL-SDR so its frequency correction is learned (ppm.py, v1.9.0)
freq_check() {
  local band=$1 out off snr mhz ideal
  [ -s "$WORK_DIR/$band/spectrum.npz" ] || return 0
  out=$(nice -n 10 python3 "$IMAGE_PROC_DIR/freq_offset.py" npz "$WORK_DIR/$band/spectrum.npz" "$TLE_FILE" \
          "$SAT_NAME" "$LAT" "$LON" 2>> "$DOWNLINK_LOG")
  read -r off snr mhz <<< "$(python3 -c 'import json,sys; d=json.loads(sys.argv[1] or "{}"); print(d.get("offset_hz", ""), d.get("snr", ""), d.get("mhz", ""))' "$out" 2>/dev/null)"
  if [ -z "$off" ] || [ -z "$mhz" ]; then
    log "${LABEL} $(band_label "$band"): no signal clear enough to check ${B_NAME[$band]} #${B_IDX[$band]}'s frequency" "DEBUG"
    return 0
  fi
  ideal=$(ppm_tool record "$EPOCH_START" "$SAT_NAME" "$band" "${B_SERIAL[$band]}" "$mhz" "$off" "$snr" "${B_PPM[$band]:-0}")
  log "${LABEL} $(band_label "$band"): the signal sat ${off} Hz from its expected frequency (recorded at ${B_PPM[$band]:-0} ppm; this pass suggests ${ideal} ppm for ${B_NAME[$band]} ${B_SERIAL[$band]:-#${B_IDX[$band]}})" "INFO"
}

# interference_check BAND: steady lines inside the satellite's channels (interference.py, v1.22.0), for
# the Home page's warning and Admin > Interference
interference_check() {
  local band=$1 npz="$WORK_DIR/$1/spectrum.npz" kind mhz db line
  [ -s "$npz" ] || return 0
  while read -r kind mhz db line; do
    [ "${db:-0}" -ge 15 ] 2>/dev/null &&
      log "${LABEL} ${kind^^} ${mhz} MHz: a steady signal ${db} dB over the noise was in its channel (${line} MHz): local interference" "WARN"
  done < <(nice -n 10 python3 "$TOOLS/interference.py" pass "$npz" "$SAT_NAME" "$EPOCH_START" "$STATUS_DIR/interference.json" \
             $(awk 'NF { printf "%s:%s ", $1, $2 }' <<< "${B_CH[$band]}") 2>> "$DOWNLINK_LOG")
}

for band in $MAIN_BAND $OTHER_BAND; do
  band_spectrogram "$band"
  freq_check "$band"
  interference_check "$band"
  while read -r kind mhz proto grsat vf; do
    [ -n "$kind" ] || continue
    case "$kind" in
      sstv)
        f=$(ch_file "$band" "$mhz")
        [ -s "$f" ] || continue
        sstv_tune "$band" "$mhz" "$f"
        log "Decoding SSTV ($(band_label "$band"), ${mhz} MHz)" "INFO"
        sstv_add "$(band_label "$band")" < <(nice -n 10 python3 "$IMAGE_PROC_DIR/sstv_decode.py" "$f" "$WORK_DIR/sstv-${mhz}" --rate $RATE 2>> "$DOWNLINK_LOG") ;;
      aprs)
        f=$(ch_file "$band" "$mhz")
        APRS_MHZ=${APRS_MHZ:-$mhz}
        if [ ! -s "$WORK_DIR/$band/aprs-$mhz.csv" ] && [ ! -s "$WORK_DIR/$band/direwolf-$mhz.out" ] && [ -s "$f" ]; then
          printf 'ADEVICE stdin null\nCHANNEL 0\nMODEM 1200\n' > "$WORK_DIR/direwolf.conf"
          direwolf -c "$WORK_DIR/direwolf.conf" -r $RATE -b 16 -n 1 -t 0 -a 0 -q hd -L "$WORK_DIR/$band/aprs-$mhz.csv" - \
            < "$f" > "$WORK_DIR/$band/direwolf-$mhz.out" 2>&1
        fi
        log "APRS on ${mhz} MHz ($(band_label "$band")): $(grep -c '^\[' "$WORK_DIR/$band/direwolf-$mhz.out" 2>/dev/null) packet(s)" "INFO"
        if [ -s "$WORK_DIR/$band/aprs-$mhz.csv" ]; then
          if [ -s "$APRS_ALL" ]; then tail -n +2 "$WORK_DIR/$band/aprs-$mhz.csv" >> "$APRS_ALL"
          else cp "$WORK_DIR/$band/aprs-$mhz.csv" "$APRS_ALL"; fi
        fi
        cat "$WORK_DIR/$band/direwolf-$mhz.out" >> "$DW_ALL" 2>/dev/null ;;
      voice)
        f=$(ch_file "$band" "$mhz")
        [ -s "$f" ] && voice_channel "$f" "$mhz" "$vf" ;;
      digital)
        f=$(iq_file "$band" "$mhz")
        [ -s "$f" ] || continue
        digital_channel "$f" "$mhz" "$proto" "$grsat"
        # the raw signal, for decoding again later (keep_data_recordings, redecode.sh)
        if [ "${KEEP_DATA_RECORDINGS:-0}" -gt 0 ]; then
          mkdir -p "$SAT_AUDIO_DIR"
          mv "$f" "${AUDIO_FILE_BASE}-${mhz}.cs16" 2>> "$DOWNLINK_LOG" || rm -f "$f"
        else
          rm -f "$f"
        fi ;;
    esac
  done <<< "${B_CH[$band]}"
done
[ "$DIGI" -gt 0 ] && log "${LABEL}: ${DIGI} picture(s) from data" "INFO"

stations=0
if [ -n "$APRS_MHZ" ]; then
  if [ -s "$APRS_ALL" ]; then
    stations=$(python3 "$IMAGE_PROC_DIR/aprs_pass.py" "$APRS_ALL" "$DW_ALL" "$TLE_FILE" "$SAT_NAME" \
               "$EPOCH_START" $((EPOCH_START + CAPTURE_TIME)) "$LAT" "$LON" "$IMAGE_FILE_BASE" "$APRS_MHZ" 2>> "$DOWNLINK_LOG" | tail -1)
  fi
  [[ "$stations" =~ ^[0-9]+$ ]] || stations=0
  if [ "$stations" -gt 0 ]; then
    log "APRS: ${stations} station(s), $(grep -c '^\[' "$DW_ALL" 2>/dev/null) packet(s) heard through ${LABEL}" "INFO"
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-aprs-map.png" "${IMAGE_THUMB_BASE}-aprs-map.png" >> "$DOWNLINK_LOG" 2>&1
  else
    log "No APRS packets heard in this ${LABEL} pass" "INFO"
    rm -f "${IMAGE_FILE_BASE}-aprs-map.png" "${IMAGE_FILE_BASE}-aprs.json"
  fi
fi
n=$N_SSTV
[ "$n" -eq 0 ] && grep -q '^sstv ' <<< "${B_CH[$MAIN_BAND]}${OTHER_BAND:+
${B_CH[$OTHER_BAND]}}" && log "No SSTV pictures in this ${LABEL} pass (no event, or too weak)" "INFO"

if [ $((n + DIGI + stations + VOICE + DIGI_TLM)) -eq 0 ] && [ "$has_spectrogram" -eq 0 ]; then
  log "Nothing decoded in this ${LABEL} pass and no spectrogram: nothing kept" "INFO"
  forget_pass
  exit 0
fi

# the card's picture: SSTV, else data pictures, else the APRS map, else the voice, else the spectrogram
if [ "$n" -gt 0 ]; then
  cp "${IMAGE_THUMB_BASE}-SSTV_1.jpg" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg"
elif [ "$DIGI" -gt 0 ]; then
  cp "${IMAGE_THUMB_BASE}-DIGI_1.jpg" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg"
elif [ "$stations" -gt 0 ]; then
  "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-aprs-map.png" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg" >> "$DOWNLINK_LOG" 2>&1
elif [ -n "$VOICE_PNG" ] && [ -f "$VOICE_PNG" ]; then
  "$IMAGE_PROC_DIR/thumbnail.sh" 300 "$VOICE_PNG" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg" >> "$DOWNLINK_LOG" 2>&1
else
  "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-spectrogram.png" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg" >> "$DOWNLINK_LOG" 2>&1
fi

# the recordings, for decoding again later (keep_recordings): the main band's anchor as
# <base>.wav, every other audio channel as <base>-<MHz>.wav; the newest N passes stay
if [ "${KEEP_RECORDINGS:-0}" -gt 0 ]; then
  mkdir -p "$SAT_AUDIO_DIR"
  for band in $MAIN_BAND $OTHER_BAND; do
    for f in "$WORK_DIR/$band"/ch-*.raw; do
      [ -s "$f" ] || continue
      mhz=$(basename "$f" .raw); mhz=${mhz#ch-}
      out="${AUDIO_FILE_BASE}-${mhz}.wav"
      [ "$f" == "$MAIN_RAW" ] && out="${AUDIO_FILE_BASE}.wav"
      $SOX -t raw -r $RATE -e signed -b 16 -c 1 "$f" "$out" >> "$DOWNLINK_LOG" 2>&1
    done
  done
  log "Recordings kept in ${SAT_AUDIO_DIR}" "INFO"
  # the passes by their base (SAT-YYYYmmdd-HHMMSS): the newest KEEP_RECORDINGS keep all their files
  ls -1t "$SAT_AUDIO_DIR"/*.wav "$SAT_AUDIO_DIR"/*.kss "$SAT_AUDIO_DIR"/*.ssdv 2>/dev/null |
    sed -nE 's#^(.*/[^/]*-[0-9]{8}-[0-9]{6})([-.].*)?$#\1#p' | awk '!seen[$0]++' | tail -n +$((KEEP_RECORDINGS + 1)) |
    while read -r old; do
      for x in "$old".* "$old"-*; do [[ "$x" == *.cs16 ]] || rm -f "$x"; done
    done
fi
# the data channels' raw signals: the newest KEEP_DATA_RECORDINGS passes of this satellite
if [ -d "$SAT_AUDIO_DIR" ]; then
  ls -1t "$SAT_AUDIO_DIR"/*.cs16 2>/dev/null |
    sed -nE 's#^(.*/[^/]*-[0-9]{8}-[0-9]{6})-[0-9.]+\.cs16$#\1#p' | awk '!seen[$0]++' |
    tail -n +$((${KEEP_DATA_RECORDINGS:-0} + 1)) |
    while read -r old; do rm -f "$old"-*.cs16; done
fi

polar_direction=0
if [[ "${PRODUCE_POLAR_DIRECTION}" == "true" ]]; then
  python3 "$IMAGE_PROC_DIR/polar_plot.py" "$SAT_NAME" "$TLE_FILE" "$EPOCH_START" $((EPOCH_START + CAPTURE_TIME)) \
    "$LAT" "$LON" "${MIN_ELEVATION:-20}" "$PASS_DIRECTION" "${IMAGE_FILE_BASE}-polar-direction.png" direction >> "$DOWNLINK_LOG" 2>&1 &&
    "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-polar-direction.png" "${IMAGE_THUMB_BASE}-polar-direction.png" >> "$DOWNLINK_LOG" 2>&1 &&
    polar_direction=1
fi
daylight=0
[ "$(python3 "$TOOLS/sun.py" $((EPOCH_START + CAPTURE_TIME / 2)))" -gt 0 ] && daylight=1
# sat_type 3 (pictures, voice or data) unless only APRS was heard (4); img_count the pictures
# (4: the stations), stations the APRS stations either way
pics=$((n + DIGI))
if [ "$pics" -eq 0 ] && [ "$stations" -gt 0 ] && [ "$VOICE" -eq 0 ]; then st=4; cnt=$stations; else st=3; cnt=$pics; fi
decoded=$(( pics + stations + VOICE + DIGI_TLM > 0 ))
$SQLITE3 "$DB_FILE" "INSERT OR REPLACE INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, stations, decoded, has_spectrogram, has_polar_az_el, has_polar_direction, gain) \
                     VALUES ($EPOCH_START, \"$PASS_REL\", $daylight, $st, $cnt, $stations, $decoded, $has_spectrogram, 0, $polar_direction, ${B_GAIN[$MAIN_BAND]});" >> "$DOWNLINK_LOG" 2>&1
pass_id=$($SQLITE3 "$DB_FILE" "SELECT id FROM decoded_passes WHERE pass_start = $EPOCH_START;")
$SQLITE3 "$DB_FILE" "UPDATE predict_passes SET is_active = 0 WHERE pass_start = $EPOCH_START;" >> "$DOWNLINK_LOG" 2>&1
log "${LABEL} pass added to the site: ${n} SSTV picture(s), ${DIGI} from data, ${stations} APRS station(s)$([ "$DIGI_TLM" -gt 0 ] && echo ", ${DIGI_TLM} telemetry message(s)")$([ "$VOICE" -eq 1 ] && echo ", with voice")" "INFO"
amateur_day_later "$EPOCH_START"
if [ "$pics" -gt 0 ]; then
  discord_pass "$PASS_REL" "$daylight" "$SAT_NAME" "$EPOCH_START" "$SAT_MAX_ELEVATION" "$PASS_DIRECTION" "$CAPTURE_TIME" "$pass_id" || true
elif [ "$stations" -gt 0 ]; then
  discord_pass "$PASS_REL" "$daylight" "${SAT_NAME}-APRS" "$EPOCH_START" "$SAT_MAX_ELEVATION" "$PASS_DIRECTION" "$CAPTURE_TIME" "$pass_id" || true
fi
log "Total processing time: $(date -ud "@$(( $(date +%s) - TIMER_START ))" +'%H:%M.%S')" "INFO"
exit 0
