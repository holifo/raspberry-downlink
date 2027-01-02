#!/bin/bash
#
# Purpose: Common code that is likely loaded in most of the scripts
#          within this framework. Handles things such as a start date/time,
#          logging, and other various "common" functionality.

# Numbers with a decimal point and dates in English for the programs, whatever the system's language
# (v1.21.0, public pull request 19 by Boubik): with Czech or German formats awk wrote a gain of 49.6 as
# 49,6, which SQLite refused, and atq's dates couldn't be read back. LC_ALL would win over both.
if [ -n "${LC_ALL:-}" ]; then
  export LANG="$LC_ALL"
  unset LC_ALL
fi
export LC_NUMERIC=C LC_TIME=C

declare -A levels=([DEBUG]=0 [INFO]=1 [WARN]=2 [ERROR]=3)
log_level=${LOG_LEVEL}

# log function
log() {
  local log_message=$1
  local log_priority=$2

  # check if level exists and is of the right level to log
  [[ ${levels[$log_priority]} ]] || return 1
  (( ${levels[$log_priority]} < ${levels[$log_level]} )) && return 2

  # log in place (which for at jobs end up in the linux mail)
  echo "${log_priority} : ${log_message}"

  # log output to a log file
  echo $(date '+%d-%m-%Y %H:%M') $0 "${log_priority} : ${log_message}" >> "$DOWNLINK_LOG"
}

# run as a normal user for any scripts within
if [ $EUID -eq 0 ]; then
  log "This script shouldn't be run as root." "ERROR"
  exit 1
fi

# binary helpers
CONVERT="/usr/bin/convert"
# the recordings: one folder per satellite (/srv/audio/amateur/<SAT>/)
AMATEUR_AUDIO_OUTPUT="${AMATEUR_AUDIO_OUTPUT:-/srv/audio/amateur}"
# v2.8.0: every file has its place (docs/folders.md). A pass's pictures go to
#   $IMAGE_OUTPUT/amateur/<SAT>/<YYYY-MM-DD>/<base>-*  (thumbnails the same under thumb/)
# and decoded_passes.file_path holds that relative path, so the web panel finds them as before.
# pass_rel BASE prints it: ISS-20261203-072921 -> amateur/ISS/2026-12-03/ISS-20261203-072921
pass_rel() {
  local base=$1 sat=${1%-*-*} d cat=amateur
  d=$(echo "$base" | sed -nE 's/.*-([0-9]{4})([0-9]{2})([0-9]{2})-[0-9]{6}$/\1-\2-\3/p')
  echo "${cat}/${sat}/${d:-undated}/${base}"
}
# pass_dirs REL: makes the pass's picture and thumbnail folders
pass_dirs() { mkdir -p "$(dirname "$IMAGE_OUTPUT/$1")" "$(dirname "$IMAGE_OUTPUT/thumb/$1")"; }
# small status files the web panel reads (live.json, iss-live*.json, sdr.json, update.json, …)
STATUS_DIR="${IMAGE_OUTPUT:-/srv/images}/live"
[ -d "$STATUS_DIR" ] || mkdir -p "$STATUS_DIR" 2>/dev/null
SOX="/usr/bin/sox"
PREDICT="${PREDICT:-/usr/bin/predict}"
RTL_FM="$(command -v rtl_fm || echo /usr/bin/rtl_fm)"
SQLITE3="/usr/bin/sqlite3"

# base directories for scripts
SCRIPTS_DIR="${DOWNLINK_HOME}/scripts"
IMAGE_PROC_DIR="${SCRIPTS_DIR}/image_processors"

