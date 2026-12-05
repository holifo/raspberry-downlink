#!/bin/bash
#
# Redo everything the station still has the data for, with the current settings and look:
#   1. every kept Meteor recording (.cadu, the newest keep_recordings passes): decoded again,
#      all images redrawn (capitals map included), the capture replaced (reprocess_meteor.sh all -y)
#   2. the daily maps of every day whose passes' data is still kept (2 days), and their
#      time-lapses, every frame projected again (daily_map.sh --all, animation.sh --redo --all)
#   3. the amateur daily maps (amateur_day.sh --all)
#
# Older captures keep their images: the station no longer has their raw data.
# It waits for passes like reprocess_meteor.sh does, so it can be left running.
#
# Usage (on the Pi, as the normal user):  ./scripts/reprocess_all.sh [-y]
#   -y   don't ask first

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

[ $EUID -eq 0 ] && { echo "Run it as your normal user, not with sudo"; exit 1; }
cd "$DOWNLINK_HOME" || exit 1

n_cadu=$(ls -1 "$METEOR_AUDIO_OUTPUT"/*.cadu 2>/dev/null | wc -l)
n_prod=$(ls -1d "$METEOR_AUDIO_OUTPUT"/products/METEOR-M2-* 2>/dev/null | wc -l)
echo "Kept recordings: $n_cadu (decoded again, their captures replaced)"
echo "Kept map data:   $n_prod pass(es) (daily maps and time-lapses redrawn)"
if [ "$1" != "-y" ] && [ -t 0 ]; then
  read -r -p "Go ahead? This takes a few minutes a pass. [y/N] " ans
  [[ "$ans" =~ ^[yY] ]] || exit 0
fi
log "reprocess_all: started ($n_cadu recordings, $n_prod kept products)" "INFO"

if [ "$n_cadu" -gt 0 ]; then
  RD1_NO_DAILY=1 ./scripts/reprocess_meteor.sh all -y
fi
echo
echo "==> Daily maps and time-lapses"
rm -f "$IMAGE_OUTPUT/daily/meteor/frames/.area"      # every frame projected again
./scripts/daily_map.sh --all
[ "${ENABLE_ANIMATION:-false}" = "true" ] && ./scripts/animation.sh --all
echo "==> Amateur daily maps"
./scripts/amateur_day.sh --all
log "reprocess_all: done" "INFO"
echo
echo "Done. See Captures and Daily map in the web panel."
