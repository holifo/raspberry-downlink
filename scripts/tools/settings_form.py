#!/usr/bin/env python3
#
# The web panel's settings page (Admin > Settings). Run as the station user by
# scripts/settings_web.sh, which www-data may start through sudo (030_www-data-switch).
#
#   settings_form.py show    print the page's sections and this station's values as JSON
#   settings_form.py apply   read {"setting": "value as typed", ...} as JSON on stdin, check every
#                            value against config/settings_schema.json, save them to
#                            config/settings.local.yml (like settings.py set), refresh the merged
#                            file and write ~/.raspberry-downlink.conf and the web panel's Config.php
#                            again (render_config.py). Prints a JSON result.
#
# Settings that need the install (drivers, nginx, NTP, predict's location, ...) are saved, but the
# installed copies keep their old values until ./install_and_upgrade.sh runs: the old values wait
# in config/.settings.pending.yml, which the install deletes. The admin password, the admin user
# name, the admin lock and the Discord webhook are never shown or changed here (SSH only).

import json
import os
import sys

import yaml

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import settings                 # noqa: E402  (scripts/tools/settings.py)
import render_config            # noqa: E402

PENDING = os.path.join(settings.REPO, 'config', '.settings.pending.yml')
MERGED = os.path.join(settings.REPO, 'config', '.settings.merged.yml')

