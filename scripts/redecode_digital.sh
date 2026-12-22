#!/bin/bash
#
# Decodes a pass's pictures and telemetry sent as data again (v1.8.0), from the raw signal of its
# data channels that receive_sat.sh kept (keep_data_recordings: <base>-<MHz>.cs16 in
# /srv/audio/amateur/<SAT>, 44 100 S/s complex int16). For trying a pass again after a change
# (gain, a newer gr-satellites, a decoder fix) without waiting for the next good pass.
#
#   scripts/redecode_digital.sh             list the kept data signals, newest first
#   scripts/redecode_digital.sh N           decode number N of that list again
#   scripts/redecode_digital.sh BASE|FILE   the same by the pass's name (GEOSCAN-5-20261219-021143)
#                                           or one of its .cs16 files
#   scripts/redecode_digital.sh --last      the newest
#
# The pass's earlier data pictures and its -digital.json are replaced; its SSTV pictures, APRS and
# voice stay. Its row on the site (pictures, decoded) is updated and the day's map redrawn.
# --force runs while a pass is being recorded (both then share the CPU). --satnogs sends the frames
# to SatNOGS DB too (with satnogs_upload; a pass's frames were already sent when it was recorded).

. "${RD1_CONF:-$HOME/.raspberry-downlink.conf}"
. "$DOWNLINK_HOME/scripts/common.sh"

TOOLS="$SCRIPTS_DIR/tools"
FORCE=0
export SATNOGS_NOW=false
ARGS=()
for a in "$@"; do
  case "$a" in
    --force) FORCE=1 ;;
    --satnogs) export SATNOGS_NOW=true ;;
    -h|--help) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) ARGS+=("$a") ;;
  esac
done

# the kept passes, newest first: "<base>" per line
kept() {
  ls -1t "$AMATEUR_AUDIO_OUTPUT"/*/*.cs16 2>/dev/null |
    sed -nE 's#^.*/([^/]*-[0-9]{8}-[0-9]{6})-[0-9.]+\.cs16$#\1#p' | awk '!seen[$0]++'
}

# row BASE: "id|file_path|pass_start|stations" of the pass on the site, or nothing
row() {
  $SQLITE3 "$DB_FILE" "SELECT id, file_path, pass_start, stations FROM decoded_passes
                       WHERE file_path = '$1' OR file_path LIKE '%/$1' ORDER BY id DESC LIMIT 1;" 2>/dev/null
}

