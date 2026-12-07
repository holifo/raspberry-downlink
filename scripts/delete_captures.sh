#!/bin/bash
#
# Deletes captures and every file they left (v2.14.0, Admin > Captures). The web panel runs it as
# the station user through the sudo rule in /etc/sudoers.d/030_www-data-switch, because the
# per-satellite, per-day folders (v2.8.0) and the recordings belong to that user, not to www-data:
#
#   scripts/delete_captures.sh --web      capture ids on stdin, one per line
#   scripts/delete_captures.sh ID…        the same from SSH
#
# Per capture: its images and thumbnails ($IMAGE_OUTPUT/<file_path>-*), its recordings (Meteor
# .cadu, the ISS's and amateur satellites' .wav, repeater .wav, .kss/.ssdv data), its kept Meteor
# product and time-lapse frame, the decoded_passes row and its predict_passes row. The day's daily
# map (weather or amateur) is then redrawn in the background. Prints one JSON line:
# {"ok": true, "deleted": N, "files": N}.

. "${RD1_CONF:-$HOME/.raspberry-downlink.conf}"
. "$DOWNLINK_HOME/scripts/common.sh"

AMATEUR_AUDIO_OUTPUT="${AMATEUR_AUDIO_OUTPUT:-$(dirname "$METEOR_AUDIO_OUTPUT")/amateur}"
FROM=""
if [ "${1:-}" = "--web" ]; then
  FROM=" from the web panel"
  ids=$(head -c 100000 | tr -c '0-9\n' '\n')
else
  ids=$(printf '%s\n' "$@")
fi

deleted=0
files=0
meteor_days=""
amateur_days=""

# rm_count FILE…: removes the files that exist and adds them to the count
rm_count() {
  local f
  for f in "$@"; do
    if [ -f "$f" ] || [ -L "$f" ]; then
      rm -f -- "$f" && files=$((files + 1))
    fi
  done
}

for id in $ids; do
  [[ "$id" =~ ^[0-9]{1,10}$ ]] || continue
  row=$(sqlite3 -separator '|' "$DB_FILE" "SELECT file_path, pass_start, sat_type FROM decoded_passes WHERE id = $id;")
  [ -z "$row" ] && continue
  IFS='|' read -r fp start sat_type <<< "$row"
  # only plain relative paths below the images folder (the station writes nothing else)
  if [ -z "$fp" ] || [[ ! "$fp" =~ ^[A-Za-z0-9._/@\ -]+$ ]] || [[ "$fp" == /* ]] || [[ "/$fp/" == */../* ]]; then
    log "Capture $id not deleted: unexpected file path '$fp'" "WARN" > /dev/null
    continue
  fi
  base=$(basename "$fp")
  sat="${base%-*-*}"
  before=$files

  shopt -s nullglob
  rm_count "$IMAGE_OUTPUT/$fp"-* "$IMAGE_OUTPUT/thumb/$fp"-*
  rm_count "$METEOR_AUDIO_OUTPUT/$base".* "$METEOR_AUDIO_OUTPUT/$base"-*
  rm_count "$AMATEUR_AUDIO_OUTPUT/$sat/$base".* "$AMATEUR_AUDIO_OUTPUT/$sat/$base"-*
  rm_count "$AMATEUR_AUDIO_OUTPUT/$sat/repeater/$base".* "$AMATEUR_AUDIO_OUTPUT/ISS/repeater/$base".*
  rm_count "$IMAGE_OUTPUT/daily/meteor/frames/$base".*
  shopt -u nullglob
  if [ -d "$METEOR_AUDIO_OUTPUT/products/$base" ]; then
    rm -rf -- "$METEOR_AUDIO_OUTPUT/products/$base" && files=$((files + 1))
  fi

  sqlite3 "$DB_FILE" "DELETE FROM decoded_passes WHERE id = $id;"
  # a geostationary picture set (sat_type 2) has no pass of its own and no daily map
  [ "$sat_type" == "2" ] && start=""
  [[ "$start" =~ ^[0-9]+$ ]] && sqlite3 "$DB_FILE" "DELETE FROM predict_passes WHERE pass_start = $start;"
  deleted=$((deleted + 1))
  log "Capture $base deleted$FROM ($((files - before)) files)" "INFO" > /dev/null

  if [[ "$start" =~ ^[0-9]+$ ]]; then
    if [ "${sat_type:-0}" -ge 3 ] 2>/dev/null; then
      [[ " $amateur_days " == *" $(date -d "@$start" +%F) "* ]] || { amateur_days="$amateur_days $(date -d "@$start" +%F)"; [ -n "${RD1_NO_DAILY:-}" ] || amateur_day_later "$start"; }
    else
      [[ " $meteor_days " == *" $(date -d "@$start" +%F) "* ]] || { meteor_days="$meteor_days $(date -d "@$start" +%F)"; [ -n "${RD1_NO_DAILY:-}" ] || daily_map_later "$start"; }
    fi
  fi
done

# the per-satellite, per-day folders left empty (v2.8.0)
find "$IMAGE_OUTPUT/meteor" "$IMAGE_OUTPUT/amateur" "$IMAGE_OUTPUT/geo" "$IMAGE_OUTPUT/thumb/meteor" "$IMAGE_OUTPUT/thumb/amateur" "$IMAGE_OUTPUT/thumb/geo" \
     -mindepth 2 -type d -empty -delete 2>/dev/null

echo "{\"ok\": true, \"deleted\": $deleted, \"files\": $files}"
