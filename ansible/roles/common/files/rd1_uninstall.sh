#!/bin/bash
#
# Purpose: The purpose of this uninstall script is to remove the RD1 environment
#          and key packages like satdump and predict. As well
#          as removal of RD1 crontab entries and Audio, Videos and Images in /srv
#
#          Software other programs may share is only removed if you say so: it asks about
#          the web server (nginx and PHP) and the RTL-SDR driver package (Enter keeps them).
#          A kept nginx gets its own site back if the install saved one
#          (default.before-raspberry-downlink-<date>).
#
# Author:  Richard Creasey (AI4Y)
#
# Created: July 20th, 2024

start=$(date +%s)

UNINSTALL_LOG=/tmp/uninstall.log
PACKAGES="predict"
# SatDump: installed by Raspberry-Downlink 2.x, not since v1.2.0; removed when it is still there
dpkg -s satdump >/dev/null 2>&1 && PACKAGES="satdump $PACKAGES"
OS=$(. /etc/os-release && echo "${DEBIAN_CODENAME:-$VERSION_CODENAME}")
case "${OS}" in
  trixie)   PHP=8.4 ;;
  bookworm) PHP=8.2 ;;
  *) echo "Aborting, unsupported Operating System ${OS}"; exit 1 ;;
esac
WEB_PACKAGES="nginx php${PHP}-intl php${PHP}-sqlite3 php${PHP}-mbstring php${PHP}-fpm"
WEB_SERVICES="phpsessionclean.service phpsessionclean.timer nginx.service"
PATHS="/srv/audio /srv/images $HOME/raspberry-downlink $HOME/raspberry-lrpt $HOME/.raspberry-downlink.conf $HOME/.raspberry-lrpt.conf /var/log/raspberry-lrpt /etc/logrotate.d/raspberry-lrpt /usr/local/share/raspberry-downlink /usr/local/share/raspberry-lrpt /usr/local/bin/ssdv /var/log/raspberry-downlink /etc/logrotate.d/raspberry-downlink /etc/sudoers.d/020_www-data-atrm-nopasswd /etc/sudoers.d/030_www-data-switch /etc/sudoers.d/040_rd1-sdrplay-restart /usr/local/bin/rd1-sdrplay-rx /etc/modprobe.d/rd1-sdrplay.conf /usr/local/bin/rd1-airspy-rx /usr/local/bin/rd1-mirisdr-rx /etc/modprobe.d/rd1-sdr.conf /etc/udev/rules.d/66-rd1-sdr.rules /etc/sudoers.d/050_rd1-maintenance-reboot /etc/sudoers.d/040_rl1-sdrplay-restart /etc/sudoers.d/050_rl1-maintenance-reboot /var/www/wx-new /usr/share/satdump/resources/lut/cal/rd1_rain.png /usr/share/satdump/resources/lut/cal/rl1_rain.png $HOME/.rl1_utils /usr/local/sbin/rd1-tls /etc/rd1-tls $HOME/.ground-station/claims-downlink.json $HOME/.ground-station/installed-downlink $HOME/.ground-station/downlink-passes.json $HOME/.ground-station/site-downlink.json"
# software and folders the sibling projects also use: only removed when none is on this machine
# (docs/two_projects.md)
SHARED_PATHS="$HOME/.config/composer $HOME/.config/matplotlib $HOME/.config/satdump $HOME/.predict /usr/local/bin/rtl_* /usr/local/bin/station-update /tmp/rtl-sdr /etc/modprobe.d/rtlsdr.conf"
SATWX=false; SIBLING=""
[ -f "$HOME/.raspberry-aerolink.conf" ] && SIBLING="Raspberry-AeroLink"      # uses nginx, PHP and the driver
[ -f "$HOME/.raspberry-satwx.conf" ] && { SATWX=true; SIBLING="Raspberry-SatWX"; }
$SATWX && PACKAGES=""                 # SatDump and predict
if [ -z "$SIBLING" ]; then
  PATHS="$PATHS $SHARED_PATHS"
fi
SITES=${NGINX_SITES:-/etc/nginx/sites-available}
ENABLED=${NGINX_ENABLED:-/etc/nginx/sites-enabled}

# asks on the terminal; Enter (or no terminal) keeps the software
ask_remove() {
  local a=""
  [ -r /dev/tty ] && read -r -p "$1 [y/N] " a < /dev/tty
  [[ "$a" =~ ^[Yy] ]]
}

echo "Raspberry-Downlink uninstall: the station's programs, folders, settings and cron jobs go."
MACHINE=$(python3 "$HOME/raspberry-downlink/scripts/tools/machine.py" 2>/dev/null || echo computer)
echo "Two kinds of software may also be used by other programs on this ${MACHINE}:"
echo ""
REMOVE_WEB=false
if [ -n "$SIBLING" ]; then
  echo "$SIBLING is on this ${MACHINE} too: nginx, PHP and the RTL-SDR driver stay."
