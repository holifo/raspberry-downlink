#!/bin/bash
#
# A reboot now and then, in a gap between passes (settings maintenance_reboot, maintenance_hour;
# public issue #5). Run by cron every 15 minutes; it does nothing unless all of these hold:
#
#   - maintenance_reboot is daily, weekly or monthly, and the Pi has been up at least 1, 7 or 30
#     days (just under, so a reboot at the same hour each time stays on schedule)
#   - it is between maintenance_hour and six hours later (local time)
#   - no capture, install, re-processing or band scan is running
#   - no pass is in progress or starts in the next 20 minutes
#
#   maintenance.sh            check, and reboot when it is time
#   maintenance.sh status     say what it would do now, without rebooting
#
# The reboot goes through `sudo -n systemctl reboot` (sudo rule 050_rd1-maintenance-reboot, added
# by the install). After it, cron's @reboot run of schedule.sh schedules the passes again.

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

DRY=false
[ "$1" == "status" ] && DRY=true

say() {   # MESSAGE: to the terminal with status, else to the log at INFO when it matters
  if $DRY; then echo "$1"; fi
}

case "${MAINTENANCE_REBOOT:-never}" in
  daily)   days=1 ;;
  weekly)  days=7 ;;
  monthly) days=30 ;;
  *)       say "Maintenance reboot is off (maintenance_reboot: ${MAINTENANCE_REBOOT:-never})"; exit 0 ;;
esac

up=${RD1_FAKE_UPTIME:-$(cut -d. -f1 /proc/uptime)}      # RD1_FAKE_UPTIME: for tests
need=$(( days * 86400 - 3 * 3600 ))
if [ "$up" -lt "$need" ]; then
  say "Up $(( up / 3600 )) h: the ${MAINTENANCE_REBOOT} reboot is due after about $(( need / 3600 )) h"
  exit 0
fi

hour=$((10#$(date +%H)))
start=${MAINTENANCE_HOUR:-3}
if [ $(( (hour - start + 24) % 24 )) -ge 6 ]; then
  say "Due, but it waits for ${start}:00-$(( (start + 6) % 24 )):00 (maintenance_hour)"
  exit 0
fi

busy=""
pgrep -f "^(/usr)?/bin/bash [^ ]*/(receive_sat|receive_iss|amateur_day)\.sh" >/dev/null && busy="a capture or a map is being made"
[ -z "$busy" ] && pgrep -f "(^|/)satdump live" >/dev/null && busy="Raspberry-SatWX is recording"
[ -z "$busy" ] && [ -e /tmp/rd1-install.lock ] && ! flock -n /tmp/rd1-install.lock true 2>/dev/null && busy="the install is running"
[ -z "$busy" ] && pgrep -x rtl_power >/dev/null && busy="a band scan is running"
if [ -z "$busy" ] && ! pass_clear 1200; then busy="a pass is under way or starts within 20 minutes"; fi
if [ -n "$busy" ]; then
  say "Due, but not now: $busy"
  exit 0
fi

if $DRY; then
  echo "Due and clear: the next run (every 15 minutes) reboots the $(python3 "$DOWNLINK_HOME/scripts/tools/machine.py")"
  exit 0
fi

log "Maintenance reboot (${MAINTENANCE_REBOOT}; up $(( up / 86400 )) days): no pass in the next 20 minutes" "INFO"
sync
if ! sudo -n /usr/bin/systemctl reboot 2>>"$DOWNLINK_LOG"; then
  log "Maintenance reboot failed: no sudo rule for it yet (run ./install_and_upgrade.sh once)" "WARN"
fi