# flags: a = advanced (folded), i = needs the install, r = reschedules the passes,
#        s = secret (only "set" / "not set"), l = locked (shown, changed over SSH only)
# (setting, flags, label, help)
FORM = [
  ('station', [
    ('station_title', '', 'Station name', 'Shown at the top of the Passes page, in the browser tab and in Discord posts.'),
    ('latitude', 'ir', 'Latitude', 'Decimal degrees, north positive. Used for the pass predictions and the maps.'),
    ('longitude', 'ir', 'Longitude', 'Decimal degrees, east positive.'),
    ('altitude', 'ir', 'Altitude', 'Metres above sea level.'),
    ('lang_setting', '', 'Default language', 'The web panel\'s language for visitors who haven\'t picked one in the menu.'),
    ('ntp_server', 'i', 'NTP server', 'Time server for ntpsec, e.g. a pool like pool.ntp.org or a local stratum-1 server. Not used when the Pi runs chrony or openntpd.'),
  ]),
  ('receiver', [
    ('sdr_gains', 'r', 'Gain per receiver', 'WHICH=dB, space-separated: amateur (the amateur satellites\' dongle), meteor (Raspberry-SatWX\'s dongle, when 2 m passes borrow it) or an RTL-SDR\'s serial; dB 0-49.6 or max. Every recording on that receiver uses it, over the satellites\' own gains (a satellite\'s entry in Gain per satellite still wins). Admin > Reception > Gain sweep suggests values. Example: amateur=30. Empty = the gains below.'),
    ('test_gain', 'a', 'Test scripts: gain', 'Gain used by the scripts in scripts/testing.'),
    ('test_sdr_device_id', 'a', 'Test scripts: SDR index', 'SDR used by the scripts in scripts/testing.'),
    ('test_enable_bias_tee', 'a', 'Test scripts: bias tee', 'Bias tee for the scripts in scripts/testing.'),
    ('test_freq_offset', 'a', 'Test scripts: frequency offset', 'PPM correction for the scripts in scripts/testing.'),
  ]),
  ('amateur', [
    ('select_best_overlapping_passes', 'r', 'Pick the best of overlapping passes', 'When two passes overlap on one RTL-SDR, keep the better one (the ISS first, then the higher). Off: both stay and you delete one yourself.'),
    ('days_to_schedule_passes', 'r', 'Days to schedule', 'How many days ahead the passes are scheduled (today counts as 1).'),
    ('keep_recordings', '', 'Recordings to keep', 'The newest N recordings stay for download, per satellite: its audio (.wav) (0 = none).'),
    ('iss_sstv', 'r', 'Record the ISS', 'Every ISS pass: SSTV pictures during ARISS events, the APRS stations it relays, and (with ISS voice) the crew\'s voice and its cross-band repeater. The same switch as Admin > Passes.'),
    ('iss_sstv_dates', 'r', 'SSTV event dates', '"YYYY-MM-DD YYYY-MM-DD": record SSTV only between these dates (empty = every pass).'),
    ('iss_sstv_min_elevation', 'r', 'Minimum elevation', 'Passes of the ISS and the other amateur satellites whose highest point is lower than this (degrees) are not recorded.'),
    ('iss_sstv_frequency', '', 'SSTV frequency', 'MHz: 437.550 (70 cm, the 2026 events) or 145.800 (2 m).'),
    ('iss_sstv_gain', '', 'Gain', 'The RTL-SDR\'s gain for the ISS and the other amateur satellites (dB), when Gain per receiver and Gain per satellite say nothing.'),
    ('sat_gains', 'r', 'Gain per satellite or band', 'Overrides the gain above: NAME=dB, space-separated; NAME is a satellite (ISS, UMKA-1, …) or a band (2m, 70cm), a satellite\'s own entry wins. Example: 2m=36 70cm=44 SO-50=40. Empty = the gain above for all.'),
    ('iss_aprs', 'r', 'APRS between SSTV events', 'Record the APRS stations heard through the ISS; they show live on the Satellites map.'),
    ('iss_aprs_frequency', '', 'APRS frequency', 'MHz: 437.825 (70 cm, since 2026) or 145.825 (2 m); ARISS\'s station status page says which is on.'),
    ('iss_voice', '', 'ISS voice', 'Keep the ISS\'s FM voice (145.800) and the talking through its cross-band repeater (437.800), noise-filtered and playable on the pass\'s page. Every ISS pass records both bands when there are two RTL-SDRs (see the 2 m setting below) and decodes SSTV and APRS on both whatever this says.'),
    ('iss_voice_frequency', '', 'Voice frequency', 'MHz: 145.800 (crew and school contacts).'),
    ('iss_repeater_frequency', '', 'Repeater frequency', 'MHz: 437.800, the cross-band repeater\'s downlink (radio amateurs talking through the ISS), taken from the ISS\'s whole-band recording (two RTL-SDRs, no extra dongle); 0 = not recorded.'),
    ('ham_sats', 'r', 'Other amateur satellites', 'Recorded like the ISS on its RTL-SDR. Names separated by spaces, each plain (every pass) or NAME@YYYY-MM-DD..YYYY-MM-DD (an event\'s days). SSTV: UMKA-1, VIZARD-METEO, SAKHACUBE, UTMN-2, MONITOR-4, MONITOR-3, LOBACHEVSKY, QMR-KWT-2, GALAPAGOS, SONATE-2, IO-86; APRS: SONATE-2, NO-44, IO-86; FM voice repeaters: SO-50, AO-123, PO-101, SO-131, QMR-KWT-2 (when switched on); pictures as data: HADES-SA (SSDV), AO-123 (SSDV), HYPERVIEW-1G, LUCA, the Space-pi SSTV satellites (USP), GEOSCAN-2, GEOSCAN-4, GEOSCAN-5, 239ALFEROV (Geoscan). scripts/ham_sat.sh list shows them all.'),
    ('ham_digital', 'i', 'Pictures sent as data', 'Install gr-satellites and GNU Radio for the satellites that send pictures as data (USP, Geoscan, 9k6 BPSK SSDV). Built at the install: about 30 minutes the first time on a Pi 4, several hundred MB. HADES-SA\'s SSDV works without it.'),
    ('sdr_2m', 'r', '2 m satellites\' RTL-SDR', 'The list names each choice by its dongle\'s serial. iss = the amateur dongle (no sharing); meteor = Raspberry-SatWX\'s Meteor dongle and antenna on the same Pi (it hears 2 m when there is no 137 MHz filter or SAW LNA on it), shared with its Meteor passes, which come first. 70 cm satellites always use the amateur dongle.'),
    ('iss_sdr_device', 'r', 'Amateur dongle', 'The RTL-SDR for the ISS and the other amateur satellites, picked by its serial number from the RTL-SDRs on this Pi. Automatic = the first one Raspberry-SatWX doesn\'t use.'),
    ('iss_bias_tee', '', 'ISS bias tee', 'Bias tee on the amateur RTL-SDR (a borrowed one keeps Raspberry-SatWX\'s setting).'),
  ]),
  ('images', [
    ('produce_polar_direction_graph', '', 'Sky track graph', 'The pass drawn on the sky.'),
    ('produce_polar_az_el_graph', '', 'Elevation & azimuth graph', 'Elevation and azimuth over the pass.'),
  ]),
  ('web', [
    ('web_passes_date_format', '', 'Date format', 'PHP date format, e.g. d/m/Y.'),
    ('web_datetime_format', '', 'Date and time format', 'PHP date format, e.g. d/m/Y H:i:s.'),
    ('web_server_name', 'i', 'Server name', 'The station\'s host name (DNS name or IP), used for the TLS certificate.'),
    ('enable_non_tls', 'i', 'Plain HTTP', 'Serve the web panel over HTTP.'),
    ('web_port', 'i', 'HTTP port', 'The port the web panel listens on.'),
    ('enable_tls', 'i', 'HTTPS', 'Serve the web panel over HTTPS (needs a certificate, see docs/tls_webserver.md).'),
    ('web_tls_port', 'i', 'HTTPS port', 'The port for HTTPS.'),
    ('tls_auto', 'i', 'HTTPS done for you', 'Get and renew a free Let\'s Encrypt certificate for the server name (a DuckDNS name) through DuckDNS; turning it on accepts Let\'s Encrypt\'s subscriber agreement.'),
    ('letsencrypt_email', 'i', 'E-mail for Let\'s Encrypt', 'Your address for the Let\'s Encrypt account.'),
    ('duckdns_token', 's', 'DuckDNS token', 'Set with the setup questions (./install_and_upgrade.sh).'),
    ('tls_public_port', 'i', 'HTTPS port seen from the internet', 'When the router forwards another port to the HTTPS port (0 = the same). Admin pages on plain HTTP redirect there.'),
    ('cloudflare_tunnel', 'i', 'Cloudflare Tunnel', 'Hide the station\'s IP address: visitors come through Cloudflare and no router port has to be open. off; quick: a free random *.trycloudflare.com address that changes each time the tunnel starts (for trying it); named: your own hostname on a domain in your Cloudflare account (needs the tunnel\'s token, set with the setup questions). Cloudflare serves HTTPS and sees the pages\' traffic.'),
    ('cloudflare_token', 's', 'Cloudflare tunnel token', 'Set with the setup questions (./install_and_upgrade.sh).'),
    ('cloudflare_hostname', 'i', 'Cloudflare hostname', 'The named tunnel\'s public hostname, e.g. station.example.com; its route to http://localhost and the web port is set in Cloudflare\'s dashboard.'),
    ('lock_admin_page', 'l', 'Admin login', 'Ask for the user name and password on the admin pages.'),
    ('admin_username', 'l', 'Admin user name', ''),
    ('admin_password', 's', 'Admin password', ''),
  ]),
  ('discord', [
    ('discord_webhook', 's', 'Webhook', 'Empty = no posts.'),
    ('discord_site_url', '', 'Web panel address', 'The web panel as seen from the internet, for a link to each capture (empty = no link).'),
    ('discord_images', '', 'Images per post', '0-9.'),
    ('discord_sky_track', '', 'Post the sky track', 'Add the sky track graph to each post.'),
    ('discord_alerts', '', 'Station alerts', 'A message when the station needs a look (a missing receiver, a full disk, a hot Pi, old orbits) and when it is fine again.'),
  ]),
  ('housekeeping', [
    ('delete_older_than_n', '', 'Delete captures older than', 'Days (0 = keep).'),
    ('delete_oldest_n', '', 'Delete the oldest N captures', 'On each clean-up run (0 = none).'),
    ('update_check', '', 'Update check', 'Look for a newer Raspberry-Downlink on GitHub once a day (it never updates by itself).'),
    ('prune_disk_percent', '', 'Delete when the disk is fuller than', 'Percent (0 = never): the oldest captures go first, hourly.'),
    ('backup_dir', '', 'Backup folder', 'A mounted USB stick or network share for a nightly backup (empty = none).'),
    ('backup_keep', '', 'Backups kept', 'The newest N backups stay.'),
    ('backup_images_days', '', 'Pictures in a backup', 'Days of pictures in each backup (0 = database and settings only).'),
    ('live_log_public', '', 'Live log for everyone', 'Let anyone read the Live log page (/log). Off: only after signing in to Admin; the Home tab\'s station status stays public.'),
    ('page_analytics', '', 'Page analytics', 'Count the public pages\' views for Admin > Analytics, in the station\'s own database: no addresses kept, nothing sent anywhere.'),
    ('space_weather', '', 'Space weather', 'Fetch the planetary K index from NOAA SWPC (services.swpc.noaa.gov) once an hour for the Home tab.'),
    ('maintenance_reboot', '', 'Reboot now and then', 'never, daily, weekly or monthly: once the Pi has been up that long, it reboots in a gap between passes (20 minutes with no pass, capture or install).'),
    ('maintenance_hour', '', 'Reboot from (hour)', 'Local hour from which that reboot may happen; it waits up to six hours for a gap.'),
    ('log_level', '', 'Log level', 'How much the scripts write to the Live log.'),
    ('storage', 'i', 'The Pi runs from', 'sd: record on a RAM disk to spare the card; ssd: no RAM disk.'),
    ('disable_wifi_power_mgmt', 'i', 'Wi-Fi power saving off', 'Keep wlan0 awake (needs a reboot after the install).'),
    ('disable_at_mail', 'a', 'No mail from at', 'Don\'t let the scheduled captures send local mail.'),
  ]),
]

