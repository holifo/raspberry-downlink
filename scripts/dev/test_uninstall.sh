#!/bin/bash
# What the uninstall takes away while a sibling project stays on the Pi (run by check_syntax.sh):
# the lines that decide it, with a made-up home folder. Nothing is removed.
cd "$(dirname "$0")/../.." || exit 1
f=$(ls ansible/roles/common/files/*_uninstall.sh) bad=0
part=$(sed -n '/^SHARED_PATHS=/,/^SITES=/p' "$f" | sed '$d')
for left in "" satwx aerolink; do
  home=$(mktemp -d); [ -n "$left" ] && touch "$home/.raspberry-$left.conf"
  out=$(HOME=$home PACKAGES=predict PATHS=/srv/own bash -c "$part"$'\necho "$PATHS|sibling=$SIBLING"')
  if [ -z "$left" ]; then [[ "$out" == *rtlsdr.conf* && "$out" == *bin/station-update* && "$out" == *"sibling=" ]]
  else [[ "$out" != *rtlsdr.conf* && "$out" != *bin/station-update* && "$out" != *"sibling=" ]]; fi || { echo "FAIL uninstall with '$left' left: $out"; bad=1; }
  rm -rf "$home"
done
grep -q 'elif ask_remove "Remove the web server' "$f" && grep -q '^if \[ -n "$SIBLING" \]; then' "$f" || { echo "FAIL $f asks about nginx although a sibling needs it"; bad=1; }
[ $bad -eq 0 ] && echo "uninstall tests: passed"
exit $bad
