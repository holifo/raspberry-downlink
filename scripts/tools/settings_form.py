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
import machine                  # noqa: E402  (scripts/tools/machine.py)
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
    ('ntp_server', 'i', 'NTP server', 'Time server for ntpsec, e.g. a pool like pool.ntp.org or a local stratum-1 server. Not used when the {machine} runs chrony or openntpd.'),
  ]),
  ('amateur', [
    ('satellites', 'r', 'Satellites', 'Recorded on every pass, the ISS like the others. Names separated by spaces, each plain (every pass) or NAME@YYYY-MM-DD..YYYY-MM-DD (only those days, e.g. an ARISS SSTV event). Every pass records all the satellite\'s downlinks (SSTV, APRS, FM voice and repeaters, pictures as data), both bands at once when each band has its own RTL-SDR. ISS: APRS 437.825 / 145.825, SSTV 437.550 / 145.800, voice 145.800, repeater 437.800. SSTV: UMKA-1, VIZARD-METEO, SAKHACUBE, UTMN-2, MONITOR-4, MONITOR-3, LOBACHEVSKY, QMR-KWT-2, GALAPAGOS, LUCA, JAMX01, SONATE-2, IO-86; APRS: SONATE-2, NO-44, IO-86; FM voice repeaters: SO-50, AO-123, PO-101, SO-131, QMR-KWT-2 (when switched on); pictures as data: HADES-SA (SSDV), AO-123 (SSDV), LUCA, the Space-pi SSTV satellites (USP), GEOSCAN-2, GEOSCAN-4, GEOSCAN-5, 239ALFEROV (Geoscan). scripts/satellite.sh list shows them all.'),
    ('min_elevation', 'r', 'Minimum elevation', 'Passes whose highest point is lower than this (degrees) are not recorded.'),
    ('select_best_overlapping_passes', 'r', 'Pick the best of overlapping passes', 'When two passes overlap on one RTL-SDR, keep the better one (the next setting says which). Off: both stay and you delete one yourself.'),
    ('clash_rule', 'r', 'Which overlapping pass to keep', 'history: the satellite this station decodes more often (the last 60 days), weighed with how high the pass goes; with no history yet, the higher pass. elevation: always the higher pass.'),
    ('days_to_schedule_passes', 'r', 'Days to schedule', 'How many days ahead the passes are scheduled (today counts as 1).'),
    ('keep_recordings', '', 'Recordings to keep', 'The newest N recordings stay for download, per satellite: its audio (.wav) (0 = none).'),
    ('keep_data_recordings', 'a', 'Data signals to keep', 'The raw signal of the data channels (Geoscan, USP, SSDV) of the newest N passes per satellite, about 120 MB each, so scripts/redecode_digital.sh can decode a pass again, e.g. after a gain change (0 = none).'),
    ('ham_digital', 'i', 'Pictures sent as data', 'Install gr-satellites and GNU Radio for the satellites that send pictures as data (USP, Geoscan, 9k6 BPSK SSDV). Built at the install: about 30 minutes the first time on a Pi 4, several hundred MB. HADES-SA\'s SSDV works without it.'),
  ]),
  ('receiver', [
    ('sdr_70cm_device', 'r', '70 cm RTL-SDR', 'The RTL-SDR on the 70 cm antenna (430-440 MHz), picked by its serial number from the RTL-SDRs on this {machine}. Automatic = the first one Raspberry-SatWX doesn\'t use; meteor = Raspberry-SatWX\'s Meteor dongle, shared with its Meteor passes, which come first.'),
    ('sdr_2m_device', 'r', '2 m RTL-SDR', 'The RTL-SDR on the 2 m antenna (144-146 MHz). Automatic = the second one Raspberry-SatWX doesn\'t use (the first when there is one); meteor = Raspberry-SatWX\'s Meteor dongle and antenna (a 137 MHz antenna with no filter hears 2 m well), shared with its Meteor passes, which come first. On a different RTL-SDR from the 70 cm one, satellites with both bands record both at once.'),
    ('sat_sdrs', 'r', 'RTL-SDR per satellite', 'A satellite\'s own RTL-SDR, over its band\'s: NAME=DONGLE or NAME/2m=DONGLE, NAME/70cm=DONGLE, space-separated; DONGLE a serial, an index, or meteor. Example: SO-50=3. Empty = the bands\' dongles.'),
    ('bias_tee_70cm', '', '70 cm bias tee', 'Power an LNA at the 70 cm antenna through the coax (a borrowed Meteor dongle keeps Raspberry-SatWX\'s setting).'),
    ('bias_tee_2m', '', '2 m bias tee', 'Power an LNA at the 2 m antenna through the coax.'),
    ('sdrplay_licence_accepted', 'i', 'SDRplay licence accepted', 'To use an SDRplay (RSP1A, RSPdx, ...) the install downloads SDRplay\'s closed-source API under SDRplay\'s licence (https://www.sdrplay.com/api/). Not needed when Raspberry-SatWX uses an SDRplay on this {machine}.'),
    ('sdrplay_antennas', '', 'SDRplay antenna sockets', 'For an SDRplay with more than one: BAND=SOCKET, space-separated, socket A, B or C (RSP2 A-B, RSPdx A-C, RSPduo tuner A-B). Empty = A. Example: 2m=A 70cm=B.'),
    ('default_gain', '', 'Gain', 'The receivers\' gain (dB) when Gain per receiver and Gain per satellite say nothing. On an SDRplay 49.6 is its most gain and 0 is automatic.'),
    ('sdr_gains', 'r', 'Gain per receiver', 'WHICH=dB, space-separated: 70cm or 2m (the band\'s RTL-SDR), amateur (any of this station\'s), meteor (Raspberry-SatWX\'s dongle, when a band borrows it) or an RTL-SDR\'s serial; dB 0-49.6 or max. Every recording on that receiver uses it, over the gain above (a satellite\'s entry in Gain per satellite still wins). Admin > Reception > Gain sweep suggests values. Example: 70cm=30 2m=max.'),
    ('sat_gains', 'r', 'Gain per satellite or band', 'Overrides the gains above: NAME=dB, space-separated; NAME is a satellite (ISS, UMKA-1, …) or a band (2m, 70cm), a satellite\'s own entry wins. Example: 2m=36 70cm=44 SO-50=40.'),
    ('auto_ppm', '', 'Learn the frequency correction', 'Measure each RTL-SDR\'s frequency error from where the satellites\' signals sit on every pass, and record with the correction it learned (once 3 passes of 2 satellites agree). Admin > Reception > Frequency shows it.'),
    ('sdr_ppm', 'a', 'Frequency correction per receiver', 'Fixed ppm corrections that win over the learned ones: WHICH=ppm, space-separated, WHICH a band (70cm, 2m) or an RTL-SDR\'s serial. Example: 70cm=-5. Empty = learned (or none).'),
    ('test_gain', 'a', 'Test scripts: gain', 'Gain used by the scripts in scripts/testing.'),
    ('test_sdr_device_id', 'a', 'Test scripts: SDR index', 'SDR used by the scripts in scripts/testing.'),
    ('test_enable_bias_tee', 'a', 'Test scripts: bias tee', 'Bias tee for the scripts in scripts/testing.'),
    ('test_freq_offset', 'a', 'Test scripts: frequency offset', 'PPM correction for the scripts in scripts/testing.'),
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
    ('discord_alerts', '', 'Station alerts', 'A message when the station needs a look (a missing receiver, a full disk, a hot {machine}, old orbits) and when it is fine again.'),
  ]),
  ('satnogs', [
    ('satnogs_upload', '', 'Send decoded frames to SatNOGS', 'The data frames this station decodes (Geoscan, USP, SSDV, GENESIS) go to SatNOGS DB as telemetry (SiDS, no account), with your callsign and the station\'s latitude and longitude, public on db.satnogs.org. Frames only: SatNOGS takes no recordings from stations outside its network.'),
    ('callsign', '', 'Callsign', 'Your amateur radio callsign, sent with the frames (SatNOGS shows it as the source).'),
  ]),
  ('rotator', [
    ('rotator_enable', 'r', 'Point the antenna', 'Turn the rotator to each pass a little before it starts, follow the satellite, then park. Admin > Rotator moves it by hand.'),
    ('rotator_sats', 'r', 'Satellites that use it', 'Only these turn the rotator, separated by spaces, e.g. SO-50 AO-123; the others record without it. Empty = every satellite.'),
    ('rotator_host', '', 'rotctld address', 'The computer Hamlib\'s rotctld runs on: 127.0.0.1 when the rotator is plugged into this {machine}, else that computer\'s address.'),
    ('rotator_port', '', 'rotctld port', 'Usually 4533.'),
    ('rotator_model', 'i', 'Rotator plugged in here', 'Its Hamlib model number (rotctl -l lists them; 1 = a dummy for testing): the install then runs rotctld on this {machine} for both projects. 0 = none plugged in here.'),
    ('rotator_device', 'ia', 'Serial port', 'Where the rotator\'s controller is plugged in, e.g. /dev/ttyUSB0 (a /dev/serial/by-id/... name keeps working after a replug).'),
    ('rotator_speed', 'ia', 'Serial speed', 'Baud; the controller\'s manual gives it (SPID 600/1200 often 600: pick 1200 and check).'),
    ('rotator_az_min', 'a', 'Azimuth from', 'The rotator\'s own lowest azimuth, in its degrees (0, or below 0 for one with overlap).'),
    ('rotator_az_max', 'a', 'Azimuth to', 'Its highest azimuth: 360, or up to 540 with overlap (no swing when a pass crosses its stop).'),
    ('rotator_el_max', 'a', 'Elevation up to', '90; 180 if it can tip over the top: then a pass across its stop is followed upside down instead of swinging round.'),
    ('rotator_az_offset', 'a', 'Azimuth correction', 'Degrees added to every azimuth, when the rotator\'s 0 doesn\'t point at true north.'),
    ('rotator_park', '', 'Park position', 'Azimuth and elevation to rest at, e.g. "0 0", or "0 90" to point straight up.'),
    ('rotator_park_after', '', 'Park after each pass', 'Unless this project\'s next pass starts within five minutes.'),
    ('rotator_lead', 'r', 'Point early by', 'Seconds before a pass starts: time to turn to where it rises.'),
    ('rotator_tolerance', 'a', 'Move every', 'Degrees the satellite moves before the rotator is told again: less wear, a little less precise.'),
    ('rotator_peer', '', 'Raspberry-SatWX', 'Its web panel\'s address (e.g. http://192.168.1.20 or http://127.0.0.1:8080 on this {machine}), when it uses the same rotator: the higher pass gets it. Empty = not shared.'),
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
    ('sat_status_check', '', 'Satellite status', 'Once a week, ask SatNOGS DB (db.satnogs.org) whether your satellites are still on the air and their downlinks active; the Home tab and the Satellites page say so.'),
    ('space_weather', '', 'Space weather', 'Fetch the planetary K index from NOAA SWPC (services.swpc.noaa.gov) once an hour for the Home tab.'),
    ('maintenance_reboot', '', 'Reboot now and then', 'never, daily, weekly or monthly: once the {machine} has been up that long, it reboots in a gap between passes (20 minutes with no pass, capture or install).'),
    ('maintenance_hour', '', 'Reboot from (hour)', 'Local hour from which that reboot may happen; it waits up to six hours for a gap.'),
    ('log_level', '', 'Log level', 'How much the scripts write to the Live log.'),
    ('storage', 'i', 'The {machine} runs from', 'sd: record on a RAM disk to spare the card; ssd: no RAM disk.'),
    ('disable_wifi_power_mgmt', 'i', 'Wi-Fi power saving off', 'Keep wlan0 awake (needs a reboot after the install).'),
    ('disable_at_mail', 'a', 'No mail from at', 'Don\'t let the scheduled captures send local mail.'),
  ]),
]

FORM = [(sec, [(k, fl, machine.fill(lb), machine.fill(hp)) for k, fl, lb, hp in items]) for sec, items in FORM]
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
