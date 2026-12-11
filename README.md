<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/raspberry-downlink-dark.svg">
    <img src="assets/raspberry-downlink-light.svg" alt="Raspberry-Downlink" width="560">
  </picture>
</p>

<h1 align="center">Raspberry-Downlink</h1>

<p align="center">
  <b>Turn a Raspberry Pi and an SDR into a weather-satellite ground station.</b><br>
  METEOR-M2 3 and M2 4 pictures (LRPT, 137.9 MHz), and as extras a geostationary weather satellite, the ISS and 23 amateur satellites.<br>
  Free and open source. Raspberry Pi OS Bookworm or Trixie, 64-bit.
</p>

<p align="center">
  <a href="https://github.com/holifo/raspberry-downlink/releases/latest"><img src="https://img.shields.io/github/v/release/holifo/raspberry-downlink?label=release&color=2f80ed" alt="Latest release"></a>
  <a href="https://github.com/holifo/raspberry-downlink/actions/workflows/checks.yml"><img src="https://img.shields.io/github/actions/workflow/status/holifo/raspberry-downlink/checks.yml?branch=main&label=checks" alt="Checks"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/holifo/raspberry-downlink?color=5fd38a" alt="Licence GPL-3.0"></a>
  <img src="https://img.shields.io/badge/Raspberry%20Pi%20OS-Bookworm%20%7C%20Trixie-c51a4a?logo=raspberrypi&logoColor=white" alt="Raspberry Pi OS Bookworm or Trixie">
  <img src="https://img.shields.io/badge/decoder-SatDump%201.2.3-f2b33d" alt="SatDump 1.2.3">
  <img src="https://img.shields.io/badge/web%20panel-9%20languages-7c5cd6" alt="9 languages">
  <a href="https://github.com/holifo/raspberry-downlink/stargazers"><img src="https://img.shields.io/github/stars/holifo/raspberry-downlink?style=flat&color=f472b6" alt="Stars"></a>
  <img src="https://img.shields.io/github/last-commit/holifo/raspberry-downlink?color=4fd1c5" alt="Last commit">
</p>

<p align="center">
  <a href="https://downlink.sv5qnf.net"><b>See a station live</b></a>&nbsp;·&nbsp;
  <a href="#install"><b>Install</b></a>&nbsp;·&nbsp;
  <a href="docs/USER_GUIDE.md"><b>User guide</b></a>&nbsp;·&nbsp;
  <a href="docs/webpanel_screenshots.md"><b>Screenshots</b></a>&nbsp;·&nbsp;
  <a href="docs/hardware.md"><b>Hardware</b></a>&nbsp;·&nbsp;
  <a href="docs/troubleshooting.md"><b>Troubleshooting</b></a>&nbsp;·&nbsp;
  <a href="CHANGELOG.md"><b>Changelog</b></a>&nbsp;·&nbsp;
  <a href="https://github.com/holifo/raspberry-downlink/issues"><b>Issues</b></a>
</p>

<p align="center">
  <a href="docs/webpanel_screenshots.md"><img src="docs/assets/screenshots/home.jpg" alt="The Home page of the web panel" width="720"></a><br>
  <sub>The Home page: station status, the next passes, the newest pictures and maps.</sub>
</p>

---

<div align="center">
<table>
  <tr>
    <td align="center" width="33%"><a href="docs/assets/screenshots/live-decode.jpg"><img src="docs/assets/screenshots/live-decode.jpg" width="300" alt="Live decode"></a><br><sub><b>Passes</b>: the live decode while a pass is recorded</sub></td>
    <td align="center" width="33%"><a href="docs/assets/screenshots/capture.jpg"><img src="docs/assets/screenshots/capture.jpg" width="300" alt="A capture"></a><br><sub><b>A capture</b>: every image, spectrogram and sky track</sub></td>
    <td align="center" width="33%"><a href="docs/assets/screenshots/satellites.jpg"><img src="docs/assets/screenshots/satellites.jpg" width="300" alt="Satellites"></a><br><sub><b>Satellites</b>: live ground-track map</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><a href="docs/assets/screenshots/daily.jpg"><img src="docs/assets/screenshots/daily.jpg" width="300" alt="Daily map"></a><br><sub><b>Daily map</b>: a day's passes on one map, and a time-lapse</sub></td>
    <td align="center" width="33%"><a href="docs/assets/screenshots/iss-aprs.jpg"><img src="docs/assets/screenshots/iss-aprs.jpg" width="300" alt="ISS APRS"></a><br><sub><b>ISS APRS</b>: the stations heard, on a map</sub></td>
    <td align="center" width="33%"><a href="docs/assets/screenshots/captures.jpg"><img src="docs/assets/screenshots/captures.jpg" width="300" alt="Captures"></a><br><sub><b>Captures</b>: 30-day overview and every pass by day</sub></td>
  </tr>
