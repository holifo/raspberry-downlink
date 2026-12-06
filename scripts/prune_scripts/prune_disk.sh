#!/bin/bash
#
# Deletes the oldest captures while the image disk is fuller than PRUNE_DISK_PERCENT (v2.17.0,
# setting prune_disk_percent, 0 = never; cron hourly, docs/pruning.md). Captures go with all
# their files through delete_captures.sh, ten at a time, oldest first; the last day is never
# touched (if that is not enough, the Discord alert for a full disk says so).
#
#   prune_disk.sh          prune now
#   prune_disk.sh status   how full the disk is and what would happen

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

LIMIT=${PRUNE_DISK_PERCENT:-0}
used() { df -P "$IMAGE_OUTPUT" | awk 'NR==2 { sub("%", "", $5); print $5 }'; }
now=$(used)
if [ "${1:-}" = status ]; then
  echo "Image disk ${now}% full; limit ${LIMIT}% ($([ "$LIMIT" -eq 0 ] && echo off || ([ "$now" -gt "$LIMIT" ] && echo "would prune" || echo "nothing to do")))"
  exit 0
fi
[ "$LIMIT" -gt 0 ] || exit 0
[ "$now" -gt "$LIMIT" ] || exit 0

log "Image disk ${now}% full (limit ${LIMIT}%): deleting the oldest captures" "INFO"
keep_from=$(( $(date +%s) - 86400 ))
total=0
for round in $(seq 1 100); do
  ids=$($SQLITE3 "$DB_FILE" "SELECT id FROM decoded_passes WHERE pass_start < $keep_from ORDER BY pass_start LIMIT 10;")
  [ -n "$ids" ] || break
  # shellcheck disable=SC2086
  RD1_NO_DAILY=1 "$DOWNLINK_HOME/scripts/delete_captures.sh" $ids > /dev/null
  total=$((total + $(echo "$ids" | wc -l)))
  now=$(used)
  [ "$now" -gt "$LIMIT" ] || break
done
# old recordings beyond the captures (frames, .wav) go too when still over
if [ "$now" -gt "$LIMIT" ]; then
  find "$(dirname "$METEOR_AUDIO_OUTPUT")" -type f \( -name '*.cadu' -o -name '*.wav' -o -name '*.kss' -o -name '*.ssdv' \) -mtime +1 -delete 2>/dev/null
  now=$(used)
fi
if [ "$now" -gt "$LIMIT" ]; then
  log "Image disk still ${now}% full after deleting $total captures (the last day is kept)" "WARN"
else
  log "Image disk ${now}% full after deleting $total captures" "INFO"
fi
