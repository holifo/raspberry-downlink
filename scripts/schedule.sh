#!/bin/bash
#
# Purpose: High-level scheduling script - schedules all desired satellite
#          and orbital captures.
#
# Parameters:
#   -t: Update/re-download TLE files
#   -x: Wipe all existing future scheduled captures and start fresh
#
# Example:
#   ./schedule.sh -t -x
#
# Since the split (v1.0.0) only the amateur satellites (the ISS is one of them): the Meteors are
# Raspberry-SatWX's (docs/two_projects.md).
#
#
# Changes: 
#
# 09-Jul-2024 - AI4Y 
#    Unsetting XTERM varibles during scheduling passes, so that AT jobs are not running as XTERM envionmment which causes image annotations 
#    to fail due to : # (wkhtmltoimage:106508): Gtk-WARNING **: 19:48:38.546: cannot open display:

# import common lib and settings
. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

unset `env | egrep "WAYLAND|WAYFIRE|SESSION|TERM|GIO_|DISPLAY|GPG|QT_|SAL|XDG_" | egrep -o '^[^=]+'`
export XDG_RUNTIME_DIR=/tmp/runtime-${USER};mkdir -p -m 700 $XDG_RUNTIME_DIR

# the satellites' orbits, one file (predict can't read deeper folders than tmp/), each with the
# catalogue's name as its name line ("ISS", "NO-44", …)
SAT_TLE="${DOWNLINK_HOME}/tmp/sats.tle"
sat_names=$(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" enabled "$SATELLITES" 2>/dev/null)

# check if TLE file should be updated
update_tle=0
wipe_existing=0
while getopts ":tx" opt; do
  case $opt in
    # update TLE files
    t)
      update_tle=1
      ;;
    x)
      wipe_existing=1
      ;;
    *)
      echo "Usage: schedule.sh [-t] [-x]  (-t: download the orbits now, -x: wipe and schedule again)" >&2
      exit 1
      ;;
  esac
done

# a clock still behind (just booted, not yet set from the network) would place every pass in the past,
# or, a night behind, schedule yesterday and today and leave out the last day
wait_for_clock || exit 1

# download the orbits anyway (as with -t) when they are over a day old: a Pi that was off at 00:01
# would otherwise wait for the nightly run (public issue #2). Missing ones are fetched below anyway.
if [ "$update_tle" = 0 ] && [ -n "$sat_names" ] && [ -n "$(find "$SAT_TLE" -mmin +1560 2>/dev/null)" ]; then
  log "Orbit data (TLEs) over a day old - downloading new ones" "INFO"
  update_tle=1
fi

if [ "${update_tle}" == "1" ]; then
  # wait (at most a minute, e.g. just after a boot) until a TLE source's name resolves. This only
  # checks DNS: ping is blocked on many networks and CelesTrak is unreachable from some.
  waited=0
  until getent hosts celestrak.org >/dev/null || getent hosts tle.ivanstanojevic.me >/dev/null ||
        getent hosts www.amsat.org >/dev/null || getent hosts db.satnogs.org >/dev/null; do
    if [ $waited -ge 60 ]; then
      log "No DNS for any TLE source after ${waited} s - trying the downloads anyway" "WARN"
      break
    fi
    [ $waited -eq 0 ] && log "Waiting for DNS before downloading TLEs (up to 60 s)..." "INFO"
    sleep 5; ((waited+=5))
  done
  [ $waited -gt 0 ] && [ $waited -lt 60 ] && log "DNS ready after ${waited} s" "INFO"
else
  log "Not updating local copies of TLE files from source" "INFO"
fi

