#!/bin/bash
# station-update (scripts/tools/station_update.sh) with made-up projects in a made-up home folder, and
# this project's installer waiting for recordings. The same file in all three projects; run by
# check_syntax.sh. Nothing is installed.
cd "$(dirname "$0")/../.." || exit 1
ROOT=$PWD bad=0
check() { if eval "$1"; then :; else echo "FAIL $2"; [ -n "$out" ] && sed 's/^/     /' <<<"$out"; bad=1; fi; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HOME=$T/home STATION_UPDATE_BIN=$T/bin/station-update GIT_CONFIG_GLOBAL=$T/gitconfig
mkdir -p "$HOME" "$T/bin"
git config --global user.name t; git config --global user.email t@example.com; git config --global init.defaultBranch main

# a project: its repo, a clone in ~/raspberry-<name>, and an installer that notes how it was run
project() {
  local n=$1 w=$T/work-$1
  git init -q "$w" && mkdir -p "$w/scripts/tools" && cp "$ROOT/scripts/tools/station_update.sh" "$w/scripts/tools/"
  echo 1.0.0 > "$w/VERSION"
  cat > "$w/install_and_upgrade.sh" <<I
#!/bin/bash
cd "\$HOME/raspberry-$n" || exit 1
echo "$n \$(cat VERSION) \$*" >> "$T/ran"
[ -e "$T/fail-$n" ] && exit 1
scripts/tools/station_update.sh --installed $n
I
  chmod +x "$w/install_and_upgrade.sh"
  git -C "$w" add -A && git -C "$w" commit -qm 1 && git clone -q "$w" "$HOME/raspberry-$n"
}
release() { echo "$2" > "$T/work-$1/VERSION"; git -C "$T/work-$1" commit -qam "$2"; }
run() { : > "$T/ran"; out=$("$STATION_UPDATE_BIN" "$@" 2>&1 </dev/null); code=$?; ran=$(cat "$T/ran"); }

project aerolink; project satwx
out=$("$HOME/raspberry-satwx/install_and_upgrade.sh" 2>&1)
check '[ -x "$STATION_UPDATE_BIN" ]' "the install puts the command in place"
check '[ "$(cat "$HOME/.ground-station/installed-satwx")" = "$(git -C "$HOME/raspberry-satwx" rev-parse HEAD)" ]' "the install notes what it installed"

run
check '[ "$ran" = "aerolink 1.0.0 -y --no-reboot" ] && [ $code -eq 0 ]' "an install that never finished is run, a current one isn't ($ran)"
run
check '[ -z "$ran" ] && [ $code -eq 0 ]' "nothing new, nothing installed"
release satwx 1.1.0
run --check
check '[ -z "$ran" ] && [[ "$out" == *"1.0.0"*"1.1.0"* ]] && [ "$(cat "$HOME/raspberry-satwx/VERSION")" = 1.0.0 ]' "--check says what is new and changes nothing"
release aerolink 1.0.1
run
check '[ "$ran" = "satwx 1.1.0 -y --no-reboot
aerolink 1.0.1 -y --no-reboot" ]' "both updated, AeroLink last ($ran)"
check '[[ "$out" == *"1.0.0 → 1.1.0"* ]]' "the summary names the versions"

release satwx 1.2.0; release aerolink 1.0.2; touch "$T/fail-satwx"
run
check '[ $code -ne 0 ] && [[ "$ran" == *"aerolink 1.0.2"* ]] && [[ "$out" == *"SatWX"*"failed"* ]]' "one failing doesn't stop the other, and shows in the exit code"
rm "$T/fail-satwx"; run
check '[ "$ran" = "satwx 1.2.0 -y --no-reboot" ] && [ $code -eq 0 ]' "the failed one is tried again next time ($ran)"

release satwx 1.3.0; echo mine > "$HOME/raspberry-satwx/VERSION"
run
check '[ $code -ne 0 ] && [ -z "$ran" ] && [ "$(cat "$HOME/raspberry-satwx/VERSION")" = mine ] && [[ "$out" == *VERSION* ]]' "a file changed here is kept and named, not overwritten"
git -C "$HOME/raspberry-satwx" checkout -q VERSION
run aerolink
check '[ -z "$ran" ] && [[ "$out" != *SatWX* ]]' "only the named project"
run aerolink --force
check '[ "$ran" = "aerolink 1.0.2 -y --no-reboot" ]' "--force installs again"
run nonsense
check '[ $code -ne 0 ] && [ -z "$ran" ]' "an unknown name is refused"
mv "$T/work-aerolink" "$T/gone"; run aerolink; mv "$T/gone" "$T/work-aerolink"
check '[ $code -ne 0 ] && [ -z "$ran" ]' "GitHub out of reach is an error"
sed -i 's/^REVISION=.*/REVISION=99999/' "$STATION_UPDATE_BIN"; "$HOME/raspberry-satwx/install_and_upgrade.sh" >/dev/null 2>&1
check 'grep -q "^REVISION=99999" "$STATION_UPDATE_BIN"' "an older project doesn't replace a newer command"
out=""

# the installer waits for a recording, whichever project's it is
fn=$(grep -m1 -E '^(busy|recording)\(\) ' install_and_upgrade.sh); name=${fn%%(*}
printf '%s\n%s\n' "$fn" "$name" > "$T/busy.sh"      # a file: pgrep must not find the words in this test
while_recording() {          # CMDLINE FILE...
  "$@" 2>/dev/null & local p=$!; disown; sleep 0.3
  bash "$T/busy.sh"; local r=$?
  pkill -P $p 2>/dev/null; kill $p 2>/dev/null
  return $r
}
for s in receive_sat.sh receive_meteor.sh; do
  printf '#!/bin/bash\nsleep 20\n:\n' > "$T/$s"; chmod +x "$T/$s"
  check "while_recording '$T/$s' 'METEOR-M2 4' 123" "the installer waits for $s"
done
check "while_recording bash -c 'exec -a satdump\ live sleep 20'" "the installer waits for SatDump"
if ! pgrep -f 'satdump live|receive_(sat|meteor)' >/dev/null; then
  check '! bash "$T/busy.sh"' "the installer goes on when nothing is recorded"
fi
[ $bad -eq 0 ] && echo "station-update tests: passed"
exit $bad
