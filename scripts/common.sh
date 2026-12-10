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
#   $IMAGE_OUTPUT/<meteor|amateur>/<SAT>/<YYYY-MM-DD>/<base>-*  (thumbnails the same under thumb/)
# and decoded_passes.file_path holds that relative path, so the web panel finds them as before.
# pass_rel BASE prints it: METEOR-M2-3-20261203-072921 -> meteor/METEOR-M2-3/2026-12-03/METEOR-…
pass_rel() {
  local base=$1 sat=${1%-*-*} d cat=amateur
  d=$(echo "$base" | sed -nE 's/.*-([0-9]{4})([0-9]{2})([0-9]{2})-[0-9]{6}$/\1-\2-\3/p')
  [[ "$sat" == METEOR* ]] && cat=meteor
  [[ "$sat" =~ ^(ELEKTRO|GK-2|GOES|FY-4) ]] && cat=geo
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

# a capture script that is running (its process, not an editor or a shell that mentions it)
METEOR_RUNNING='^(/usr)?/bin/bash [^ ]*/receive_meteor\.sh '
ISS_RUNNING='^(/usr)?/bin/bash [^ ]*/receive_iss\.sh '
# meteor_sdr_busy: true while a Meteor recording holds its RTL-SDR, i.e. `satdump live` runs and
# its recording time (live.json's "end") is not over. receive_meteor.sh itself keeps going for many
# minutes after that (products, rain and capitals maps, labels), with the dongle already free: a 2 m
# pass (sdr_2m) that waited for the whole script was skipped after every Meteor pass (v1.57.1).
meteor_sdr_busy() {
  pgrep -f '(^|/)satdump live meteor_' >/dev/null || return 1
  local end
  end=$(sed -n 's/.*"end": *\([0-9]*\).*/\1/p' "${STATUS_DIR}/live.json" 2>/dev/null)
  [ -z "$end" ] && return 0
  [ $(( end + 15 )) -gt "$(date +%s)" ]
}

# frequency ranges for objects
METEOR_M2_3_FREQ="137.9000"
METEOR_M2_4_FREQ="137.9000"
ELEKTRO_L3_FREQ="1691.0000"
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
  [ -n "${GEO_SAT:-}" ] && [ "${GEO_RECEIVER:-rtlsdr}" == "rtlsdr" ] && geo="${GEO_SDR_DEVICE:-}"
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

# geo_sdr: the RTL-SDR for the geostationary dish (geo_sat, receive_geo.sh): prints
# "<index> <serial> <ok|taken|none>" (rtlsdr_list.py geo); taken = the Meteors' or the ISS's
geo_sdr() {
  local meteor=0 iss_on=false
  [ "$USE_DEVICE_STRING" == "true" ] && meteor="${METEOR_M2_3_SDR_DEVICE_ID:-0}"
  { [ "${ISS_SSTV:-false}" == "true" ] || [ -n "${HAM_SATS:-}" ]; } && iss_on=true
  python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" geo "${GEO_SDR_DEVICE:-}" "$meteor" \
    "${RECEIVER_TYPE:-rtlsdr}" "${ISS_SDR_DEVICE:-}" "$iss_on" 2>> "${DOWNLINK_LOG:-/dev/null}" || echo "- - none"
}
# a geostationary recording (receive_geo.sh): SatDump running one of the xRIT pipelines
GEO_SATDUMP='(^|/)satdump live (elektro|gk2a|goes|fengyun4)_'

# sdr_roles: JSON list of the RTL-SDRs with each one's role (meteor, iss, meteor+iss, spare), as
# schedule.sh saves it for the Live log ($STATUS_DIR/sdr.json); the other amateur satellites
# (ham_sats) record on the ISS's dongle, so they give it its role too
sdr_roles() {
  local meteor=0
  [ "$USE_DEVICE_STRING" == "true" ] && meteor="${METEOR_M2_3_SDR_DEVICE_ID:-0}"
  python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" roles "${ISS_SDR_DEVICE:-}" "$meteor" \
    "${RECEIVER_TYPE:-rtlsdr}" "$( { [ "${ISS_SSTV:-false}" == "true" ] || [ -n "${HAM_SATS:-}" ]; } && echo true || echo false)" \
    "$(m2=false; for n in $([ "${ISS_SSTV:-false}" == "true" ] && echo ISS) $(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" enabled "${HAM_SATS:-}" 2>/dev/null); do
         on_meteor_sdr "$n" && { m2=true; break; }; done; echo $m2)" \
    "$( [ -n "${GEO_SAT:-}" ] && [ "${GEO_RECEIVER:-rtlsdr}" == "rtlsdr" ] && echo "${GEO_SDR_DEVICE:-*}" || echo -)"
}

# the pass's start time: set once, by the script that starts the pass (receive_meteor.sh,
# reprocess_meteor.sh); helpers that source this file later keep it
export START_DATE=${START_DATE:-$(date '+%d-%m-%Y %H:%M')}

# throttle: call right after starting a background job (cmd &); waits while PARALLEL_JOBS of this
# shell's jobs are running, so loops use every core of the Pi without overloading it. Finish the
# loop with a plain `wait`.
PARALLEL_JOBS=${PARALLEL_JOBS:-$(nproc 2>/dev/null || echo 2)}
throttle() {
  while [ "$(jobs -rp | wc -l)" -ge "$PARALLEL_JOBS" ]; do wait -n 2>/dev/null || break; done
}

# tle_file_ok FILE: true when FILE holds TLEs for both Meteors (name line, then lines 1 and 2)
# band_scan_yield ROLE: a pass needs its dongle (ROLE meteor or iss): stop a band scan running on
# it (Admin > Band scan). What the scan recorded is still drawn.
band_scan_yield() {
  [ -f "$DOWNLINK_HOME/tmp/band-scan.json" ] || return 0
  DOWNLINK_HOME="$DOWNLINK_HOME" DOWNLINK_LOG="$DOWNLINK_LOG" python3 "$DOWNLINK_HOME/scripts/tools/band_scan.py" yield "$1" > /dev/null 2>&1
  sleep 1
  return 0
}

# SDRplay: SatDump only sees a receiver that SDRplay's service lists. The service can lose one (a
# receiver plugged in after it started, a USB hiccup); satdump live then stops at once with "Could
# not find a handler for source type : sdrplay" (right after "SDRPlay API is ready!") and the pass
# is lost. sdrplay_probe prints the receivers SatDump finds, one a line (e.g. "RSP1A 2103...").
sdrplay_probe() {
  timeout 60 satdump sdr_probe 2>&1 | sed 's/\x1b\[[0-9;]*m//g' \
    | grep -oE -- '- (Unknown )?RSP[A-Za-z0-9]* [0-9A-Fa-f]+' | sed 's/^- //'
}

# sdrplay_check: before a pass, make sure SatDump finds the SDRplay receiver; if not, restart
# SDRplay's service (sudo rule 040_rd1-sdrplay-restart, made by the install) and look again.
# Returns 1 when there is still none (the pass is tried anyway).
sdrplay_check() {
  local found
  found=$(sdrplay_probe)
  if [ -n "$found" ]; then
    log "SDRplay receiver found: $(echo "$found" | paste -sd ',' - | sed 's/,/, /g')" "INFO"
    return 0
  fi
  log "SatDump finds no SDRplay receiver: restarting SDRplay's service (sdrplay)" "WARN"
  if sudo -n systemctl restart sdrplay 2>/dev/null; then
    sleep 5
    found=$(sdrplay_probe)
    if [ -n "$found" ]; then
      log "SDRplay receiver found after the restart: $(echo "$found" | paste -sd ',' - | sed 's/,/, /g')" "INFO"
      return 0
    fi
  else
    log "Could not restart the sdrplay service: no sudo rule for it yet (run ./install_and_upgrade.sh once)" "WARN"
  fi
  if lsusb 2>/dev/null | grep -qi '1df7:'; then
    log "Still no SDRplay receiver, though it is on USB: unplug it for a few seconds and plug it back in, or reboot (docs/receivers.md, 'When an SDRplay receiver gets no pictures')" "ERROR"
  else
    log "Still no SDRplay receiver, and none is on USB (lsusb shows no 1df7 device): check its cable and power" "ERROR"
  fi
  return 1
}

# tle_source_name SOURCE: the name of a backup_tle.py source for the log
tle_source_name() {
  case "$1" in tleapi) echo "the TLE API" ;; amsat) echo "AMSAT" ;; satnogs) echo "the SatNOGS DB" ;; *) echo "$1" ;; esac
}

