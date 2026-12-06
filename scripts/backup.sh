#!/bin/bash
#
# Nightly backup (v2.17.0, docs/backups.md; cron 02:47, settings backup_dir, backup_keep,
# backup_images_days): one archive in BACKUP_DIR with
#   db/panel.db                   the database (sqlite3 .backup, safe while it is in use)
#   config/settings.local.yml     the setup answers (secrets too: the archive is mode 600)
#   config/annotation/            the label settings and logo
#   images/…                      the last BACKUP_IMAGES_DAYS days of pictures, thumbnails and
#                                 daily maps, and the station photo (no status files)
# named raspberry-downlink-<host>-YYYYmmdd-HHMM.tar.gz; the newest BACKUP_KEEP stay. The result
# goes to $STATUS_DIR/backup.json for the Home tab.
#
#   backup.sh           back up now (does nothing when backup_dir is empty)
#   backup.sh status    the last backup

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

STATE="$STATUS_DIR/backup.json"
note() {    # note ok|error "text" [file size]
  python3 -c 'import json,sys,time
d={"made":int(time.time()),"ok":sys.argv[1]=="ok","text":sys.argv[2],"file":sys.argv[3],"size":int(sys.argv[4] or 0),"dir":sys.argv[5]}
json.dump(d,open(sys.argv[6]+".tmp","w"))' "$1" "$2" "${3:-}" "${4:-0}" "$BACKUP_DIR" "$STATE" && mv -f "$STATE.tmp" "$STATE"
}

if [ "${1:-}" = status ]; then
  [ -f "$STATE" ] && cat "$STATE" && echo || echo "No backup yet"
  exit 0
fi
if [ -z "${BACKUP_DIR:-}" ]; then
  rm -f "$STATE"
  echo "Backups are off (backup_dir is empty)"
  exit 0
fi
fail() { log "Backup failed: $1" "ERROR"; note error "$1"; echo "Backup failed: $1" >&2; exit 1; }
[ -d "$BACKUP_DIR" ] || fail "$BACKUP_DIR is not there (is the USB stick or share mounted?)"
[ -w "$BACKUP_DIR" ] || fail "$BACKUP_DIR can't be written by $(whoami)"
if [ "$(stat -c %d "$BACKUP_DIR")" = "$(stat -c %d "$DOWNLINK_HOME")" ]; then
  log "Backup folder $BACKUP_DIR is on the same disk as the station: it won't survive that disk failing" "WARN"
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/rd1-backup.XXXXXX") || fail "no temp folder"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/db" "$WORK/config"
$SQLITE3 "$DB_FILE" ".backup '$WORK/db/panel.db'" || fail "the database copy failed"
[ -f "$DOWNLINK_HOME/config/settings.local.yml" ] && cp -p "$DOWNLINK_HOME/config/settings.local.yml" "$WORK/config/"
[ -d "$DOWNLINK_HOME/config/annotation" ] && cp -rp "$DOWNLINK_HOME/config/annotation" "$WORK/config/"
echo "$(cat "$DOWNLINK_HOME/VERSION" 2>/dev/null) $(hostname) $(date -Is)" > "$WORK/BACKUP_INFO"

# the pictures of the last days (paths relative to IMAGE_OUTPUT)
LIST="$WORK/images.list"
days=${BACKUP_IMAGES_DAYS:-2}
( cd "$IMAGE_OUTPUT" && {
    [ "$days" -gt 0 ] && find . -path ./live -prune -o -type f -mtime "-$days" -print
    [ -d station ] && find station -type f
  } | sed 's#^\./##' | sort -u ) > "$LIST"
need=$(( $(du -sm "$WORK" | cut -f1) + $( (cd "$IMAGE_OUTPUT" && tr '\n' '\0' < "$LIST" | du -cm --files0-from=- 2>/dev/null | tail -1 | cut -f1) || echo 0) + 50 ))
free=$(df -Pm "$BACKUP_DIR" | awk 'NR==2 { print $4 }')
[ "${free:-0}" -gt "$need" ] || fail "not enough room in $BACKUP_DIR (${free} MB free, about ${need} MB needed)"

NAME="raspberry-downlink-$(hostname -s)-$(date +%Y%m%d-%H%M).tar.gz"
ln -s "$IMAGE_OUTPUT" "$WORK/images"       # the files are listed as images/<path> through it
sed 's#^#images/#' "$LIST" > "$WORK/files.list"
umask 077
if ! nice -n 19 ionice -c 3 tar -czf "$BACKUP_DIR/.$NAME.part" -C "$WORK" BACKUP_INFO db config \
       --files-from "$WORK/files.list" 2>"$WORK/tar.err"; then
  # a picture pruned while tar ran is not a reason to fail
  if grep -qv "No such file or directory\|Exiting with failure status" "$WORK/tar.err" || [ ! -s "$BACKUP_DIR/.$NAME.part" ]; then
    rm -f "$BACKUP_DIR/.$NAME.part"
    fail "tar: $(head -c 300 "$WORK/tar.err" | tr '\n' ' ')"
  fi
fi
mv -f "$BACKUP_DIR/.$NAME.part" "$BACKUP_DIR/$NAME" || fail "could not name $BACKUP_DIR/$NAME"
size=$(stat -c %s "$BACKUP_DIR/$NAME")

# keep the newest BACKUP_KEEP
ls -1t "$BACKUP_DIR"/raspberry-downlink-*.tar.gz 2>/dev/null | tail -n +$(( ${BACKUP_KEEP:-7} + 1 )) | while read -r old; do
  rm -f "$old" && log "Backup removed: $(basename "$old")" "INFO"
done
n=$(wc -l < "$LIST")
log "Backup made: $BACKUP_DIR/$NAME ($((size / 1048576)) MB, database, settings and $n picture files)" "INFO"
note ok "database, settings and $n picture files" "$NAME" "$size"
echo "$BACKUP_DIR/$NAME"
