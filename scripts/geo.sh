#!/bin/bash
#
# The geostationary dish in one command (v2.21.0, docs/geostationary.md).
#
#   scripts/geo.sh [status]          what is received now, the signal, where to point the dish
#   scripts/geo.sh list              every satellite this knows, and where it is in your sky
#   scripts/geo.sh NAME [lrit|hrit]  receive NAME (e.g. ELEKTRO-L5) from now on
#   scripts/geo.sh --off             stop
#
# The settings are geo_sat and geo_mode (saved in config/settings.local.yml, like Admin > Settings);
# the receiver (rd1-geo.service, scripts/receive_geo.sh) sees the change within a minute.

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

TOOL="$DOWNLINK_HOME/scripts/tools/geo_sats.py"

status() {
  if [ -z "${GEO_SAT:-}" ]; then
    echo "Geostationary: off. scripts/geo.sh list shows the satellites; scripts/geo.sh NAME starts one."
    return
  fi
  read -r az el < <(python3 "$TOOL" look "$GEO_SAT" "$LAT" "$LON" "${ALT:-0}")
  echo "Geostationary: $GEO_SAT ${GEO_MODE^^} with the ${GEO_RECEIVER:-rtlsdr} (gain ${GEO_GAIN:-40} dB$([ "${GEO_BIAS_TEE:-false}" == "true" ] && echo ", bias tee on"))"
  echo "Point the dish at azimuth ${az}° (true north), elevation ${el}°."
  awk -v e="$el" 'BEGIN { exit !(e < 5) }' && echo "  It is too low in your sky to receive (under 5°): pick another one."
  python3 "$TOOL" plan "$GEO_SAT" "${GEO_MODE:-lrit}" "${GEO_RECEIVER:-rtlsdr}" | python3 -c '
import json, sys
p = json.load(sys.stdin)
print("SatDump: {} on {} MHz at {:.3f} MS/s".format(p["pipeline"], p["mhz"], p["rate"] / 1e6) if p["ok"] else "Not possible: " + p["why"])
if p["ok"] and p["why"]: print("  " + p["why"])'
  if [ "${GEO_RECEIVER:-rtlsdr}" == "rtlsdr" ]; then
    read -r idx serial state < <(geo_sdr)
    case "$state" in
      ok) echo "RTL-SDR: #$idx, serial $serial" ;;
      taken) echo "RTL-SDR: #$idx is the Meteors' or the ISS's - the dish needs its own (geo_sdr_device)" ;;
      *) echo "RTL-SDR: none free (connected: $(python3 "$DOWNLINK_HOME/scripts/tools/rtlsdr_list.py" | wc -l))" ;;
    esac
  fi
  echo "Receiver service: $(systemctl is-active rd1-geo 2>/dev/null || echo unknown)"
  [ -f "$STATUS_DIR/geo.json" ] && python3 -c '
import json, sys, time
s = json.load(open(sys.argv[1]))
if s.get("state") == "receiving":
    print("Signal: {} dB SNR, {}, receiving for {} min".format(s.get("snr", "?"), "locked" if s.get("lock") else "not locked",
          (int(time.time()) - int(s.get("start", time.time()))) // 60))
else:
    print("State: {} {}".format(s.get("state"), s.get("why", "")))' "$STATUS_DIR/geo.json"
  last=$(sqlite3 "$DB_FILE" "SELECT datetime(pass_start, 'unixepoch', 'localtime') || ', ' || img_count || ' picture(s)' FROM decoded_passes WHERE sat_type = 2 ORDER BY pass_start DESC LIMIT 1;" 2>/dev/null)
  echo "Newest picture set: ${last:-none yet}"
}

apply() {          # JSON
  local result
  result=$(python3 "$DOWNLINK_HOME/scripts/tools/settings_form.py" apply <<< "$1")
  if ! python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin)["ok"] else 1)' <<< "$result" 2>/dev/null; then
    echo "Not saved: $result"
    exit 1
  fi
  log "Geostationary settings changed: $1" "INFO" > /dev/null
  . "$HOME/.raspberry-downlink.conf"
  status
  echo "The receiver picks this up within a minute."
}

case "${1:-}" in
  ""|status|--status)
    status ;;
  list)
    python3 "$TOOL" catalogue "$LAT" "$LON" "${ALT:-0}" ;;
  --off|off)
    apply '{"geo_sat": ""}' ;;
  -h|--help|help)
    sed -n '3,12p' "$0" | sed 's/^# \{0,1\}//' ;;
  *)
    name=${1^^}
    if ! python3 "$TOOL" check "$name" 2> /dev/null; then
      echo "'$1' is not a satellite this knows. These are:"
      python3 "$TOOL" catalogue "$LAT" "$LON" "${ALT:-0}"
      exit 1
    fi
    mode=${2:-${GEO_MODE:-lrit}}
    [[ "$mode" =~ ^(lrit|hrit)$ ]] || { echo "Mode is lrit or hrit"; exit 1; }
    apply "{\"geo_sat\": \"$name\", \"geo_mode\": \"$mode\"}" ;;
esac