tle_file_ok() {
  [ -s "$1" ] && grep -A1 '^METEOR-M2 3' "$1" | grep -q '^1 57166' && grep -A1 '^METEOR-M2 4' "$1" | grep -q '^1 59051'
}

# save_daily_product DIR BASE EPOCH: keep a pass's SatDump product (product.cbor and the raw
# channel images) in $METEOR_AUDIO_OUTPUT/products/BASE for the daily map (daily_map.sh).
# Only passes whose decode had an orbit and sane line times (a map was drawn) are kept.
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

save_daily_product() {
  local src="$1/MSU-MR (Filled)" dst="$METEOR_AUDIO_OUTPUT/products/$2"
  [ "${DAILY_MAP:-false}" = "true" ] || return 0
  [ -f "$src/product.cbor" ] && ls "$src"/*map.png >/dev/null 2>&1 && satdump_times_ok "$1" "$3" || return 0
  mkdir -p "$dst" && cp "$src/product.cbor" "$src"/MSU-MR-*.png "$dst"/ 2>/dev/null
}

# daily_map_later EPOCH: rebuild the daily map of the pass's (local) day in the background
daily_map_later() {
  [ "${DAILY_MAP:-false}" = "true" ] || return 0
  # in a subshell, so it is not a job of this shell (a later `wait` or `throttle` won't wait for it)
  ( setsid nohup nice -n 19 "$DOWNLINK_HOME/scripts/daily_map.sh" "$(date -d "@$1" +%F)" >/dev/null 2>&1 </dev/null & )
}

# amateur_day_later EPOCH: redraw the amateur satellites' daily map of the pass's (local) day in
# the background (v2.1.0, scripts/amateur_day.sh); like daily_map_later, not a job of this shell
amateur_day_later() {
  [ "${DAILY_MAP:-false}" = "true" ] || return 0
  ( setsid nohup nice -n 19 "$DOWNLINK_HOME/scripts/amateur_day.sh" "$(date -d "@$1" +%F)" >/dev/null 2>&1 </dev/null & )
}

# satdump_times_ok DIR EPOCH: true when the SatDump decode in DIR has line times within an
# hour of the pass (EPOCH). The map overlay, projections and MCIR are drawn from those
# times; corrupt frames (a weak or noisy pass) can carry nonsense ones, and then the
# coastlines land somewhere else entirely.
satdump_times_ok() {
  local t
  t=$(python3 -c 'import json,sys; print(int(json.load(open(sys.argv[1]))["timestamp"]))' "$1/dataset.json" 2>/dev/null) || return 0
  [ $(( t > $2 ? t - $2 : $2 - t )) -lt 3600 ]
}

# work_dir NAME: make a scratch folder for one decode and print its path. With storage: sd it is
# on the RAM disk ($RAMFS_AUDIO), which spares the SD card the ~250 MB of images a decode writes,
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
# starts within SECONDS. Heavy jobs (re-processing) wait for it, so they never take the CPU
# and memory a live decode needs.
pass_clear() {
  local now; now=$(date +%s)
  pgrep -f "^(/usr)?/bin/bash [^ ]*/receive_(meteor|iss)\.sh " >/dev/null 2>&1 && return 1
  [ -n "$($SQLITE3 "$DB_FILE" "SELECT 1 FROM predict_passes WHERE is_active = 1
        AND pass_start < $((now + ${1:-900})) AND pass_end > $now LIMIT 1;" 2>/dev/null)" ] && return 1
  return 0
}

