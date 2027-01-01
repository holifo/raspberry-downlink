#!/bin/bash
#
# The interference meter (Admin > Interference, docs/interference.md): how strong the steady lines of a
# band are, once a second, while you unplug one thing after another (scripts/tools/noise_meter.py).
# The web panel runs this as the station user, through the sudo rule in
# /etc/sudoers.d/030_www-data-switch (these three commands only):
#
#   scripts/noise_meter.sh status          the bands that can be measured (JSON)
#   scripts/noise_meter.sh start < JSON    {"band": "2m"} or {"band": "70cm"}
#   scripts/noise_meter.sh stop
#
# It ends by itself after 15 minutes, or a minute before the next pass on that RTL-SDR.

set -a
[ -f "$HOME/.raspberry-downlink.conf" ] && . "$HOME/.raspberry-downlink.conf"
set +a
here="$(cd "$(dirname "$0")/.." && pwd)"
case "${1:-}" in
  status|start|stop) exec python3 "${DOWNLINK_HOME:-$here}/scripts/tools/noise_meter.py" "$1" ;;
  *) sed -n '3,13p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
