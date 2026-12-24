#!/bin/bash
#
# Are the recorded satellites still on the air? (v1.15.0, setting sat_status_check): once a week by
# cron, scripts/tools/sat_status.py asks SatNOGS DB (db.satnogs.org) about each satellite in the
# `satellites` setting and writes $STATUS_DIR/sat-status.json for the Home tab and the Satellites page.
# With the setting off it asks nothing and removes the file.
#
#   sat_status.sh          check now (prints the result)

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

OUT="${STATUS_DIR}/sat-status.json"
if [ "${SAT_STATUS_CHECK:-false}" != "true" ]; then
  rm -f "$OUT"
  echo "The satellite status check is off (sat_status_check: false)"
  exit 0
fi
if msg=$(python3 "$DOWNLINK_HOME/scripts/tools/sat_status.py" check "$OUT" "${SATELLITES:-}" 2>&1); then
  log "Satellite status: $msg" "INFO" > /dev/null
  echo "$msg"
else
  log "Satellite status not updated: $msg" "WARN" > /dev/null
  echo "$msg" >&2
  exit 1
fi
