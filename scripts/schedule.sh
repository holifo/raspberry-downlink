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
# Since the split (v1.0.0) only the ISS and the other amateur satellites: the Meteors are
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

# orbit files (predict can't read deeper folders than tmp/)
ISS_TLE="${DOWNLINK_HOME}/tmp/iss.tle"
HAM_TLE="${DOWNLINK_HOME}/tmp/ham.tle"
ham_names=$(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" enabled "$HAM_SATS" 2>/dev/null)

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

# download the orbits anyway (as with -t) when they are over a day old: a Pi that was off at 00:01
# would otherwise wait for the nightly run (public issue #2). Missing ones are fetched below anyway.
if [ "$update_tle" = 0 ]; then
  for f in $([ "$ISS_SSTV" == "true" ] && echo "$ISS_TLE") $([ -n "$ham_names" ] && echo "$HAM_TLE"); do
    if [ -n "$(find "$f" -mmin +1560 2>/dev/null)" ]; then
      log "Orbit data (TLEs) over a day old - downloading new ones" "INFO"
      update_tle=1; break
    fi
  done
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

# ISS SSTV (iss_sstv): the ISS's orbit is in CelesTrak's "stations" list. Its name line is
# written as plain "ISS" (CelesTrak says "ISS (ZARYA)"), so file names and predict stay simple.
# A failed download keeps the previous orbit; the ISS orbit changes with every reboost.
if [ "$ISS_SSTV" == "true" ] && { [ "${update_tle}" == "1" ] || [ ! -s "$ISS_TLE" ]; }; then
  iss_tmp=$(mktemp)
  if wget -q -t 1 -T 20 "https://celestrak.org/NORAD/elements/gp.php?CATNR=25544&FORMAT=tle" -O "$iss_tmp" >> $DOWNLINK_LOG 2>&1 &&
     sed -n '2p' "$iss_tmp" | grep -q '^1 25544'; then
    { echo "ISS"; sed -n '2,3p' "$iss_tmp"; } | tr -d '\r' > "$ISS_TLE"
    log "ISS orbit updated" "INFO"
  else
    iss_ok=0
    for src in tleapi amsat satnogs; do
      if python3 "$DOWNLINK_HOME/scripts/tools/backup_tle.py" $src "$iss_tmp" 25544="ISS" >> $DOWNLINK_LOG 2>&1 &&
         sed -n '2p' "$iss_tmp" | grep -q '^1 25544'; then
        tr -d '\r' < "$iss_tmp" > "$ISS_TLE"
        log "ISS orbit from $(tle_source_name $src) (CelesTrak failed)" "WARN"
        iss_ok=1; break
      fi
    done
    [ "$iss_ok" = 1 ] || log "ISS orbit download failed everywhere - keeping the previous one" "WARN"
  fi
  rm -f "$iss_tmp"
fi

# Other amateur satellites (ham_sats, scripts/tools/ham_sats.py): their orbits in tmp/ham.tle,
# each with the catalogue's name as its name line. CelesTrak one by one, then the backups for
# those still missing; a satellite with no new orbit keeps its previous one.
ham_missing() {      # the enabled satellites with no orbit in ham.tle
  local n
  for n in $ham_names; do grep -qx "$n" "$HAM_TLE" 2>/dev/null || echo "$n"; done
}
if [ -n "$ham_names" ] && { [ "${update_tle}" == "1" ] || [ -n "$(ham_missing)" ]; }; then
  ham_new=$(mktemp -d)
  for n in $ham_names; do
    norad=$(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" norad "$n")
    tleid=$(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" tleid "$n")   # Alpha-5 above 99999
    if wget -q -t 1 -T 20 "https://celestrak.org/NORAD/elements/gp.php?CATNR=${norad}&FORMAT=tle" -O "$ham_new/dl" >> $DOWNLINK_LOG 2>&1 &&
       sed -n '2p' "$ham_new/dl" | grep -q "^1 ${tleid}"; then
      { echo "$n"; sed -n '2,3p' "$ham_new/dl"; } | tr -d '\r' > "$ham_new/$n"
    fi
  done
  missing=""
  for n in $ham_names; do [ -s "$ham_new/$n" ] || missing="$missing $(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" norad "$n")=$n"; done
  for src in tleapi amsat satnogs; do
    [ -n "$missing" ] || break
    python3 "$DOWNLINK_HOME/scripts/tools/backup_tle.py" $src "$ham_new/backup" $missing >> $DOWNLINK_LOG 2>&1 || true
    still=""
    for pair in $missing; do
      n=${pair#*=}
      if grep -qx "$n" "$ham_new/backup" 2>/dev/null; then
        grep -x -A2 "$n" "$ham_new/backup" | head -3 | tr -d '\r' > "$ham_new/$n"
        log "${n} orbit from $(tle_source_name $src) (CelesTrak failed)" "WARN"
      else
        still="$still $pair"
      fi
    done
    missing=$still
  done
  # keep the previous orbit of those that failed everywhere
  for n in $ham_names; do
    [ -s "$ham_new/$n" ] || grep -x -A2 "$n" "$HAM_TLE" 2>/dev/null | head -3 > "$ham_new/$n"
    [ -s "$ham_new/$n" ] || log "No orbit for ${n} anywhere - its passes are not scheduled" "WARN"
  done
  for n in $ham_names; do cat "$ham_new/$n" 2>/dev/null; done > "$HAM_TLE.tmp" &&
    python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" tidy "$HAM_TLE.tmp" &&   # six-digit NORADs for predict
    mv "$HAM_TLE.tmp" "$HAM_TLE"
  rm -rf "$ham_new"
  log "Orbits of the other amateur satellites updated ($(grep -c '^1 ' "$HAM_TLE") of $(echo $ham_names | wc -w))" "INFO"
fi

# publish the TLEs for the web panel's ground-track map (Satellites tab)
if [ -d "${WEB_HOME}/App/Static" ]; then
  # (the tests are ifs: as "[ … ] && cat" a group ends with "false" when the ISS is off, and
  # that was logged as a failed copy although the file was written)
  { if [ "$ISS_SSTV" == "true" ] && [ -s "$ISS_TLE" ]; then cat "$ISS_TLE"; fi
    if [ -n "$ham_names" ] && [ -s "$HAM_TLE" ]; then cat "$HAM_TLE"; fi; } \
    > "${WEB_HOME}/App/Static/meteor.tle" 2>> $DOWNLINK_LOG ||
    log "Could not copy TLE file for the web panel map" "WARN"
fi

# the enabled amateur satellites (names, NORAD, frequencies) for the Satellites tab's map and details
if [ -n "$ham_names" ]; then
  python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" json "$HAM_SATS" > "${STATUS_DIR}/ham-sats.json.tmp" 2>/dev/null &&
    mv "${STATUS_DIR}/ham-sats.json.tmp" "${STATUS_DIR}/ham-sats.json"
else
  rm -f "${STATUS_DIR}/ham-sats.json"
fi

# the RTL-SDRs and what each records, for the web panel's Live log (sdr_roles, common.sh), and
# the ISS's dongle for the Passes pages. Written before the "all passes already scheduled" exit
# below, so a re-install or a dongle swap updates them too.
sdr_roles > "${STATUS_DIR}/sdr.json.tmp" 2>/dev/null && mv "${STATUS_DIR}/sdr.json.tmp" "${STATUS_DIR}/sdr.json"
shared_claims      # the amateur dongle, for Raspberry-SatWX on the same Pi
if [ "$ISS_SSTV" == "true" ] || [ -n "$ham_names" ]; then     # the other amateur satellites use the ISS's dongle
  read -r iss_idx iss_mode <<< "$(iss_sdr)"
  # the 2 m satellites that record on the Meteors' dongle (sdr_2m: meteor), for the conflict marks
  m_list=""
  for n in $([ "$ISS_SSTV" == "true" ] && echo ISS) $ham_names; do
    on_meteor_sdr "$n" && m_list="$m_list${m_list:+, }\"$n\""
  done
  printf '{"index": "%s", "mode": "%s", "on_meteor": [%s], "made": %s}\n' "$iss_idx" "$iss_mode" "$m_list" "$(date +%s)" \
    > "${STATUS_DIR}/iss-sdr.json" 2>/dev/null
fi

# section to remove all existing scheduled jobs/captures and clear
# all future database captures, making room for a brand new schedule
# What is scheduled depends on these settings: when they changed since the last run (an update
# that added satellites, ham_sats, sdr_2m, the switches), schedule everything again. Without this
# a station whose days were already scheduled kept the old list until those days had passed.
SCHED_SIG_FILE="${DOWNLINK_HOME}/tmp/schedule.sig"
sched_sig="sep1|${SATWX_METEOR_SERIAL:-}|${SDR_GAINS:-}|${SAT_GAINS:-}|${ISS_SSTV}|${ISS_SSTV_DATES}|${ISS_FREQ}|${ISS_APRS}|${ISS_APRS_FREQ}|${ISS_SSTV_MIN_ELEV}|${HAM_SATS}|${SDR_2M:-iss}|${ISS_SDR_DEVICE}|${DAYS_TO_SCHEDULE_PASSES}|${DOWNLINK_HOME}"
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

on_meteor=""         # satellites whose passes borrow Raspberry-SatWX's Meteor dongle (sdr_2m: meteor, 2 m)
meteor_sdr_ok=false
read -r meteor_idx m_mode <<< "$(SDR_2M=meteor iss_sdr_for 145.8)"
[ "$m_mode" == "shared" ] && meteor_sdr_ok=true
# for each pass's plan (pass_plan.py, called by schedule_captures.sh): the RTL-SDR it records on,
# whether it shares the Meteors' one, and what the amateur recordings can do here
export PLAN_WIDE=false PLAN_GRSAT=false PLAN_SDR="${meteor_idx:--}" PLAN_SHARED=false
command -v rtl_sdr >/dev/null && python3 -c 'import scipy' 2>/dev/null && PLAN_WIDE=true
command -v gr_satellites >/dev/null && PLAN_GRSAT=true

# create schedules to call respective receive scripts
log "Scheduling new capture jobs..." "INFO"
iss_own_sdr=false
# sat_sdr NAME LABEL: says where NAME records; false when it has no RTL-SDR to record on
sat_sdr() {
  PLAN_SDR=$iss_idx; PLAN_SHARED=$([ "$iss_mode" == "dedicated" ] && echo false || echo true)
  if on_meteor_sdr "$1"; then
    [ "$meteor_sdr_ok" == "true" ] || { log "$2 is set to record on Raspberry-SatWX's Meteor RTL-SDR (sdr_2m: meteor) and there is none - not scheduled" "WARN"; return 1; }
    PLAN_SDR=$meteor_idx; PLAN_SHARED=true
    on_meteor="$on_meteor,$1"
    log "Scheduling $2 captures on Raspberry-SatWX's Meteor RTL-SDR and antenna (2 m; Meteor passes come first)..." "INFO"
  elif [ "$iss_mode" == "none" ]; then
    log "$2 records with an RTL-SDR (rtl_fm) and none is connected - not scheduled" "WARN"
    return 1
  elif [ "$iss_mode" == "dedicated" ]; then
    iss_own_sdr=true
    log "Scheduling $2 captures on RTL-SDR #${iss_idx} (its own)..." "INFO"
  else
    log "Scheduling $2 captures on the Meteors' RTL-SDR (Meteor passes come first)..." "INFO"
  fi
}
if [ "$ISS_SSTV" == "true" ]; then
  if [ ! -s "$ISS_TLE" ]; then
    log "No ISS orbit yet - ISS passes not scheduled" "WARN"
  elif sat_sdr ISS ISS; then
    $DOWNLINK_HOME/scripts/schedule_captures.sh "ISS" "receive_iss.sh" $ISS_TLE $start_time_ms $end_time_ms >> $DOWNLINK_LOG 2>&1
  fi
fi
for n in $ham_names; do
  grep -qx "$n" "$HAM_TLE" 2>/dev/null || continue
  sat_sdr "$n" "$n" || continue
  $DOWNLINK_HOME/scripts/schedule_captures.sh "$n" "receive_iss.sh" $HAM_TLE $start_time_ms $end_time_ms >> $DOWNLINK_LOG 2>&1
done
log "Done scheduling jobs!" "INFO"
echo "$sched_sig" > "$SCHED_SIG_FILE" 2>/dev/null

# Check if the variable is set and true
if [ "$SELECT_BEST_OVERLAPPING_PASSES" == true ]; then
    log "Program automatically selected the best pass!" "INFO"
    $DOWNLINK_HOME/scripts/select_best_overlapping_passes.py $DB_FILE true $iss_own_sdr "${on_meteor#,}"
else
    log "You should manually remove overlapping passes." "INFO"
fi

# this project's passes, for Raspberry-SatWX on the same Pi (its reboots and re-processing wait)
shared_passes
