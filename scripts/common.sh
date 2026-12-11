#!/bin/bash
#
# Purpose: Common code that is likely loaded in most of the scripts
#          within this framework. Handles things such as a start date/time,
#          logging, and other various "common" functionality.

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
FFMPEG="/usr/bin/ffmpeg"
# v2.7.2: the ISS's and amateur satellites' recordings live apart from the Meteor ones, one folder
# per satellite (/srv/audio/amateur/<SAT>/, the ISS repeater in ISS/repeater/)
AMATEUR_AUDIO_OUTPUT="${AMATEUR_AUDIO_OUTPUT:-$(dirname "${METEOR_AUDIO_OUTPUT:-/srv/audio/meteor}")/amateur}"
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
GMIC="/usr/bin/gmic"
IDENTIFY="/usr/bin/identify"
PREDICT="/usr/bin/predict"
RTL_FM="$(command -v rtl_fm || echo /usr/bin/rtl_fm)"
SQLITE3="/usr/bin/sqlite3"
SATDUMP="/usr/bin/satdump"

# base directories for scripts
SCRIPTS_DIR="${DOWNLINK_HOME}/scripts"
AUDIO_PROC_DIR="${SCRIPTS_DIR}/audio_processors"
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
# The "Meteor dongle" the rest of these scripts know about is Raspberry-SatWX's: its serial, or
# none (no Raspberry-SatWX here, or it records with another receiver), when every RTL-SDR is ours.
satwx_meteor_serial() {
  [ -f "$SHARED_DIR/claims-satwx.json" ] || return 0
  python3 -c 'import json,sys
d=json.load(open(sys.argv[1]))
print(next((x["serial"] for x in d.get("dongles", []) if x.get("serial") and "meteor" in x.get("role","").split("+")), ""))' \
    "$SHARED_DIR/claims-satwx.json" 2>/dev/null
}
SATWX_METEOR_SERIAL=$(satwx_meteor_serial)
if [ -n "$SATWX_METEOR_SERIAL" ]; then
  USE_DEVICE_STRING=true; METEOR_M2_3_SDR_DEVICE_ID=$SATWX_METEOR_SERIAL; RECEIVER_TYPE=rtlsdr
else
  USE_DEVICE_STRING=false; METEOR_M2_3_SDR_DEVICE_ID=0; RECEIVER_TYPE=none
fi

# a capture script that is running (its process, not an editor or a shell that mentions it)
ISS_RUNNING='^(/usr)?/bin/bash [^ ]*/receive_iss\.sh '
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

# frequencies
ISS_FREQ="${ISS_SSTV_FREQ:-437.5500}"
ISS_APRS_FREQ="${ISS_APRS_FREQ:-437.825}"   # ARISS APRS digipeater (packet, 1200 baud AFSK): iss_aprs_frequency
ISS_VOICE_FREQ="${ISS_VOICE_FREQ:-145.800}"  # ISS FM voice downlink (iss_voice, scripts/iss_voice.sh)
ISS_REPEATER_FREQ="${ISS_REPEATER_FREQ:-437.800}"  # its cross-band repeater, from the whole-band recording
# v2.23.0: an ISS pass listens to both bands at once (receive_iss.sh on 70 cm, iss_voice.sh on 2 m),
# each for SSTV, APRS and voice. The 70 cm channels are the settings' when they are 70 cm; on 2 m
# SSTV and voice share 145.800 and APRS is 145.825.
iss_70() { awk -v f="$1" -v d="$2" 'BEGIN { printf "%s", (f + 0 >= 300 ? f : d) }'; }
ISS_SSTV_70=$(iss_70 "$ISS_FREQ" 437.550)
ISS_APRS_70=$(iss_70 "$ISS_APRS_FREQ" 437.825)
ISS_APRS_2M="${ISS_APRS_2M_FREQ:-145.825}"
ISS_SDR_MARK="${DOWNLINK_HOME}/tmp/iss-sdr"    # while the ISS records: "<index> <dedicated|shared>"

