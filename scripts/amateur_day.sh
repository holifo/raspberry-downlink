#!/bin/bash
#
# Purpose: Draw the amateur satellites' daily map (v2.1.0): the ground tracks of one (local) day's
#          ISS and other amateur satellite passes, the APRS stations heard and the station, with
#          a list of the passes (SSTV pictures, APRS, voice). The Daily map page shows it in the
#          Amateur half of the site.
#
# Output:  $IMAGE_OUTPUT/daily/amateur/<YYYY-MM-DD>.png, thumb/<YYYY-MM-DD>.jpg and .json
#
# Usage:   ./amateur_day.sh [YYYY-MM-DD]     (default: today; run after each amateur pass)
#          ./amateur_day.sh --all            draw every day that has amateur captures

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

day="${1:-$(date +%F)}"
if [ "$day" != "--all" ] && ! [[ "$day" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
  echo "Usage: $0 [YYYY-MM-DD|--all]" >&2
  exit 1
fi

# one at a time (passes can end close together)
exec 9>"$DOWNLINK_HOME/tmp/amateur_day.lock"
flock 9

python3 "$IMAGE_PROC_DIR/amateur_day.py" "$DB_FILE" "$IMAGE_OUTPUT" "$DOWNLINK_HOME/tmp" "$LAT" "$LON" "$day" 2>&1 |
  while read -r line; do log "$line" "INFO"; done
