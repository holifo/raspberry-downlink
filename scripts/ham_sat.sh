#!/bin/bash
#
# Other amateur satellites (besides the ISS) in one command: which are recorded, and when.
# They record like the ISS: 70 cm on the ISS's RTL-SDR, 2 m on the one sdr_2m names (docs/ham_sats.md).
#
#   scripts/ham_sat.sh [status]                 what is recorded now and next
#   scripts/ham_sat.sh list                     every satellite this knows, with its frequencies
#   scripts/ham_sat.sh NAME                     record every pass of NAME (APRS ones: their APRS)
#   scripts/ham_sat.sh NAME FROM TO             an event: NAME's passes from FROM to TO (SSTV)
#   scripts/ham_sat.sh --off NAME [FROM]        stop NAME (or only its event starting FROM)
#   scripts/ham_sat.sh --off all                stop them all
#
# e.g. scripts/ham_sat.sh UMKA-1 2026-12-05 2026-12-08. The setting is ham_sats (saved in
# config/settings.local.yml, like Admin > Settings), and the passes are scheduled again.

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

TOOL="$DOWNLINK_HOME/scripts/tools/ham_sats.py"

status() {
  python3 "$TOOL" status "$HAM_SATS"
  if [ -n "$HAM_SATS" ]; then
    echo "70 cm ones record on the ISS's RTL-SDR ($(iss_sdr | awk '{ print ($2 == "dedicated" ? "its own" : ($2 == "shared" ? "shared with the Meteors, which come first" : "none connected")) }'))."
    if [ "${SDR_2M:-iss}" == "meteor" ]; then
      echo "2 m ones (sdr_2m: meteor) on the Meteors' RTL-SDR and antenna; Meteor passes come first."
    else
      echo "2 m ones too (sdr_2m: iss; set it to meteor to use the Meteors' 2 m-capable antenna)."
    fi
  fi
  echo "Events are announced on community.libre.space and AMSAT's news (ans)."
}

apply() {          # NEW_SETTING
  local result json
  if pgrep -f "$METEOR_RUNNING" > /dev/null || pgrep -f "$ISS_RUNNING" > /dev/null; then
    echo "A pass is being recorded - try again when it has finished."
    exit 2
  fi
  json=$(python3 -c 'import json,sys; print(json.dumps({"ham_sats": sys.argv[1]}))' "$1")
  result=$(python3 "$DOWNLINK_HOME/scripts/tools/settings_form.py" apply <<< "$json")
  if ! python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin)["ok"] else 1)' <<< "$result" 2>/dev/null; then
    echo "Not saved: $result"
    exit 1
  fi
  log "Other amateur satellites changed: ${1:-none}" "INFO" > /dev/null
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
    for word in $HAM_SATS; do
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
    case " ${HAM_SATS^^} " in
      *" $entry "*) echo "Already set."; status; exit 0 ;;
    esac
    apply "$(echo "$HAM_SATS $entry" | xargs)" ;;
esac