# the RTL-SDR the ISS records with: prints "<index> <mode>", mode dedicated (its own dongle, records
# alongside the Meteors), shared (the Meteors' dongle: Meteor passes come first) or none ("- none")
iss_sdr() {
  local meteor=0
  [ "$USE_DEVICE_STRING" == "true" ] && meteor="${METEOR_M2_3_SDR_DEVICE_ID:-0}"
  python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" pick "${ISS_SDR_DEVICE:-}" "$meteor" "${RECEIVER_TYPE:-rtlsdr}" 2>> "${DOWNLINK_LOG:-/dev/null}" ||
    echo "- none"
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

# sdr_gain WHICH: the gain sdr_gains sets for one receiver (v2.23.0), or nothing: WHICH is an
# RTL-SDR's index, or meteor / iss / geo. Entries name a role, a serial or an index: "meteor=max
# iss=30" (max = 49.6 dB); an entry naming the dongle itself wins over its role's.
sdr_gain() {
  [ -n "${SDR_GAINS:-}" ] || return 0
  local meteor=0 geo=-
  [ "$USE_DEVICE_STRING" == "true" ] && meteor="${METEOR_M2_3_SDR_DEVICE_ID:-0}"
  python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" gain "$SDR_GAINS" "$1" "$meteor" \
    "${RECEIVER_TYPE:-rtlsdr}" "${ISS_SDR_DEVICE:-}" "$geo" 2>> "${DOWNLINK_LOG:-/dev/null}"
}
# sat_gain NAME MHZ [INDEX]: the RTL-SDR gain for an amateur satellite's recording (v2.16.0): its
# own SAT_GAINS entry, else the dongle's (sdr_gains, v2.23.0, with INDEX), else its band's SAT_GAINS
# entry (2m below 300 MHz, else 70cm), else ISS_SSTV_GAIN; 0-50 dB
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
    d=$(sdr_gain "$3")
    [ -n "$d" ] && g=$d
  fi
  awk -v g="${g:-${ISS_SSTV_GAIN:-40}}" 'BEGIN { if (g < 0) g = 0; if (g > 50) g = 50; print g + 0 }'
}
is_2m() { awk -v f="$1" 'BEGIN { exit !(f > 0 && f < 300) }'; }
# iss_sdr_for MHZ: the RTL-SDR for a recording on MHZ (receive_iss.sh), like iss_sdr. With
# sdr_2m: meteor a 2 m frequency (under 300 MHz) goes to the Meteors' RTL-SDR and antenna,
# shared with them (Meteor passes come first); everything else to the ISS's dongle.
iss_sdr_for() {
  if [ "${SDR_2M:-iss}" == "meteor" ] && [ "${RECEIVER_TYPE:-rtlsdr}" == "rtlsdr" ] && is_2m "$1"; then
    local meteor=0
    [ "$USE_DEVICE_STRING" == "true" ] && meteor="${METEOR_M2_3_SDR_DEVICE_ID:-0}"
    python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" pick "$meteor" "$meteor" rtlsdr 2>> "${DOWNLINK_LOG:-/dev/null}" ||
      echo "- none"
  else
    iss_sdr
  fi
}
# on_meteor_sdr NAME: true when NAME's passes record on the Meteors' RTL-SDR (sdr_2m: meteor and a
# 2 m satellite; the ISS when both its SSTV and, with iss_aprs, its APRS frequency are 2 m)
on_meteor_sdr() {
  [ "${SDR_2M:-iss}" == "meteor" ] && [ "${RECEIVER_TYPE:-rtlsdr}" == "rtlsdr" ] || return 1
  if [ "$1" == "ISS" ]; then
    is_2m "$ISS_FREQ" && { [ "${ISS_APRS:-false}" != "true" ] || is_2m "$ISS_APRS_FREQ"; }
  else
    [ "$(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" band "$1" 2>/dev/null)" == "2m" ]
  fi
}

# sdr_roles: JSON list of the RTL-SDRs with each one's role (iss = the amateur dongle, meteor =
# Raspberry-SatWX's, meteor+iss when 2 m passes borrow it, spare), as schedule.sh saves it for the
# Live log ($STATUS_DIR/sdr.json); the other amateur satellites record on the amateur dongle too
sdr_roles() {
  local meteor=0
  [ "$USE_DEVICE_STRING" == "true" ] && meteor="${METEOR_M2_3_SDR_DEVICE_ID:-0}"
  python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" roles "${ISS_SDR_DEVICE:-}" "$meteor" \
    "${RECEIVER_TYPE:-rtlsdr}" "$( { [ "${ISS_SSTV:-false}" == "true" ] || [ -n "${HAM_SATS:-}" ]; } && echo true || echo false)" \
    "$(m2=false; for n in $([ "${ISS_SSTV:-false}" == "true" ] && echo ISS) $(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" enabled "${HAM_SATS:-}" 2>/dev/null); do
         on_meteor_sdr "$n" && { m2=true; break; }; done; echo $m2)" \
    -
}

# the pass's start time: set once, by the script that starts the pass (receive_iss.sh);
# helpers that source this file later keep it
export START_DATE=${START_DATE:-$(date '+%d-%m-%Y %H:%M')}

# throttle: call right after starting a background job (cmd &); waits while PARALLEL_JOBS of this
# shell's jobs are running, so loops use every core of the Pi without overloading it. Finish the
# loop with a plain `wait`.
PARALLEL_JOBS=${PARALLEL_JOBS:-$(nproc 2>/dev/null || echo 2)}
throttle() {
  while [ "$(jobs -rp | wc -l)" -ge "$PARALLEL_JOBS" ]; do wait -n 2>/dev/null || break; done
}

# band_scan_yield ROLE: a pass needs its dongle (ROLE iss, or meteor for a borrowed one): stop a band scan running on
# it (Admin > Band scan). What the scan recorded is still drawn.
band_scan_yield() {
  [ -f "$DOWNLINK_HOME/tmp/band-scan.json" ] || return 0
  DOWNLINK_HOME="$DOWNLINK_HOME" DOWNLINK_LOG="$DOWNLINK_LOG" python3 "$DOWNLINK_HOME/scripts/tools/band_scan.py" yield "$1" > /dev/null 2>&1
  sleep 1
  return 0
}

# tle_source_name SOURCE: the name of a backup_tle.py source for the log
tle_source_name() {
  case "$1" in tleapi) echo "the TLE API" ;; amsat) echo "AMSAT" ;; satnogs) echo "the SatNOGS DB" ;; *) echo "$1" ;; esac
}