# The weather satellites are Raspberry-SatWX's since the split (v1.0.0, docs/two_projects.md). Both
# projects can run on one Pi: they share ~/.ground-station (same user). Raspberry-SatWX writes there
# which RTL-SDR it records the Meteors with (claims-satwx.json), its Meteor passes
# (satwx-passes.json) and the recording in progress (satwx-live.json); this project writes its own
# dongle (claims-downlink.json), its passes (downlink-passes.json) and, while a recording borrows
# Raspberry-SatWX's dongle (sdr_2m: meteor), holds/<pid> ("<index> <serial>"), so its Meteor pass
# can stop it: Meteor passes come first. Each project schedules and removes only its own `at` jobs.
SHARED_DIR="${HOME}/.ground-station"
[ -d "$SHARED_DIR/holds" ] || mkdir -p "$SHARED_DIR/holds" 2>/dev/null
PROJECT=downlink
. "$DOWNLINK_HOME/scripts/recording_note.sh"      # the running recordings and this web panel's address (v1.30.0)
# The "Meteor dongle" the rest of these scripts know about is Raspberry-SatWX's: its serial, or
# none (no Raspberry-SatWX here, or it records with another receiver), when every RTL-SDR is ours. Its
# SDRplay, Airspy or MiriSDR counts too when this project can use it; RECEIVER_TYPE below is "rtlsdr" for it as well:
# it only says that there is a receiver shared with Raspberry-SatWX.
satwx_meteor_serial() {
  [ -f "$SHARED_DIR/claims-satwx.json" ] || [ -f "$HOME/.raspberry-satwx.conf" ] || return 0
  python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" satwx 2>/dev/null
}
SATWX_METEOR_SERIAL=$(satwx_meteor_serial)
if [ -n "$SATWX_METEOR_SERIAL" ]; then
  USE_DEVICE_STRING=true; METEOR_M2_3_SDR_DEVICE_ID=$SATWX_METEOR_SERIAL; RECEIVER_TYPE=rtlsdr
else
  USE_DEVICE_STRING=false; METEOR_M2_3_SDR_DEVICE_ID=0; RECEIVER_TYPE=none
fi
export USE_DEVICE_STRING METEOR_M2_3_SDR_DEVICE_ID RECEIVER_TYPE   # tools/pass_plan.py reads them

# a capture script that is running (its process, not an editor or a shell that mentions it);
# receive_iss.sh is the name before v1.5.0 (an `at` job scheduled before the update still runs it)
SAT_RUNNING='^(/usr)?/bin/bash [^ ]*/receive_(sat|iss)\.sh '
# meteor_sdr_busy: true while Raspberry-SatWX records a Meteor pass with its RTL-SDR (`satdump live`
# runs and its satwx-live.json "end" is not over); after that its script goes on processing for
# minutes with the dongle already free (v1.57.1)
meteor_sdr_busy() {
  pgrep -f '(^|/)satdump live meteor_' >/dev/null || return 1
  local end
  end=$(sed -n 's/.*"end": *\([0-9]*\).*/\1/p' "$SHARED_DIR/satwx-live.json" 2>/dev/null)
  [ -z "$end" ] && return 0
  [ $(( end + 15 )) -gt "$(date +%s)" ]
}
# satwx_next_meteor: the start (epoch) of Raspberry-SatWX's next Meteor pass on its dongle, if any
satwx_next_meteor() {
  [ -f "$SHARED_DIR/satwx-passes.json" ] || return 0
  python3 -c 'import json,sys,time
d=json.load(open(sys.argv[1])); now=time.time()
s=[p["start"] for p in d.get("passes", []) if p.get("start", 0) > now]
print(min(s) if s else "")' "$SHARED_DIR/satwx-passes.json" 2>/dev/null
}

# while a band records: tmp/sat-sdr-<pid>-<band> holds "<index> <dedicated|shared> <main|second>"
# (receive_sat.sh): a pass's main band takes its dongle from another pass's second band
SAT_SDR_MARK="${DOWNLINK_HOME}/tmp/sat-sdr"

