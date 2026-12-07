#!/bin/bash
#
# Cloudflare Tunnel status (v2.22.0, docs/cloudflare_tunnel.md).
#
#   scripts/cloudflare.sh     the mode, the rd1-cloudflared service and the public address
#
# The tunnel is set with the setting cloudflare_tunnel (off, quick, named) and the install
# (./install_and_upgrade.sh), which installs cloudflared and the service.

. "$HOME/.raspberry-downlink.conf"

METRICS="http://127.0.0.1:20241"
mode="${CLOUDFLARE_TUNNEL:-off}"

if [ "$mode" == "off" ]; then
  echo "Cloudflare Tunnel: off (setting cloudflare_tunnel). Visitors from the internet reach this station's own IP address."
  exit 0
fi
state=$(systemctl is-active rd1-cloudflared 2>/dev/null)
echo "Cloudflare Tunnel: $mode, service rd1-cloudflared ${state:-not installed}"
if [ "$state" != "active" ]; then
  echo "  Run ./install_and_upgrade.sh after changing cloudflare_tunnel; the log: journalctl -u rd1-cloudflared"
  exit 1
fi
ready=$(curl -s -m 2 "$METRICS/ready")
conns=$(printf '%s' "$ready" | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("readyConnections", 0))
except Exception: print(0)')
echo "  Connections to Cloudflare: $conns"
if [ "$mode" == "quick" ]; then
  host=$(curl -s -m 2 "$METRICS/quicktunnel" | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("hostname", ""))
except Exception: pass')
  [ -n "$host" ] && echo "  Address (changes when the tunnel restarts): https://$host/" \
                 || echo "  No address yet: wait a few seconds and run this again."
else
  [ -n "${CLOUDFLARE_HOSTNAME:-}" ] && echo "  Address: https://$CLOUDFLARE_HOSTNAME/"
fi
[ "$conns" == "0" ] && exit 1
exit 0
