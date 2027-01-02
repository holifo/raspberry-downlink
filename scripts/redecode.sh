#!/bin/bash
#
# Decodes a pass again from what was kept of it (v1.20.0): its SSTV channels from their audio
# (keep_recordings: .wav) and its pictures and telemetry sent as data from their raw signal
# (keep_data_recordings: .cs16), both in /srv/audio/amateur/<SAT>. For trying a pass again after an
# update of the decoders.
#
#   scripts/redecode.sh             list the kept passes, newest first
#   scripts/redecode.sh N           decode number N of that list again
#   scripts/redecode.sh BASE|FILE   the same by the pass's name (ISS-20261231-195719) or one of its files
#   scripts/redecode.sh --last      the newest
#
# The pass's pictures are replaced only when the new result is at least as good (no fewer pictures;
# for data, no fewer frames either); its APRS and voice stay. Its row on the site is updated and the
# day's map redrawn. --data takes the data channels only (redecode_digital.sh). --force runs while a
# pass is being recorded (both then share the CPU). --satnogs sends the data frames to SatNOGS DB too
# (with satnogs_upload; a pass's frames were already sent when it was recorded).
#
# The "Decode again" button on a capture's page (admin only) runs, as the station user through
# /etc/sudoers.d/030_www-data-switch, with the capture's id on stdin:
#   scripts/redecode.sh --web status     {"can": what can be decoded, "running": id or 0, "last": …}
#   scripts/redecode.sh --web start      {"ok": true} or {"ok": false, "error": busy|recording|none|gone}

[ -f "${RD1_CONF:-$HOME/.raspberry-downlink.conf}" ] || { echo "No ${RD1_CONF:-$HOME/.raspberry-downlink.conf}: is the station installed?" >&2; exit 1; }
. "${RD1_CONF:-$HOME/.raspberry-downlink.conf}"
. "$DOWNLINK_HOME/scripts/common.sh"

TOOLS="$SCRIPTS_DIR/tools"
FORCE=0; DATA_ONLY=0; LOCKED=0; WEB=""
export SATNOGS_NOW=false
ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --force) FORCE=1 ;;
    --satnogs) export SATNOGS_NOW=true ;;
    --data) DATA_ONLY=1 ;;
    --locked) LOCKED=1 ;;                  # started by --web start, which holds the lock for it
    --web) WEB=${2:-status}; shift ;;
    -h|--help) sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) ARGS+=("$1") ;;
  esac
  shift
done

mkdir -p "$DOWNLINK_HOME/tmp"
STATE="$DOWNLINK_HOME/tmp/redecode.json"     # the last run, for the web panel
# held while one runs (--locked: --web start's own file 9, already locked, comes with the process)
[ "$LOCKED" -eq 1 ] || exec 9>> "$DOWNLINK_HOME/tmp/redecode.lock"

NAME_RE='[^/]*-[0-9]{8}-[0-9]{6}'

# the kept passes, newest first: "<base>" per line
kept() {
  local files=("$AMATEUR_AUDIO_OUTPUT"/*/*.cs16)
  [ "$DATA_ONLY" -eq 1 ] || files+=("$AMATEUR_AUDIO_OUTPUT"/*/*.wav)
  ls -1 "${files[@]}" 2>/dev/null | sed -nE "s#^.*/(${NAME_RE})(-[0-9.]+)?\.(cs16|wav)\$#\1#p" | sort -u |
    sed -E 's/^(.*)-([0-9]{8}-[0-9]{6})$/\2 \1-\2/' | sort -r | cut -d' ' -f2
}

# row WHERE: "id|file_path|pass_start|stations" of the pass on the site, or nothing
row() {
  $SQLITE3 "$DB_FILE" "SELECT id, file_path, pass_start, stations FROM decoded_passes WHERE $1 ORDER BY id DESC LIMIT 1;" 2>/dev/null
}
row_of() { [[ "$1" =~ ^[A-Za-z0-9._-]+$ ]] && row "file_path = '$1' OR file_path LIKE '%/$1'"; }