# The RTL-SDRs (v1.5.0): one per band, sdr_70cm_device and sdr_2m_device (empty = automatic,
# "meteor" = Raspberry-SatWX's Meteor dongle on this Pi, shared: its Meteor passes come first),
# a satellite's own in sat_sdrs ("NAME=DONGLE" for its bands, "NAME/2m=DONGLE" for one).
# sat_sdr_want NAME BAND: the dongle setting for NAME's recording on BAND
sat_sdr_want() {
  local name=${1^^} band=$2 e k v want="" own=""
  [ "$band" == "2m" ] && want="${SDR_2M_DEVICE:-}" || want="${SDR_70CM_DEVICE:-}"
  for e in ${SAT_SDRS:-}; do
    k=${e%%=*}; v=${e#*=}; k=${k^^}
    [ "$k" == "${name}/${band^^}" ] && { own=$v; break; }
    [ "$k" == "$name" ] && own=$v
  done
  echo "${own:-$want}"
}
# band_sdr BAND [NAME]: the RTL-SDR for a recording on BAND (2m, 70cm), NAME's own when sat_sdrs
# has one: prints "<index> <mode>", mode dedicated, shared (Raspberry-SatWX's Meteor dongle) or
# none ("- none")
band_sdr() {
  local meteor=0 w70 w2
  [ "$USE_DEVICE_STRING" == "true" ] && meteor="${METEOR_M2_3_SDR_DEVICE_ID:-0}"
  w70=${SDR_70CM_DEVICE:-}; w2=${SDR_2M_DEVICE:-}
  if [ -n "${2:-}" ]; then
    [ "$1" == "2m" ] && w2=$(sat_sdr_want "$2" 2m) || w70=$(sat_sdr_want "$2" 70cm)
  fi
  python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" band "$1" "$w70" "$w2" "$meteor" "${RECEIVER_TYPE:-rtlsdr}" 2>> "${DOWNLINK_LOG:-/dev/null}" ||
    echo "- none"
}
band_of_mhz() { if is_2m "$1"; then echo 2m; else echo 70cm; fi; }
band_label() { case "$1" in 2m) echo "2 m" ;; 70cm) echo "70 cm" ;; *) echo "$1" ;; esac; }

