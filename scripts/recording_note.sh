# What is being recorded now, for this project's web panel and its sibling's on the same computer
# (docs/two_projects.md). The same file in Raspberry-SatWX and Raspberry-Downlink; sourced by common.sh.
# It needs SHARED_DIR, PROJECT (satwx, downlink) and the settings' WEB_SERVER_NAME, WEBPANEL_PORT, …
#   site-<project>.json              the web panel's address, so the sibling can link to it
#   recording/<project>-<pid>.json   one per running recording; read by webpanel/Lib/Recordings.php

# note_site NAME: this project's web panel
note_site() {
  local f="$SHARED_DIR/site-$PROJECT.json" host=$WEB_SERVER_NAME tunnel=false
  [ "${CLOUDFLARE_TUNNEL:-off}" == "named" ] && [ -n "${CLOUDFLARE_HOSTNAME:-}" ] && { host=$CLOUDFLARE_HOSTNAME; tunnel=true; }
  python3 -c 'import json, sys
a = sys.argv
print(json.dumps({"project": a[1], "name": a[2], "host": a[3], "port": int(a[4] or 80), "tls_port": int(a[5] or 443),
                  "http": a[6] != "false", "tls": a[7] == "true", "tunnel": a[8] == "true"}))' \
    "$PROJECT" "$1" "$host" "${WEBPANEL_PORT:-80}" "${WEBPANEL_TLS_PORT:-443}" "${ENABLE_NON_TLS:-true}" "${ENABLE_TLS:-false}" \
    "$tunnel" > "$f.tmp" 2>/dev/null && chmod 644 "$f.tmp" && mv "$f.tmp" "$f"
}

# recording_note SAT START END ELEV SERIALS PATH: this script records a pass from now on. START and END
# are the pass's, SERIALS the dongles' ("7" or "7 2"), PATH opens it on this project's web panel. recording_done when it ends (and in the exit trap)
recording_note() {
  local f="$SHARED_DIR/recording/$PROJECT-$$.json"
  mkdir -p "$SHARED_DIR/recording" 2>/dev/null
  python3 -c 'import json, sys
a = sys.argv
print(json.dumps({"project": a[1], "pid": int(a[2]), "sat": a[3], "start": int(a[4]), "end": int(a[5]),
                  "elev": round(float(a[6] or 0)), "serials": a[7].split(), "path": a[8]}))' \
    "$PROJECT" "$$" "$1" "$2" "$3" "$4" "$5" "$6" > "$f.tmp" 2>/dev/null && chmod 644 "$f.tmp" && mv "$f.tmp" "$f"
  rm -f "$f.tmp"
}
recording_done() { rm -f "$SHARED_DIR/recording/$PROJECT-$$.json"; }

# dongle_serial INDEX SDR_JSON: the serial of the RTL-SDR with this index in the list schedule.sh wrote
dongle_serial() {
  python3 -c 'import json, sys
print(next((d.get("serial", "") for d in json.load(open(sys.argv[2])) if str(d.get("index")) == sys.argv[1]), ""))' "$1" "$2" 2>/dev/null
}