# channels_of BASE: what can be decoded again, "sstv MHZ FILE" or "digital MHZ FILE PROTO SATYAML".
# A band's first channel is its anchor: the main band's is kept as <base>.wav, the others with their MHz.
channels_of() {
  local base=$1 sat=${1%-*-*} band kind mhz proto grsat first f a
  a="$AMATEUR_AUDIO_OUTPUT/$sat/$base"
  for band in $(python3 "$TOOLS/ham_sats.py" bands "$sat" 2>/dev/null); do
    first=""
    while read -r kind mhz proto grsat _; do
      [ -n "$kind" ] || continue
      first=${first:-$mhz}
      f=""
      case "$kind" in
        digital) f="$a-$mhz.cs16" ;;
        sstv) [ "$DATA_ONLY" -eq 1 ] && continue
              f="$a-$mhz.wav"
              [ ! -s "$f" ] && [ "$mhz" == "$first" ] && f="$a.wav" ;;
      esac
      [ -n "$f" ] && [ -s "$f" ] && echo "$kind $mhz $f $proto $grsat"
    done < <(python3 "$TOOLS/ham_sats.py" channels "$sat" "$band" 2>/dev/null)
  done
}

# data_sum DIGITAL.json: "<pictures> <frames> <telemetry messages>"
data_sum() {
  python3 -c 'import json,sys
try: c = json.load(open(sys.argv[1]))["channels"]
except Exception: c = []
print(sum(len(x.get("pictures") or []) for x in c), sum(x.get("frames") or 0 for x in c),
      sum(((x.get("tlm") or {}).get("messages") or 0) + len(x.get("morse") or []) for x in c))' "$1"
}

# state STATE [KEY=NUMBER…]: the last run, for the web panel (written in one step)
state() {
  python3 - "$STATE" "$pass_id" "$base" "$@" <<'PY'
import json, os, sys, time
path, pid, base, st, *kv = sys.argv[1:]
d = {'id': int(pid), 'base': base, 'state': st, 'time': int(time.time())}
d.update((k, int(v)) for k, v in (x.split('=') for x in kv))
json.dump(d, open(path + '.new', 'w'))
os.replace(path + '.new', path)
PY
}

if [ -n "$WEB" ]; then
  id=$(head -c 20 | tr -cd '0-9')
  id=${id:0:10}
  fail() { echo "{\"ok\": false, \"error\": \"$1\"}"; exit 0; }
  r=$(row "id = ${id:-0}")
  IFS='|' read -r pass_id PASS_REL _ <<< "$r"
  base=$(basename "${PASS_REL:-}")
  case "$WEB" in
    status)
      running=0
      flock -n 9 || running=1
      python3 - "$STATE" "$running" "$([ -n "$base" ] && [ "$running" -eq 0 ] && channels_of "$base" | cut -d' ' -f1,2)" <<'PY'
import json, sys
path, running, can = sys.argv[1], sys.argv[2] == '1', sys.argv[3].splitlines()
try:
    last = json.load(open(path))
except (OSError, ValueError):
    last = None
if last and last['state'] == 'running' and not running:
    last['state'] = 'error'            # it was stopped (a reboot)
print(json.dumps({'can': can, 'running': last['id'] if running and last else 0, 'busy': running, 'last': last}))
PY
      ;;
    start)
      [ -n "$base" ] || fail gone
      flock -n 9 || fail busy
      pgrep -f "$SAT_RUNNING" > /dev/null && fail recording
      [ -n "$(channels_of "$base")" ] || fail none
      state running
      setsid nohup nice -n 10 "$DOWNLINK_HOME/scripts/redecode.sh" --locked "$base" > /dev/null 2>&1 < /dev/null &
      echo '{"ok": true}' ;;
    *) fail bad_request ;;
  esac
  exit 0
fi