# SDRplay receivers (v1.25.0): recorded by scripts/tools/sdrplay_rx.c, which the install builds
SDRPLAY_RX="${SDRPLAY_RX:-/usr/local/bin/rd1-sdrplay-rx}"
# an Airspy's and a MiriSDR's (v1.26.0): scripts/tools/sdr_rx.c, built when the install sees one
AIRSPY_RX="${AIRSPY_RX:-/usr/local/bin/rd1-airspy-rx}"
MIRISDR_RX="${MIRISDR_RX:-/usr/local/bin/rd1-mirisdr-rx}"
export SDRPLAY_RX AIRSPY_RX MIRISDR_RX
# a receiver kind's recorder and its name in the log
sdr_recorder() { case "$1" in sdrplay) echo "$SDRPLAY_RX" ;; airspy) echo "$AIRSPY_RX" ;; mirisdr) echo "$MIRISDR_RX" ;; *) echo rtl_sdr ;; esac; }
sdr_name() { case "$1" in sdrplay) echo SDRplay ;; airspy) echo Airspy ;; mirisdr) echo MiriSDR ;; *) echo RTL-SDR ;; esac; }
# the commands that record from receiver number INDEX, for pgrep -f and pkill -f
sdr_users() { echo "(rtl_(sdr|fm)|rd1-(sdrplay|airspy|mirisdr)-rx) .*-d $1( |\$)"; }
sdr_kind() { python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" kind "$1" 2>/dev/null || echo rtlsdr; }
# sdrplay_antenna BAND: the socket sdrplay_antennas ("70cm=B 2m=A") gives a band, else A
sdrplay_antenna() {
  local e
  for e in ${SDRPLAY_ANTENNAS:-}; do [ "${e%%=*}" == "$1" ] && { echo "${e#*=}"; return; }; done
  echo A
}
# sdrplay_ready LABEL: does SDRplay's service list a receiver? It can lose one (plugged in after it
# started, a USB hiccup); then the service is restarted once (sudo rule 040_rd1-sdrplay-restart)
# unless another recording is using it. 1 when there is still none.
sdrplay_ready() {
  timeout 20 "$SDRPLAY_RX" -l 2>/dev/null | grep -q . && return 0
  if pgrep -f '(^|/)rd1-sdrplay-rx -s ' >/dev/null || pgrep -f '(^|/)satdump .*sdrplay' >/dev/null; then
    log "$1: SDRplay's service lists no free receiver (one is recording)" "WARN"
    return 1
  fi
  log "$1: SDRplay's service lists no receiver: restarting it" "WARN"
  sudo -n systemctl restart sdrplay 2>/dev/null || log "Could not restart the sdrplay service (run ./install_and_upgrade.sh once)" "WARN"
  sleep 5
  timeout 20 "$SDRPLAY_RX" -l 2>/dev/null | grep -q . && return 0
  log "$1: still no SDRplay receiver: unplug it for a few seconds and plug it back in, or restart the computer (docs/sdrplay.md)" "ERROR"
  return 1
}

# sdr_wait_free INDEX LABEL (v2.23.3): wait up to 45 s while another program has RTL-SDR #INDEX
# open (a band scan or self-test still letting go of it, a recording of another pass), logging who;
# returns 1 when it is still held. An RTL-SDR in use can't be opened: rtl_fm / rtl_sdr print
# "usb_claim_interface error -6" and record nothing.
sdr_wait_free() {
  local idx=$1 label=$2 who i
  for i in $(seq 15); do
    who=$(python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" holders "$idx" 2>/dev/null)
    [ -z "$who" ] && return 0
    [ "$i" -eq 1 ] && log "${label}: RTL-SDR #${idx} is in use by: $(tr '\n' ';' <<< "$who" | sed 's/;$//'); waiting for it" "WARN"
    sleep 3
  done
  log "${label}: RTL-SDR #${idx} is still in use by: $(tr '\n' ';' <<< "$who" | sed 's/;$//')" "WARN"
  return 1
}

# sdr_gain WHICH [BAND]: the gain sdr_gains sets for one receiver, or nothing: WHICH is an RTL-SDR's
# index, or 2m / 70cm (the bands' dongles) / meteor (Raspberry-SatWX's, when a band borrows it).
# Entries name a role (amateur = any of this project's dongles), a serial or an index:
# "2m=max 70cm=30" (max = 49.6 dB); an entry naming the dongle itself wins over its role's.
# BAND (2m, 70cm): the recording's band, whose entry wins on a dongle that records both.
sdr_gain() {
  [ -n "${SDR_GAINS:-}" ] || return 0
  local meteor=0
  [ "$USE_DEVICE_STRING" == "true" ] && meteor="${METEOR_M2_3_SDR_DEVICE_ID:-0}"
  python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" gain "$SDR_GAINS" "$1" "${SDR_70CM_DEVICE:-}" \
    "${SDR_2M_DEVICE:-}" "$meteor" "${RECEIVER_TYPE:-rtlsdr}" ${2:+"$2"} 2>> "${DOWNLINK_LOG:-/dev/null}"
}
# sat_gain NAME MHZ [INDEX]: the RTL-SDR gain for a satellite's recording: its own SAT_GAINS
# entry, else the dongle's (sdr_gains, with INDEX), else its band's SAT_GAINS entry (2m below
# 300 MHz, else 70cm), else DEFAULT_GAIN; 0-50 dB
sat_gain() {
  local name=${1^^} band=70CM g="" e k v own=""
  is_2m "$2" && band=2M
  for e in ${SAT_GAINS:-}; do
    k=${e%%=*}; v=${e#*=}; k=${k^^}
    [[ "$v" =~ ^[0-9]+(\.[0-9]+)?$ ]] || continue
    [ "$k" == "$name" ] && { own=$v; break; }
    [ "$k" == "$band" ] && g=$v
  done
  if [ -n "$own" ]; then
    g=$own
  elif [ -n "${3:-}" ] && [ "$3" != "-" ]; then
    local d
    d=$(sdr_gain "$3" "$([ "$band" == 2M ] && echo 2m || echo 70cm)")
    [ -n "$d" ] && g=$d
  fi
  awk -v g="${g:-${DEFAULT_GAIN:-40}}" 'BEGIN { if (g < 0) g = 0; if (g > 50) g = 50; print g + 0 }'
}
is_2m() { awk -v f="$1" 'BEGIN { exit !(f > 0 && f < 300) }'; }

# sdr_roles: JSON list of the RTL-SDRs with each one's role (70cm, 2m, 2m+70cm, meteor =
# Raspberry-SatWX's, meteor+2m when a band borrows it, spare), as schedule.sh saves it for the
# Live log ($STATUS_DIR/sdr.json)
sdr_roles() {
  local meteor=0
  [ "$USE_DEVICE_STRING" == "true" ] && meteor="${METEOR_M2_3_SDR_DEVICE_ID:-0}"
  python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" roles "${SDR_70CM_DEVICE:-}" "${SDR_2M_DEVICE:-}" "$meteor" \
    "${RECEIVER_TYPE:-rtlsdr}" "$([ -n "${SATELLITES:-}" ] && echo true || echo false)"
}

# the pass's start time: set once, by the script that starts the pass (receive_sat.sh);
# helpers that source this file later keep it
export START_DATE=${START_DATE:-$(date '+%d-%m-%Y %H:%M')}

# throttle: call right after starting a background job (cmd &); waits while PARALLEL_JOBS of this
# shell's jobs are running, so loops use every core of the Pi without overloading it. Finish the
# loop with a plain `wait`.
PARALLEL_JOBS=${PARALLEL_JOBS:-$(nproc 2>/dev/null || echo 2)}
throttle() {
  while [ "$(jobs -rp | wc -l)" -ge "$PARALLEL_JOBS" ]; do wait -n 2>/dev/null || break; done
}

# band_scan_yield INDEX: a pass needs RTL-SDR #INDEX: stop a band scan running on it (Admin >
# Band scan). What the scan recorded is still drawn.
# The interference meter (noise_meter.py, v1.22.0) too.
band_scan_yield() {
  if [ -f "$DOWNLINK_HOME/tmp/noise-meter.json" ]; then
    DOWNLINK_HOME="$DOWNLINK_HOME" DOWNLINK_LOG="$DOWNLINK_LOG" IMAGE_OUTPUT="$IMAGE_OUTPUT" python3 "$DOWNLINK_HOME/scripts/tools/noise_meter.py" yield "$1" > /dev/null 2>&1
  fi
  [ -f "$DOWNLINK_HOME/tmp/band-scan.json" ] || return 0
  DOWNLINK_HOME="$DOWNLINK_HOME" DOWNLINK_LOG="$DOWNLINK_LOG" python3 "$DOWNLINK_HOME/scripts/tools/band_scan.py" yield "$1" > /dev/null 2>&1
  sleep 1
  return 0
}

# tle_source_name SOURCE: the name of a backup_tle.py source for the log
tle_source_name() {
  case "$1" in tleapi) echo "the TLE API" ;; amsat) echo "AMSAT" ;; satnogs) echo "the SatNOGS DB" ;; *) echo "$1" ;; esac
}

