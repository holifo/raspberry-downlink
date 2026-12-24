#!/bin/bash
#
# Update the station's Raspberry projects on this computer: Raspberry-Downlink, Raspberry-SatWX and
# Raspberry-AeroLink, those that are installed. Each one that has something new is pulled from
# GitHub and installed; one that fails doesn't stop the others.
#
#   station-update               update everything
#   station-update --check       only say what is new
#   station-update satwx         only this one (downlink, satwx, aerolink)
#   station-update --force       install again even when nothing is new
#
# An update waits for a pass that is being recorded. It never reboots.
#
# The same file in all three projects (scripts/tools/station_update.sh); each install puts it in
# /usr/local/bin/station-update. Raise REVISION with every change: an older project doesn't replace
# a newer command.
REVISION=1

BIN=${STATION_UPDATE_BIN:-/usr/local/bin/station-update}
SHARED="$HOME/.ground-station"
declare -A NAMES=([downlink]=Raspberry-Downlink [satwx]=Raspberry-SatWX [aerolink]=Raspberry-AeroLink)

# called at the end of each install: --installed PROJECT, from the project's folder
installed() {
  local have
  mkdir -p "$SHARED" && git rev-parse HEAD > "$SHARED/installed-$1"
  have=$(sed -n 's/^REVISION=//p' "$BIN" 2>/dev/null)
  if [ "${have:-0}" -lt "$REVISION" ]; then
    if [ -w "$(dirname "$BIN")" ]; then install -m 755 "$0" "$BIN"; else sudo install -m 755 "$0" "$BIN"; fi
  fi
}

# sets NEW: how many commits GitHub has that this folder doesn't
fetch() {
  local dir=$1 why
  if ! why=$(git -C "$dir" fetch -q 2>&1); then
    echo "   ${RED}✗ GitHub did not answer:${RESET} $(tail -1 <<<"$why")"
    return 1
  fi
  NEW=$(git -C "$dir" rev-list --count 'HEAD..@{u}' 2>/dev/null) ||
    { echo "   ${RED}✗ This folder doesn't follow a branch on GitHub${RESET} (git status)"; return 1; }
}

update() {
  local p=$1 dir="$HOME/raspberry-$1" old new why later
  echo ""; echo "${BOLD}${NAMES[$p]}${RESET}"
  old=$(cat "$dir/VERSION" 2>/dev/null)
  fetch "$dir" || return 1
  later=$(git -C "$dir" show '@{u}:VERSION' 2>/dev/null)
  local unfinished=false
  [ "$(cat "$SHARED/installed-$p" 2>/dev/null)" == "$(git -C "$dir" rev-parse HEAD)" ] || unfinished=true
  if [ "$NEW" -eq 0 ] && ! $unfinished && ! $FORCE; then
    echo "   ${GREEN}✓ up to date${RESET} ($old)"; RESULT="$old, up to date"; return 0
  fi
  if $CHECK; then
    if [ "$NEW" -gt 0 ]; then RESULT="$(versions "$old" "$later") is ready ($NEW change$([ "$NEW" -eq 1 ] || echo s))"
    elif $unfinished; then RESULT="$old is downloaded, not installed yet"
    else RESULT="$old, up to date"; fi
    echo "   $RESULT"; return 0
  fi
  if [ "$NEW" -gt 0 ] && ! why=$(git -C "$dir" merge -q --ff-only '@{u}' 2>&1); then
    echo "   ${RED}✗ Files changed on this computer are in the way:${RESET}"
    git -C "$dir" status --porcelain --untracked-files=no | sed 's/^/     /'
    echo "     $(grep -v '^$' <<<"$why" | head -1)"
    echo "     Undo a change with: cd $dir && git checkout -- <file>"
    return 1
  fi
  new=$(cat "$dir/VERSION" 2>/dev/null)
  ( cd "$dir" && ./install_and_upgrade.sh -y --no-reboot ) || return 1
  RESULT=$(versions "$old" "$new")
}
versions() { if [ "$1" == "$2" ]; then echo "$1"; else echo "$1 → $2"; fi; }

main() {
  if [ "$1" == "--installed" ]; then installed "$2"; exit; fi
  RED="" GREEN="" YELLOW="" BOLD="" RESET=""
  if [ -t 1 ]; then RED=$(tput setaf 1) GREEN=$(tput setaf 2) YELLOW=$(tput setaf 3) BOLD=$(tput bold) RESET=$(tput sgr0); fi
  CHECK=false FORCE=false
  local want=() p a
  for a in "$@"; do
    case "$a" in
      -c|--check) CHECK=true ;;
      -f|--force) FORCE=true ;;
      -h|--help)  sed -n '3,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
      *) p=${a,,}; p=${p#raspberry-}
         [ -n "${NAMES[$p]}" ] || { echo "Unknown: $a (see --help)" >&2; exit 2; }
         [ -d "$HOME/raspberry-$p/.git" ] || { echo "${NAMES[$p]} is not on this computer (~/raspberry-$p)" >&2; exit 2; }
         want+=("$p") ;;
    esac
  done
  [ $EUID -eq 0 ] && [ -n "$SUDO_USER" ] && { echo "Run this as your normal user, not with sudo" >&2; exit 2; }
  # AeroLink last: it reads what the other two write
  if [ ${#want[@]} -eq 0 ]; then
    for p in downlink satwx aerolink; do [ -d "$HOME/raspberry-$p/.git" ] && want+=("$p"); done
  fi
  [ ${#want[@]} -gt 0 ] || { echo "None of the projects is in $HOME" >&2; exit 2; }
  mkdir -p "$SHARED"
  exec 8>"$SHARED/update.lock"
  flock -n 8 || { echo "station-update is already running" >&2; exit 1; }

  local lines=() failed=0
  for p in "${want[@]}"; do
    RESULT=""
    if update "$p" 8>&-; then lines+=("${GREEN}✓${RESET} $(printf '%-19s' "${NAMES[$p]}") $RESULT")
    else failed=1; lines+=("${RED}✗${RESET} $(printf '%-19s' "${NAMES[$p]}") failed, see above"); fi
  done
  echo ""; echo "${BOLD}Summary${RESET}"
  printf ' %s\n' "${lines[@]}"
  if ! $CHECK && [ -e /var/run/reboot-required ]; then echo " ${YELLOW}! The system asks for a reboot: sudo reboot, when no pass is near${RESET}"; fi
  exit $failed
}
main "$@"; exit
