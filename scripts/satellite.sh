#!/bin/bash
#
# The satellites the station records (the ISS is one of them, v1.5.0) in one command: which, when,
# and on which RTL-SDR each band records (sdr_70cm_device, sdr_2m_device; docs/ham_sats.md).
#
#   scripts/satellite.sh [status]               what is recorded now and next, and the dongles
#   scripts/satellite.sh list                   every satellite this knows, with its frequencies
#   scripts/satellite.sh NAME                   record every pass of NAME
#   scripts/satellite.sh NAME FROM TO           only NAME's passes from FROM to TO (an SSTV event)
#   scripts/satellite.sh --off NAME [FROM]      stop NAME (or only its dates starting FROM)
#   scripts/satellite.sh --off all              stop them all
#
# e.g. scripts/satellite.sh ISS, scripts/satellite.sh UMKA-1 2026-12-05 2026-12-08. The setting is
# satellites (saved in config/settings.local.yml, like Admin > Settings), and the passes are
# scheduled again.

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

TOOL="$DOWNLINK_HOME/scripts/tools/ham_sats.py"

status() {
  python3 "$TOOL" status "$SATELLITES"
  for band in 70cm 2m; do
    read -r idx mode <<< "$(band_sdr "$band")"
    case "$mode" in
      dedicated) echo "$(band_label "$band"): receiver #${idx}$(python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" serial "$idx" | sed 's/^./ (serial &/; s/$/)/;/^$/d')" ;;
      shared)    echo "$(band_label "$band"): receiver #${idx}, Raspberry-SatWX's Meteor dongle (its passes come first)" ;;
      *)         echo "$(band_label "$band"): no receiver" ;;
    esac
  done
  echo "A satellite with both bands records both at once when they are on two receivers."
  echo "Events are announced on community.libre.space and AMSAT's news (ans)."
}

apply() {          # NEW_SETTING
  local result json
  if pgrep -f "$SAT_RUNNING" > /dev/null; then
    echo "A pass is being recorded - try again when it has finished."
    exit 2
  fi
  json=$(python3 -c 'import json,sys; print(json.dumps({"satellites": sys.argv[1]}))' "$1")
  result=$(python3 "$DOWNLINK_HOME/scripts/tools/settings_form.py" apply <<< "$json")
  if ! python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin)["ok"] else 1)' <<< "$result" 2>/dev/null; then
    echo "Not saved: $result"
    exit 1
  fi
  log "Satellites changed: ${1:-none}" "INFO" > /dev/null
  . "$HOME/.raspberry-downlink.conf"         # the value just written
  status
  echo "Scheduling the passes again..."
  flock "$DOWNLINK_HOME/tmp/settings-schedule.lock" "$DOWNLINK_HOME/scripts/schedule.sh" -t -x >> "$DOWNLINK_LOG" 2>&1 &&
    echo "Done." || echo "The scheduler reported a problem - see $DOWNLINK_LOG"
}

known() {
  python3 "$TOOL" norad "$1" > /dev/null 2>&1 && return 0
  echo "'$1' is not a satellite this knows. These are:"
  python3 "$TOOL" catalogue
  exit 1
}

case "${1:-}" in
  ""|status|--status)
    status ;;
  list)
    python3 "$TOOL" catalogue ;;
  --off|off)
    name=$(echo "${2:-}" | tr '[:lower:]' '[:upper:]')
    if [ "$name" == "ALL" ]; then apply ""; exit; fi
    [ -n "$name" ] || { echo "Which one? $0 --off NAME [FROM] (or --off all)"; exit 1; }
    known "$name"
    new=""
    for word in $SATELLITES; do
      word=$(echo "$word" | tr '[:lower:]' '[:upper:]')
      if [ -n "${3:-}" ]; then
        [[ "$word" == "$name@$3.."* ]] && continue      # only that event
      else
        [[ "$word" == "$name" || "$word" == "$name@"* ]] && continue
      fi
      new="$new $word"
    done
    apply "${new# }" ;;
  *)
    name=$(echo "$1" | tr '[:lower:]' '[:upper:]')
    known "$name"
    if [ -n "${2:-}" ]; then
      from="$2"; to="${3:-$2}"
      if ! date -d "$from" +%F >/dev/null 2>&1 || ! date -d "$to" +%F >/dev/null 2>&1 || [[ "$to" < "$from" ]]; then
        echo "Give two dates, the first not after the second: $0 $name 2026-12-05 2026-12-08"
        exit 1
      fi
      entry="$name@$(date -d "$from" +%F)..$(date -d "$to" +%F)"
    else
      entry="$name"
    fi
    case " ${SATELLITES^^} " in
      *" $entry "*) echo "Already set."; status; exit 0 ;;
    esac
    apply "$(echo "$SATELLITES $entry" | xargs)" ;;
esac