# tle_file_ok FILE NAME: true when FILE holds NAME's TLE (its name line, then line 1)
tle_file_ok() {
  [ -s "$1" ] && grep -A1 -x "$2" "$1" | grep -q '^1 '
}

# spectro_thumbs IMAGE_BASE THUMB_BASE: thumbnails of the full-resolution spectrograms that
# spectrogram.py writes next to the card (-spectrogram-full.jpg: the band, very wide, shown
# squeezed; -spectrogram-channel.jpg: the satellite's channel, tall); BAND (2m, 70cm) for a
# pass's second band (-spectrogram-<band>-full.jpg, …)
spectro_thumbs() {
  local b=${3:+-$3} f
  [ -f "$1-spectrogram${b}-full.jpg" ] && $CONVERT "$1-spectrogram${b}-full.jpg" -resize '300x220!' -strip -interlace Line \
    "$2-spectrogram${b}-full.jpg" >> "$DOWNLINK_LOG" 2>&1
  [ -f "$1-spectrogram${b}-channel.jpg" ] && $CONVERT "$1-spectrogram${b}-channel.jpg" -thumbnail 300x -strip -interlace Line \
    "$2-spectrogram${b}-channel.jpg" >> "$DOWNLINK_LOG" 2>&1
  for f in "$1-spectrogram${b}"-ch-*.jpg; do             # the other channels (v1.27.0)
    [ -f "$f" ] && $CONVERT "$f" -thumbnail 300x -strip -interlace Line "$2${f#"$1"}" >> "$DOWNLINK_LOG" 2>&1
  done
  return 0
}