META = {key: (flags, label, hint) for _, items in FORM for key, flags, label, hint in items}


def flag(key, f):
    return f in META[key][0]


def load_pending():
    return settings.load(PENDING)


def save_yaml(path, data, header):
    old = os.umask(0o077)
    try:
        with open(path, 'w') as f:
            f.write(header)
            yaml.safe_dump(data, f, default_flow_style=False, sort_keys=False, allow_unicode=True)
    finally:
        os.umask(old)


def show():
    with open(settings.SCHEMA) as f:
        props = json.load(f)['properties']
    data = settings.merged()
    pending = load_pending()
    out = []
    for section, items in FORM:
        rows = []
        for key, flags, label, hint in items:
            p = props.get(key, {})
            row = {'key': key, 'label': label, 'help': hint, 'type': p.get('type', 'string'),
                   'advanced': 'a' in flags, 'install': 'i' in flags, 'reschedule': 'r' in flags,
                   'pending': key in pending}
            for k in ('enum', 'minimum', 'maximum', 'pattern'):
                if k in p:
                    row[k] = p[k]
            if 's' in flags:
                row['secret'] = True
                row['set'] = bool(data.get(key))
            else:
                row['value'] = data.get(key)
                row['locked'] = 'l' in flags
            rows.append(row)
        out.append({'id': section, 'settings': rows})
    print(json.dumps({'sections': out}, ensure_ascii=False))


