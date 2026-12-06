#!/bin/bash
#
# Restore a backup made by scripts/backup.sh (v2.17.0, docs/backups.md).
#
#   restore.sh FILE [-y] [--no-images] [--no-settings]
#
# Puts back the database (the current one is kept as db/panel.db.before-restore-<date>), the
# setup answers and label settings (the current ones kept as *.before-restore-<date>) and the
# pictures (files already here are left as they are). Then run ./install_and_upgrade.sh so the
# settings are applied and the database is brought up to date. Waits for no capture to run.

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

FILE="" YES=0 IMAGES=1 SETTINGS=1
for a in "$@"; do
  case "$a" in
    -y|--yes) YES=1 ;;
    --no-images) IMAGES=0 ;;
    --no-settings) SETTINGS=0 ;;
    -h|--help) sed -n 3,11p "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) FILE=$a ;;
  esac
done
[ "$(id -u)" -ne 0 ] || { echo "Run it as the station user, not root." >&2; exit 1; }
[ -n "$FILE" ] && [ -f "$FILE" ] || { echo "Usage: restore.sh FILE [-y] [--no-images] [--no-settings]" >&2; exit 2; }
tar -tzf "$FILE" db/panel.db >/dev/null 2>&1 || { echo "$FILE is not a Raspberry-Downlink backup (no db/panel.db)." >&2; exit 1; }

info=$(tar -xzOf "$FILE" BACKUP_INFO 2>/dev/null)
echo "Backup : $(basename "$FILE")"
echo "Made   : ${info:-unknown}"
echo "Puts back: the database$( [ $SETTINGS -eq 1 ] && echo ", the settings")$( [ $IMAGES -eq 1 ] && echo " and its pictures")."
if [ $YES -eq 0 ]; then
  read -r -p "Restore it over this station? [y/N] " ans </dev/tty || ans=n
  [[ "$ans" =~ ^[Yy] ]] || { echo "Nothing changed."; exit 0; }
fi
for i in $(seq 1 60); do
  pass_clear 300 && break
  [ "$i" -eq 1 ] && echo "Waiting for the capture to finish..."
  sleep 30
done
pass_clear 300 || { echo "A pass is still running or about to start: try again later." >&2; exit 1; }

WORK=$(mktemp -d "${TMPDIR:-/tmp}/rd1-restore.XXXXXX") || exit 1
trap 'rm -rf "$WORK"' EXIT
stamp=$(date +%Y%m%d-%H%M)
tar -xzf "$FILE" -C "$WORK" db config BACKUP_INFO 2>/dev/null
$SQLITE3 "$WORK/db/panel.db" "PRAGMA integrity_check;" | grep -qx ok || { echo "The backup's database is damaged: nothing changed." >&2; exit 1; }
cp -p "$DB_FILE" "$DB_FILE.before-restore-$stamp"
cat "$WORK/db/panel.db" > "$DB_FILE"          # in place: keeps its owner, group www-data and mode
echo "Database restored (the old one: $DB_FILE.before-restore-$stamp)"
if [ $SETTINGS -eq 1 ]; then
  if [ -f "$WORK/config/settings.local.yml" ]; then
    [ -f "$DOWNLINK_HOME/config/settings.local.yml" ] && cp -p "$DOWNLINK_HOME/config/settings.local.yml" "$DOWNLINK_HOME/config/settings.local.yml.before-restore-$stamp"
    install -m 600 "$WORK/config/settings.local.yml" "$DOWNLINK_HOME/config/settings.local.yml"
    echo "Settings restored (config/settings.local.yml)"
  fi
  if [ -d "$WORK/config/annotation" ]; then
    cp -rp "$WORK/config/annotation/." "$DOWNLINK_HOME/config/annotation/"
    echo "Label settings restored (config/annotation)"
  fi
fi
if [ $IMAGES -eq 1 ]; then
  n=$(tar -tzf "$FILE" 2>/dev/null | grep -c '^images/.*[^/]$')
  tar -xzf "$FILE" -C "$IMAGE_OUTPUT" --strip-components=1 --skip-old-files --wildcards 'images/*' 2>/dev/null
  echo "Pictures restored: $n files (files already here kept)"
fi
log "Backup restored: $(basename "$FILE")" "INFO"
echo ""
echo "Now run:  cd $DOWNLINK_HOME && ./install_and_upgrade.sh"
