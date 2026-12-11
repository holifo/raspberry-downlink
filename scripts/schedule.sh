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

# TLE data files
WEATHER_TXT="${DOWNLINK_HOME}/tmp/weather.txt"
TLE_OUTPUT="${DOWNLINK_HOME}/tmp/orbit.tle"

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

# download the orbits anyway (as with -t) when there are none yet, when they are broken, or when
# they are over a day old: a first install whose download failed, or a Pi that was off at 00:01,
# would otherwise wait for the nightly run with nothing scheduled (public issue #2)
if [ "$update_tle" = 0 ]; then
  if ! tle_file_ok "$WEATHER_TXT" || ! grep -q '^1 57166' "$TLE_OUTPUT" 2>/dev/null ||
     ! grep -q '^1 59051' "$TLE_OUTPUT" 2>/dev/null; then
    log "No valid orbit data (TLEs) yet - downloading them now" "INFO"
    update_tle=1
  elif [ -n "$(find "$WEATHER_TXT" -mmin +1560 2>/dev/null)" ]; then
    log "Orbit data (TLEs) over a day old - downloading new ones" "INFO"
    update_tle=1
  fi
fi

if [ "${update_tle}" == "1" ]; then
  # wait (at most a minute, e.g. just after a boot) until a TLE source's name resolves. This only
  # checks DNS: ping is blocked on many networks and CelesTrak is unreachable from some, which
  # used to cost a minute of "waiting for DNS" lines before every update.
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

  # get the txt files for orbit information. CelesTrak sometimes fails (HTTP 500): the old
  # files are only replaced by a download that holds both Meteors' TLEs, because an empty
  # file leaves SatDump with no orbits (no map overlay, projections or MCIR) and nothing
  # to schedule passes from.
  log "Downloading new TLE files from source" "INFO"
  tle_tmp=$(mktemp)
  got_tle=0
  # CelesTrak: two tries over https (it sometimes answers HTTP 500 for a moment), one over http;
  # then the backups in the owner's order: TLE API, AMSAT, SatNOGS DB (backup_tle.py).
  # -t 1: wget's own retries would multiply the wait when a site is unreachable.
  for url in "https://celestrak.org/NORAD/elements/gp.php?GROUP=weather&FORMAT=tle" \
             "https://celestrak.org/NORAD/elements/gp.php?GROUP=weather&FORMAT=tle" \
             "http://celestrak.org/NORAD/elements/gp.php?GROUP=weather&FORMAT=tle"; do
    if wget -q -t 1 -T 20 "$url" -O "$tle_tmp" >> $DOWNLINK_LOG 2>&1 && tle_file_ok "$tle_tmp"; then
      got_tle=1; break
    fi
    log "TLE download from CelesTrak failed: $url" "WARN"
    sleep 5
  done
  # backups when CelesTrak can't be reached: TLE API, then AMSAT, then the SatNOGS DB
  if [ "$got_tle" = 0 ]; then
    for src in tleapi amsat satnogs; do
      if python3 "$DOWNLINK_HOME/scripts/tools/backup_tle.py" $src "$tle_tmp" 57166="METEOR-M2 3" 59051="METEOR-M2 4" >> $DOWNLINK_LOG 2>&1 &&
         tle_file_ok "$tle_tmp"; then
        got_tle=1
        log "CelesTrak failed - TLEs from $(tle_source_name $src) instead" "WARN"
        break
      fi
      log "TLE backup $(tle_source_name $src) failed" "WARN"
    done
  fi

  if [ "$got_tle" = 1 ]; then
    mv "$tle_tmp" "${WEATHER_TXT}"
    log "Copying TLEs for SatDump" "INFO"
    cp "${WEATHER_TXT}" "/home/$TARGET_USER/.config/satdump/satdump_tles.txt" >> $DOWNLINK_LOG 2>&1

    # create tle files for scheduling
    #   note: it's really unfortunate but a directory structure any deeper than 'tmp' in the
    #   below results in a buffer overflow reported by the predict application, presumably
    #   because it cannot handle that level of sub-directory
    log "Clearing and re-creating TLE file with latest..." "INFO"
    { grep "METEOR-M2 3" "$WEATHER_TXT" -A 2; grep "METEOR-M2 4" "$WEATHER_TXT" -A 2; } > "${TLE_OUTPUT}.new" &&
      mv "${TLE_OUTPUT}.new" "$TLE_OUTPUT"
  else
    rm -f "$tle_tmp"
    if tle_file_ok "$WEATHER_TXT"; then
      log "No TLE source sent valid TLEs - keeping the previous ones ($(date -r "$WEATHER_TXT" '+%d-%m-%Y %H:%M'))" "WARN"
      # put them back for SatDump too, in case its own copy was emptied
      tle_file_ok "/home/$TARGET_USER/.config/satdump/satdump_tles.txt" ||
        cp "${WEATHER_TXT}" "/home/$TARGET_USER/.config/satdump/satdump_tles.txt"
    else
      log "No TLE source sent valid TLEs and there are no previous ones - nothing scheduled" "ERROR"
      exit 1
    fi
  fi
else
  log "Not updating local copies of TLE files from source" "INFO"
fi

