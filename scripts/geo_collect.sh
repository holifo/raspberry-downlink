#!/bin/bash
#
# Geostationary pictures (v2.21.0, docs/geostationary.md): every 10 minutes (cron) take the full-disk
# picture sets SatDump has finished out of tmp/geo, keep them as captures (one set per geo_interval
# minutes) and delete those older than geo_keep_days. Does nothing while geo_sat is empty and
# nothing is left in tmp/geo.

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

[ -z "${GEO_SAT:-}" ] && [ -z "$(ls -A "$DOWNLINK_HOME/tmp/geo" 2>/dev/null | grep -v '^satdump.log$')" ] &&
  ! sqlite3 "$DB_FILE" "SELECT 1 FROM decoded_passes WHERE sat_type = 2 LIMIT 1;" 2>/dev/null | grep -q 1 && exit 0

export IMAGE_OUTPUT DB_FILE DOWNLINK_HOME LAT LON ALT GEO_SAT GEO_INTERVAL GEO_KEEP_DAYS
exec 9> "$DOWNLINK_HOME/tmp/geo_collect.lock"
flock -n 9 || exit 0
nice -n 15 python3 "$DOWNLINK_HOME/scripts/tools/geo_collect.py" collect >> "$DOWNLINK_LOG" 2>&1