# amateur_day_later EPOCH: redraw the amateur satellites' daily map of the pass's (local) day in
# the background (v2.1.0, scripts/amateur_day.sh); not a job of this shell. Always on: the
# daily_map setting went with the weather half at the split (it left this check never passing)
amateur_day_later() {
  ( setsid nohup nice -n 19 "$DOWNLINK_HOME/scripts/amateur_day.sh" "$(date -d "@$1" +%F)" >/dev/null 2>&1 </dev/null & )
}

# work_dir NAME: make a scratch folder for one decode and print its path. With storage: sd it is
# on the RAM disk ($RAMFS_AUDIO), which spares the SD card the recording and its decoding,
# as long as the RAM disk is mounted and both it and the Pi's free memory have WORK_RAM_MB
# (600 MB) to spare. Otherwise (storage: ssd, or no room) it is in $DOWNLINK_HOME/tmp.
work_dir() {
  local base="$DOWNLINK_HOME/tmp" need=${WORK_RAM_MB:-600} room avail
  if [ "${STORAGE:-sd}" = "sd" ] && [ -n "$RAMFS_AUDIO" ] && mountpoint -q "$RAMFS_AUDIO" 2>/dev/null; then
    room=$(df -Pm "$RAMFS_AUDIO" | awk 'NR == 2 { print $4 }')
    avail=$(awk '/^MemAvailable:/ { print int($2 / 1024) }' /proc/meminfo)
    if [ "${room:-0}" -ge "$need" ] && [ "${avail:-0}" -ge "$need" ]; then base="$RAMFS_AUDIO"; fi
  fi
  mkdir -p "$base" && mktemp -d "$base/$1.XXXXXX"
}

# pass_clear SECONDS: true when no pass is being recorded or processed and no scheduled pass
# starts within SECONDS (Raspberry-SatWX's included). The maintenance reboot waits for it.
pass_clear() {
  local now; now=$(date +%s)
  pgrep -f "$SAT_RUNNING" >/dev/null 2>&1 && return 1
  [ -n "$($SQLITE3 "$DB_FILE" "SELECT 1 FROM predict_passes WHERE is_active = 1
        AND pass_start < $((now + ${1:-900})) AND pass_end > $now LIMIT 1;" 2>/dev/null)" ] && return 1
  # Raspberry-SatWX's Meteor passes on the same Pi count too (its shared list)
  [ -f "$SHARED_DIR/satwx-passes.json" ] || return 0
  python3 -c 'import json,sys
d=json.load(open(sys.argv[1])); now=int(sys.argv[2]); w=int(sys.argv[3])
sys.exit(1 if any(p["start"] < now + w and p["end"] > now for p in d.get("passes", [])) else 0)' \
    "$SHARED_DIR/satwx-passes.json" "$now" "${1:-900}" 2>/dev/null || return 1
  return 0
}