# ISS SSTV (iss_sstv): the ISS's orbit is in CelesTrak's "stations" list. Its name line is
# written as plain "ISS" (CelesTrak says "ISS (ZARYA)"), so file names and predict stay simple.
# A failed download keeps the previous orbit; the ISS orbit changes with every reboost.
ISS_TLE="${DOWNLINK_HOME}/tmp/iss.tle"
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
HAM_TLE="${DOWNLINK_HOME}/tmp/ham.tle"
ham_names=$(python3 "$DOWNLINK_HOME/scripts/tools/ham_sats.py" enabled "$HAM_SATS" 2>/dev/null)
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

# publish the TLEs for the web panel's ground-track map (Satellites tab); the ISS goes on it too
if [ -f "${TLE_OUTPUT}" ] && [ -d "${WEB_HOME}/App/Static" ]; then
  # (the ISS test is an if: as "[ … ] && cat" it ended the group with "false" whenever the ISS
  # was off, and that was logged as a failed copy although the file was written)
  { cat "${TLE_OUTPUT}"; if [ "$ISS_SSTV" == "true" ] && [ -s "$ISS_TLE" ]; then cat "$ISS_TLE"; fi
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
sched_sig="v3|${SDR_GAINS:-}|${SAT_GAINS:-}|${METEOR_M2_3_SCHEDULE}|${METEOR_M2_4_SCHEDULE}|${ISS_SSTV}|${ISS_SSTV_DATES}|${ISS_FREQ}|${ISS_APRS}|${ISS_APRS_FREQ}|${ISS_SSTV_MIN_ELEV}|${HAM_SATS}|${SDR_2M:-iss}|${ISS_SDR_DEVICE}|${DAYS_TO_SCHEDULE_PASSES}|${DOWNLINK_HOME}"
if [ "${wipe_existing}" != "1" ] && [ "$(cat "$SCHED_SIG_FILE" 2>/dev/null)" != "$sched_sig" ]; then
  log "The satellites to record changed since the last schedule - scheduling every pass again" "INFO"
  wipe_existing=1
fi

atq_date=""
if [ "${wipe_existing}" == "1" ]; then
  # remove 'at' jobs to make way for new jobs
  log "Clearing existing scheduled 'at' capture jobs..." "INFO"
  for i in $(atq | awk '{print $1}'); do
    atrm "$i"
  done

  # remove database passes for remainder of day
  cur_ms=$(date +"%s")
  log "Clearing existing passes specified in the database for remainder of the captures..." "INFO"
  $SQLITE3 $DB_FILE "DELETE FROM predict_passes WHERE pass_start > $cur_ms;"
else
  log "Determining latest scheduled capture job date..." "INFO"
  atq_date=$(atq | sort -k 6n -k 3M -k 4n -k 5 -k 7 -k 1 | awk '{print $3 " " $4 ", " $6}' | tail -1)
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
    exit
  else
    start_time_ms=$(($latest_scheduled_ms + 60))
    log "Scheduling starting at ${start_time_ms} ms through ${end_time_ms} ms..." "INFO"
  fi
fi

on_meteor=""         # satellites whose passes record on the Meteors' dongle (sdr_2m: meteor, 2 m)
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
if [ "$METEOR_M2_3_SCHEDULE" == "true" ]; then
  log "Scheduling Meteor-M2 3 captures..." "INFO"
  $DOWNLINK_HOME/scripts/schedule_captures.sh "METEOR-M2 3" "receive_meteor.sh" $TLE_OUTPUT $start_time_ms $end_time_ms >> $DOWNLINK_LOG 2>&1
fi
if [ "$METEOR_M2_4_SCHEDULE" == "true" ]; then
  log "Scheduling Meteor-M2 4 captures..." "INFO"
  $DOWNLINK_HOME/scripts/schedule_captures.sh "METEOR-M2 4" "receive_meteor.sh" $TLE_OUTPUT $start_time_ms $end_time_ms >> $DOWNLINK_LOG 2>&1
fi
iss_own_sdr=false
# sat_sdr NAME LABEL: says where NAME records; false when it has no RTL-SDR to record on
sat_sdr() {
  PLAN_SDR=$iss_idx; PLAN_SHARED=$([ "$iss_mode" == "dedicated" ] && echo false || echo true)
  if on_meteor_sdr "$1"; then
    [ "$meteor_sdr_ok" == "true" ] || { log "$2 is set to record on the Meteors' RTL-SDR (sdr_2m: meteor) and it isn't connected - not scheduled" "WARN"; return 1; }
    PLAN_SDR=$meteor_idx; PLAN_SHARED=true
    on_meteor="$on_meteor,$1"
    log "Scheduling $2 captures on the Meteors' RTL-SDR and antenna (2 m; Meteor passes come first)..." "INFO"
  elif [ "$iss_mode" == "none" ]; then
    log "$2 records with an RTL-SDR (rtl_fm) and none is connected - not scheduled" "WARN"
    return 1
  elif [ "$iss_mode" == "dedicated" ]; then
    iss_own_sdr=true
    log "Scheduling $2 captures on RTL-SDR #${iss_idx} (its own: alongside the Meteor passes)..." "INFO"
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
