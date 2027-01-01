#!/bin/bash
#
# Install or upgrade a Raspberry-Downlink station (the ISS and other amateur satellites).
# Run from ~/raspberry-downlink as the normal user (not with sudo):
#   cd ~/raspberry-downlink && git pull && ./install_and_upgrade.sh
#
# Options:
#   -y, --yes        don't ask: wait for a running capture, reboot after a first install
#   --no-reboot      never reboot at the end (a first install then needs a manual reboot)
#   -h, --help       show this help
#
# Everything is also written to ~/raspberry-downlink/install.log.

REPO="$HOME/raspberry-downlink"
OLD_REPO="$HOME/raspberry-lrpt"         # the folder's name until v1.58.0
LOG="$REPO/install.log"
ASSUME_YES=false
NO_REBOOT=false
ARGS=("$@")                             # for the restart from the new folder (v1.58.0)

# ---- output helpers -------------------------------------------------------------
if [ -t 1 ]; then
  RED=$(tput setaf 1); GREEN=$(tput setaf 2); YELLOW=$(tput setaf 3); DIM=$(tput dim); BOLD=$(tput bold); RESET=$(tput sgr0)
fi
STEP=0
STEPS=7
START=$(date +%s)

LOGGING=false
die()  { >&2 echo "${RED}✗ Error: $1${RESET}"; $LOGGING && >&2 echo "  ${DIM}Full output: $LOG${RESET}"; exit 1; }
warn() { echo " ${YELLOW}! $1${RESET}"; }
step() { STEP=$((STEP + 1)); echo ""; echo "${BOLD}[$STEP/$STEPS] $1${RESET}"; }
ok()   { echo " ${GREEN}✓ $1${RESET}"; }
ask()  { $ASSUME_YES && return 0; local a; read -r -p " $1 [Y/n] " a < /dev/tty; [[ -z "$a" || "$a" =~ ^[Yy] ]]; }

usage() { sed -n '3,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0; }

while [ $# -gt 0 ]; do
  case "$1" in
    -y|--yes)    ASSUME_YES=true ;;
    --no-reboot) NO_REBOOT=true ;;
    -h|--help)   usage ;;
    *)           die "Unknown option: $1 (see --help)" ;;
  esac
  shift
done

# ---- checks before touching anything ---------------------------------------------
[ $EUID -eq 0 ] && die "Don't run this with sudo; run it as your normal user"

# v1.59.0: the settings file is ~/.raspberry-downlink.conf and its variables DOWNLINK_HOME and
# DOWNLINK_LOG (were ~/.raspberry-lrpt.conf, LRPT_HOME, LRPT_LOG). Moved and renamed here, before
# anything else, so a capture that starts during this install still finds its settings; the old
# name is a link only until step 7 has rescheduled the passes (v2.0.0). Step 4 writes the file afresh.
if [ -f "$HOME/.raspberry-lrpt.conf" ] && [ ! -L "$HOME/.raspberry-lrpt.conf" ] && [ ! -e "$HOME/.raspberry-downlink.conf" ]; then
  sed -e 's/LRPT_HOME/DOWNLINK_HOME/g; s/LRPT_LOG/DOWNLINK_LOG/g' "$HOME/.raspberry-lrpt.conf" > "$HOME/.raspberry-downlink.conf" &&
    chmod 600 "$HOME/.raspberry-downlink.conf" && rm -f "$HOME/.raspberry-lrpt.conf" &&
    ln -s .raspberry-downlink.conf "$HOME/.raspberry-lrpt.conf" &&
    echo " ${GREEN}✓ Settings file: now ~/.raspberry-downlink.conf${RESET}"
fi

