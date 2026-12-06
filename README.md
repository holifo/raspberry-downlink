<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/raspberry-downlink-dark.svg">
    <img src="assets/raspberry-downlink-light.svg" alt="Raspberry-Downlink" width="560">
  </picture>
</p>

# Raspberry-Downlink

A Raspberry Pi ground station for the **METEOR-M2 3** and **METEOR-M2 4** weather satellites (LRPT,
137.9 MHz), decoding with **SatDump 1.2.3**. Built on
[raspberry-noaa-v2](https://github.com/jekhokie/raspberry-noaa-v2) and reworked for METEOR LRPT.
**Extras:** between Meteor passes it also catches the **ISS** (its slow-scan TV pictures during
ARISS events, its APRS digipeater live on a map, its voice) and other **amateur satellites'** SSTV
pictures and APRS. Made by holifo (SV5QNF). Called Raspberry-LRPT until v1.55.

> **Use at your own risk.** This code has not had a security review. It is a hobby project, much of it
> written with the help of AI and tested on one working station. Don't expose the web panel to the
> internet without HTTPS ([how](docs/tls_webserver.md)) and a strong admin password, and keep the Pi's
> other services in mind.

## What it does

- Schedules every METEOR-M2 3 / M2 4 pass above 15° with `at`, from CelesTrak orbits (backups: the TLE API, AMSAT, the SatNOGS DB).
- Records and decodes each pass live with SatDump and makes every composite the satellite's
  channels allow (MSA, AVHRR 221, Natural Color, MCIR, 10.8 µm and 3.9 µm IR, …), annotated with the
  station's details.
- Draws a spectrogram (waterfall, SNR, decoder lock, elevation), a sky track and an
  elevation/azimuth graph for every pass, and keeps the decoded frames (`.cadu`) of the last 5
  passes for offline re-processing.
- Can post each pass to a Discord channel (message, best images, sky track, link to the
  capture), earlier captures on request, and alerts when the station needs a look (failing passes,
  a missing receiver, a full disk, heat, under-voltage, old orbits); off until you give it a webhook
  ([how](docs/discord.md)).
- Looks after itself: a nightly backup to a USB stick or share with a one-command restore
  ([how](docs/backups.md)), the oldest captures deleted when the disk fills up, and HTTPS with a
  free Let's Encrypt certificate through DuckDNS, renewed by itself ([how](docs/tls_webserver.md)).
- Web panel in nine languages (English, Deutsch, Français, Italiano, Español, Ελληνικά, 中文, हिन्दी, العربية), light or dark:
  - **Home:** the station at a glance: status, the next passes with a countdown, the best pass of
    the day, the newest pictures and daily maps, today's results, sun and moon, notes (failing passes,
    updates, SSTV events, station alerts) and, if you switch it on, the space weather (NOAA SWPC's
    Kp index). From there, install the panel **as a phone app** (home-screen icon, full screen,
    works offline with the last pages) with notifications before a pass and for new pictures (HTTPS).
  - **Passes:** next-pass countdown, passes grouped by day, and a live decode panel while a pass
    is recorded (spectrum and waterfall, SNR, Viterbi and frame-sync locks, BER, and a live picture
    of what has been decoded so far).
  - **Satellites** (`/satellite`): live ground-track map of every satellite the station records
    (full screen, zoom), the selected satellite's details (position, look angles, next pass, orbit,
    downlink) and the coming passes; tap a pass to see its track.
  - **About** (`/about`), in tabs: **Station** (the software version and whether an update is out,
    checked daily with `git fetch`; the footer says so too, it never updates itself), **Meteor-M**
    (the satellites working now, every launch and the planned ones, the LRPT signal and the
    instruments), **ISS** as an extra (its orbit, its amateur radio frequencies and the year's ARISS
    SSTV events), **Antennas** as an extra (calculators for a V-dipole, dipole, ground plane, J-pole,
    QFH, turnstile, eggbeater, parasitic Lindenblad, hand-held Yagi and an experimental,
    AI-suggested crossed V: a live drawing to scale and a cut list in metric or imperial, and a printable build
    sheet with the short parts at full size; how to connect the coax to each antenna (feed-point
    drawing, steps, choke, multimeter check, bias-tee warning); the gain and direction of each antenna as a sky map
    and side and top views, with the RHCP gain a satellite pass sees; and the feed line and front end: coax loss,
    connectors, LNA and filter, the system noise figure and a warning when a filter blocks the
    frequency) and **Sources**. Add a photo of your station to it with
    `./scripts/station_photo.sh photo.jpg "caption"`.
  - **Weather / Amateur:** a bar under the menu switches the whole site between the weather
    satellites (the Meteors) and the amateur extras (the ISS and the other amateur satellites):
    Passes, Captures, Satellites and About show only that half, and the choice is remembered. It
    appears once the station records an amateur satellite.
  - **Captures:** a 30-day overview (totals, one mark per pass) and the passes by day; every pass keeps its spectrogram, also the ones that gave
    nothing. Image grid per pass with a zoomable viewer.
  - **Daily map** (`/daily`): every pass of a day projected onto one map of the region, one for the
    daytime passes and one for the night (SatDump's projection tool), plus a time-lapse of the
    day's passes over Greece. They are drawn in a GIS look, like each pass's **capitals map**: a
    Lambert conic map with a red latitude/longitude grid, white coastlines, orange borders, the
    capitals in yellow and the station as a red cross (`map_projection`, `capitals_map_style`). Days fold open and shut. In the Amateur half: one map per day with
    the ground tracks of the ISS and other amateur satellite passes and the APRS stations heard,
    next to the day's SSTV pictures.
  - **Live log** (`/log`): system dashboard (CPU, temperature, memory, SDR, disk) and the station log, after signing in to Admin (or for everyone with `live_log_public`).
  - **Admin** (at `/admin/passes`, password protected): delete passes and captures, switch Meteor and
    the ISS on or off, and **Settings**: every station setting on one page, grouped, with the rarely
    used ones folded ([how it works](docs/admin_settings.md)), and **Band scan**: look at one of five
    bands (Meteor, 2 m, 70 cm, VHF overview, FM broadcast) or a range you set, for up to an hour, as a waterfall and a
    spectrum with the strongest signals, shown only behind the login ([how](docs/band_scan.md)), and
    **Reception**: what the station's own passes say about its receiver, the frequency correction
    (PPM) to set, the gain that decodes best, a horizon map of where across the sky the signal is
    lost, and a self-test of each RTL-SDR, and **Analytics**: who looks at the public pages, per day
    and hour, which pages, which countries (on a world map), from where and on what, counted on the Pi
    itself with no addresses kept. The admin pages have their own sign-in page and a Sign out button, and **Security** lists wrong sign-ins and banned addresses: repeated wrong sign-ins ban an address for longer each time (15 min, 6 h, 7 days, 30 days). Every page is sent with security headers (HSTS over HTTPS, a Content-Security-Policy). The login is rate-limited and every admin form is
    protected against forged requests; still, use it over HTTPS.
  - Live UTC and local clocks, and the station's version in the footer.

### Extra: ISS SSTV pictures and APRS

A few times a year, during ARISS events, the International Space Station sends slow-scan TV
pictures. Between Meteor passes the station records the ISS's passes and decodes them:

- **Frequency:** 437.550 MHz FM by default (ARISS's 2026 events, Robot 36), or 145.800 MHz (PD120);
  the decoder finds the mode itself and copes with weak, drifting signals.
- **One SDR or two:** with a second RTL-SDR the ISS gets its own and records at the same time as
  the Meteors (chosen automatically, or by index, serial or model with `iss_sdr_device`). With one,
  Meteor comes first: an overlapping ISS pass isn't recorded, and a Meteor pass stops an ISS
  recording that is still running.
- **On the site:** violet ISS cards on the Captures page (filter chip **ISS**), the ISS on the
  Satellites map, and Discord posts with the pictures. Passes with no pictures leave no trace.
- **Between events, APRS:** outside the event dates it records the ISS's APRS digipeater
  (437.825 MHz since 2026, decoded with Dire Wolf): the stations heard show up live on the Satellites map,
  and each pass gets a page with a map and a list of the stations (`iss_aprs`).
- **ISS voice:** with a second RTL-SDR, every ISS pass also records the ISS's FM voice on 145.800
  MHz. Only the stretches with someone talking are kept, noise-filtered, playable on the pass's
  page with a filter on/off switch (`iss_voice`, off by default).
- Needs an RTL-SDR (it can be a second one beside another receiver); off by default, with an on/off switch on Admin > Passes (`iss_sstv`). See [ISS SSTV](docs/iss_sstv.md).
- **Other amateur satellites:** the same way, SSTV pictures from UmKA-1, VIZARD-meteo,
  SakhaCube, UTMN-2, Monitor-3/4, Lobachevsky, QMR-KWT-2, GALAPAGOS-UTE-SWSU, SONATE-2 and (near the
  equator) IO-86, and the APRS digipeaters of NO-44, SONATE-2 and IO-86, on the ISS's RTL-SDR, or the 2 m ones on the Meteors' antenna (`sdr_2m`)
  (`ham_sats`, none by default;
  `scripts/ham_sat.sh UMKA-1 2026-12-05 2026-12-08` for an event). See
  [other amateur satellites](docs/ham_sats.md).

<p align="center">
  <img src="docs/assets/screenshots/home.jpg" alt="Home page" width="32%">
  <img src="docs/assets/screenshots/passes-dark.jpg" alt="Passes page" width="32%">
  <img src="docs/assets/screenshots/capture.jpg" alt="A capture" width="32%">
</p>

More in [the screenshots](docs/webpanel_screenshots.md).

## Requirements

- Raspberry Pi 4 or 5 (or a 64-bit Debian PC) with **Raspberry Pi OS Bookworm or Trixie, 64-bit**.
  Both have a ready SatDump package ([Trixie](docs/trixie.md)).
- A receiver: an RTL-SDR, Airspy (Mini, R2 or HF+ Discovery), HackRF One, SDRplay RSP or MSi2500
  (MiriSDR) receiver, or an RTL-SDR on another computer through `rtl_tcp` ([receivers](docs/receivers.md)), and a 137 MHz antenna such as a QFH. The
  extras need an RTL-SDR, best a second one ([two RTL-SDRs](docs/two_rtlsdrs.md)). More in
  [hardware](docs/hardware.md).

## Install

```bash
sudo apt install git -y
cd ~ && git clone https://github.com/holifo/raspberry-downlink raspberry-downlink
cd raspberry-downlink
./install_and_upgrade.sh
```

The folder must be `~/raspberry-downlink`. A first install asks about your station: name, location
(latitude, longitude, altitude), the text on the images, receiver (from a list; the install sets up
its drivers), SD card or SSD, gains, bias tee, web panel port, admin login and an optional Discord
webhook. Enter keeps the value shown. The
answers are saved in `config/settings.local.yml` (not in git), which overrides
`config/settings.yml`; everything else stays in `settings.yml`.
The install then checks the system, runs Ansible, sets up the web panel and schedules the passes,
and ends by printing the web panel's address.

**On a Pi that does other jobs too:** the web panel uses nginx's `default` site. If your Pi
already serves its own site there, the install shows it and asks before replacing it (it keeps a
copy as `default.before-raspberry-downlink-<date>`); answer no and nothing is changed. A Pi that
already keeps its clock with chrony or openntpd keeps it. Everything the install removes, replaces
or adds is listed in [what the install changes](docs/install_changes.md).

## Coming from raspberry-noaa-v2

A raspberry-noaa-v2 station keeps its settings and Meteor captures:

```bash
cd ~ && git clone https://github.com/holifo/raspberry-downlink raspberry-downlink
~/raspberry-downlink/scripts/tools/upgrade_from_noaa_v2.sh
```

It needs Bookworm or Trixie, 64-bit; an older system saves the station to a file first
(`--export`) and loads it on the new one (`--import`). See
[upgrading from raspberry-noaa-v2](docs/upgrade_from_noaa_v2.md).

## Update

```bash
cd ~/raspberry-downlink && git pull && ./install_and_upgrade.sh
```

An upgrade shows the station's settings and asks whether to keep them; answer `n` to go through
the questions again. Questions added in a newer version (such as the Discord webhook) are asked
once. With `-y` it keeps them without asking.

## Re-processing a pass

The decoded frames of the last 5 passes are kept. To decode one again offline and publish it on the
web panel (for example a pass whose live processing failed):

```bash
cd ~/raspberry-downlink && ./scripts/reprocess_meteor.sh
```

It lists the recordings and asks which to process. `-a` processes every recording that isn't on
the site yet, `all` processes every one, `-l` only lists them, and `./scripts/reprocess_meteor.sh 2`
processes number 2. `./scripts/daily_map.sh --all` redraws the daily maps that can still be redrawn.

To redo everything the station still has data for in one go (every kept recording, the daily maps,
the time-lapses and the amateur daily maps), for example after changing how the maps look:

```bash
cd ~/raspberry-downlink && ./scripts/reprocess_all.sh
```

## Files and paths

| What | Where |
|---|---|
| Code, database, settings | `~/raspberry-downlink` (`config/settings.yml`, your answers in `config/settings.local.yml`, `db/panel.db`) |
| Shell settings made by the install | `~/.raspberry-downlink.conf` |
| Log | `/var/log/raspberry-downlink/output.log` |
| Images / recordings | by category, satellite and day: `/srv/images/meteor/…`, `/srv/images/amateur/…`, `/srv/audio/meteor`, `/srv/audio/amateur/<SAT>` ([folders](docs/folders.md)) |
| Web panel | `/var/www/wx-new` |

## More

- **[User guide](docs/USER_GUIDE.md)**: how the station works, every page, commands, settings and
  troubleshooting ([troubleshooting](docs/troubleshooting.md))
- [Screenshots of every view](docs/webpanel_screenshots.md) · [Changelog](CHANGELOG.md)
- **Station:** [hardware](docs/hardware.md), [receivers](docs/receivers.md),
  [two RTL-SDRs](docs/two_rtlsdrs.md), [Trixie](docs/trixie.md),
  [what the install changes on your Pi](docs/install_changes.md), [where the files are](docs/folders.md),
  [upgrading from raspberry-noaa-v2](docs/upgrade_from_noaa_v2.md)
- **Satellites:** [METEOR-M2 LRPT](docs/meteor.md), [ISS](docs/iss_sstv.md),
  [other amateur satellites](docs/ham_sats.md)
- **Web panel and images:** [Admin settings](docs/admin_settings.md), [band scan](docs/band_scan.md),
  [the image label](docs/annotation.md), [TLS for the web panel](docs/tls_webserver.md),
  [posting to Discord](docs/discord.md)
- **Upkeep:** [backups](docs/backups.md), [pruning](docs/pruning.md), [HTTPS](docs/tls_webserver.md)

## Licence

GPL-3.0, as the project it is based on. See [LICENSE](LICENSE).

## Credits

* **holifo (SV5QNF)**: Raspberry-Downlink (Raspberry-LRPT until v1.55), the rework of raspberry-noaa-v2 for METEOR LRPT and its extras. Much of the code,
  documentation and translations was written with the help of AI ([Claude](https://www.anthropic.com/claude)
  by Anthropic), to holifo's instructions and tested on a working station.

### The projects it grew from

* **[jekhokie](https://github.com/jekhokie/raspberry-noaa-v2)**: raspberry-noaa-v2, the project Raspberry-Downlink is built on.
* **[MihajloPi](https://github.com/MihajloPi/raspberry-noaa-v2)**: the raspberry-noaa-v2 fork it started from. Brought in SatDump
  for live Meteor decoding and support for Airspy, HackRF and SDRplay receivers.
* **[Richard AI4Y](https://www.qrz.com/db/AI4Y)**: Debian 12 (Bookworm) and 64-bit Raspberry Pi OS support, the verification
  tool, the backup/restore and uninstall utilities, and SatDump/predict packages for the Pi.
* **[Dom Robinson](https://github.com/dom-robinson)**: Meteor enhancements in raspberry-noaa-v2.
* **[Nico Rey](https://github.com/reynico/raspberry-noaa)** and **[haslettj](https://www.instructables.com/id/Raspberry-Pi-NOAA-Weather-Satellite-Receiver/)**:
  raspberry-noaa and the original Raspberry Pi weather-satellite receiver guide that started it all.
* **[Silvio I6CBI](https://www.qrz.com/db/I6CBI)**: testing of the SDRplay and MiriSDR receivers.

### Software it uses

* **[SatDump](https://github.com/SatDump/SatDump)**: records and decodes the Meteor LRPT passes and makes the images and maps.
* **Backup orbit (TLE) sources** when CelesTrak can't be reached, tried in this order: the
  **[TLE API](https://tle.ivanstanojevic.me)** (in NASA's API catalogue), **[AMSAT](https://www.amsat.org/keplerian-elements-res)**'s
  daily file, and the **[SatNOGS DB](https://db.satnogs.org)** (Libre Space Foundation).
* **[predict](https://github.com/kd2bd/predict)** by John Magliacane, KD2BD: pass predictions.
* **[RTL-SDR Blog drivers](https://github.com/rtlsdrblog/rtl-sdr-blog)**: the RTL-SDR driver the install builds.
* **[d3](https://d3js.org)** and **[satellite.js](https://github.com/shashwatak/satellite-js)**: the live map on the Satellites page.
* **[sstv](https://github.com/colaclanth/sstv)**: SSTV decoding for the ISS extra (besides the station's own decoder).
* **[Dire Wolf](https://github.com/wb2osz/direwolf)** by John Langner, WB2OSZ: decodes the ISS's APRS packets.
* **[gr-satellites](https://github.com/daniestevez/gr-satellites)** by Daniel Estévez, EA4GPZ, with **[GNU Radio](https://www.gnuradio.org)**, and Daniel's **[ssdv](https://github.com/daniestevez/ssdv)** (after Philip Heron's original): pictures sent as data by amateur satellites.
* **[SatsDecoder](https://github.com/baskiton/SatsDecoder)** by baskiton: puts together the USP and Geoscan cubesats' pictures.
* **[AMSAT-EA](https://www.amsat-ea.org)**: HADES-SA's GENESIS format, which the station's own decoder follows.
* **[flag-icons](https://github.com/lipis/flag-icons)** (MIT): the flags in the language menu.
* **[IP Geolocation by DB-IP](https://db-ip.com)** (CC BY 4.0): the free IP to Country Lite list
  that Admin > Analytics looks visitors' countries up in, on the Pi itself.
* **[John Coppens, ON6JC](https://jcoppens.com/ant/qfh/calc.en.php)**: the QFH calculator whose formulas
  the Antennas tab uses (conductor-diameter correction table, loop factors, bending correction), with
  the results checked against **[KF8EEZ](https://kf8eez.github.io/qfh-antenna/)**'s port of it.
