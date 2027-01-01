# Admin > Settings

> **Not security-reviewed. Use it at your own risk.** The page changes the station's settings, and
> the admin login travels with every request, so use it over HTTPS ([TLS](tls_webserver.md)) if the
> web panel can be reached from the internet, and keep `lock_admin_page: true`.

`/admin/settings` shows every setting of `config/settings.yml` in nine tabs, one per section:
Station, Satellites, Receiver, Images, Web panel, Discord, SatNOGS, Antenna rotator and
Housekeeping. Each section folds its rarely used settings (test scripts, fixed frequency
corrections, the rotator's limits, ...) under **Advanced**. The search box finds a setting by its name, key or help text.

## Saving

**Save** sends only the settings you changed. The station checks each against
`config/settings_schema.json` (ranges, choices, formats); if one is wrong, nothing is saved and
it is marked in red with what you typed. Otherwise:

- the values go to `config/settings.local.yml`, exactly as `scripts/tools/settings.py set` would,
  so updates and the install keep them;
- `~/.raspberry-downlink.conf` and the web panel's `Config.php` are written again from the same
  templates the install uses (`scripts/tools/render_config.py`), so most settings work from the
  next pass or page;
- settings marked **reschedules** (which satellites, the minimum elevation, days ahead, the
  RTL-SDRs and gains, the rotator's satellites, ...) schedule the passes again in the background (`schedule.sh -t -x`);
- saving is refused while a pass is being recorded;
- the Live log notes which settings changed.

## Settings that need the install

Some settings change things only the install can: nginx (`web_port`, `enable_tls`, ...), the clock (`ntp_server`),
predict's location (`latitude`, `longitude`, `altitude`), GNU Radio (`ham_digital`), SDRplay's API (`sdrplay_licence_accepted`), the Cloudflare Tunnel,
a rotator plugged in here (`rotator_model`), the RAM disk (`storage`) and `disable_wifi_power_mgmt`. They are marked
**needs the install**. They are saved, but the station keeps using the installed values until you run

```bash
cd ~/raspberry-downlink && ./install_and_upgrade.sh
```

Until then the page lists them as **waiting for the install** (the installed values wait in
`config/.settings.pending.yml`, which the install deletes).

## Never on the page

The admin password, the Discord webhook and the DuckDNS and Cloudflare tokens are shown only as "Set" / "Not set", and the admin user
name and `lock_admin_page` are shown but can't be changed here: a mistake there could lock you out
or open the admin pages to everyone. Change them over SSH: the install's setup questions ask for
them, or edit `config/settings.local.yml` and run the install.

To change the admin password:

```bash
cd ~/raspberry-downlink && ./install_and_upgrade.sh
```

Answer **n** to "Keep these settings?", press Enter at every question to keep its answer, and type
the new password (8 characters or more; it isn't shown) at "Admin password". Changing it signs every
browser out of Admin.

## Signing in and out

Since v2.19.0 the admin pages have their own sign-in page (`/admin/login`) instead of the browser's
password box. Tick "Keep me signed in" to stay signed in on that device for 30 days; otherwise
the sign-in lasts 12 hours or until the browser closes. **Sign out** is at the right end of the
admin tabs.

## Wrong sign-ins and bans

10 wrong sign-ins from one address within 15 minutes ban that address, and each new ban (within
30 days of the last) lasts longer: 15 minutes, 6 hours, 7 days, then 30 days. An address banned from
the internet gets a plain "Blocked" page for the whole site. An address on your home network is
only kept from signing in, and never for longer than 15 minutes, so a typo at home can't lock you
out for days. **Admin > Security** lists the wrong sign-ins (time, address, country, the user name
tried; kept 30 days) and the bans, with a **Lift** button. Over SSH, a ban can be lifted with

```bash
sqlite3 ~/raspberry-downlink/db/panel.db "UPDATE bans SET until = 0 WHERE ip = '1.2.3.4';"
```

## How it runs

For this page the web server (www-data) may run exactly two commands as the station user, through
the sudo rule in `/etc/sudoers.d/030_www-data-switch`: `scripts/settings_web.sh show` and
`scripts/settings_web.sh apply` (the changes come as JSON on standard input). The page only
accepts posts from its own site (Origin / Referer check). Values with line breaks or control
characters are refused, and the templates quote every text value, so text such as a station name
with an apostrophe can't break the shell or PHP settings files.