# v1.58.0: the folder is ~/raspberry-downlink. A clone still in ~/raspberry-lrpt is moved there once.
# The old name is a link only while this install runs (passes scheduled with the old path may start
# meanwhile); step 7 reschedules them and removes it (v2.0.0). The install goes on from the new folder.
if [ ! -L "$OLD_REPO" ] && [ -d "$OLD_REPO/.git" ] && [ ! -e "$REPO" ]; then
  if [ -e /tmp/rd1-install.lock ] && ! flock -n /tmp/rd1-install.lock true 2>/dev/null; then
    die "Another install is already running"
  fi
  mv "$OLD_REPO" "$REPO" || die "Could not move $OLD_REPO to $REPO"
  ln -s raspberry-downlink "$OLD_REPO" 2>/dev/null   # until step 7
  echo " ${GREEN}✓ The folder is now ~/raspberry-downlink${RESET}"
  cd "$REPO" && exec "$REPO/install_and_upgrade.sh" "${ARGS[@]}"
fi
[ -d "$REPO/.git" ] || die "The repository must be cloned to ~/raspberry-downlink"
cd "$REPO" || die "Can't change to $REPO"
MACHINE=$(python3 scripts/tools/machine.py 2>/dev/null || echo PC)     # Pi, BRIX, …: what the texts call it

# only one install at a time
exec 9>"/tmp/rd1-install.lock"
if ! flock -n 9; then
  # the other install's processes (this run's own subshells close the lock first, so only $$ is ours)
  holder=$( { exec 9>&-; fuser /tmp/rd1-install.lock 2>/dev/null | tr -s " " "\n" | grep -vx "$$" | grep . | xargs -r ps -o pid=,etime=,args= -p 2>/dev/null; } )
  die "Another install is already running${holder:+:
$holder}"
fi

# everything from here on also goes to the log file
: > "$LOG"
exec > >(tee -a "$LOG") 2>&1
LOGGING=true

echo "${BOLD}Raspberry-Downlink - install/upgrade v$(cat VERSION 2>/dev/null || echo '?') ($(git rev-parse --short HEAD 2>/dev/null))${RESET}"
echo "${DIM}$(date '+%d/%m/%Y %H:%M:%S') · log: $LOG${RESET}"

step "Checking the system"

codename=$(. /etc/os-release && echo "${DEBIAN_CODENAME:-$VERSION_CODENAME}")  # Debian-based (LMDE "gigi" = trixie)
case "$codename" in
  bookworm|trixie) ;;
  *) die "This station needs Raspberry Pi OS / Debian Bookworm or Trixie (found: ${codename:-unknown})" ;;
esac
arch=$(dpkg --print-architecture)
case "$arch" in arm64|armhf|amd64) ;; *) die "Unsupported architecture: $arch" ;; esac
ok "OS: ${codename^} ($arch)"

free_mb=$(df -Pm / | awk 'NR==2 {print $4}')
[ "$free_mb" -lt 1024 ] && die "Only ${free_mb} MB free on / - free at least 1 GB first"
[ "$free_mb" -lt 3072 ] && warn "Only ${free_mb} MB free on / (3 GB or more is better for captures)"
ok "Disk: ${free_mb} MB free"

getent hosts deb.debian.org >/dev/null || die "No internet/DNS - apt and the orbit download need it"
ok "Internet: OK"

# sudo once now, so the steps below don't stop half-way for a password
. scripts/tools/sudo_password.sh
sudo_start || die "This script needs sudo rights"
# (9>&-: the loop must not hold the install lock after the install ends)
( while kill -0 $$ 2>/dev/null; do sudo -n true; sleep 50; done ) >/dev/null 2>&1 9>&- &

