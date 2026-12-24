#!/bin/bash
#
# The antenna rotator (scripts/tools/rotator.py; docs/rotator.md) with this station's settings.
#
#   rotator.sh track TLE SAT START END   follow one pass: the `at` job schedule_captures.sh adds
#                                         ROTATOR_LEAD s before each pass (rotator_enable)
#   rotator.sh --web status|stop|park|plan
#   rotator.sh --web goto                 Admin > Rotator, as the station user (sudo rule
#                                         030_www-data-switch); goto reads {"az": .., "el": ..} on stdin
#   rotator.sh status|stop|park|plan|goto AZ EL   by hand, over SSH
#   rotator.sh uses SAT                  "yes" when that satellite uses the rotator (rotator_sats)

# the station's settings (set -a: exported to rotator.py); without them, as in the web panel test on
# a dev machine, the environment's. No common.sh: nothing of it is needed here.
set -a
[ -f "$HOME/.raspberry-downlink.conf" ] && . "$HOME/.raspberry-downlink.conf"
set +a
DOWNLINK_HOME="${DOWNLINK_HOME:-$(cd "$(dirname "$0")/.." && pwd)}"
export STATUS_DIR="${IMAGE_OUTPUT:-/srv/images}/live" PROJECT=downlink
export LAT LON ALT DB_FILE
LOG="${DOWNLINK_LOG:-/dev/null}"
TOOL="$DOWNLINK_HOME/scripts/tools/rotator.py"

[ "${1:-}" == "--web" ] && shift
case "${1:-}" in
  track)
    [ "$#" -eq 5 ] || { echo "usage: rotator.sh track TLE SAT START END" >&2; exit 2; }
    exec python3 "$TOOL" track "$2" "$3" "$4" "$5" 2>>"$LOG"
    ;;
  uses)
    exec python3 "$TOOL" uses "${2:-}" 2>>"$LOG"
    ;;
  status|stop|park|plan)
    exec python3 "$TOOL" "$1" 2>>"$LOG"
    ;;
  goto)
    if [ "$#" -ge 3 ]; then exec python3 "$TOOL" goto "$2" "$3" 2>>"$LOG"; fi
    exec python3 "$TOOL" goto - 2>>"$LOG"
    ;;
  *)
    echo "usage: rotator.sh track TLE SAT START END | status | stop | park | plan | goto [AZ EL]" >&2
    exit 2
    ;;
esac
