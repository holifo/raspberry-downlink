#!/bin/bash
#
# Receiver self-test (Admin > Reception): ten seconds from each RTL-SDR (scripts/tools/selftest.py).
# The web panel runs this as the station user through the sudo rule in
# /etc/sudoers.d/030_www-data-switch (these three commands only):
#
#   scripts/selftest.sh status     the last result (JSON)
#   scripts/selftest.sh start      start a test (JSON: ok, or the reason it can't run now)
#   scripts/selftest.sh sweep      start a gain sweep (v2.23.0): the best gain for each RTL-SDR

set -a
[ -f "$HOME/.raspberry-downlink.conf" ] && . "$HOME/.raspberry-downlink.conf"
set +a
here="$(cd "$(dirname "$0")/.." && pwd)"
case "${1:-}" in
  status|start|sweep) exec python3 "${DOWNLINK_HOME:-$here}/scripts/tools/selftest.py" "$1" ;;
  *) sed -n '3,10p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