# tle_file_ok FILE: true when FILE holds the ISS's TLE (name line ISS, then line 1)
tle_file_ok() {
  [ -s "$1" ] && grep -A1 '^ISS$' "$1" | grep -q '^1 25544'
}

# spectro_thumbs IMAGE_BASE THUMB_BASE: thumbnails of the full-resolution spectrograms that
# spectrogram.py writes next to the card (-spectrogram-full.jpg: the band, very wide, shown
# squeezed; -spectrogram-channel.jpg: the ISS channel, tall)
spectro_thumbs() {
  [ -f "$1-spectrogram-full.jpg" ] && $CONVERT "$1-spectrogram-full.jpg" -resize '300x220!' -strip -interlace Line \
    "$2-spectrogram-full.jpg" >> "$DOWNLINK_LOG" 2>&1
  [ -f "$1-spectrogram-channel.jpg" ] && $CONVERT "$1-spectrogram-channel.jpg" -thumbnail 300x -strip -interlace Line \
    "$2-spectrogram-channel.jpg" >> "$DOWNLINK_LOG" 2>&1
  return 0
}

# amateur_day_later EPOCH: redraw the amateur satellites' daily map of the pass's (local) day in
# the background (v2.1.0, scripts/amateur_day.sh); like daily_map_later, not a job of this shell
amateur_day_later() {
  [ "${DAILY_MAP:-false}" = "true" ] || return 0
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
  pgrep -f "^(/usr)?/bin/bash [^ ]*/receive_(meteor|iss)\.sh " >/dev/null 2>&1 && return 1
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
  if [[ "$sat" == *-APRS ]]; then        # an APRS pass (the ISS or another amateur satellite)
    local n who="${sat%-APRS}" mhz="${ISS_APRS_FREQ}"
    [ "$who" != "ISS" ] && mhz=$(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" freq "$who" aprs 2>/dev/null)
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

# shared_claims: write this project's dongle (the amateur one) to the shared folder
shared_claims() {
  python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" claims "$PROJECT" "$STATUS_DIR/sdr.json" \
    > "$SHARED_DIR/claims-$PROJECT.json.tmp" 2>/dev/null &&
    mv "$SHARED_DIR/claims-$PROJECT.json.tmp" "$SHARED_DIR/claims-$PROJECT.json"
}

# shared_passes: this project's passes from now on, for Raspberry-SatWX's maintenance reboot and
# re-processing (they wait for them)
shared_passes() {
  $SQLITE3 -json "$DB_FILE" "SELECT sat_name AS sat, pass_start AS start, pass_end AS end FROM predict_passes
     WHERE is_active = 1 AND pass_end > strftime('%s','now') ORDER BY pass_start;" 2>/dev/null |
    python3 -c 'import json,sys,time
rows=json.loads(sys.stdin.read() or "[]")
print(json.dumps({"made": int(time.time()), "passes": rows}))' \
    > "$SHARED_DIR/downlink-passes.json.tmp" && mv "$SHARED_DIR/downlink-passes.json.tmp" "$SHARED_DIR/downlink-passes.json"
}

# shared_hold INDEX / shared_unhold: while a recording borrows Raspberry-SatWX's RTL-SDR (a shared
# one), say so, so its Meteor pass stops it (holds/<pid of this script>)
shared_hold() { echo "$1 ${SATWX_METEOR_SERIAL:-}" > "$SHARED_DIR/holds/$$" 2>/dev/null; }
shared_unhold() { rm -f "$SHARED_DIR/holds/$$"; }