elif ask_remove "Remove the web server too (nginx and PHP)? Other websites on this ${MACHINE} would stop."; then
  REMOVE_WEB=true; PACKAGES="${PACKAGES} ${WEB_PACKAGES}"
fi
if [ -z "$SIBLING" ] && dpkg -s rtl-sdr >/dev/null 2>&1 && ask_remove "Remove the RTL-SDR driver package (rtl-sdr)? Other SDR programs use it."; then
  PACKAGES="${PACKAGES} rtl-sdr"
fi
echo ""

secs_to_human() {
    if [[ -z ${1} || ${1} -lt 60 ]] ;then
        min=0 ; secs="${1}"
    else
        time_mins=$(echo "scale=2; ${1}/60" | bc)
        min=$(echo ${time_mins} | cut -d'.' -f1)
        secs="0.$(echo ${time_mins} | cut -d'.' -f2)"
        secs=$(echo ${secs}*60|bc|awk '{print int($1+0.5)}')
    fi
    echo "Time Elapsed : ${min} minutes and ${secs} seconds."
}

# loggit function
loggit() {
  local log_type=$1
  local log_message=$2

  echo "${log_type} : ${log_message}"

  # log output to a log file
  echo $(date '+%d-%m-%Y %H:%M') "${log_type} : ${log_message}" >> "$UNINSTALL_LOG"

}

# Check Package status
package_statuses() {

  loggit "INFO" ""
  loggit "INFO" "------------------------------"
  loggit "INFO" "Package statues"
  loggit "INFO" "------------------------------"
  for package in `echo ${PACKAGES}`;
  do
  
    PkgInstalled=$(sudo dpkg -s ${package} 2>/dev/null | grep -i "Status:" | wc -l)
  
    if [[ ${PkgInstalled} -eq 1 ]]; then
      loggit "INFO" "${package} is installed"
    else
      loggit "INFO" "${package} is NOT installed"
    fi
 
  done
}

remove_services() {

  loggit "INFO" ""
  loggit "INFO" "------------------------------"
  loggit "INFO" "Remove RD1 Services"
  loggit "INFO" "------------------------------"
  $REMOVE_WEB || { loggit "INFO" "Keeping nginx and PHP running"; return; }
  for svc in `echo ${WEB_SERVICES}`;
  do
   
    loggit "INFO" "Stopping and removing ${svc} service"
    sudo systemctl stop ${svc}
	  # Disable causes it to remain disabled even after the service is removed and reinstalled by Ansible 
	  # this is because disable removes /etc/systemd/system/multi-user.target.wants/nginx.service and is not added back when Ansible installs it. 
	  # If Ansible had issued an systemctl enable nsinx enable it would worked. 
	  # Commenting out the disable command because disabling the service is no impact since it will be removed when removing packages 
    # sudo systemctl disable ${svc}
     
  done

}

# Remove software packages
remove_packages() {

  loggit "INFO" ""
  loggit "INFO" "------------------------------"
  loggit "INFO" "Removing packages"
  loggit "INFO" "------------------------------"
  
  for pkg in `echo ${PACKAGES}`;
  do
  
    v_result=$(sudo apt -y remove --purge ${pkg} 2>&1>/dev/null )
  
    PkgInstalled=$(sudo dpkg -s ${pkg} 2>/dev/null | grep -i "Status:" | wc -l)
 
    if [[ ${PkgInstalled} -eq 1 ]]; then
      loggit "INFO" "${pkg} is installed"
    else
      loggit "INFO" "${pkg} is no longer installed"
    fi
  
  done
}

remove_paths() {

  loggit "INFO" ""
  loggit "INFO" "------------------------------"
  loggit "INFO" "Removing Files and Directories"
  loggit "INFO" "------------------------------"
  # gr-satellites (ham_digital) was built into /usr/local: remove its files by the build's list
  if [ -f /usr/local/share/raspberry-downlink/gr-satellites.files ]; then
    sudo xargs -d '\n' rm -f < /usr/local/share/raspberry-downlink/gr-satellites.files
    sudo ldconfig
  fi
  for path in `echo ${PATHS}`;
  do
  
    sudo rm -rf ${path}
  
    if ! (( $? )); then
      loggit "PASS" "${path} no longer exists"
    else
      loggit "FAIL" "${path} failed to remove"
    fi

  done  
}