if [ ${#ARGS[@]} -eq 0 ]; then
  list=$(kept)
  if [ -z "$list" ]; then
    echo "Nothing kept in $AMATEUR_AUDIO_OUTPUT (keep_recordings and keep_data_recordings in Admin > Settings, Housekeeping)."
    exit 0
  fi
  i=0
  while read -r base; do
    i=$((i + 1))
    ch=$(channels_of "$base" | cut -d' ' -f1,2 | paste -sd, | sed 's/,/, /g; s/digital/data/g')
    r=$(row_of "$base")
    if [ -n "$r" ]; then
      IFS='|' read -r pass_id rel start _ <<< "$r"
      read -r pics frames _ < <(data_sum "$IMAGE_OUTPUT/$rel-digital.json")
      n=$(ls "$IMAGE_OUTPUT/$rel"-SSTV_*.jpg 2>/dev/null | wc -l)
      site="$(date -d "@$start" '+%d/%m/%Y %H:%M')  id ${pass_id}: ${n} SSTV, ${pics} from data, ${frames} frame(s)"
    else
      site="not on the site"
    fi
    printf '%3d  %-32s %-36s %s\n' "$i" "$base" "${ch:-no SSTV or data channel}" "$site"
  done <<< "$list"
  echo
  echo "Decode one again: $0 N"
  exit 0
fi

pick=${ARGS[0]}
case "$pick" in
  --last) base=$(kept | head -1) ;;
  *.cs16|*.wav) base=$(basename "$pick" | sed -nE "s#^(${NAME_RE})(-[0-9.]+)?\.(cs16|wav)\$#\1#p") ;;
  *[!0-9]*) base=$pick ;;
  *) base=$(kept | sed -n "${pick}p") ;;
esac
[ -n "$base" ] || { echo "No such kept pass: $pick (run $0 for the list)"; exit 1; }
r=$(row_of "$base")
[ -n "$r" ] || { echo "$base is not on the site (deleted?): nothing to add its pictures to"; exit 1; }
IFS='|' read -r pass_id PASS_REL EPOCH_START stations <<< "$r"
stations=${stations:-0}

if [ "$LOCKED" -eq 0 ]; then
  flock -n 9 || { echo "Another pass is being decoded again: wait for it to finish."; exit 2; }
  if [ "$FORCE" -eq 0 ] && pgrep -f "$SAT_RUNNING" > /dev/null; then
    echo "A pass is being recorded now: try again when it has finished (or add --force)."
    exit 2
  fi
fi

SAT_NAME=${base%-*-*}
LABEL=$SAT_NAME
channels=$(channels_of "$base")
[ -n "$channels" ] || { echo "No SSTV or data channel of $base was kept in $AMATEUR_AUDIO_OUTPUT/$SAT_NAME"; exit 1; }
SITE="$IMAGE_OUTPUT/$PASS_REL"
THUMB="$IMAGE_OUTPUT/thumb/$PASS_REL"
KEPT="$AMATEUR_AUDIO_OUTPUT/$SAT_NAME/$base"
WORK_DIR=$(mktemp -d "$DOWNLINK_HOME/tmp/redecode.XXXXXX")
finished=0
trap 'rm -rf "$WORK_DIR"; [ "$finished" -eq 1 ] || state error' EXIT
trap 'exit 1' INT TERM
state running

# everything is made in the work folder first, and only then takes the old pictures' place
mkdir -p "$WORK_DIR/img" "$WORK_DIR/thumb" "$WORK_DIR/audio"
IMAGE_FILE_BASE="$WORK_DIR/img/new"
IMAGE_THUMB_BASE="$WORK_DIR/thumb/new"
SAT_AUDIO_DIR="$WORK_DIR/audio"
AUDIO_FILE_BASE="$WORK_DIR/audio/new"
N_SSTV=0; DIGI=0; DIGI_FRAMES=0; DIGI_TLM=0
. "$SCRIPTS_DIR/sstv_add.sh"
. "$SCRIPTS_DIR/digital_channel.sh"

# take PATTERN: the pass's files of that kind on the site are replaced by the new ones
take() {
  local f
  rm -f "$SITE"-$1 "$THUMB"-$1
  for f in "$WORK_DIR"/img/new-$1; do [ -f "$f" ] && mv "$f" "$SITE-${f##*/new-}"; done
  for f in "$WORK_DIR"/thumb/new-$1; do [ -f "$f" ] && mv "$f" "$THUMB-${f##*/new-}"; done
}

