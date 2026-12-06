#!/bin/bash
#
# Station alerts (v2.17.0, docs/discord.md "Alerts"; cron every 10 minutes): runs
# scripts/tools/alerts.py check and posts what changed to Discord when discord_alerts is on and
# there is a webhook. The problems also show on the Home tab ($STATUS_DIR/alerts.json), with or
# without Discord.
#
#   alerts.sh          check now
#   alerts.sh status   the problems now

set -a
. "$HOME/.raspberry-downlink.conf"
set +a
. "$DOWNLINK_HOME/scripts/common.sh"

if [ "${1:-}" = status ]; then
  python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print("\n".join(a["text"] for a in d["alerts"]) or "No problems")' "$STATUS_DIR/alerts.json" 2>/dev/null || echo "Not checked yet"
  exit 0
fi
msg=$(python3 "$DOWNLINK_HOME/scripts/tools/alerts.py" check 2>>"$DOWNLINK_LOG") || exit 1
[ -n "$msg" ] || exit 0
while read -r line; do log "Alert: $line" "WARN" > /dev/null; done <<< "$msg"
if [ "${DISCORD_ALERTS:-false}" = "true" ] && [ -n "${DISCORD_WEBHOOK:-}" ]; then
  "$DOWNLINK_HOME/scripts/push_discord.sh" "**${STATION_TITLE:-Raspberry-Downlink}**
$msg"
fi
exit 0