</table>
<sub>Screenshots use sample passes and real METEOR-M2 imagery decoded by SatDump. Click one to enlarge; <a href="docs/webpanel_screenshots.md">every view</a>.</sub>
</div>

## Contents

- [What it receives](#what-it-receives) · [What is new](#what-is-new) · [Install](#install) · [Quick start](#quick-start)
- [Features](#features) · [Supported receivers](#supported-receivers) · [Update](#update) · [Re-processing a pass](#re-processing-a-pass)
- [Files and paths](#files-and-paths) · [Documentation](#documentation) · [Licence](#licence) · [Credits](#credits)

## What it receives

Raspberry-Downlink is built on [raspberry-noaa-v2](https://github.com/jekhokie/raspberry-noaa-v2) and
reworked for METEOR LRPT, decoding with **SatDump 1.2.3**. The Meteors come first; the amateur
satellites are **extras**, recorded between Meteor passes (or at the same time on a second RTL-SDR).

| Family | Satellites | What you get |
|---|:---:|---|
| **Weather (LRPT)** | METEOR-M2 3, METEOR-M2 4 | Every composite the satellite's channels allow (MSA, Natural Colour, AVHRR 221, MCIR, IR, cold cloud tops, snow and ice, cloud phase, NDVI), a GIS-style capitals map, a daily map per day and night, a time-lapse |
| **Geostationary (LRIT/HRIT)** *(extra)* | ELEKTRO-L3/L4/L5, GK-2A, GOES-18/19, FY-4A/B | Full-disk pictures all day from a small dish: every channel and SatDump's colour composites |
| **ISS SSTV** *(extra)* | ISS | Slow-scan TV pictures during ARISS events (Robot 36, PD120, PD180, …), decoded by the station's own decoder |
| **ISS APRS** *(extra)* | ISS | The digipeater's packets, live on the Satellites map, and a map and list of the stations per pass |
| **ISS voice** *(extra)* | ISS | The 2 m FM voice and the cross-band repeater, noise-filtered and playable on the pass's page; every pass listens to both bands for SSTV, APRS and voice at once |
| **Amateur SSTV** *(extra)* | UmKA-1, VIZARD-meteo, SakhaCube, UTMN-2, Monitor-3/4, Lobachevsky, QMR-KWT-2, Nanozond-1, GALAPAGOS, SONATE-2, IO-86 | SSTV pictures |
| **Pictures as data** *(extra)* | HyperView-1G, Luca, Geoscan-2/4/5, 239Alferov, HADES-SA, AO-123 and the Space-π cubesats | Pictures sent as packets (USP, Geoscan, GENESIS, SSDV) |
| **Amateur APRS and FM** *(extra)* | NO-44, SONATE-2, IO-86, SO-50, PO-101, AO-123, SO-131, QMR-KWT-2 | APRS stations on a map, FM repeater voice |

Every pass, also one that gave nothing, keeps a spectrogram (waterfall, SNR, decoder lock and
elevation), a sky track and an elevation/azimuth graph.

> [!WARNING]
> **Use at your own risk.** This code has not had a security review. It is a hobby project, much of it
> written with the help of AI and tested on one working station. Don't expose the web panel to the
> internet without HTTPS ([how](docs/tls_webserver.md)) and a strong admin password, and keep the Pi's
> other services in mind.

## What is new

<details open>
<summary><b>2.24: satellites re-checked, SO-131</b></summary>

- New amateur satellite **SO-131** (FM repeater 436.888 MHz), and QMR-KWT-2's FM repeater recorded with its SSTV.
- Six-digit NORAD numbers (new launches) are handled for the pass predictions.
- Nanozond-1 removed (re-entered); the 2026 ARISS SSTV events brought up to date.

</details>

<details>
<summary><b>2.23: gain per receiver, the ISS on both bands, Settings in tabs</b></summary>

- **Gain per receiver** (`sdr_gains`, e.g. `meteor=max amateur=30`) and a **gain sweep** on Admin >
  Reception that suggests each RTL-SDR's best gain and saves it with one button ([gain](docs/gain.md)).
  If you ran the sweep before 2.23.3, run it again: it used to suggest too much gain.
- **The ISS on both bands at once:** every pass decodes SSTV, APRS and voice on 70 cm and 2 m,
  whatever the date ([ISS](docs/iss_sstv.md)).
- **Admin > Settings in tabs**, one per section, with a dot on the tabs you changed.
- The dongles are called **Meteor**, **Amateur** and **LRIT** everywhere; a pass whose dongle another
  program holds waits for it and names that program in the log.

</details>

<details>
<summary><b>2.22: Cloudflare Tunnel</b></summary>

- **Hide the station's IP address:** with `cloudflare_tunnel` the web panel is reached through
  Cloudflare, and no router port has to be open. `quick` gives a free random address to try it,
  `named` your own domain ([how](docs/cloudflare_tunnel.md)).
- Visitors' real addresses still reach the sign-in bans and Analytics; Admin > Security shows
  whether the tunnel is connected.

</details>

<details>
<summary><b>2.21: geostationary weather satellites</b></summary>

- **A dish for a geostationary satellite:** ELEKTRO-L5 (and L3, L4), GK-2A, GOES-18/19, FY-4A/B.
  A small dish with a 1.7 GHz LNA and its own receiver gets full-disk pictures all day, LRIT or HRIT.
- `scripts/geo.sh list` shows which ones are in your sky and where to point the dish;
  `scripts/geo.sh ELEKTRO-L5` starts one ([how](docs/geostationary.md)).
- It is one more weather satellite: its full disks are with the Meteor passes in Captures (with
  its own filter), it is on the Satellites map, and the weather half's Passes, Captures and
  Satellites pages show the dish's signal.

</details>

<details>
<summary><b>2.20: bans, security headers, Live log in the Admin panel</b></summary>

- **Repeat offenders are banned:** 10 wrong admin sign-ins from one address within 15 minutes ban it,
  for longer each time (15 min, 6 h, 7 days, 30 days). **Admin > Security** lists the bans and the
  wrong sign-ins, with a button to lift a ban.
- **Security headers** on every page: HSTS over HTTPS, a Content-Security-Policy and a Permissions-Policy.
- **Live log** needs the Admin sign-in and lives in the Admin panel only.

</details>

<details>
<summary><b>2.19: countries in Analytics, a sign-in page</b></summary>

- Admin > Analytics shows the visitors' countries on a world map, looked up on the Pi itself
  (DB-IP's free list), with no addresses kept.
- The admin pages have their own sign-in page and a Sign out button.

</details>

<details>
<summary><b>2.17–2.18: HTTPS, backups, alerts, phone app, Reception, Analytics</b></summary>

- Free HTTPS through DuckDNS and Let's Encrypt, renewed by itself.
- A nightly backup with a one-command restore, alerts to Discord, the oldest captures deleted when the disk fills up.
- The web panel installs as a phone app, with notifications before a pass and for new pictures.
- **Reception:** the frequency correction (PPM) to set, the gain that decodes best, where across the sky the signal is lost.
- **Analytics:** who looks at the public pages, counted on the Pi.

</details>

Everything else is in the [changelog](CHANGELOG.md), also on the web panel's About > Changes tab.

## Install

| What | You need | How |
|---|---|---|
| **Computer** | Raspberry Pi 4 or 5, or a 64-bit Debian PC | Raspberry Pi OS **Bookworm** or **Trixie**, 64-bit. Both have a ready SatDump package ([Trixie](docs/trixie.md)) |
| **Receiver** | An RTL-SDR, Airspy, HackRF, SDRplay or MiriSDR, or an RTL-SDR on another computer through `rtl_tcp` | The install sets up its drivers ([receivers](docs/receivers.md)) |
| **Antenna** | A 137 MHz antenna such as a QFH or V-dipole | The About > Antennas tab calculates one and prints a build sheet ([hardware](docs/hardware.md)) |
| **Extras** | An RTL-SDR, best a second one, and a 2 m / 70 cm antenna | ([two RTL-SDRs](docs/two_rtlsdrs.md)) |
| **Geostationary** *(extra)* | A 60 cm-1 m dish with a 1.7 GHz LNA and a receiver of its own | ([geostationary](docs/geostationary.md)) |

```bash
sudo apt install git -y
cd ~ && git clone https://github.com/holifo/raspberry-downlink raspberry-downlink
cd raspberry-downlink
./install_and_upgrade.sh
```

> [!IMPORTANT]
> The folder must be `~/raspberry-downlink`.

A first install asks about your station: name, location (latitude, longitude, altitude), the text
on the images, receiver (from a list), SD card or SSD, gains, bias tee, web panel port, admin login
and an optional Discord webhook. Enter keeps the value shown. The answers are saved in
`config/settings.local.yml` (not in git), which overrides `config/settings.yml`. The install then
checks the system, runs Ansible, sets up the web panel, schedules the passes and prints the web
panel's address.

> [!NOTE]
> **On a Pi that does other jobs too:** the web panel uses nginx's `default` site. If your Pi already
> serves its own site there, the install shows it and asks before replacing it (it keeps a copy as
> `default.before-raspberry-downlink-<date>`); answer no and nothing is changed. A Pi that already
> keeps its clock with chrony or openntpd keeps it. Everything the install removes, replaces or adds
> is listed in [what the install changes](docs/install_changes.md).

<details>
<summary><b>Coming from raspberry-noaa-v2</b></summary>

A raspberry-noaa-v2 station keeps its settings and Meteor captures:

```bash
cd ~ && git clone https://github.com/holifo/raspberry-downlink raspberry-downlink
~/raspberry-downlink/scripts/tools/upgrade_from_noaa_v2.sh
```

It needs Bookworm or Trixie, 64-bit; an older system saves the station to a file first
(`--export`) and loads it on the new one (`--import`). See
[upgrading from raspberry-noaa-v2](docs/upgrade_from_noaa_v2.md).

</details>

## Quick start

1. Install as above and open the address the install prints.
2. **Home** shows the next pass with a countdown; **Passes** lists the coming days.
3. When a pass starts, **Passes** shows the live decode: spectrum, waterfall, SNR, locks and the picture so far.
4. A few minutes after it ends, its pictures are on **Captures**, and the day's map on **Daily map**.
5. Settings and the extras' switches are in the Admin panel at `/admin/passes`.

> [!TIP]
> No pictures? **Admin > Reception** and the pass's spectrogram tell you whether the signal reached
> the station, and [troubleshooting](docs/troubleshooting.md) goes through the usual causes.

## Features

**Recording and decoding**
- Schedules every METEOR-M2 3 / M2 4 pass above 15° with `at`, from CelesTrak orbits (backups: the TLE API, AMSAT, the SatNOGS DB).
- Records and decodes each pass live with SatDump and makes every image the satellite's channels allow, annotated with the station's details.
- Drops the images of channels the satellite didn't send, and keeps the decoded frames (`.cadu`) of the last passes for re-processing.

**The web panel** (nine languages: English, Deutsch, Français, Italiano, Español, Ελληνικά, 中文, हिन्दी, العربية; light or dark)
- **Home:** status, the next passes, the best pass of the day, the newest pictures and maps, sun and moon, notes and, if you switch it on, the space weather (Kp index).
- **Passes:** passes by day with frequency, receiver and gain, and a live decode panel while a pass is recorded.
- **Captures:** a 30-day overview and every pass by day, with a zoomable image viewer; the dish's full disks sit with the Meteor passes.
- **Daily map:** every pass of a day on one map (day and night) and a time-lapse, in a GIS look; in the Amateur half, the day's tracks, APRS stations and SSTV pictures.
- **Satellites:** a live ground-track map of every satellite the station records, its details and the coming passes.
- **About:** the station and its version, the Meteor-M satellites, the ISS, an **Antennas** tab with calculators for ten antennas (live drawing, cut list, printable build sheet, coax connection, gain pattern, feed line and front end), the changes and the sources.
- **Weather / Amateur:** a bar under the menu switches the whole site between the Meteors and the amateur extras.
- **Phone app:** install the panel on a phone's home screen, with notifications before a pass and for new pictures (HTTPS).

**The Admin panel** (`/admin/passes`, behind a sign-in)
- **Passes** and **Captures** to delete, switches for Meteor and the ISS, and **Settings**: every station setting, in tabs by section ([how](docs/admin_settings.md)).
- **Band scan:** a waterfall and spectrum of five bands or a range you set ([how](docs/band_scan.md)).
- **Reception:** PPM, best gain, a horizon map, a self-test of each RTL-SDR and a gain sweep that
  suggests each receiver's gain ([gain](docs/gain.md)).
- **Analytics:** page views per day and hour, pages, countries on a world map, counted on the Pi.
- **Security:** wrong sign-ins and banned addresses. **Live log:** CPU, temperature, memory, SDR, disk and the station log, live.

**Looking after itself**
- Optional Discord posts for each pass and alerts when the station needs a look ([how](docs/discord.md)).
- A nightly backup to a USB stick or share with a one-command restore ([how](docs/backups.md)).
- The oldest captures deleted when the disk fills up ([pruning](docs/pruning.md)), a daily update check, an optional maintenance reboot.
- Free HTTPS with a Let's Encrypt certificate through DuckDNS ([how](docs/tls_webserver.md)).
- A Cloudflare Tunnel to reach the panel without showing the station's IP address ([how](docs/cloudflare_tunnel.md)).

<details>
<summary><b>The extras in detail</b></summary>

- **ISS SSTV:** 437.550 MHz FM by default (ARISS's 2026 events, Robot 36) or 145.800 MHz (PD120); the
  decoder finds the mode itself and copes with weak, drifting signals. Off by default, with an on/off
  switch on Admin > Passes (`iss_sstv`). See [ISS SSTV](docs/iss_sstv.md).
- **ISS APRS:** outside the event dates it records the ISS's APRS digipeater (437.825 MHz since 2026,
  decoded with Dire Wolf) (`iss_aprs`).
- **ISS voice:** with a second RTL-SDR, every ISS pass also records the 2 m FM voice and the
  cross-band repeater; only the stretches with a signal are kept, noise-filtered (`iss_voice`).
- **One SDR or two:** with a second RTL-SDR the extras get their own and record at the same time as
  the Meteors. With one, Meteor comes first. The 2 m satellites can use the Meteors' antenna (`sdr_2m`).
- **Geostationary satellites:** `geo_sat` (empty = off) receives one of ELEKTRO-L3/L4/L5, GK-2A,
  GOES-18/19 or FY-4A/B without stop on its own receiver; `scripts/geo.sh` sets it up and shows where to
  point the dish. See [geostationary](docs/geostationary.md).
- **Other amateur satellites:** `ham_sats`, none by default; `scripts/ham_sat.sh UMKA-1 2026-12-05
  2026-12-08` for an event. Gain per satellite or band with `sat_gains`. See
  [other amateur satellites](docs/ham_sats.md).

</details>

## Supported receivers

| Receiver | Meteor LRPT | Amateur extras | Notes |
|---|:---:|:---:|---|
| RTL-SDR (Blog V3/V4 and others) | ✅ | ✅ | The install builds the RTL-SDR Blog drivers; two dongles are told apart by serial |
| RTL-SDR through `rtl_tcp` | ✅ | ❌ | The dongle on another computer on the network |
| Airspy Mini, R2, HF+ Discovery | ✅ | ⚠️ | Extras need an RTL-SDR beside it |
| HackRF One | ✅ | ⚠️ | Extras need an RTL-SDR beside it |
| SDRplay RSP | ✅ | ⚠️ | The install fetches SDRplay's API (you accept its licence); extras need an RTL-SDR |
| MSi2500 (MiriSDR) | ✅ | ⚠️ | Extras need an RTL-SDR beside it |

✅ works · ⚠️ with a second receiver · ❌ not possible. More in [receivers](docs/receivers.md) and [hardware](docs/hardware.md).

## Update

```bash
cd ~/raspberry-downlink && git pull && ./install_and_upgrade.sh
```

An upgrade shows the station's settings and asks whether to keep them; answer `n` to go through
the questions again. Questions added in a newer version are asked once. With `-y` it keeps them
without asking. About > Station and the footer say when an update is out.

## Re-processing a pass

<details>
<summary><b>Decode a kept recording again</b></summary>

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

</details>

## Files and paths

| What | Where |
|---|---|
| Code, database, settings | `~/raspberry-downlink` (`config/settings.yml`, your answers in `config/settings.local.yml`, `db/panel.db`) |
| Shell settings made by the install | `~/.raspberry-downlink.conf` |
| Log | `/var/log/raspberry-downlink/output.log` |
| Images / recordings | by category, satellite and day: `/srv/images/meteor/…`, `/srv/images/amateur/…`, `/srv/audio/meteor`, `/srv/audio/amateur/<SAT>` ([folders](docs/folders.md)) |
| Web panel | `/var/www/wx-new` |

## Documentation

| Topic | Pages |
|---|---|
| **Start here** | [User guide](docs/USER_GUIDE.md) · [troubleshooting](docs/troubleshooting.md) · [screenshots](docs/webpanel_screenshots.md) · [changelog](CHANGELOG.md) |
| **Station** | [hardware](docs/hardware.md) · [receivers](docs/receivers.md) · [two RTL-SDRs](docs/two_rtlsdrs.md) · [gain](docs/gain.md) · [Trixie](docs/trixie.md) · [what the install changes](docs/install_changes.md) · [where the files are](docs/folders.md) · [upgrading from raspberry-noaa-v2](docs/upgrade_from_noaa_v2.md) |
| **Satellites** | [METEOR-M2 LRPT](docs/meteor.md) · [geostationary](docs/geostationary.md) · [ISS](docs/iss_sstv.md) · [other amateur satellites](docs/ham_sats.md) |
| **Web panel and images** | [Admin settings](docs/admin_settings.md) · [band scan](docs/band_scan.md) · [the image label](docs/annotation.md) · [posting to Discord](docs/discord.md) |
| **Upkeep** | [backups](docs/backups.md) · [pruning](docs/pruning.md) · [HTTPS](docs/tls_webserver.md) · [Cloudflare Tunnel](docs/cloudflare_tunnel.md) |

## Licence

GPL-3.0, as the project it is based on. See [LICENSE](LICENSE).

## Credits

* **holifo (SV5QNF)**: Raspberry-Downlink (Raspberry-LRPT until v1.55), the rework of raspberry-noaa-v2 for METEOR LRPT and its extras. Much of the code,
  documentation and translations was written with the help of AI ([Claude](https://www.anthropic.com/claude)
  by Anthropic), to holifo's instructions and tested on a working station.

<details>
<summary><b>The projects it grew from</b></summary>

* **[jekhokie](https://github.com/jekhokie/raspberry-noaa-v2)**: raspberry-noaa-v2, the project Raspberry-Downlink is built on.
* **[MihajloPi](https://github.com/MihajloPi/raspberry-noaa-v2)**: the raspberry-noaa-v2 fork it started from. Brought in SatDump
  for live Meteor decoding and support for Airspy, HackRF and SDRplay receivers.
* **[Richard AI4Y](https://www.qrz.com/db/AI4Y)**: Debian 12 (Bookworm) and 64-bit Raspberry Pi OS support, the verification
  tool, the backup/restore and uninstall utilities, and SatDump/predict packages for the Pi.
* **[Dom Robinson](https://github.com/dom-robinson)**: Meteor enhancements in raspberry-noaa-v2.
* **[Nico Rey](https://github.com/reynico/raspberry-noaa)** and **[haslettj](https://www.instructables.com/id/Raspberry-Pi-NOAA-Weather-Satellite-Receiver/)**:
  raspberry-noaa and the original Raspberry Pi weather-satellite receiver guide that started it all.
* **[Silvio I6CBI](https://www.qrz.com/db/I6CBI)**: testing of the SDRplay and MiriSDR receivers.

</details>

<details>
<summary><b>Software it uses</b></summary>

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

</details>

---

<p align="center"><sub>Questions and bug reports: <a href="https://github.com/holifo/raspberry-downlink/issues">GitHub Issues</a>. 73 de holifo.</sub></p>