log "Decoding ${base} again" "INFO"
sstv_ran=0; data_ran=0
while read -r kind mhz file proto grsat; do
  case "$kind" in
    sstv)
      sstv_ran=1
      sstv_add "${mhz} MHz" < <(python3 "$IMAGE_PROC_DIR/sstv_decode.py" "$file" "$WORK_DIR/sstv-${mhz}" 2>> "$DOWNLINK_LOG") ;;
    digital)
      if [ "$proto" != "genesis" ] && ! command -v gr_satellites > /dev/null; then
        log "${LABEL}: ${mhz} MHz (${proto}) needs gr-satellites (ham_digital: true and the install), left out" "WARN"
        continue
      fi
      data_ran=1
      digital_channel "$file" "$mhz" "$proto" "$grsat"
      # the frames file gets the recording's age: receive_sat.sh keeps the newest passes by it
      [ -f "$AUDIO_FILE_BASE-$mhz.kss" ] && touch -r "$file" "$AUDIO_FILE_BASE-$mhz.kss" ;;
  esac
done <<< "$channels"

old_kept=0
if [ "$sstv_ran" -eq 1 ]; then
  n=$(ls "$SITE"-SSTV_*.jpg 2>/dev/null | wc -l)
  if [ "$N_SSTV" -ge "$n" ]; then take 'SSTV_*.jpg'
  else old_kept=1; log "${base}: ${N_SSTV} SSTV picture(s) this time, the ${n} from before stay" "INFO"; fi
fi
if [ "$data_ran" -eq 1 ]; then
  read -r pics frames _ < <(data_sum "$SITE-digital.json")
  if [ "$DIGI" -gt "$pics" ] || { [ "$DIGI" -eq "$pics" ] && [ "$DIGI_FRAMES" -ge "$frames" ]; }; then
    take 'DIGI_*.jpg'
    take 'digital.json'
    for f in "$AUDIO_FILE_BASE"-*.kss; do [ -f "$f" ] && mv "$f" "$KEPT-${f##*/new-}"; done
  else
    old_kept=1
    log "${base}: ${DIGI} data picture(s) and ${DIGI_FRAMES} frame(s) this time, the ${pics} and ${frames} from before stay" "INFO"
  fi
fi

# the pass's row: pictures = SSTV + data, decoded when anything is there
n=$(ls "$SITE"-SSTV_*.jpg 2>/dev/null | wc -l)
read -r pics frames tlm < <(data_sum "$SITE-digital.json")
voice=0
[ -f "$SITE-voice.json" ] || [ -f "$SITE-repeater.json" ] && voice=1
all=$((n + pics))
if [ "$all" -eq 0 ] && [ "$stations" -gt 0 ] && [ "$voice" -eq 0 ]; then st=4; cnt=$stations; else st=3; cnt=$all; fi
decoded=$(( all + stations + voice + tlm > 0 ))
$SQLITE3 -cmd '.timeout 10000' "$DB_FILE" "UPDATE decoded_passes SET sat_type = $st, img_count = $cnt, decoded = $decoded WHERE id = $pass_id;" >> "$DOWNLINK_LOG" 2>&1
if [ "$n" -gt 0 ]; then cp "$THUMB-SSTV_1.jpg" "$THUMB-website-thumbnail.jpg"
elif [ "$pics" -gt 0 ]; then cp "$THUMB-DIGI_1.jpg" "$THUMB-website-thumbnail.jpg"; fi
amateur_day_later "$EPOCH_START" 9>&-

finished=1
state done sstv="$n" data="$pics" frames="$frames" kept="$old_kept"
log "${base} decoded again: ${n} SSTV picture(s), ${pics} from data, ${frames} data frame(s)$([ "$tlm" -gt 0 ] && echo ", ${tlm} telemetry message(s)")" "INFO"
echo "Its page: /captures/listImages?pass_id=${pass_id}"
