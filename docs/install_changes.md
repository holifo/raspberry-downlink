# What the install changes on your Pi

`./install_and_upgrade.sh` sets the Pi up as a Meteor ground station. If your Pi also does other
jobs, this page lists everything the install **removes, replaces, turns off or adds**, so you can
check it before you run it. Each line says when it happens.

## Removed or replaced

| What | When |
|---|---|
| Any other SatDump package (Debian's own `satdump` / `satdump-data`, SatDump 2.x), replaced by SatDump 1.2.3 from `software/` | Always |
| Debian's `librtlsdr0` and `rtl-sdr` packages, replaced by the RTL-SDR Blog build of the same packages (it supports the RTL-SDR Blog V4) | RTL-SDR receiver |
| An old hand-built RTL-SDR driver in `/usr/local` (`rtl_*`, `librtlsdr*`, its headers) and `/etc/udev/rules.d/rtl-sdr.rules` | RTL-SDR receiver, if present |
| nginx's `default` site, replaced by the web panel. **If it is your own site, the install asks first** (default no) and keeps a copy as `default.before-raspberry-downlink-<date>`; no stops the install before anything changes | Always (asks only for your own site) |
| systemd's time sync (`systemd-timesyncd`) stopped and disabled, ntpsec installed instead, `/etc/ntp.conf` deleted | Only when the Pi has no chrony or openntpd: those are left alone |
| A left-over sury PHP repository entry in `/etc/apt/sources.list.d` (from raspberry-noaa-v2) | If present |
| The web panel folder `/var/www/wx-new` is mirrored from the repo: files you put there yourself are deleted | Every run |

## Kernel drivers blocked

These stop the Linux drivers from taking the receiver, so SatDump can use it. They also mean the
dongle can't be used as a TV tuner.

| What | When |
|---|---|
| `dvb_usb_rtl28xxu`, `rtl2832`, `rtl2830` blocked and unloaded (`/etc/modprobe.d/rtlsdr.conf`; the initramfs is rebuilt when there is one) | RTL-SDR receiver |
| `airspy` (`/etc/modprobe.d/airspy-blacklist.conf`) | Airspy receiver |
| `msi001`, `msi2500` blocked and unloaded (`/etc/modprobe.d/blacklist-msi.conf`) | SDRplay or MiriSDR receiver |

## Added

| What | Where |
|---|---|
| Packages: SatDump, predict, nginx, PHP-FPM, ImageMagick, ffmpeg, sox, Direwolf, Python libraries and build tools (the full list is in `ansible/roles/common/tasks/dependencies.yml`); `sstv` from pip | apt, pip |
| The receiver's own pieces: the Airspy or HackRF tools, udev rules, or SDRplay's API with its `sdrplay` service and SatDump's SDRplay plugin | Only for that receiver |
| Amateur picture decoders: [ssdv](https://github.com/daniestevez/ssdv) built into `/usr/local/bin`, [SatsDecoder](https://github.com/baskiton/SatsDecoder) in `/usr/local/share/raspberry-downlink/SatsDecoder`, `python3-construct`; with `ham_digital: true` also GNU Radio (apt, about 700 MB with the build tools) and [gr-satellites](https://github.com/daniestevez/gr-satellites) built into `/usr/local` | apt, `/usr/local` |
| Cron jobs: schedule passes daily at 00:01 and after a reboot, check for a new version daily, fix `/run/user` permissions after a reboot, and every 15 minutes the maintenance-reboot check (it does nothing unless `maintenance_reboot` is set), every hour the space-weather fetch for the Home tab (it fetches nothing unless `space_weather` is on: then it downloads NOAA SWPC's Kp index from services.swpc.noaa.gov), the nightly backup at 02:47 (nothing unless `backup_dir` is set), the station alerts every 10 minutes (Discord only with a webhook and `discord_alerts`), every hour the disk-space pruning (`prune_disk_percent`), every 10 minutes the geostationary picture collector (nothing unless `geo_sat` is set or geostationary pictures are kept) and on the 4th of each month the country table for Admin > Analytics (only with `page_analytics`: it downloads DB-IP's free IP to Country Lite list, about 20 MB, from download.db-ip.com, else jsDelivr, into `db/geoip.sqlite`; no visitor address is sent anywhere) | your user's crontab |
| SatDump's rain colour table and two "Rain Likelihood" composites (setting `rain_images`; taken out again when it is off) | `/usr/share/satdump/resources/lut/cal/rd1_rain.png`, `/usr/share/satdump/satdump_cfg.json` |
| sudo rules so the web panel can remove scheduled passes, use the Meteor / ISS switches, the settings page, the band scan, capture deletion and the receiver self-test (only those commands: `atrm`, `switch.sh --web …`, `settings_web.sh show` / `apply`, `band_scan.sh status` / `start` / `stop` / `delete`, `delete_captures.sh --web` and `selftest.sh status` / `start` / `sweep`, all as the station user, never as root) | `/etc/sudoers.d/020_*`, `030_*` |
| HTTPS done for you (`tls_auto` only): Debian's `lego` package, the certificate and its settings (the DuckDNS token readable by root only), the renewal helper and root's daily renewal job at 03:41; the certificate check reaches Let's Encrypt and DuckDNS | `/etc/rd1-tls`, `/usr/local/sbin/rd1-tls`, root's crontab |
| a sudo rule letting the station user reboot the Pi (`systemctl reboot`, nothing else), used by `scripts/maintenance.sh` only when `maintenance_reboot` is daily, weekly or monthly | `/etc/sudoers.d/050_rd1-maintenance-reboot` |
| SDRplay only: a sudo rule letting the station user restart SDRplay's service (`systemctl restart sdrplay`, nothing else), which a capture does when SatDump lists no SDRplay receiver | `/etc/sudoers.d/040_rd1-sdrplay-restart` |
| Cloudflare Tunnel (`cloudflare_tunnel` quick or named only): Cloudflare's apt repository and key, the `cloudflared` package and the service `rd1-cloudflared` (runs as your user; it keeps an outgoing connection to Cloudflare, no port is opened); the named tunnel's token readable by your user only. Turning the setting off removes the service and folder, not the package | `/etc/apt/sources.list.d/cloudflared.list`, `/usr/share/keyrings/cloudflare-main.gpg`, `/etc/systemd/system/rd1-cloudflared.service`, `/etc/rd1-cloudflared` |
| The geostationary receiver service `rd1-geo` (runs `scripts/receive_geo.sh` as your user; it only receives while `geo_sat` names a satellite, and otherwise checks the settings once a minute) | `/etc/systemd/system/rd1-geo.service` |
| A folder for the band scans, readable by the web panel but not served by nginx | `/srv/scans` |
| Your user added to the `www-data` group; your home folder set to mode 755 so nginx can reach the web panel | |
| A 1000 MB RAM disk at `/var/ramfs` in `/etc/fstab` (removed again with `storage: ssd`) | SD-card systems |
| A service that switches Wi-Fi power saving off | With `disable_wifi_power_mgmt: true` |
| Logs in `/var/log/raspberry-downlink` and their logrotate file | |
| Images and recordings in `/srv`, sorted by category, satellite and day (`/srv/images/meteor/<SAT>/<date>/`, `/srv/images/amateur/<SAT>/<date>/`, `/srv/images/geo/<SAT>/<date>/`, `/srv/audio/amateur/<SAT>/`); an upgrade moves older files there once and fixes their database rows ([folders](folders.md)) | |
| Settings for the scripts (`~/.raspberry-downlink.conf`), predict (`~/.predict`) and SatDump (`~/.config/satdump`: its own TLE download off and city names in green; the station position in `/usr/share/satdump/satdump_cfg.json`) | |

A first install reboots at the end, after asking (`--no-reboot` skips it).

## Not touched

- Your network protection and remote-access programs: the install doesn't check for or change them.
- chrony or openntpd, if the Pi already keeps its clock with one of them.
- Other nginx sites (any name other than `default` and `default-tls`).

## Taking it off again

`~/.rd1_utils/rd1_uninstall.sh` removes what the install added: the station's folders and
settings, its cron jobs (your other cron jobs stay), its sudo rules, and the SatDump and predict
packages. It **asks** before removing software other programs may use, and Enter keeps it:

- **the web server (nginx and PHP).** If you keep it, the web panel's site is taken out and
  your own site comes back if the install saved a copy (`default.before-raspberry-downlink-<date>`);
  nginx is then reloaded.
- **the RTL-SDR driver package (`rtl-sdr`).**

gr-satellites (`ham_digital`) is removed by the list of files its build installed. GNU Radio is
left in place, since other radio programs use it; `sudo apt purge gnuradio` removes it.

Back up first with `~/.rd1_utils/rd1_backup_restore.sh` if you want to keep your captures.
