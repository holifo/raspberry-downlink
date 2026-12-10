#!/bin/bash
#
# Geostationary weather satellite, received without stop (v2.21.0, docs/geostationary.md).
#
# Run by systemd (rd1-geo.service, as the station user, restarted if it ever stops). With geo_sat
# empty it only looks at the settings again every minute. Otherwise it runs
#   satdump live <pipeline> tmp/geo/<SAT>-<mode> --source … --frequency … --http_server 127.0.0.1:8092
# for as long as the settings stay the same: a dish pointed at one satellite receives its LRIT or
# HRIT broadcast all day, and SatDump writes each full-disk picture as it comes in. Every 30 s the
# signal goes to $STATUS_DIR/geo.json (Home tab, Live log); scripts/geo_collect.sh (cron, every 10
# minutes) turns the finished pictures into captures.
#
# The dish needs a receiver of its own: an RTL-SDR the Meteors and the ISS don't use (geo_sdr_device,
# empty = the first free one), or another kind of SDR (geo_receiver). SatDump's own messages go to
# tmp/geo/satdump.log (kept under 20 MB); the station log gets the starts, stops and problems.

CONF="$HOME/.raspberry-downlink.conf"
. "$CONF"
. "$DOWNLINK_HOME/scripts/common.sh"

WORK_TOP="$DOWNLINK_HOME/tmp/geo"
SD_LOG="$WORK_TOP/satdump.log"
STATUS="$STATUS_DIR/geo.json"
PORT=8092
TOOLS="$DOWNLINK_HOME/scripts/tools"
mkdir -p "$WORK_TOP"

sd_pid=""
stop_satdump() {
  [ -n "$sd_pid" ] || return 0
  kill -TERM "$sd_pid" 2>/dev/null       # (a background job ignores SIGINT in a script)
  for _ in $(seq 1 20); do kill -0 "$sd_pid" 2>/dev/null || break; sleep 1; done
  kill -KILL "$sd_pid" 2>/dev/null
  wait "$sd_pid" 2>/dev/null
  sd_pid=""
}
trap 'stop_satdump; rm -f "$STATUS"; exit 0' TERM INT

# status STATE [WHY]: geo.json without the signal (off, waiting, error)
status() {
  python3 - "$STATUS" "$1" "${2:-}" "${GEO_SAT:-}" "${GEO_MODE:-}" <<'EOF'
import json, os, sys, time
out, state, why, sat, mode = sys.argv[1:6]
tmp = out + '.tmp'
with open(tmp, 'w') as f:
    json.dump({'state': state, 'why': why, 'sat': sat, 'mode': mode, 'made': int(time.time())}, f)
os.replace(tmp, out)
EOF
}

sig() { stat -c %Y "$CONF" 2>/dev/null; }
settings_key() { echo "${GEO_SAT^^}|$GEO_MODE|$GEO_RECEIVER|$GEO_SDR_DEVICE|$GEO_GAIN|$GEO_BIAS_TEE|${SDR_GAINS:-}"; }
last_problem=""
problem() {          # once per new problem in the station log, every time in geo.json
  status error "$1"
  [ "$1" == "$last_problem" ] || log "Geostationary: $1" "WARN"
  last_problem="$1"
}

