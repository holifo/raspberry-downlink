#!/bin/bash
#
# Space weather for the web panel's Home tab (v2.15.0, setting space_weather): NOAA SWPC's
# planetary K index, fetched once an hour by cron into $STATUS_DIR/space.json
# (scripts/tools/space_weather.py). With the setting off it fetches nothing and removes the file.
#
#   space_weather.sh          fetch now (prints the result)

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

OUT="${STATUS_DIR}/space.json"
if [ "${SPACE_WEATHER:-false}" != "true" ]; then
  rm -f "$OUT"
  echo "Space weather is off (space_weather: false)"
  exit 0
fi
if msg=$(python3 "$DOWNLINK_HOME/scripts/tools/space_weather.py" "$OUT" 2>&1); then
  log "Space weather: $msg" "DEBUG" > /dev/null
  echo "$msg"
else
  log "Space weather not updated: $msg" "WARN" > /dev/null
  echo "$msg" >&2
  exit 1
fi
