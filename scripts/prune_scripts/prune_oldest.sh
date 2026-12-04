#!/bin/bash
#
# Purpose: Prunes (removes) the $PRUNE_OLDEST number of oldest captures, including
#          database records and associated images/files on disk.

# import common lib and settings
. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

log "Pruning captures..." "INFO"
for img_path in $(sqlite3 ${DB_FILE} "select file_path from decoded_passes order by pass_start limit ${PRUNE_OLDEST};"); do
  rm -f "$IMAGE_OUTPUT/${img_path}"-* "$IMAGE_OUTPUT/thumb/${img_path}"-*
  log "  ${img_path} file pruned" "INFO"
  sqlite3 "${DB_FILE}" "delete from decoded_passes where file_path = \"$img_path\";"
  log "  Database entry pruned" "INFO"
done
# v2.8.0: the files go with their pass above (the old find here deleted the newest pictures, -mtime -N);
# then the per-satellite, per-day folders left empty
find "$IMAGE_OUTPUT/meteor" "$IMAGE_OUTPUT/amateur" "$IMAGE_OUTPUT/thumb/meteor" "$IMAGE_OUTPUT/thumb/amateur" -mindepth 2 -type d -empty -delete 2>/dev/null