# reproject IN OUT W N E S [extra args]: turn an equirectangular map covering W N E S into the
# map_projection (equal_earth: image_processors/equal_earth.py); with equirectangular, or if the
# warp fails, OUT is IN unchanged. Prints the size of OUT (WxH).
reproject() {
  local in=$1 out=$2 w=$3 n=$4 e=$5 s=$6; shift 6
  if [ "${MAP_PROJECTION:-equal_earth}" = "equal_earth" ] &&
     python3 "$DOWNLINK_HOME/scripts/image_processors/equal_earth.py" "$in" "$out.tmp.${out##*.}" --bounds "$w" "$n" "$e" "$s" "$@" >/dev/null 2>>"$DOWNLINK_LOG"; then
    mv -f "$out.tmp.${out##*.}" "$out"
  else
    rm -f "$out.tmp.${out##*.}"
    [ "${MAP_PROJECTION:-equal_earth}" = "equal_earth" ] && log "Equal Earth warp failed for $in - kept as equirectangular" "WARN"
    [ "$in" = "$out" ] || cp -f "$in" "$out"
  fi
  $CONVERT "$out" -format '%wx%h' info: 2>/dev/null
}

# discord_pass FILE_BASE DAYLIGHT SAT_NAME EPOCH_START MAX_ELEV DIRECTION SECONDS PASS_ID [--wait]
#   Posts one pass to Discord (discord_webhook in settings): a short message, the first
#   DISCORD_IMAGES full-size images in the order of the day or night thumbnail list, then the
#   day or night image list, and the sky track. Detached unless --wait. Returns 1 when the pass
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
  if [[ "$sat" != METEOR* ]]; then        # the ISS or another amateur satellite: its SSTV pictures
    # SSTV pictures, then pictures sent as data (DIGI_n, v2.12.0)
    order=$(cd "$(dirname "${IMAGE_OUTPUT}/${base}")" && { ls "$(basename "$base")"-SSTV_*.jpg 2>/dev/null | sort -t_ -k2n
            ls "$(basename "$base")"-DIGI_*.jpg 2>/dev/null | sort -t_ -k2n; } | sed "s/^.*-\(\(SSTV\|DIGI\)_[0-9]*\)\.jpg$/\1/" | tr '\n' ' ')
    day_word="pictures"
  elif [ "$day" == "1" ]; then
    order="${METEOR_DAY_THUMBNAIL} ${METEOR_DAY_ENHANCEMENTS}"; day_word="day pass"
  else
    order="${METEOR_NIGHT_THUMBNAIL} ${METEOR_NIGHT_ENHANCEMENTS}"; day_word="night pass"
  fi
  local files=()
  for name in $order; do
    [ ${#files[@]} -ge "${DISCORD_IMAGES:-2}" ] && break
    f="${IMAGE_OUTPUT}/${base}-${name}.jpg"
    [ -f "$f" ] && [[ ! " ${files[*]} " == *" $f "* ]] && files+=("$f")
  done
  if [ ${#files[@]} -eq 0 ] && [ "${DISCORD_IMAGES:-2}" -gt 0 ]; then
    for f in "${IMAGE_OUTPUT}/${base}"-*_corrected.jpg; do    # none of the listed ones: any image
      [ -f "$f" ] && { files+=("$f"); break; }
    done
  fi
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

# drop_dark_images DIR: delete the images made from a channel with no picture in it (night passes:
# channels 1-3 need sunlight), checked against the raw MSU-MR-N.png channels in DIR. Setting
# drop_dark_images; it never fails the pass.
drop_dark_images() {
  [ "${DROP_DARK_IMAGES:-true}" == "true" ] || return 0
  local line
  while IFS= read -r line; do
    [ -n "$line" ] && log "$line" "INFO"
  done < <(python3 "$DOWNLINK_HOME/scripts/image_processors/drop_dark_images.py" "$1" 2>&1)
  return 0
}

# rain_images DIR DAYLIGHT [FLIP]: setting rain_images (FLIP true: a northbound pass that is turned
# 180° afterwards, so the legend is drawn upside down to end up upright). Night passes get the relative "Coldest cloud tops"
# image from channel 4 (cold_tops.py; the satellites send no calibration now, so no temperatures).
# SatDump's own "Rain Likelihood" composites (configs.yml) appear by themselves when calibration
# comes back; the 3.7 um one is dropped by day, when that channel also sees reflected sunlight.
rain_images() {
  [ "${RAIN_IMAGES:-true}" == "true" ] || return 0
  local dir=$1 line ch4="$1/msu_mr_MSU-MR_Channel_4_corrected.png"
  if [ "$2" == "1" ]; then
    rm -f "$dir"/*Rain_Likelihood_\(3.7_um_night\)*
  elif [ -f "$ch4" ]; then
    while IFS= read -r line; do
      [ -n "$line" ] && log "$line" "INFO"
    done < <(python3 "$DOWNLINK_HOME/scripts/image_processors/cold_tops.py" "$ch4" "$dir/msu_mr_rgb_Cold_Cloud_Tops_corrected.png" \
               $([ "${3:-false}" == "true" ] && echo --flip) 2>&1)
  fi
  return 0
}

# channels_in DIR…: the MSU-MR channels a decode received, as digits ("123"), from the raw
# MSU-MR-N.png SatDump writes per channel (read before they are deleted)
channels_in() {
  local n d out=""
  for n in 1 2 3 4 5 6; do
    for d in "$@"; do
      [ -f "$d/MSU-MR-$n.png" ] && { out+=$n; break; }
    done
  done
  printf '%s' "$out"
}

# channel_products DIR [FLIP]: setting channel_products; image_processors/channel_products.py makes
# the relative daytime images from the channels the pass sent (natural colour enhanced, snow and ice,
# cloud phase, vegetation; channel 3 needed, which M2-3 sends since 04/12/2026). The script skips
# dark channels itself, so a dusk pass flagged night still gets them. Never fails the pass.
channel_products() {
  [ "${CHANNEL_PRODUCTS:-true}" == "true" ] || return 0
  local line
  while IFS= read -r line; do
    [ -n "$line" ] && log "$line" "INFO"
  done < <(python3 "$DOWNLINK_HOME/scripts/image_processors/channel_products.py" "$1" \
             $([ "${2:-false}" == "true" ] && echo --flip) 2>&1)
  return 0
}

# capitals_map DIR DAYLIGHT EPOCH: the whole pass with the borders, the station and the capitals'
# names, MSA by day and MCIR at night, as DIR/msu_mr_Capitals_map_projected.png, which the
# label/thumbnail loop then picks up like the others. capitals_map_style gis (default): projected
# without overlays, then gis_map.py warps it to a Lambert conic map and draws the grid, coasts,
# borders, capitals and the station itself; classic: north up, SatDump's overlays (capitals green: its
# default_cities_color, set by Ansible). SatDump can't fit a projection to the pass by itself, so it projects
# onto a box wide enough for any pass heard here (90° x 75° around the station, 0.025°/px) and
# crop_to_swath.py cuts that down to the pass (the borders and names drawn outside it don't
# count). With capitals_map_area ("west east south north") it projects that area at 0.01°/px
# instead. Only with a map (orbit known) and line times that fit the pass. Never fails the pass.
capitals_map() {
  [ "${CAPITALS_MAP:-true}" == "true" ] || return 0
  local dir=$1 comp=MCIR out="$1/msu_mr_Capitals_map_projected.png" w e s n res tmp line
  [ -f "$dir/product.cbor" ] && ls "$dir"/*map.png >/dev/null 2>&1 || return 0
  satdump_times_ok "$(dirname "$dir")" "$3" || return 0
  [ "$2" == "1" ] && comp=MSA
  read -r w e s n <<< "${CAPITALS_MAP_AREA:-}"
  if [ -n "$n" ]; then
    res=0.01
  else
    # the whole pass: a box around the station, cropped to the pass afterwards
    read -r w e s n <<< "$(awk -v la="$LAT" -v lo="$LON" 'BEGIN {
      s = la - 35; n = la + 40; if (s < -85) s = -85; if (n > 85) n = 85
      printf "%.2f %.2f %.2f %.2f", lo - 45, lo + 45, s, n }')"
    res=0.025
  fi
  tmp="$dir/capitals_map.tmp.png"
  local gis=0 overlays=(--draw_map_overlay --draw_qth_overlay
                        --draw_cities_overlay --cities_type 0 --cities_scale_rank 3 --cities_size 24)
  [ "${CAPITALS_MAP_STYLE:-gis}" == "gis" ] && { gis=1; overlays=(); }
  nice -n 10 $SATDUMP project -layer --type product --file "$dir/product.cbor" --composite "$comp" \
    -target --type equirec --offset_x "$w" --offset_y "$n" --scalar_x "$res" --scalar_y "-$res" \
            --width "$(awk -v a="$w" -v b="$e" -v r="$res" 'BEGIN{printf "%d", (b-a)/r}')" \
            --height "$(awk -v a="$s" -v b="$n" -v r="$res" 'BEGIN{printf "%d", (b-a)/r}')" \
            "${overlays[@]}" --file "$tmp" >> "$DOWNLINK_LOG" 2>&1
  if [ -s "$tmp" ] && [ $gis -eq 1 ]; then
    while IFS= read -r line; do [ -n "$line" ] && log "$line" "INFO"; done < <(
      nice -n 10 python3 "$DOWNLINK_HOME/scripts/image_processors/gis_map.py" "$tmp" "$out" \
        --bounds "$w" "$n" "$e" "$s" --qth "$LAT" "$LON" 2>&1)
  elif [ -s "$tmp" ]; then
    while IFS= read -r line; do [ -n "$line" ] && log "$line" "INFO"; done < <(
      python3 "$DOWNLINK_HOME/scripts/image_processors/crop_to_swath.py" "$tmp" "$out" \
        $([ -n "${CAPITALS_MAP_AREA:-}" ] && echo --keep) 2>&1)
  fi
  [ -s "$out" ] || log "Capitals map ($comp): none made" "INFO"
  rm -f "$tmp"
  return 0
}

# pass_fail_reason SNR_PEAK LOCKED_S RAN_S CAPTURE_TIME: why a Meteor pass gave no images, as one
# word for the Passes page (the numbers come from the spectrogram recorder; NULL when it didn't run):
#   receiver   SatDump stopped long before the pass ended (receiver missing or busy, a crash)
#   no_signal  no signal above the noise (peak SNR under 3 dB): antenna, cable, LNA or a low pass
#   no_lock    a signal, but the decoder never locked on to it (too weak or interference)
#   too_short  the decoder locked, but not long enough for a picture
#   no_images  none of the above fits (no signal numbers, e.g. spectrogram off)
pass_fail_reason() {
  local snr=$1 locked=$2 ran=$3 capture=$4 recorded=${5:-}
  if [ "$recorded" = "none" ]; then
    # SatDump ran but the spectrum never changed (spectrogram.py got no rows) and no frame came:
    # the SDR sent no samples (stuck dongle, or a kernel DVB driver holding it)
    echo no_samples
  elif [ -n "$ran" ] && [ -n "$capture" ] && [ "$capture" -gt 0 ] && [ "$ran" -lt $((capture / 2)) ]; then
    echo receiver
  elif [ "$locked" = "NULL" ] || [ -z "$locked" ]; then
    echo no_images
  elif [ "$locked" -gt 0 ]; then
    echo too_short
  elif awk -v s="$snr" 'BEGIN { exit !(s + 0 < 3) }'; then
    echo no_signal
  else
    echo no_lock
  fi
}