# the public repo was renamed raspberry-lrpt -> raspberry-downlink (v1.57.4): GitHub redirects the
# old address, but point the clone at the new one so it never depends on the redirect
origin=$(git remote get-url origin 2>/dev/null)
if [[ "$origin" =~ ^(https://github\.com/|git@github\.com:)holifo/raspberry-lrpt(\.git)?$ ]]; then
  git remote set-url origin "${origin/raspberry-lrpt/raspberry-downlink}" &&
    ok "Git remote: now ${origin/raspberry-lrpt/raspberry-downlink} (the repo was renamed)"
fi

# local changes to tracked files block the next "git pull"
changed=$(git status --porcelain --untracked-files=no)
if [ -n "$changed" ]; then
  warn "These repo files were changed on this ${MACHINE} (the next 'git pull' may refuse to run):"
  echo "$changed" | sed 's/^/     /'
  warn "Undo with: git checkout -- <file>"
fi

# don't restart services or swap libraries in the middle of a pass: ours, or Raspberry-SatWX's
# Meteor pass on the same Pi (the RTL-SDR driver is shared)
recording() { pgrep -f "satdump live|^(/usr)?/bin/bash [^ ]*/receive_(sat|meteor)\.sh " >/dev/null; }
if recording; then
  warn "A pass is being recorded right now."
  if ask "Wait for it to finish before installing?"; then
    echo -n "   waiting"
    while recording; do echo -n "."; sleep 15; done
    echo " done"
  else
    die "Stopped - run the install again after the pass"
  fi
fi

# a first install reboots at the end; the station's shell settings (or, on stations from before
# v1.23.0 and raspberry-noaa-v2 ones, the RTL-SDR modprobe config) mark an existing install
install_type='install'
{ [ -f "$HOME/.raspberry-downlink.conf" ] || [ -f /etc/modprobe.d/rtlsdr.conf ]; } && install_type='upgrade'
ok "Mode: $install_type"

# The split (v1.0.0): the weather satellites (Meteor, the geostationary dish) are Raspberry-SatWX's
# now (docs/two_projects.md). A station that recorded them gets Raspberry-SatWX installed beside this
# one, from the same GitHub account; its install brings the settings, captures and recordings over.
SATWX="$HOME/raspberry-satwx"
if [ "$install_type" == "upgrade" ] && [ ! -f "$HOME/.raspberry-satwx.conf" ] && [ ! -f "$REPO/tmp/satwx-declined" ]; then
  weather=false
  m="$REPO/config/.settings.merged.yml"
  if [ -f "$m" ] && python3 -c 'import sys, yaml
d = yaml.safe_load(open(sys.argv[1])) or {}
sys.exit(0 if d.get("meteor_m2_3_schedule") or d.get("meteor_m2_4_schedule") or d.get("geo_sat") else 1)' "$m" 2>/dev/null; then
    weather=true
  fi
  db=$(sed -n 's/^DB_FILE=//p' "$HOME/.raspberry-downlink.conf" 2>/dev/null | tr -d "'\"")
  [ -n "$db" ] && [ "$(sqlite3 "$db" 'SELECT COUNT(*) FROM decoded_passes WHERE sat_type < 3;' 2>/dev/null)" -gt 0 ] 2>/dev/null && weather=true
  if $weather; then
    origin=$(git remote get-url origin 2>/dev/null)
    satwx_url=${origin/raspberry-downlink/raspberry-satwx}
    warn "This station records weather satellites: since v1.0.0 that is Raspberry-SatWX's job."
    echo "   Raspberry-SatWX installs beside it (~/raspberry-satwx, its own web panel on another port)"
    echo "   and takes the Meteor and geostationary settings, captures and recordings with it."
    if ask "Install Raspberry-SatWX now?"; then
      if [ ! -d "$SATWX/.git" ]; then
        # the same account and way in as this clone; a deploy key only opens its own repository,
        # so when that fails the public repository is used (its settings come from this station)
        if ! git clone -q "$satwx_url" "$SATWX" 2>/dev/null; then
          warn "Could not clone $satwx_url (a deploy key opens one repository only)"
          git clone -q https://github.com/holifo/raspberry-satwx "$SATWX" ||
            die "Could not clone Raspberry-SatWX - clone it to ~/raspberry-satwx yourself, then run this again"
          ok "Cloned the public repository instead"
        fi
      fi
      ok "Raspberry-SatWX cloned"
      echo "   ${DIM}its own install runs now (it shows its steps; this one goes on after it)${RESET}"
      ( cd "$SATWX" && ./install_and_upgrade.sh -y --no-reboot ) || die "Raspberry-SatWX's install failed - fix it, then run this again"
      ok "Raspberry-SatWX installed"
    else
      mkdir -p "$REPO/tmp" && touch "$REPO/tmp/satwx-declined"
      warn "Not installed: this station records no weather satellites from now on (the old captures stay in the database)"
    fi
  fi
fi

# nginx's default site becomes the web panel. If the Pi already serves its own site there (not
# the web panel, not Debian's untouched sample), ask before replacing it, and keep a copy.
sites="${NGINX_SITES:-/etc/nginx/sites-available}"
stock=$(dpkg-query -W -f='${Conffiles}\n' nginx-common 2>/dev/null | awk '$1 ~ /sites-available\/default$/ {print $2}')
own_sites=()
for f in "$sites/default" "$sites/default-tls"; do
  [ -f "$f" ] || continue
  grep -qE 'Raspberry-(LRPT|Downlink) web panel|/var/www/wx-new' "$f" && continue        # ours (or raspberry-noaa-v2's)
  [ -n "$stock" ] && [ "$(md5sum < "$f" | cut -d' ' -f1)" == "$stock" ] && continue   # Debian's sample
  own_sites+=("$f")
done
if [ ${#own_sites[@]} -gt 0 ]; then
  warn "nginx on this ${MACHINE} already serves its own site, which the web panel would replace:"
  printf '     %s\n' "${own_sites[@]}"
  echo "   A copy is kept next to it as <name>.before-raspberry-downlink-$(date +%Y%m%d). To keep your"
  echo "   site running too, move it to a file of its own name in $sites first."
  replace=false
  if $ASSUME_YES; then replace=true
  else read -r -p " Replace it with the web panel? [y/N] " a < /dev/tty; [[ "$a" =~ ^[Yy] ]] && replace=true; fi
  $replace || die "Stopped - nothing was changed"
  for f in "${own_sites[@]}"; do
    sudo cp -p "$f" "$f.before-raspberry-downlink-$(date +%Y%m%d)" || die "Could not keep a copy of $f"
  done
  ok "nginx: your site is kept as a copy and will be replaced"
fi

step "Station settings"
sudo apt-get install -qq -y python3-yaml python3-jsonschema >/dev/null \
  || die "Could not install the Python modules needed to check the settings"
# answers to the setup questions live in config/settings.local.yml (not in git), over settings.yml
if [ -f config/settings.local.yml ] || [ "$install_type" == "upgrade" ]; then
  # questions added since this station was set up (e.g. SD card or SSD) are asked once
  $ASSUME_YES || python3 scripts/tools/settings.py ask-new || die "Setup questions stopped"
  python3 scripts/tools/settings.py summary
  if $ASSUME_YES; then
    ok "Keeping these settings"
  elif ask "Keep these settings?"; then
    ok "Keeping these settings"
  else
    python3 scripts/tools/settings.py setup || die "Setup questions stopped"
  fi
elif $ASSUME_YES; then
  warn "First install with -y: using config/settings.yml as it is"
else
  echo " First install: a few questions about your station (Enter keeps the value shown)."
  python3 scripts/tools/settings.py setup || die "Setup questions stopped"
fi
python3 scripts/tools/settings.py merged config/.settings.merged.yml || die "Could not merge the settings"
python3 scripts/tools/validate_yaml.py config/.settings.merged.yml config/settings_schema.json \
  || die "Please fix config/settings.yml or config/settings.local.yml (see the errors above)"
ok "Settings OK"

step "Preparing Ansible"
if ! command -v ansible-playbook >/dev/null; then
  sudo apt-get update -qq && sudo apt-get install -qq -y ansible >/dev/null || die "Could not install Ansible"
fi
ok "$(ansible --version | head -1)"

step "Running Ansible (packages, settings, web server)"
echo "   ${DIM}a few minutes on an upgrade, much longer on a first install${RESET}"
# compact output (ansible/callback_plugins/compact.py): one line per part, the tasks that changed
# something under it, and details only when a task fails
ANSIBLE_STDOUT_CALLBACK=compact ANSIBLE_CALLBACK_PLUGINS="$REPO/ansible/callback_plugins" \
ANSIBLE_PYTHON_INTERPRETER=auto_silent ANSIBLE_DEPRECATION_WARNINGS=false ANSIBLE_LOCALHOST_WARNING=false \
sudo_run ansible-playbook -i ansible/hosts --extra-vars "@config/.settings.merged.yml" ansible/site.yml \
  -e "target_user=$USER system_architecture=$arch" \
  || die "Ansible failed - see the task marked ✗ above"
ok "Ansible complete"
# settings changed on the web panel that waited for the install are applied now
rm -f config/.settings.pending.yml

. "$HOME/.raspberry-downlink.conf"

step "Updating the database"
"$DOWNLINK_HOME/db_migrations/update_database.sh" || die "Database update failed"
ok "Database schema up to date"
# v2.8.0: pictures sorted into amateur/<SAT>/<date>, status files into live/ (does nothing once
# done; docs/folders.md)
if sorted=$(python3 "$DOWNLINK_HOME/scripts/tools/sort_files.py" "$IMAGE_OUTPUT" "$DB_FILE" 2>&1); then
  ok "Files in their folders: $sorted"
else
  echo "  WARN: sorting the files failed: $sorted"
fi

step "Updating the web panel"
# mirror webpanel/ into the web root; keep the generated Config.php, the composer
# packages and the map's orbit file, which are not in the repo (orbits.tle since v1.3.0;
# meteor.tle before)
if [ -f "$WEB_HOME/App/Static/meteor.tle" ] && [ ! -f "$WEB_HOME/App/Static/orbits.tle" ]; then
  mv "$WEB_HOME/App/Static/meteor.tle" "$WEB_HOME/App/Static/orbits.tle"
fi
rsync -a --delete --exclude /Config/ --exclude /vendor/ --exclude /App/Static/orbits.tle \
  "$DOWNLINK_HOME"/webpanel/ "$WEB_HOME"/ || die "Copying the web panel failed"
cp -f "$DOWNLINK_HOME"/VERSION "$WEB_HOME"/VERSION || die "Copying VERSION failed"   # shown in the footer
echo "$MACHINE" > "$WEB_HOME"/MACHINE || die "Writing MACHINE failed"                     # Lib\Lang
cp -f "$DOWNLINK_HOME"/CHANGELOG.md "$WEB_HOME"/CHANGELOG.md || warn "Copying CHANGELOG.md failed"   # About > Changes
sudo chown -R "$USER":www-data "$WEB_HOME"/ || die "Setting web panel ownership failed"
composer install -q --no-interaction -d "$WEB_HOME"/ || die "composer install failed"
sudo_again      # Composer makes sudo forget the password
if [ "$ENABLE_NON_TLS" = true ]; then
  code=$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:${WEBPANEL_PORT}/passes")
  if [ "$code" = "200" ]; then ok "Web panel answers (HTTP 200)"; else warn "Web panel returned HTTP $code - check nginx and PHP"; fi
else
  ok "Web panel updated"
fi

step "Scheduling passes"
# reuse today's orbit data (CelesTrak limits repeat downloads); missing or old ones are downloaded
if ./scripts/schedule.sh; then ok "Passes scheduled"; else warn "The scheduler reported a problem - see $DOWNLINK_LOG"; fi
# v2.0.0: no links to the old names (~/raspberry-lrpt, ~/.raspberry-lrpt.conf, /var/log/raspberry-lrpt).
# Passes still scheduled with the old path are scheduled again first, and old cron lines rewritten.
old_jobs=false
for j in $(atq 2>/dev/null | awk '{print $1}'); do at -c "$j" 2>/dev/null | grep -q 'raspberry-lrpt/' && old_jobs=true && break; done
if $old_jobs; then
  ./scripts/schedule.sh -x >/dev/null 2>&1 && ok "Passes scheduled again with the new folder" || warn "Could not reschedule the passes - run ./scripts/schedule.sh -x"
fi
cron_now=$(crontab -l 2>/dev/null)
if grep -q 'raspberry-lrpt/' <<<"$cron_now"; then
  sed 's#raspberry-lrpt/#raspberry-downlink/#g' <<<"$cron_now" | crontab - && ok "Cron jobs point to the new folder"
fi
removed=""
still_old=false
for j in $(atq 2>/dev/null | awk '{print $1}'); do at -c "$j" 2>/dev/null | grep -q 'raspberry-lrpt/' && still_old=true && break; done
if [ -L "$OLD_REPO" ]; then
  if $still_old; then warn "~/raspberry-lrpt kept: passes are still scheduled with it (run ./scripts/schedule.sh -x, then remove it)"
  else rm -f "$OLD_REPO" && removed+=" ~/raspberry-lrpt"; fi
fi
[ -L "$HOME/.raspberry-lrpt.conf" ] && rm -f "$HOME/.raspberry-lrpt.conf" && removed+=" ~/.raspberry-lrpt.conf"
[ -L /var/log/raspberry-lrpt ] && sudo rm -f /var/log/raspberry-lrpt && removed+=" /var/log/raspberry-lrpt"
[ -n "$removed" ] && ok "Old names removed:$removed"
# v2.1.0: the amateur satellites' daily maps, drawn for the days that already have captures
# (in the background; later days are drawn after each pass)
( setsid nohup nice -n 19 ./scripts/amateur_day.sh --all >/dev/null 2>&1 </dev/null & )
# the About page's update status (git fetch only; daily from cron too)
./scripts/update_check.sh >/dev/null 2>&1 || true
./scripts/space_weather.sh >/dev/null 2>&1 || true      # Home tab's Kp index (space_weather)
# what SatNOGS DB says about the satellites (sat_status_check; weekly from cron), in the background
( setsid nohup nice -n 19 ./scripts/sat_status.sh >/dev/null 2>&1 </dev/null & )
# Admin > Analytics' country table (page_analytics), 20 MB from db-ip.com, only when it's missing
[ -s "$(dirname "$DB_FILE" 2>/dev/null)/geoip.sqlite" ] || [ ! -f "$HOME/.raspberry-downlink.conf" ] ||
  ( setsid nohup nice -n 19 ./scripts/geoip_update.sh >/dev/null 2>&1 </dev/null & )

# one command updates every project on this computer; it also notes that this version is installed
scripts/tools/station_update.sh --installed downlink || warn "The station-update command could not be put in /usr/local/bin"

# ---- summary ------------------------------------------------------------------------
svc() { systemctl is-active --quiet "$1" && echo "${GREEN}$1${RESET}" || echo "${RED}$1 (stopped)${RESET}"; }
next=$(sqlite3 "$DB_FILE" "SELECT sat_name || ' at ' || strftime('%d/%m %H:%M', pass_start, 'unixepoch', 'localtime')
                                   || ', max ' || max_elev || '°'
                            FROM predict_passes WHERE pass_start > strftime('%s','now') AND is_active = 1
                            ORDER BY pass_start LIMIT 1;" 2>/dev/null)
# the RTL-SDRs on USB
sdr_count=$(lsusb 2>/dev/null | grep -ciE "RTL28|0bda:28")
rsp=$(lsusb 2>/dev/null | grep -ciE " 1df7:")                         # SDRplay receivers (v1.25.0)
more_sdrs=$(python3 scripts/tools/rtlsdr_list.py 2>/dev/null | awk -F'\t' '$2 == "Airspy" || $2 == "MiriSDR" { printf "%s%s %s", (n++ ? ", " : ""), $2, $4 }')     # v1.26.0
secs=$(( $(date +%s) - START ))

echo ""
echo "${BOLD}${GREEN}✓ Install/upgrade complete${RESET} in $((secs / 60)) min $((secs % 60)) s"
echo "   Machine   : $(python3 scripts/tools/machine.py full)"
echo "   Web panel : http://$(hostname -I | awk '{print $1}'):${WEBPANEL_PORT}   (public name: ${WEB_SERVER_NAME})"
if [ -f "$HOME/.raspberry-satwx.conf" ]; then     # the weather satellites' project on the same Pi
  echo "   SatWX     : http://$(hostname -I | awk '{print $1}'):$(sed -n 's/^WEBPANEL_PORT=//p' "$HOME/.raspberry-satwx.conf" | tr -d "'\"")   (Raspberry-SatWX: the weather satellites)"
fi
# HTTPS (enable_tls / tls_auto): served when its site is enabled
if [ -L /etc/nginx/sites-enabled/default-tls ]; then
  echo "   HTTPS     : ${GREEN}on${RESET} https://${WEB_SERVER_NAME}:${WEBPANEL_TLS_PORT:-443} ${DIM}$( [ -x /usr/local/sbin/rd1-tls ] && sudo /usr/local/sbin/rd1-tls status 2>/dev/null | cut -d: -f2-)${RESET}"
elif [ "${TLS_AUTO:-false}" == "true" ] || [ "${ENABLE_TLS:-false}" == "true" ]; then
  echo "   HTTPS     : ${YELLOW}waiting for its certificate${RESET} - see /log, then run the install again"
fi
if [ -n "$next" ]; then echo "   Next pass : $next"
else echo "   Next pass : ${YELLOW}none scheduled${RESET} - run ${BOLD}./scripts/schedule.sh -t${RESET} and see /log (it also retries at boot and at 00:01)"; fi
if [ "${sdr_count:-0}" -gt 0 ]; then echo "   SDR       : ${GREEN}found${RESET} ${DIM}${sdr_count} RTL-SDR(s) on USB${RESET}"
elif [ "${rsp:-0}" -eq 0 ] && [ -z "$more_sdrs" ]; then echo "   SDR       : ${YELLOW}no receiver found on USB${RESET}"; fi
[ -n "$more_sdrs" ] && echo "   SDR       : ${GREEN}found${RESET} ${DIM}${more_sdrs}${RESET}"
if [ "${rsp:-0}" -gt 0 ] && [[ "$more_sdrs" != *MiriSDR* ]]; then
  if [ -x /usr/local/bin/rd1-sdrplay-rx ]; then echo "   SDRplay   : ${GREEN}found${RESET} ${DIM}${rsp} on USB${RESET}, $(svc sdrplay)"
  else echo "   SDRplay   : ${YELLOW}on USB, not set up${RESET} - accept SDRplay's licence in the setup questions to record with it (docs/sdrplay.md)"; fi
fi
php_fpm=$(systemctl list-unit-files --no-legend 'php*-fpm.service' 2>/dev/null | awk '{print $1}' | sort -V | tail -1)
php_fpm=${php_fpm%.service}
# the time service: ntpsec, or the Pi's own chrony / openntpd, which the install leaves alone
timed=ntpsec
for t in chrony openntpd; do systemctl list-unit-files --no-legend "$t.service" 2>/dev/null | grep -q . && timed=$t && break; done
echo "   Services  : $(svc nginx) $(svc "${php_fpm:-php-fpm}") $(svc atd) $(svc $timed)"
echo "   Log       : $LOG"
echo "   Update    : ${BOLD}station-update${RESET}  ${DIM}(every Raspberry project on this ${MACHINE})${RESET}"

if [ "$install_type" == 'install' ]; then
  echo ""
  echo " ${YELLOW}* First install: reloading the SDR udev rules and running the checks${RESET}"
  sudo udevadm control --reload-rules && sudo udevadm trigger
  scripts/tools/verification_tool/verification.sh quick
  if $NO_REBOOT; then
    warn "Reboot before the first pass so the SDR drivers load: sudo reboot"
  elif ask "Reboot now (needed after a first install)?"; then
    sudo reboot
  else
    warn "Reboot before the first pass: sudo reboot"
  fi
fi
