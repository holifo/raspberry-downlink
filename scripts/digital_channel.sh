#!/bin/bash
# Sourced by receive_sat.sh and redecode.sh (v1.8.0): decodes one data channel.
#
# digital_channel IQ MHZ PROTO SATYAML: pictures and telemetry sent as data, from a channel's raw
# signal (44 100 S/s complex int16, iq_fm.py --iq). Needs LABEL, WORK_DIR, IMAGE_FILE_BASE,
# IMAGE_THUMB_BASE, IMAGE_PROC_DIR, AUDIO_FILE_BASE, SAT_AUDIO_DIR, CONVERT and DIGI / DIGI_FRAMES /
# DIGI_TLM (counters it adds to). Writes <base>-DIGI_n.jpg (+ thumbs) and adds the channel to
# <base>-digital.json. The raw signal is left where it is.

digital_channel() {
  local f=$1 mhz=$2 proto=$3 grsat=$4 out line kss="" src what n tm
  log "${LABEL}: decoding the data on ${mhz} MHz (${proto})" "INFO"
  if [ "${KEEP_RECORDINGS:-0}" -gt 0 ]; then
    mkdir -p "$SAT_AUDIO_DIR"
    kss="${AUDIO_FILE_BASE}-${mhz}.kss"
  fi
  rm -f "$WORK_DIR/digi-${mhz}-frames.json"
  out=$(nice -n 15 ionice -c 3 python3 "$IMAGE_PROC_DIR/digital_decode.py" "$f" 44100 "$proto" "$grsat" \
          "$WORK_DIR/digi-${mhz}" $([ -n "$kss" ] && echo "--kiss $kss") --start "${REC_START:-$EPOCH_START}" \
          --frames "$WORK_DIR/digi-${mhz}-frames.json" 2>> "$DOWNLINK_LOG")
  while read -r line; do
    case "$line" in
      *'"file"'*)
        DIGI=$((DIGI + 1))
        src=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["file"])' "$line")
        what=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["what"])' "$line")
        $CONVERT "$src" -quality 95 "${IMAGE_FILE_BASE}-DIGI_${DIGI}.jpg" >> "$DOWNLINK_LOG" 2>&1 &&
          "$IMAGE_PROC_DIR/thumbnail.sh" 300 "${IMAGE_FILE_BASE}-DIGI_${DIGI}.jpg" "${IMAGE_THUMB_BASE}-DIGI_${DIGI}.jpg" >> "$DOWNLINK_LOG" 2>&1
        log "${LABEL}: picture ${DIGI} from data on ${mhz} MHz: ${what}" "INFO" ;;
      *'"frames"'*)
        n=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["frames"])' "$line")
        tm=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1]).get("tlm", 0))' "$line")
        log "${LABEL}: ${n} data frame(s) decoded on ${mhz} MHz$([ "${tm:-0}" -gt 0 ] && echo ", ${tm} telemetry message(s)")" "INFO"
        # where the signal was, and what decoding around it added (v1.28.0)
        what=$(python3 -c 'import json,sys
s = json.loads(sys.argv[1]).get("signal")
n = json.loads(sys.argv[1])["frames"]
if s and n: print("the signal was %+.1f kHz from where it was expected: %d frame(s) as recorded, %d more around it" % (s["offset_hz"] / 1e3, s["plain"], n - s["plain"]))' "$line")
        [ -n "$what" ] && log "${LABEL} ${mhz} MHz: ${what}" "INFO"
        # Morse in the channel (morse.py, v1.29.0): each transmission counts as a telemetry message
        while read -r what; do
          [ -n "$what" ] || continue
          log "${LABEL}: Morse on ${mhz} MHz: ${what}" "INFO"
          DIGI_TLM=$(( DIGI_TLM + 1 ))
        done < <(python3 -c 'import json,sys; print("\n".join(json.loads(sys.argv[1]).get("morse") or []))' "$line")
        DIGI_FRAMES=$(( DIGI_FRAMES + n ))
        DIGI_TLM=$(( DIGI_TLM + ${tm:-0} )) ;;
    esac
  done <<< "$out"
  # the frames to SatNOGS DB (satnogs_upload, v1.9.0; not when a pass is decoded again)
  if [ "${SATNOGS_UPLOAD:-false}" == "true" ] && [ "${SATNOGS_NOW:-true}" == "true" ] && [ -s "$WORK_DIR/digi-${mhz}-frames.json" ]; then
    satnogs_send "$WORK_DIR/digi-${mhz}-frames.json" "$mhz"
  fi
  # the pass's list of data pictures and frames, for its page
  [ -f "$WORK_DIR/digi-${mhz}-digital.json" ] && python3 - "$WORK_DIR/digi-${mhz}-digital.json" "${IMAGE_FILE_BASE}-digital.json" "$mhz" "$DIGI" <<'PY' 2>> "$DOWNLINK_LOG"
import json, os, sys
src, dst, mhz, total = sys.argv[1:]
d = json.load(open(src))
have = json.load(open(dst)) if os.path.isfile(dst) else {'channels': []}
first = int(total) - d['pictures'] + 1
ch = {'mhz': float(mhz), 'proto': d['proto'], 'frames': d['frames'],
      'pictures': [{'n': first + i, 'what': p['what']} for i, p in enumerate(d['list'])]}
for k in ('kinds', 'baud', 'tlm', 'morse'):    # genesis: packets by kind, the baud rate; usp/geoscan: telemetry
    if d.get(k):
        ch[k] = d[k]
have['channels'].append(ch)
json.dump(have, open(dst, 'w'))
PY
}

# satnogs_send FRAMES.json MHZ: the decoded frames to SatNOGS DB as telemetry (satnogs_sids.py)
satnogs_send() {
  local norad res
  norad=$(python3 "$IMAGE_PROC_DIR/../tools/ham_sats.py" norad "$SAT_NAME" 2>/dev/null)
  if [ -z "$norad" ] || [ -z "${CALLSIGN:-}" ]; then
    log "${LABEL}: not sent to SatNOGS: $([ -z "${CALLSIGN:-}" ] && echo "set your callsign (Admin > Settings > SatNOGS)" || echo "no NORAD number")" "WARN"
    return 0
  fi
  res=$(CALLSIGN="$CALLSIGN" LAT="$LAT" LON="$LON" START="${REC_START:-$EPOCH_START}" \
        DOWNLINK_VERSION="$(cat "$DOWNLINK_HOME/VERSION" 2>/dev/null)" \
        timeout 300 python3 "$IMAGE_PROC_DIR/../tools/satnogs_sids.py" "$1" "$norad" 2>> "$DOWNLINK_LOG")
  log "${LABEL}: ${res%% *} frame(s) from ${2} MHz sent to SatNOGS DB$([ "${res##* }" != "0" ] && [ -n "$res" ] && echo ", ${res##* } failed")" "INFO"
}