# The satellites' orbits (satellites, scripts/tools/ham_sats.py) in tmp/sats.tle, each with the
# catalogue's name as its name line (the ISS as plain "ISS": CelesTrak says "ISS (ZARYA)").
# CelesTrak one by one, then the backups for those still missing; a satellite with no new orbit
# keeps its previous one (the orbit files before v1.5.0, iss.tle and ham.tle, count too).
tle_check() { python3 "$DOWNLINK_HOME/scripts/tools/backup_tle.py" check "$@"; }
sat_missing() {      # the enabled satellites with no orbit predict can use in sats.tle
  tle_check "$SAT_TLE" $sat_names | cut -d' ' -f1
}
if [ -n "$sat_names" ] && { [ "${update_tle}" == "1" ] || [ -n "$(sat_missing)" ]; }; then
  sat_new=$(mktemp -d)
  for n in $sat_names; do
    norad=$(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" norad "$n")
    tleid=$(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" tleid "$n")   # Alpha-5 above 99999
    if wget -q -t 1 -T 20 "https://celestrak.org/NORAD/elements/gp.php?CATNR=${norad}&FORMAT=tle" -O "$sat_new/dl" >> $DOWNLINK_LOG 2>&1 &&
       sed -n '2p' "$sat_new/dl" | grep -q "^1 ${tleid}"; then
      { echo "$n"; sed -n '2,3p' "$sat_new/dl"; } | tr -d '\r' > "$sat_new/$n"
      tle_check "$sat_new/$n" "$n" >/dev/null || rm -f "$sat_new/$n"
    fi
  done
  missing=""
  for n in $sat_names; do [ -s "$sat_new/$n" ] || missing="$missing $(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" norad "$n")=$n"; done
  for src in tleapi amsat satnogs; do
    [ -n "$missing" ] || break
    python3 "$DOWNLINK_HOME/scripts/tools/backup_tle.py" $src "$sat_new/backup" $missing >> $DOWNLINK_LOG 2>&1 || true
    still=""
    for pair in $missing; do
      n=${pair#*=}
      if grep -qx "$n" "$sat_new/backup" 2>/dev/null; then
        grep -x -A2 "$n" "$sat_new/backup" | head -3 | tr -d '\r' > "$sat_new/$n"
        log "${n} orbit from $(tle_source_name $src) (CelesTrak failed)" "WARN"
      else
        still="$still $pair"
      fi
    done
    missing=$still
  done
  # keep the previous orbit of those that failed everywhere
  for n in $sat_names; do
    for old in "$SAT_TLE" "${DOWNLINK_HOME}/tmp/ham.tle" "${DOWNLINK_HOME}/tmp/iss.tle"; do
      [ -s "$sat_new/$n" ] || grep -x -A2 "$n" "$old" 2>/dev/null | head -3 > "$sat_new/$n"
      tle_check "$sat_new/$n" "$n" >/dev/null || rm -f "$sat_new/$n"
    done
    [ -s "$sat_new/$n" ] || log "No orbit for ${n} anywhere - its passes are not scheduled" "WARN"
  done
  for n in $sat_names; do cat "$sat_new/$n" 2>/dev/null; done > "$SAT_TLE.tmp" &&
    python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" tidy "$SAT_TLE.tmp" &&   # six-digit NORADs for predict
    mv "$SAT_TLE.tmp" "$SAT_TLE"
  rm -rf "$sat_new" "${DOWNLINK_HOME}/tmp/iss.tle" "${DOWNLINK_HOME}/tmp/ham.tle"
  log "Satellite orbits updated ($(grep -c '^1 ' "$SAT_TLE") of $(echo $sat_names | wc -w))" "INFO"
fi

# publish the TLEs for the web panel's ground-track map (Satellites tab)
if [ -d "${WEB_HOME}/App/Static" ]; then
  if [ -n "$sat_names" ] && [ -s "$SAT_TLE" ]; then cat "$SAT_TLE"; fi > "${WEB_HOME}/App/Static/orbits.tle" 2>> $DOWNLINK_LOG ||
    log "Could not copy TLE file for the web panel map" "WARN"
fi

# the enabled satellites (names, NORAD, frequencies) for the Satellites tab's map and details
if [ -n "$sat_names" ]; then
  python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" json "$SATELLITES" > "${STATUS_DIR}/ham-sats.json.tmp" 2>/dev/null &&
    mv "${STATUS_DIR}/ham-sats.json.tmp" "${STATUS_DIR}/ham-sats.json"
else
  rm -f "${STATUS_DIR}/ham-sats.json"
fi

# the RTL-SDRs and what each records, for the web panel's Live log (sdr_roles, common.sh), and
# each satellite's main-band dongle (sat-sdr.json) for the Passes pages: passes on different
# dongles don't compete. Written before the "all passes already scheduled" exit below, so a
# re-install or a dongle swap updates them too.
sdr_roles > "${STATUS_DIR}/sdr.json.tmp" 2>/dev/null && mv "${STATUS_DIR}/sdr.json.tmp" "${STATUS_DIR}/sdr.json"
shared_claims      # this project's dongles, for Raspberry-SatWX on the same Pi
note_site Raspberry-Downlink      # and its web panel's address, for links to a running pass
main_sdrs=""         # NAME=INDEX for the overlap selector
sdr_json=""
for n in $sat_names; do
  b=$(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" bands "$n" | cut -d' ' -f1)
  read -r idx mode <<< "$(band_sdr "$b" "$n")"
  [ "$idx" == "-" ] && continue
  main_sdrs="${main_sdrs}${main_sdrs:+,}$n=$idx"
  sdr_json="${sdr_json}${sdr_json:+, }\"$n\": {\"band\": \"$b\", \"index\": $idx, \"shared\": $([ "$mode" == shared ] && echo true || echo false)}"
done
printf '{"sats": {%s}, "made": %s}\n' "$sdr_json" "$(date +%s)" > "${STATUS_DIR}/sat-sdr.json" 2>/dev/null
rm -f "${STATUS_DIR}/iss-sdr.json"

# section to remove all existing scheduled jobs/captures and clear
# all future database captures, making room for a brand new schedule
# What is scheduled depends on these settings: when they changed since the last run (an update
# that added satellites, satellites, the dongles), schedule everything again. Without this a
# station whose days were already scheduled kept the old list until those days had passed.
SCHED_SIG_FILE="${DOWNLINK_HOME}/tmp/schedule.sig"
sched_sig="sats1|${SATWX_METEOR_SERIAL:-}|${SDR_GAINS:-}|${SAT_GAINS:-}|${DEFAULT_GAIN:-}|${SATELLITES}|${MIN_ELEVATION}|${SDR_70CM_DEVICE:-}|${SDR_2M_DEVICE:-}|${SAT_SDRS:-}|${BIAS_TEE_70CM:-}|${BIAS_TEE_2M:-}|${DAYS_TO_SCHEDULE_PASSES}|${CLASH_RULE:-history}|rot:${ROTATOR_ENABLE:-false}:${ROTATOR_LEAD:-60}${ROTATOR_SATS:+:$ROTATOR_SATS}|${DOWNLINK_HOME}"
if [ "${wipe_existing}" != "1" ] && [ "$(cat "$SCHED_SIG_FILE" 2>/dev/null)" != "$sched_sig" ]; then
  log "The satellites to record changed since the last schedule - scheduling every pass again" "INFO"
  wipe_existing=1
fi

atq_date=""
if [ "${wipe_existing}" == "1" ]; then
  # remove 'at' jobs to make way for new jobs
  log "Clearing existing scheduled 'at' capture jobs..." "INFO"
  for i in $(own_jobs); do      # this project's jobs only (Raspberry-SatWX may share the Pi)
    atrm "$i"
  done

  # remove database passes for remainder of day
  cur_ms=$(date +"%s")
  log "Clearing existing passes specified in the database for remainder of the captures..." "INFO"
  $SQLITE3 $DB_FILE "DELETE FROM predict_passes WHERE pass_start > $cur_ms;"
else
  log "Determining latest scheduled capture job date..." "INFO"
  atq_date=$(own_jobs --lines | sort -k 6n -k 3M -k 4n -k 5 -k 7 -k 1 | awk '{print $3 " " $4 ", " $6}' | tail -1)
fi

start_time_ms=$(date +"%s")
last_day=$(($DAYS_TO_SCHEDULE_PASSES - 1))
end_time_ms=$(date --date="+${last_day} days 23:59:59" +"%s")
if [ -z "${atq_date}" ]; then
  log "No passes currently scheduled - scheduling all passes starting now through ${end_time_ms} ms..." "INFO"
else
  # calculate current day of last passes and what should be the
  # latest day of scheduled passes - assume if we've scheduled into
  # any point of the last day, we're covering all passes already
  latest_scheduled_ms=$(date --date="${atq_date} 23:59:59" +"%s")
  future_schedule_ms=$(date --date="+${last_day} days 00:00:00" +"%s")

  if [ "${latest_scheduled_ms}" -ge "${future_schedule_ms}" ]; then
    log "All passes already scheduled to latest date - nothing to be done" "INFO"
    shared_passes
    exit
  else
    start_time_ms=$(($latest_scheduled_ms + 60))
    log "Scheduling starting at ${start_time_ms} ms through ${end_time_ms} ms..." "INFO"
  fi
fi

# for each pass's plan (pass_plan.py, called by schedule_captures.sh): what the recordings can
# do here
export PLAN_WIDE=false PLAN_GRSAT=false
command -v rtl_sdr >/dev/null && python3 -c 'import scipy' 2>/dev/null && PLAN_WIDE=true
command -v gr_satellites >/dev/null && PLAN_GRSAT=true

# create schedules to call respective receive scripts
log "Scheduling new capture jobs..." "INFO"
sdr_hint=""
on_usb() { grep -qsix "$1" /sys/bus/usb/devices/*/idVendor && grep -qsix "$2" /sys/bus/usb/devices/*/idProduct; }
[ ! -x "$AIRSPY_RX" ] && on_usb 1d50 60a1 && sdr_hint=" (an Airspy is on USB but not set up: run ./install_and_upgrade.sh, docs/airspy_mirisdr.md)"
[ ! -x "$SDRPLAY_RX" ] && [ ! -x "$MIRISDR_RX" ] && grep -qsix 1df7 /sys/bus/usb/devices/*/idVendor &&
  sdr_hint=" (an SDRplay is on USB but not set up: run ./install_and_upgrade.sh and accept SDRplay's licence, docs/sdrplay.md; a MiriSDR needs the install only, docs/airspy_mirisdr.md)"
for n in $sat_names; do
  grep -qx "$n" "$SAT_TLE" 2>/dev/null || { log "No orbit for ${n} yet - its passes are not scheduled" "WARN"; continue; }
  read -r b1 b2 <<< "$(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" bands "$n")"
  read -r idx mode <<< "$(band_sdr "$b1" "$n")"
  if [ "$mode" == "none" ]; then
    log "${n}: no receiver is connected - not scheduled$sdr_hint" "WARN"
    continue
  fi
  where="$(sdr_name "$(sdr_kind "$idx")") #${idx} ($([ "$mode" == shared ] && echo "Raspberry-SatWX's Meteor dongle, its Meteor passes come first" || band_label "$b1"))"
  if [ -n "$b2" ]; then
    read -r idx2 mode2 <<< "$(band_sdr "$b2" "$n")"
    if [ "$mode2" == "none" ] || [ "$idx2" == "$idx" ]; then
      where="$where; its $(band_label "$b2") downlinks need a second receiver (sdr_${b2}_device), left out"
    else
      where="$where and #${idx2} for $(band_label "$b2")"
    fi
  fi
  log "Scheduling ${n} captures on ${where}..." "INFO"
  $DOWNLINK_HOME/scripts/schedule_captures.sh "$n" "receive_sat.sh" "$SAT_TLE" $start_time_ms $end_time_ms >> $DOWNLINK_LOG 2>&1
done
log "Done scheduling jobs!" "INFO"
echo "$sched_sig" > "$SCHED_SIG_FILE" 2>/dev/null

# Check if the variable is set and true
if [ "$SELECT_BEST_OVERLAPPING_PASSES" == true ]; then
    log "Program automatically selected the best pass!" "INFO"
    CLASH_RULE="${CLASH_RULE:-history}" $DOWNLINK_HOME/scripts/select_best_overlapping_passes.py $DB_FILE "$main_sdrs"
else
    log "You should manually remove overlapping passes." "INFO"
fi

# this project's passes, for Raspberry-SatWX on the same Pi (its reboots and re-processing wait)
shared_passes