# nginx kept: take the web panel's site out and give back the site the install saved, if any
web_site() {
  loggit "INFO" ""
  loggit "INFO" "------------------------------"
  loggit "INFO" "Web panel site in nginx"
  loggit "INFO" "------------------------------"
  for site in default default-tls; do
    f="${SITES}/${site}"
    if [ -f "$f" ] && grep -qE 'Raspberry-(LRPT|Downlink) web panel|/var/www/wx-new' "$f"; then
      sudo rm -f "$f" "${ENABLED}/${site}"
      loggit "PASS" "web panel site ${site} removed"
    fi
    if ! $REMOVE_WEB; then
      saved=$(ls -1t "$f".before-raspberry-downlink-* "$f".before-raspberry-lrpt-* 2>/dev/null | head -1)
      if [ -n "$saved" ] && [ ! -e "$f" ]; then
        sudo mv "$saved" "$f" && sudo ln -sf "$f" "${ENABLED}/${site}" &&
          loggit "PASS" "your own site ${site} is back (from $(basename "$saved"))"
      fi
    fi
  done
  if ! $REMOVE_WEB && command -v nginx >/dev/null; then
    if sudo nginx -t >/dev/null 2>&1; then
      sudo systemctl reload nginx && loggit "PASS" "nginx reloaded"
    else
      loggit "FAIL" "nginx's configuration has an error now - check it with: sudo nginx -t"
    fi
  fi
}

# kill any RD1 AT processes as part of clean up, otherwise danglers 
# may have the RTL-SDR open and verification dryrun test will fail

# the antenna rotator's rotctld (v1.16.0): shared by both projects, so only when this one set it up
# and Raspberry-SatWX is not on this computer too
ROT_UNIT=/etc/systemd/system/ground-station-rotctld.service
if [ -f "$ROT_UNIT" ] && [ "$SATWX" != "true" ] && head -1 "$ROT_UNIT" | grep -q "^# Raspberry-Downlink:"; then
  loggit "INFO" "Stopping and removing the antenna rotator service (ground-station-rotctld)"
  sudo systemctl disable --now ground-station-rotctld 2>/dev/null
  sudo rm -f "$ROT_UNIT"
  sudo systemctl daemon-reload
fi

# the geostationary receiver service (v2.21.0) first, or systemd would start it again
if [ -f /etc/systemd/system/rd1-cloudflared.service ]; then
  loggit "INFO" "Stopping and removing the Cloudflare Tunnel service (rd1-cloudflared)"
  sudo systemctl disable --now rd1-cloudflared 2>/dev/null
  sudo rm -f /etc/systemd/system/rd1-cloudflared.service
  sudo rm -rf /etc/rd1-cloudflared
  sudo systemctl daemon-reload
fi
if [ -f /etc/systemd/system/rd1-geo.service ]; then
  loggit "INFO" "Stopping and removing the geostationary receiver service (rd1-geo)"
  sudo systemctl disable --now rd1-geo 2>/dev/null
  sudo rm -f /etc/systemd/system/rd1-geo.service
  sudo systemctl daemon-reload
fi
# this project's recordings only (Raspberry-SatWX's keep running), and its scheduled passes
pkill -9 -f "raspberry-downlink/scripts/" 2>/dev/null
for j in $(atq 2>/dev/null | awk '{print $1}'); do
  at -c "$j" 2>/dev/null | grep -q "raspberry-downlink/scripts/" && atrm "$j"
done
package_statuses
remove_services
remove_packages
remove_paths
web_site

loggit "INFO" ""
loggit "INFO" "------------------------------"
loggit "INFO" "Removing RD1 CRON jobs"
loggit "INFO" "------------------------------"

# only the station's jobs (and the "#Ansible: <name>" line above each); other jobs stay
crontab -l 2>/dev/null | awk '
  /^#Ansible: / { held = $0; next }
  /raspberry-(lrpt|downlink)\/scripts\// { held = ""; next }
  { if (held != "") print held; held = ""; print }
  END { if (held != "") print held }' > $HOME/crontab.stripped
crontab < $HOME/crontab.stripped
CronQty=$(crontab -l 2>/dev/null | grep -cE "raspberry-(lrpt|downlink)/scripts/")
# root's job for the HTTPS certificate (tls_auto)
if sudo crontab -l 2>/dev/null | grep -q rd1-tls; then
  sudo crontab -l 2>/dev/null | awk '/^#Ansible: rd1 HTTPS/ { next } /rd1-tls/ { next } { print }' | sudo crontab -
fi

if [[ ${CronQty} -eq 0 ]]; then
  loggit "PASS" "RD1 cronjobs no longer exist"
  \rm -rf $HOME/crontab.stripped
else
  loggit "FAIL" "RD1 cronjobs were NOT removed"
fi

# Let's make sure to clean up the library cache so any dangling items are cleared
sudo ldconfig

loggit "INFO" ""
loggit "INFO" "Log of results --> ${UNINSTALL_LOG}"
echo ""

secs_to_human "$(($(date +%s) - ${start}))"