while true; do
  . "$CONF"
  conf_sig=$(sig)
  GEO_SAT=${GEO_SAT^^}
  if [ -z "$GEO_SAT" ]; then
    [ -f "$STATUS" ] && rm -f "$STATUS"
    last_problem=""
    sleep 60 & wait $!
    continue
  fi

  # what to run: pipeline, frequency, sample rate for this receiver
  plan=$(python3 "$TOOLS/geo_sats.py" plan "$GEO_SAT" "${GEO_MODE:-lrit}" "${GEO_RECEIVER:-rtlsdr}" 2>/dev/null)
  read -r ok pipeline mhz rate source mode sat_lon why < <(python3 -c '
import json, sys
p = json.loads(sys.argv[1] or "{}")
print(int(bool(p.get("ok"))), p.get("pipeline", "-"), p.get("mhz", 0), int(p.get("rate", 0)),
      p.get("source", "-"), p.get("mode", "-"), p.get("lon", 0), (p.get("why") or "-").replace(" ", "_"))' "$plan" 2>/dev/null)
  why=${why//_/ }
  if [ "$ok" != "1" ]; then
    problem "${why:-cannot receive $GEO_SAT}"
    sleep 300 & wait $!
    continue
  fi
  [ "$why" != "-" ] && [ "$why" != "$last_problem" ] && { log "Geostationary: $why" "INFO"; last_problem="$why"; }

  # the receiver: never the Meteors' or the ISS's RTL-SDR
  id_args=()
  gain=${GEO_GAIN:-40}
  case "$source" in
    rtlsdr)
      read -r idx serial state < <(geo_sdr)
      if [ "$state" == "none" ]; then
        problem "no free RTL-SDR for the dish${GEO_SDR_DEVICE:+ (geo_sdr_device '$GEO_SDR_DEVICE' matches none)}"
        sleep 120 & wait $!; continue
      fi
      if [ "$state" == "taken" ]; then
        problem "geo_sdr_device '$GEO_SDR_DEVICE' is the Meteors' or the ISS's RTL-SDR: the dish needs its own"
        sleep 300 & wait $!; continue
      fi
      [ "$serial" != "-" ] && id_args=(--source_id "$serial")
      sg=$(sdr_gain "$idx")                  # sdr_gains (v2.23.0): this dongle's, or geo=
      [ -n "$sg" ] && gain=$sg
      gain_args=(--gain "$gain") ;;
    airspy)
      [ -n "${GEO_SDR_DEVICE:-}" ] && id_args=(--source_id "$GEO_SDR_DEVICE")
      gain_args=(--general_gain "$(awk -v g="$gain" 'BEGIN { g = int(g + 0.5); if (g > 21) g = 21; if (g < 0) g = 0; print g }')") ;;
    hackrf)
      [ -n "${GEO_SDR_DEVICE:-}" ] && id_args=(--source_id "$GEO_SDR_DEVICE")
      read -r lna vga < <(awk -v g="$gain" 'BEGIN { l = int(g / 8) * 8; if (l > 40) l = 40; if (l < 0) l = 0;
                                                  v = int((g - l) / 2) * 2; if (v > 62) v = 62; if (v < 0) v = 0; print l, v }')
      gain_args=(--lna_gain "$lna" --vga_gain "$vga") ;;
    sdrplay)
      [[ "${GEO_SDR_DEVICE:-}" =~ ^[0-9]+$ ]] && id_args=(--source_id "$GEO_SDR_DEVICE")
      gain_args=(--if_gain "$(awk -v g="$gain" 'BEGIN { g = int(g + 0.5); if (g < 20) g = 20; if (g > 59) g = 59; print g }')" --lna_gain 5) ;;
    mirisdr)
      [ -n "${GEO_SDR_DEVICE:-}" ] && id_args=(--source_id "$GEO_SDR_DEVICE")
      gain_args=(--gain "$(awk -v g="$gain" 'BEGIN { g = int(g / 10 + 0.5); if (g > 10) g = 10; if (g < 0) g = 0; print g }')") ;;
    *)
      problem "geo_receiver '$GEO_RECEIVER' can't receive the dish"
      sleep 300 & wait $!; continue ;;
  esac
  bias=()
  [ "${GEO_BIAS_TEE:-false}" == "true" ] && bias=(--bias)

  # the RTL-SDRs' roles for the Live log (schedule.sh writes it too)
  sdr_roles > "$STATUS_DIR/sdr.json.tmp" 2>/dev/null && mv "$STATUS_DIR/sdr.json.tmp" "$STATUS_DIR/sdr.json"
  out="$WORK_TOP/$GEO_SAT-$mode"
  mkdir -p "$out"
  last_problem=""
  started=$(date +%s)
  running=$(settings_key)
  read -r az el < <(python3 "$TOOLS/geo_sats.py" look "$GEO_SAT" "$LAT" "$LON" "${ALT:-0}" 2>/dev/null)
  log "Geostationary: receiving $GEO_SAT ${mode^^} on $mhz MHz ($pipeline, $source at $((rate / 1000)) kS/s, gain $gain${bias:+, bias tee}; dish azimuth ${az:-?}°, elevation ${el:-?}°)" "INFO"
  echo "=== $(date -u '+%F %T') UTC: $GEO_SAT $mode" >> "$SD_LOG"
  $SATDUMP live "$pipeline" "$out" --source "$source" --samplerate "$rate" --frequency "${mhz}e6" \
    "${id_args[@]}" "${gain_args[@]}" "${bias[@]}" --http_server "127.0.0.1:$PORT" >> "$SD_LOG" 2>&1 &
  sd_pid=$!

  # while SatDump runs: the signal every 30 s, a restart when the settings change
  while kill -0 "$sd_pid" 2>/dev/null; do
    python3 "$TOOLS/geo_collect.py" status "$PORT" "$STATUS" state=receiving "sat=$GEO_SAT" "mode=$mode" \
      "mhz=$mhz" "rate=$rate" "lon=$sat_lon" "receiver=$source" "start=$started" "az=${az:-}" "el=${el:-}" "gain=$gain" 2>/dev/null
    if [ "$(stat -c %s "$SD_LOG" 2>/dev/null || echo 0)" -gt 20000000 ]; then
      tail -c 2000000 "$SD_LOG" > "$SD_LOG.tmp" && cat "$SD_LOG.tmp" > "$SD_LOG"; rm -f "$SD_LOG.tmp"
    fi
    if [ "$(sig)" != "$conf_sig" ]; then
      conf_sig=$(sig)
      . "$CONF"
      if [ "$(settings_key)" != "$running" ]; then
        log "Geostationary: settings changed, restarting" "INFO"
        stop_satdump
        break
      fi
    fi
    sleep 30 & wait $!
  done
  if [ -n "$sd_pid" ]; then
    wait "$sd_pid" 2>/dev/null
    code=$?
    sd_pid=""
    ran=$(( $(date +%s) - started ))
    problem "SatDump stopped after ${ran} s (exit $code; see tmp/geo/satdump.log)"
    # a receiver that isn't there stops it at once: wait longer before the next try
    if [ $ran -lt 60 ]; then sleep 120 & wait $!; else sleep 15 & wait $!; fi
  fi
done