def apply():
    try:
        changes = json.loads(sys.stdin.read(200000) or '{}')
    except ValueError:
        changes = None
    if not isinstance(changes, dict):
        print(json.dumps({'ok': False, 'errors': {'': 'bad request'}}))
        return 1
    errors, values = {}, {}
    for key, raw in changes.items():
        if key not in META or flag(key, 's') or flag(key, 'l'):
            errors[key] = 'can\'t be changed here'
            continue
        raw = '' if raw is None else str(raw)
        if any(ord(c) < 32 or ord(c) == 127 for c in raw):
            errors[key] = 'line breaks and control characters are not allowed'
            continue
        try:
            values[key] = settings.check_value(key, raw)
        except ValueError as e:
            errors[key] = str(e)
    if errors:
        print(json.dumps({'ok': False, 'errors': errors}, ensure_ascii=False))
        return 1

    data = settings.merged()
    changed = {k: v for k, v in values.items() if data.get(k) != v}
    pending = load_pending()
    if changed:
        # settings the install applies: the installed copies keep the old value meanwhile
        for key, value in changed.items():
            if flag(key, 'i'):
                if key not in pending:
                    pending[key] = data.get(key)
                elif pending[key] == value:
                    del pending[key]          # back to what is installed
        answers = settings.load(settings.LOCAL)
        answers.update(changed)
        settings.save_local(answers)
        settings.write_merged(MERGED)
        if pending:
            save_yaml(PENDING, pending, '# Installed values of settings changed on the web panel\'s settings page;\n'
                                        '# ./install_and_upgrade.sh applies the new ones and deletes this file.\n')
        elif os.path.exists(PENDING):
            os.remove(PENDING)
        live = settings.merged()
        live.update(pending)
        render_config.write_all(live)
    print(json.dumps({'ok': True, 'saved': sorted(changed),
                      'install': sorted(k for k in changed if flag(k, 'i')),
                      'pending': sorted(pending),
                      'reschedule': any(flag(k, 'r') and k not in pending for k in changed)},
                     ensure_ascii=False))
    return 0


if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else ''
    if cmd == 'show':
        show()
    elif cmd == 'apply':
        sys.exit(apply())
    else:
        sys.exit('Usage: settings_form.py show | apply < changes.json')
