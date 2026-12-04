#!/bin/bash
#
# Purpose: Prunes (removes) all captures older than $PRUNE_OLDER_THAN days old, including
#          database records and associated images/files on disk.

# import common lib and settings
. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

#Generate date since epoch in seconds - days
let prunedate=$(date +%s)-$PRUNE_OLDER_THAN*24*60*60

log "Pruning captures..." "INFO"
for img_path in $(sqlite3 ${DB_FILE} "select file_path from decoded_passes where pass_start < $prunedate;"); do
  rm -f "$IMAGE_OUTPUT/${img_path}"-* "$IMAGE_OUTPUT/thumb/${img_path}"-*      # every file of the pass, audio cards too
  log "  ${img_path} file pruned" "INFO"
  sqlite3 "${DB_FILE}" "delete from decoded_passes where file_path = \"$img_path\";"
  log "  Database entry pruned" "INFO"
done
find /srv/images /srv/images/thumb -type f \( -name '*.jpg' -o -name '*.png' \) -not -path '*/images/station/*' -mtime +$PRUNE_OLDER_THAN -delete
find "$IMAGE_OUTPUT/daily/meteor" -maxdepth 1 -type f -name '*.json' -mtime +$PRUNE_OLDER_THAN -delete 2>/dev/null   # daily maps (their images go above)
find "$IMAGE_OUTPUT/daily/meteor/timelapse" -maxdepth 1 -type f -mtime +$PRUNE_OLDER_THAN -delete 2>/dev/null       # daily time-lapses
find "$IMAGE_OUTPUT/daily/amateur" -type f -mtime +$PRUNE_OLDER_THAN -delete 2>/dev/null      # amateur daily maps
# the per-satellite, per-day folders left empty (v2.8.0)
find "$IMAGE_OUTPUT/meteor" "$IMAGE_OUTPUT/amateur" "$IMAGE_OUTPUT/thumb/meteor" "$IMAGE_OUTPUT/thumb/amateur" -mindepth 2 -type d -empty -delete 2>/dev/null