if [ ${#ARGS[@]} -eq 0 ]; then
  list=$(kept)
  if [ -z "$list" ]; then
    echo "No data signals kept in $AMATEUR_AUDIO_OUTPUT."
    [ "${KEEP_DATA_RECORDINGS:-0}" -gt 0 ] || echo "keep_data_recordings is 0: set it in Admin > Settings (Housekeeping) to keep them."
    exit 0
  fi
  i=0
  while read -r base; do
    i=$((i + 1))
    sat=${base%-*-*}
    files=("$AMATEUR_AUDIO_OUTPUT/$sat/$base"-*.cs16)
    mhz=$(for f in "${files[@]}"; do f=${f##*-}; echo -n "${f%.cs16} "; done)
    size=$(du -ch "${files[@]}" 2>/dev/null | tail -1 | cut -f1)
    r=$(row "$base")
    when=$(date -d "@$(cut -d'|' -f3 <<< "$r")" '+%d/%m/%Y %H:%M' 2>/dev/null)
    if [ -n "$r" ]; then
      fp=$(cut -d'|' -f2 <<< "$r")
      frames=$(python3 -c 'import json,sys
try: d=json.load(open(sys.argv[1])); print(sum(c.get("frames",0) for c in d["channels"]))
except Exception: print(0)' "$IMAGE_OUTPUT/$fp-digital.json")
      site="on the site (id $(cut -d'|' -f1 <<< "$r")), ${frames} frame(s) so far"
    else
      site="not on the site"
    fi
    printf '%3d  %-32s %s  %s MHz  %s  %s\n' "$i" "$base" "${when:-?}" "${mhz% }" "$size" "$site"
  done <<< "$list"
  echo
  echo "Decode one again: $0 N"
  exit 0
fi

pick=${ARGS[0]}
case "$pick" in
  --last) base=$(kept | head -1) ;;
  *.cs16) base=$(basename "$pick" | sed -nE 's#^(.*-[0-9]{8}-[0-9]{6})-[0-9.]+\.cs16$#\1#p') ;;
  *[!0-9]*) base=$pick ;;
  *) base=$(kept | sed -n "${pick}p") ;;
esac
[ -n "$base" ] || { echo "No such kept data signal: $pick (run $0 for the list)"; exit 1; }
SAT_NAME=${base%-*-*}
SAT_AUDIO_DIR="$AMATEUR_AUDIO_OUTPUT/$SAT_NAME"
AUDIO_FILE_BASE="$SAT_AUDIO_DIR/$base"
ls "$AUDIO_FILE_BASE"-*.cs16 > /dev/null 2>&1 || { echo "No kept data signal for $base in $SAT_AUDIO_DIR"; exit 1; }

r=$(row "$base")
[ -n "$r" ] || { echo "$base is not on the site (deleted?): nothing to add its pictures to"; exit 1; }
IFS='|' read -r pass_id PASS_REL pass_start stations <<< "$r"
EPOCH_START=$pass_start
stations=${stations:-0}

if [ "$FORCE" -eq 0 ] && pgrep -f "$SAT_RUNNING" > /dev/null; then
  echo "A pass is being recorded now: try again when it has finished (or add --force)."
  exit 2
fi

IMAGE_FILE_BASE="$IMAGE_OUTPUT/$PASS_REL"
IMAGE_THUMB_BASE="$IMAGE_OUTPUT/thumb/$PASS_REL"
LABEL=$SAT_NAME
mkdir -p "$DOWNLINK_HOME/tmp"
WORK_DIR=$(mktemp -d "$DOWNLINK_HOME/tmp/redecode.XXXXXX")
trap 'rm -rf "$WORK_DIR"' EXIT
DIGI=0
DIGI_FRAMES=0
DIGI_TLM=0
. "$SCRIPTS_DIR/digital_channel.sh"

log "Decoding the data of ${base} again (redecode_digital.sh)" "INFO"
rm -f "$IMAGE_FILE_BASE"-DIGI_*.jpg "$IMAGE_THUMB_BASE"-DIGI_*.jpg "$IMAGE_FILE_BASE"-digital.json

done_any=0
for band in $(python3 "$TOOLS/ham_sats.py" bands "$SAT_NAME" 2>/dev/null); do
  while read -r kind mhz proto grsat _; do
    [ "$kind" == "digital" ] || continue
    f="$AUDIO_FILE_BASE-$mhz.cs16"
    [ -s "$f" ] || continue
    if [ "$proto" != "genesis" ] && ! command -v gr_satellites > /dev/null; then
      log "${LABEL}: ${mhz} MHz (${proto}) needs gr-satellites (ham_digital: true and the install), left out" "WARN"
      continue
    fi
    digital_channel "$f" "$mhz" "$proto" "$grsat"
    done_any=1
  done < <(python3 "$TOOLS/ham_sats.py" channels "$SAT_NAME" "$band" 2>/dev/null)
done
[ "$done_any" -eq 1 ] || { echo "None of ${base}'s kept signals is a data channel ${SAT_NAME} has now"; exit 1; }

# the pass's row: pictures = SSTV + data, decoded when anything is there
n=$(ls "$IMAGE_FILE_BASE"-SSTV_*.jpg 2>/dev/null | wc -l)
voice=0
[ -f "$IMAGE_FILE_BASE-voice.json" ] || [ -f "$IMAGE_FILE_BASE-repeater.json" ] && voice=1
pics=$((n + DIGI))
if [ "$pics" -eq 0 ] && [ "$stations" -gt 0 ] && [ "$voice" -eq 0 ]; then st=4; cnt=$stations; else st=3; cnt=$pics; fi
decoded=$(( pics + stations + voice + DIGI_TLM > 0 ))
$SQLITE3 "$DB_FILE" "UPDATE decoded_passes SET sat_type = $st, img_count = $cnt, decoded = $decoded WHERE id = $pass_id;" >> "$DOWNLINK_LOG" 2>&1
if [ "$DIGI" -gt 0 ] && [ "$n" -eq 0 ]; then
  cp "${IMAGE_THUMB_BASE}-DIGI_1.jpg" "${IMAGE_THUMB_BASE}-website-thumbnail.jpg"
fi
amateur_day_later "$pass_start"

msg="${LABEL} ${base} decoded again: ${DIGI_FRAMES} data frame(s), ${DIGI} picture(s)$([ "$DIGI_TLM" -gt 0 ] && echo ", ${DIGI_TLM} telemetry message(s)")"
log "$msg" "INFO"
echo "Its page: /captures/listImages?pass_id=${pass_id}"