# discord_pass FILE_BASE DAYLIGHT SAT_NAME EPOCH_START MAX_ELEV DIRECTION SECONDS PASS_ID [--wait]
#   Posts one pass to Discord (discord_webhook in settings): a short message, the first
#   DISCORD_IMAGES pictures (SSTV, then pictures sent as data) and the sky track; an APRS pass
#   (SAT_NAME ending -APRS) posts its map. Detached unless --wait. Returns 1 when the pass
#   has no images left (or Discord is off).
discord_pass() {
  local base=$1 day=$2 sat=$3 start=$4 elev=$5 dir=$6 secs=$7 id=$8 wait=$9
  [ -n "${DISCORD_WEBHOOK}" ] || return 1
  local order day_word name f
  if [[ "$sat" == *-APRS ]]; then        # an APRS pass
    local n who="${sat%-APRS}" mhz
    mhz=$(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" freq "$who" aprs 2>/dev/null)
    n=$($SQLITE3 "$DB_FILE" "SELECT img_count FROM decoded_passes WHERE id = '${id}';" 2>/dev/null)
    [ -f "${IMAGE_OUTPUT}/${base}-aprs-map.png" ] || return 1
    local amsg="📡 **${who}** APRS · $(date -d "@$start" '+%d/%m/%Y %H:%M') ($(date -u -d "@$start" '+%H:%M') UTC)
${n:-?} station(s) heard through ${who} on ${mhz} MHz · max elevation ${elev}°
${STATION_TITLE}"
    [ -n "${DISCORD_SITE_URL}" ] && amsg="${amsg}
${DISCORD_SITE_URL%/}/captures/listImages?pass_id=${id}"
    log "Posting ${base} (APRS) to Discord" "INFO"
    if [ "$wait" == "--wait" ]; then
      "$DOWNLINK_HOME/scripts/push_discord.sh" "$amsg" "${IMAGE_OUTPUT}/${base}-aprs-map.png"
    else
      ( nohup "$DOWNLINK_HOME/scripts/push_discord.sh" "$amsg" "${IMAGE_OUTPUT}/${base}-aprs-map.png" > /dev/null 2>&1 & )
    fi
    return 0
  fi
  # SSTV pictures, then pictures sent as data (DIGI_n, v2.12.0)
  order=$(cd "$(dirname "${IMAGE_OUTPUT}/${base}")" && { ls "$(basename "$base")"-SSTV_*.jpg 2>/dev/null | sort -t_ -k2n
          ls "$(basename "$base")"-DIGI_*.jpg 2>/dev/null | sort -t_ -k2n; } | sed "s/^.*-\(\(SSTV\|DIGI\)_[0-9]*\)\.jpg$/\1/" | tr '\n' ' ')
  day_word="pictures"
  local files=()
  for name in $order; do
    [ ${#files[@]} -ge "${DISCORD_IMAGES:-2}" ] && break
    f="${IMAGE_OUTPUT}/${base}-${name}.jpg"
    [ -f "$f" ] && [[ ! " ${files[*]} " == *" $f "* ]] && files+=("$f")
  done
  [ ${#files[@]} -eq 0 ] && [ "${DISCORD_IMAGES:-2}" -gt 0 ] && return 1
  if [ "${DISCORD_SKY_TRACK}" == "true" ] && [ -f "${IMAGE_OUTPUT}/${base}-polar-direction.png" ]; then
    files+=("${IMAGE_OUTPUT}/${base}-polar-direction.png")
  fi
  local dir_part="" secs_part=""
  case "${dir,,}" in northbound|southbound) dir_part=" · ${dir,,}" ;; esac
  [ "${secs:-0}" -gt 0 ] 2>/dev/null && secs_part=" · $((secs / 60)) min"
  local msg="🛰️ **${sat}** · $(date -d "@$start" '+%d/%m/%Y %H:%M') ($(date -u -d "@$start" '+%H:%M') UTC)
Max elevation ${elev}°${dir_part} · ${day_word}${secs_part}
${STATION_TITLE}"
  [ -n "${DISCORD_SITE_URL}" ] && msg="${msg}
${DISCORD_SITE_URL%/}/captures/listImages?pass_id=${id}"
  log "Posting ${base} to Discord (${#files[@]} image(s))" "INFO"
  if [ "$wait" == "--wait" ]; then
    "$DOWNLINK_HOME/scripts/push_discord.sh" "$msg" "${files[@]}"
  else
    ( nohup "$DOWNLINK_HOME/scripts/push_discord.sh" "$msg" "${files[@]}" > /dev/null 2>&1 & )
  fi
}

# own_jobs [--lines]: this project's `at` job numbers (or atq's lines), told apart by the path of
# the script each job runs (Raspberry-SatWX's jobs on the same Pi are left alone)
own_jobs() {
  local j rest
  atq | while read -r j rest; do
    at -c "$j" 2>/dev/null | grep -q "${DOWNLINK_HOME}/scripts/" || continue
    if [ "${1:-}" == "--lines" ]; then echo "$j $rest"; else echo "$j"; fi
  done
}

# clock_behind [REF…]: is the clock behind the newest of these files (default the log and the
# database), by over two minutes? Right after a boot, a computer without a battery-backed clock
# (a Raspberry Pi) starts at the time it last saved and only corrects it from the network a little
# later: passes scheduled before that would be placed days in the past (and `at` runs a job set in
# the past at once). Prints how many seconds behind.
clock_behind() {
  local newest=0 f m
  [ $# -eq 0 ] && set -- "${DOWNLINK_LOG:-}" "${DB_FILE:-}"
  for f in "$@"; do
    [ -n "$f" ] && [ -e "$f" ] || continue
    m=$(stat -c %Y "$f" 2>/dev/null) || continue
    [ "$m" -gt "$newest" ] && newest=$m
  done
  local now; now=$(date +%s)
  [ $((newest - now)) -gt 120 ] && { echo $((newest - now)); return 0; }
  return 1
}

# clock_unset: has this computer just started (under 30 min ago) without its time set from the network
# yet? A Raspberry Pi switched off overnight starts at yesterday evening's time: that is not behind
# its own files, so clock_behind can't see it, but the schedule would cover yesterday and today only
# (public issue #12). Without systemd's timedatectl it says no.
clock_unset() {
  local up
  up=$(cut -d. -f1 /proc/uptime 2>/dev/null)
  [ "${up:-999999}" -lt 1800 ] || return 1
  [ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" == "no" ]
}

# wait_for_clock [MAX_S]: wait (default up to 10 min) until the clock is set from the network after a
# boot (clock_unset) and has caught up with the station's files (clock_behind). 1 when it is still
# behind the files; a clock only not confirmed by then (no network) is used as it is
wait_for_clock() {
  local max=${1:-600} waited=0 behind
  while behind=$(clock_behind) || clock_unset; do
    if [ -z "$behind" ]; then
      if [ $waited -ge "$max" ]; then
        log "The time is not set from the network after ${waited} s (timedatectl) - scheduling with the clock as it is" "WARN"
        return 0
      fi
      [ $waited -eq 0 ] && log "Just started, the time is not set from the network yet - waiting for it before scheduling" "INFO"
      sleep 10; waited=$((waited + 10))
      continue
    fi
    if [ $waited -ge "$max" ]; then
      log "The clock is still ${behind} s behind the station's own files after ${waited} s: is the time synchronised (timedatectl)?" "ERROR"
      return 1
    fi
    [ $waited -eq 0 ] && log "The clock is ${behind} s behind the station's own files (just booted, time not set from the network yet?) - waiting for it" "WARN"
    sleep 10; waited=$((waited + 10))
  done
  [ $waited -gt 0 ] && log "The clock is right again after ${waited} s" "INFO"
  return 0
}

# shared_claims: write this project's dongle (the amateur one) to the shared folder
shared_claims() {
  python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" claims "$PROJECT" "$STATUS_DIR/sdr.json" \
    > "$SHARED_DIR/claims-$PROJECT.json.tmp" 2>/dev/null &&
    mv "$SHARED_DIR/claims-$PROJECT.json.tmp" "$SHARED_DIR/claims-$PROJECT.json"
}

# shared_passes: this project's passes from now on, for Raspberry-SatWX's maintenance reboot and
# re-processing (they wait for them)
shared_passes() {
  $SQLITE3 -json "$DB_FILE" "SELECT sat_name AS sat, pass_start AS start, pass_end AS end, plan FROM predict_passes
     WHERE is_active = 1 AND pass_end > strftime('%s','now') ORDER BY pass_start;" 2>/dev/null |
    python3 "$DOWNLINK_HOME/scripts/tools/shared_passes.py" \
    > "$SHARED_DIR/downlink-passes.json.tmp" && mv "$SHARED_DIR/downlink-passes.json.tmp" "$SHARED_DIR/downlink-passes.json"
}

# shared_hold INDEX / shared_unhold: while a recording borrows Raspberry-SatWX's RTL-SDR (a shared
# one), say so, so its Meteor pass stops it (holds/<pid of this script>)
shared_hold() { echo "$1 ${SATWX_METEOR_SERIAL:-}" > "$SHARED_DIR/holds/$$" 2>/dev/null; }
shared_unhold() { rm -f "$SHARED_DIR/holds/$$"; }

# ppm_tool ARGS: scripts/tools/ppm.py with the station's settings (v1.9.0: each RTL-SDR's frequency
# correction, learned from the satellites it hears, or fixed by sdr_ppm)
ppm_tool() {
  DB_FILE="$DB_FILE" AUTO_PPM="${AUTO_PPM:-true}" SDR_PPM="${SDR_PPM:-}" \
    python3 "$DOWNLINK_HOME/scripts/tools/ppm.py" "$@" 2>> "$DOWNLINK_LOG"
}
