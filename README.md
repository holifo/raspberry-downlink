<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/raspberry-downlink-dark.svg">
    <img src="assets/raspberry-downlink-light.svg" alt="Raspberry-Downlink" width="560">
  </picture>
</p>

<h1 align="center">Raspberry-Downlink</h1>

<p align="center">
  <b>Turn a Raspberry Pi and an RTL-SDR into an amateur-satellite ground station.</b><br>
  The ISS's SSTV pictures, APRS and voice, and 23 other amateur satellites: SSTV, APRS, FM repeaters and pictures sent as data.<br>
  Free and open source. Raspberry Pi OS Bookworm or Trixie, 64-bit.
</p>

<p align="center">
  ⭐ <b>Do you like Raspberry-Downlink?</b> <a href="https://github.com/holifo/raspberry-downlink">Give it a star</a>: it costs nothing and helps other people find it.
</p>

<p align="center">
  <a href="https://github.com/holifo/raspberry-downlink/releases/latest"><img src="https://img.shields.io/github/v/release/holifo/raspberry-downlink?label=release&color=2f80ed" alt="Latest release"></a>
  <a href="https://github.com/holifo/raspberry-downlink/actions/workflows/checks.yml"><img src="https://img.shields.io/github/actions/workflow/status/holifo/raspberry-downlink/checks.yml?branch=main&label=checks" alt="Checks"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/holifo/raspberry-downlink?color=5fd38a" alt="Licence GPL-3.0"></a>
  <img src="https://img.shields.io/badge/Raspberry%20Pi%20OS-Bookworm%20%7C%20Trixie-c51a4a?logo=raspberrypi&logoColor=white" alt="Raspberry Pi OS Bookworm or Trixie">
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
  <a href="docs/two_projects.md"><b>With SatWX and AeroLink</b></a>&nbsp;·&nbsp;
  <a href="CHANGELOG.md"><b>Changelog</b></a>&nbsp;·&nbsp;
  <a href="https://github.com/holifo/raspberry-downlink/issues"><b>Issues</b></a>
</p>

<p align="center">
  <a href="docs/webpanel_screenshots.md"><img src="docs/assets/screenshots/home.jpg" alt="The Home page of the web panel" width="720"></a><br>
  <sub>The Home page: station status, the next passes, the newest pictures and the day's map.</sub>
</p>

---

<div align="center">
<table>
  <tr>
    <td align="center" width="33%"><a href="docs/assets/screenshots/live-iss.jpg"><img src="docs/assets/screenshots/live-iss.jpg" width="300" alt="Live ISS pass"></a><br><sub><b>Passes</b>: an ISS pass live, both bands</sub></td>
    <td align="center" width="33%"><a href="docs/assets/screenshots/capture.jpg"><img src="docs/assets/screenshots/capture.jpg" width="300" alt="A capture"></a><br><sub><b>A capture</b>: SSTV pictures, spectrograms and sky track</sub></td>
    <td align="center" width="33%"><a href="docs/assets/screenshots/satellites.jpg"><img src="docs/assets/screenshots/satellites.jpg" width="300" alt="Satellites"></a><br><sub><b>Satellites</b>: live ground-track map</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><a href="docs/assets/screenshots/daily.jpg"><img src="docs/assets/screenshots/daily.jpg" width="300" alt="Daily map"></a><br><sub><b>Daily map</b>: today's passes live, earlier days with their results</sub></td>
    <td align="center" width="33%"><a href="docs/assets/screenshots/iss-aprs.jpg"><img src="docs/assets/screenshots/iss-aprs.jpg" width="300" alt="ISS APRS"></a><br><sub><b>ISS APRS</b>: the stations heard, on a map</sub></td>
    <td align="center" width="33%"><a href="docs/assets/screenshots/captures.jpg"><img src="docs/assets/screenshots/captures.jpg" width="300" alt="Captures"></a><br><sub><b>Captures</b>: 30-day overview and every pass by day</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><a href="docs/assets/screenshots/passes-timeline.jpg"><img src="docs/assets/screenshots/passes-timeline.jpg" width="300" alt="Timeline of the passes"></a><br><sub><b>Timeline</b>: each day as a 24-hour strip</sub></td>
    <td align="center" width="33%"><a href="docs/assets/screenshots/statistics.jpg"><img src="docs/assets/screenshots/statistics.jpg" width="300" alt="Statistics"></a><br><sub><b>Statistics</b>: what each satellite gave</sub></td>
    <td align="center" width="33%"><a href="docs/assets/screenshots/admin-rotator.jpg"><img src="docs/assets/screenshots/admin-rotator.jpg" width="300" alt="Antenna rotator"></a><br><sub><b>Rotator</b>: the antenna follows the passes</sub></td>
  </tr>
</table>
<sub>Screenshots use sample passes. Click one to enlarge; <a href="docs/webpanel_screenshots.md">every view</a>.</sub>
</div>

## Contents

- [What it receives](#what-it-receives) · [What is new](#what-is-new) · [Install](#install) · [With Raspberry-SatWX](#with-raspberry-satwx) · [Quick start](#quick-start)
- [Features](#features) · [Supported receivers](#supported-receivers) · [Update](#update)
- [Files and paths](#files-and-paths) · [Documentation](#documentation) · [Licence](#licence) · [Credits](#credits)

## What it receives

Raspberry-Downlink is built on [raspberry-noaa-v2](https://github.com/jekhokie/raspberry-noaa-v2) and
reworked for the amateur satellites. Until v2.24.0 it recorded the weather satellites too; since the
split (v1.0.0) they are **[Raspberry-SatWX](https://github.com/holifo/raspberry-satwx)**'s, which can
run beside it on the same Pi ([sibling projects](docs/two_projects.md)). A third project,
**[Raspberry-AeroLink](https://github.com/holifo/raspberry-aerolink)**, listens to aircraft data messages.

| Family | Satellites | What you get |
|---|:---:|---|
| **ISS SSTV** | ISS | Slow-scan TV pictures during ARISS events (Robot 36, PD120, PD180, …), decoded by the station's own decoder |
| **ISS APRS** | ISS | The digipeater's packets, live on the Satellites map, and a map and list of the stations per pass |
| **ISS voice** | ISS | The 2 m FM voice and the cross-band repeater, noise-filtered and playable on the pass's page |
| **Amateur SSTV** | UmKA-1, VIZARD-meteo, SakhaCube, UTMN-2, Monitor-3/4, Lobachevsky, QMR-KWT-2, GALAPAGOS, Luca, JAMX01, SONATE-2, IO-86 | SSTV pictures |
| **Pictures as data** | Luca, Geoscan-2/4/5, 239Alferov, HADES-SA, AO-123 and the Space-π cubesats | Pictures sent as packets (USP, Geoscan, GENESIS, SSDV) |
| **APRS and FM** | NO-44, SONATE-2, IO-86, SO-50, PO-101, AO-123, SO-131, QMR-KWT-2 | APRS stations on a map, FM repeater voice |

Every pass records all of the satellite's downlinks, on 2 m and 70 cm at once when each band has
its own RTL-SDR, and keeps a whole-band spectrogram per band, a sky track and an elevation/azimuth
graph, also when it gave nothing.

> [!WARNING]
> **Use at your own risk.** This code has not had a security review. It is a hobby project, much of it
> written with the help of AI and tested on one working station. Don't expose the web panel to the
> internet without HTTPS ([how](docs/tls_webserver.md)) and a strong admin password, and keep the Pi's
> other services in mind.

## What is new

<details open>
<summary><b>1.30: the station at a glance, and links to the running pass</b></summary>

- A small "Admin" link at the foot of every page opens the admin panel, behind its sign-in as before.
- The admin panel starts with the station's state in colour: receivers, results of the last 24 hours, disk space, next pass, and what needs a look.
- "Recording now" opens the running pass, and Raspberry-SatWX's too when both record on the same computer.

</details>
<details>
<summary><b>1.29: Morse from the satellites</b></summary>

- Some satellites send their callsign and a few readings in Morse: the text is on the pass's page.
- "Decode again" reads it from kept recordings too.
- 1.29.1: decoding no longer hangs when gr-satellites doesn't know the satellite.

</details>
<details>
<summary><b>1.28: more packets from the picture data satellites</b></summary>

- The packets of Geoscan, 239Alferov, AO-123 and the USP satellites are found after the pass and decoded again around their real frequency.
- In simulations most packets off their frequency now decode, where few or none did.
- "Decode again" does it for kept recordings too.

</details>
<details>
<summary><b>1.27: the signal found after the pass, better SSTV pictures</b></summary>

- After a pass the station finds where the signal really was and decodes the SSTV again around it.
- Every channel has its own picture with the Doppler removed, and the signal found is framed ([how](docs/iss_sstv.md#spectrograms)).
- SSTV pictures start at their first line, without the green edge and with far fewer white streaks.
- "Decode again" makes the pictures of kept recordings better too.

</details>
<details>
<summary><b>1.26: Airspy and MiriSDR receivers</b></summary>

- An Airspy R2 or Mini, or a MiriSDR, records the satellites, on its own or beside RTL-SDRs ([how](docs/airspy_mirisdr.md)).
- Plug it in and run the install: nothing to set.
- Not yet tried on a real one: tell us how yours does.

</details>
<details>
<summary><b>1.25: SDRplay receivers</b></summary>

- 1.25.1: the ISS gets its passes also when CelesTrak can't be reached and the first backup sends an orbit from the future.
- An SDRplay RSP records the satellites, on its own or beside RTL-SDRs ([how](docs/sdrplay.md)).
- It can be the same one Raspberry-SatWX uses: the Meteor passes come first, the amateur ones fill the time between.
- Not yet tried on a real SDRplay: tell us how yours does.

</details>
<details>
<summary><b>1.24: five colour themes, one for OLED screens</b></summary>

- The palette button at the top of every page: Solarized Light, Nord, Dracula, Gruvbox, and Neon on true black for OLED.
- Light, Dark and "As the device" are still there. Each browser keeps its own choice.

</details>
<details>
<summary><b>1.23: easier to read, on every screen and in every language</b></summary>

- About a hundred texts that had fallen back to English are translated again in all eight languages.
- Small text, links and buttons have more contrast, in the light and the dark look.
- Nothing runs off a phone's or a tablet's screen any more, in the Admin pages too.

</details>
<details>
<summary><b>1.22: find what disturbs your reception</b></summary>

- Admin > Interference: a live number (and a tone) on your phone falls when you unplug the thing that disturbs the band.
- The Home page warns when a steady signal covers a satellite's frequency.
- The site no longer needs other sites for its look, icons and maps.

</details>
<details>
<summary><b>1.21: APRS through local interference</b></summary>

- Steady lines from a power supply near the antenna are taken out of the APRS channels, so weak packets decode again.
- The station works on systems with a decimal comma (Czech, German, French and others).
- A wrong address or a deleted capture shows a proper "Page not found".

</details>
<details>
<summary><b>1.20: decode a pass again from its page</b></summary>

- Signed in as the admin, a capture's page has a "Decode again" button: it runs the pass's saved
  recordings through the decoders again and updates the site.
- ISS recordings keep up on slower computers again: since 1.19 some lost part of the signal (1.20.1).

</details>

<details>
<summary><b>1.19: weak SSTV pictures</b></summary>

- SSTV pictures that were lost in the noise are now found by their line rhythm.
- SSTV is recorded with less noise: its channel follows the satellite's Doppler shift and is narrower.

</details>

<details>
<summary><b>1.18: the rotator follows both passes</b></summary>

- The install works where sudo asks for a password, as on a Debian PC (1.18.2).
- The ISS's holiday SSTV event (31/12/2026 to 08/01/2027) on the Home and About tabs (1.18.1).
- Two passes in a row that share less than a minute both get the antenna rotator: it follows the first
  to its end, then turns to the second. Longer overlaps still go to the higher pass.

</details>

<details>
<summary><b>1.17: choose the satellites that turn the rotator</b></summary>

- A list of satellites that use the rotator; the others record without turning it.
- A Pi that was off overnight waits for the right time before it schedules, so the last day of the
  schedule is no longer missing.
- The user guide, the other docs and their screenshots brought up to date.

</details>

<details>
<summary><b>1.16: an antenna rotator</b></summary>

- With a rotator (any one Hamlib drives) the antenna turns to every pass, follows the satellite and parks.
- One rotator can be shared with Raspberry-SatWX, on one computer or two: the higher pass gets it, and both do when they share less than a minute.
- Admin > Rotator moves it by hand; the Passes page shows where it points during a pass.

</details>

<details>
<summary><b>1.15: still on the air?</b></summary>

- Once a week the station asks SatNOGS DB whether your satellites and their downlinks are still active,
  and the Home tab tells you when one has re-entered or gone quiet.

</details>

<details>
<summary><b>1.14: one command updates everything</b></summary>

- `station-update` updates Raspberry-Downlink, Raspberry-SatWX and Raspberry-AeroLink on the computer.
- The live panel, stuck at "Waiting for the receiver" since 1.12, works again.

</details>

<details>
<summary><b>1.13: works better beside Raspberry-AeroLink</b></summary>

- Raspberry-AeroLink keeps listening through the passes that don't need its RTL-SDR.
- The pages name your machine (a Raspberry Pi, a BRIX, a PC, …).

</details>

<details>
<summary><b>1.12: every satellite alike</b></summary>

- Every satellite, the ISS too, has its own colour, the same on every page, map and picture.
- Captures filters by satellite; the legends and day summaries list each satellite.
- The Satellites page picks from one list of all satellites.

</details>

<details>
<summary><b>1.11: likes</b></summary>

- Viewers can like the pictures, once per browser; the Statistics page shows the most liked.

</details>

<details>
<summary><b>1.10: a timeline of the passes</b></summary>

- The Passes page can show each day as a 24-hour strip with night and day shaded and every pass
  as a bar at its time, as high as it climbs.

</details>

<details>
<summary><b>1.9: the station learns from its passes</b></summary>

- Each RTL-SDR's frequency error is measured on the passes and corrected on the next ones.
- A recording that stops early says why and records the rest of the pass.
- Of two overlapping passes, the one more likely to decode stays.
- A public **Statistics** page; decoded data frames can be shared with the SatNOGS DB.

</details>

<details>
<summary><b>1.8: decode a data pass again</b></summary>

- The raw signal of the passes of the satellites that send pictures and telemetry as data (Geoscan,
  USP, SSDV) is kept for the newest passes, and `scripts/redecode_digital.sh` decodes one again,
  e.g. after a gain change.

</details>

<details>
<summary><b>1.7: the antenna in 3D</b></summary>

- About > Antennas shows the calculated antenna as a 3D model with its radiation pattern around it,
  and a true-size view of the feed point: where the centre conductor, the braid and the phasing
  line go.
- Matching to 50 Ω with the SWR, a coax type picker, the hardware to buy beside the cut list, and a
  wide view.

</details>

<details>
<summary><b>1.6: the Daily map is a live map</b></summary>

- Today's passes on a zoomable map around the station, those to come too; a satellite in range
  moves along its track with its reception area.
- Back through earlier days with the arrows, the date box or the strip of days: each pass with its
  result, APRS stations and pictures.

</details>

<details>
<summary><b>1.5: one list of satellites, one RTL-SDR per band</b></summary>

- The ISS is a satellite like the others: one `satellites` list, no ISS switch, no event dates, no
  ISS frequency settings. Every pass records all the satellite's downlinks (the ISS: APRS, SSTV,
  voice and the repeater).
- An RTL-SDR per band: `sdr_70cm_device` and `sdr_2m_device` (Admin > Settings lists the dongles by
  serial), and `sat_sdrs` for a satellite of its own. Satellites on both bands record both at once.
- Overlapping passes on one dongle: the higher one stays, for every satellite.
- The install moves the old settings over by itself (`scripts/satellite.sh` replaces `ham_sat.sh`,
  `switch.sh` and `iss_event.sh`).

</details>

<details>
<summary><b>1.4: dongles by serial number</b></summary>

- Admin > Settings picks the amateur dongle, and the 2 m satellites' dongle, from a list of the
  Pi's RTL-SDRs by serial number.

</details>

<details>
<summary><b>1.3: a clean-up after the split</b></summary>

- One switch for the ISS, Admin > Reception and Settings without the Meteors, RTL-SDR drivers only,
  and the weather leftovers gone from the pages, the install and the docs.
- 1.3.1: the Captures page's styling, lost in 1.3.0, is back.

</details>

<details>
<summary><b>1.2: no more SatDump</b></summary>

- Raspberry-Downlink no longer installs SatDump: the maps' coastline comes with the project, and a
  new install is about 130 MB smaller. Raspberry-SatWX keeps SatDump on a Pi that runs both.

</details>

<details>
<summary><b>1.1: telemetry from the picture satellites</b></summary>

- The Space-π (USP) and Geoscan cubesats' housekeeping telemetry (power, temperatures, radio) is
  decoded from the same data channel as their pictures and shown as tables on the pass's page.
- The upgrade from 2.x no longer stops at step 4, and it can use the public Raspberry-SatWX
  repository when the private one can't be cloned.

</details>

<details>
<summary><b>1.0: amateur satellites only (the split)</b></summary>

- The weather satellites (Meteor LRPT, the geostationary dish) moved to their own project,
  **[Raspberry-SatWX](https://github.com/holifo/raspberry-satwx)**; Raspberry-Downlink keeps the ISS
  and the other amateur satellites, with every page and tool they had. Its releases start again at
  1.0.0, tagged `sep-1.0.0` (the old v1.x tags still name the releases before 2.0).
- Updating a station that recorded Meteor or a dish installs Raspberry-SatWX beside it and moves the
  weather captures, recordings and settings there. Both share the RTL-SDRs on one Pi, or run on
  their own Pis ([two projects](docs/two_projects.md)).
- The 2 m satellites can still borrow Raspberry-SatWX's Meteor dongle and antenna (`sdr_2m_device: meteor`);
  Meteor passes come first.

</details>

<details>
<summary><b>Before the split (2.x)</b></summary>

Raspberry-Downlink 2.x recorded the Meteors, a geostationary dish and the amateur satellites
together; see the [changelog](CHANGELOG.md) for every release.

</details>

## Install

| What | You need | How |
|---|---|---|
| **Computer** | Raspberry Pi 4 or 5, or a 64-bit Debian PC | Raspberry Pi OS **Bookworm** or **Trixie**, 64-bit ([Trixie](docs/trixie.md)) |
| **Receiver** | An RTL-SDR, best two (one for 70 cm, one for 2 m), or an [SDRplay](docs/sdrplay.md), [Airspy or MiriSDR](docs/airspy_mirisdr.md) | The install builds the RTL-SDR Blog drivers ([two RTL-SDRs](docs/two_rtlsdrs.md)) |
| **Antenna** | A 2 m / 70 cm satellite antenna (a turnstile, QFH, eggbeater or a small Yagi) | The About > Antennas tab calculates one and prints a build sheet ([hardware](docs/hardware.md)) |

```bash
sudo apt install git -y
cd ~ && git clone https://github.com/holifo/raspberry-downlink raspberry-downlink
cd raspberry-downlink
./install_and_upgrade.sh
```

> [!IMPORTANT]
> The folder must be `~/raspberry-downlink`.

A first install asks about your station: name, location (latitude, longitude, altitude), SD card or
SSD, web panel port, admin login, and optionally a Discord webhook, HTTPS (DuckDNS) and a Cloudflare
Tunnel. Enter keeps the value shown. It records the ISS until you pick more satellites. The answers are saved in
`config/settings.local.yml` (not in git), which overrides `config/settings.yml`. The install then
checks the system, runs Ansible, sets up the web panel, schedules the passes and prints the web
panel's address.

> [!NOTE]
> **On a Pi that does other jobs too:** the web panel uses nginx's `default` site. If your Pi already
> serves its own site there, the install shows it and asks before replacing it (it keeps a copy as
> `default.before-raspberry-downlink-<date>`); answer no and nothing is changed. A Pi that already
> keeps its clock with chrony or openntpd keeps it. Everything the install removes, replaces or adds
> is listed in [what the install changes](docs/install_changes.md).

> [!NOTE]
> **Updating a station from before the split** (2.x) that records Meteor or a dish: the install offers
> to set up Raspberry-SatWX beside it and moves the weather part there ([two projects](docs/two_projects.md)).
> A raspberry-noaa-v2 station moves to [Raspberry-SatWX](https://github.com/holifo/raspberry-satwx).

## With Raspberry-SatWX

[Raspberry-SatWX](https://github.com/holifo/raspberry-satwx) records the weather satellites (Meteor
LRPT, a geostationary dish). Install both on one Pi, or each on its own:

```bash
cd ~ && git clone https://github.com/holifo/raspberry-satwx raspberry-satwx
cd raspberry-satwx && ./install_and_upgrade.sh
```

Each keeps its own folder, settings, pictures, web panel (Raspberry-SatWX on port 8080 when this one
has 80) and passes; they share the RTL-SDRs and never record on the same one at once. See
[two projects](docs/two_projects.md).

### Aircraft messages: Raspberry-AeroLink

[Raspberry-AeroLink](https://github.com/holifo/raspberry-aerolink) shows the data messages airliners send
near 137 MHz (VDL Mode 2), and classic ACARS with a second RTL-SDR: the flights heard, their messages in
plain words, a map and statistics. It can use the 2 m RTL-SDR and antenna of this station between the passes, or its own:

```bash
cd ~ && git clone https://github.com/holifo/raspberry-aerolink && cd raspberry-aerolink && ./install_and_upgrade.sh
```

## Quick start

1. Install as above and open the address the install prints. The ISS is recorded from the start; add
   other satellites in **Admin > Settings > Satellites** (or with `./scripts/satellite.sh NO-44`).
2. **Home** shows the next pass with a countdown; **Passes** lists the coming days.
3. When a pass starts, **Passes** shows it live: the band, the channel with the Doppler track, APRS
   stations as they come in and the SSTV picture so far.
4. A few minutes after it ends, its pictures, stations and voice are on **Captures**, and the day on **Daily map**.

> [!TIP]
> Nothing decoded? The pass's spectrogram and **Admin > Reception** tell you whether the signal
> reached the station, and [troubleshooting](docs/troubleshooting.md) goes through the usual causes.

## Features

**Recording and decoding**
- Schedules the ISS's passes and those of the amateur satellites you pick with `at`, from CelesTrak orbits (backups: the TLE API, AMSAT, the SatNOGS DB).
- Records the whole band around each satellite with `rtl_sdr` and demodulates its channels on the way, with the Doppler shift followed: SSTV (own decoder for Robot 36 and the PD modes, plus the `sstv` package), APRS (Dire Wolf), FM voice and repeaters (noise-filtered), pictures sent as data (GENESIS, SSDV, USP, Geoscan).
- With an RTL-SDR per band, a satellite that sends on both (the ISS, SONATE-2, IO-86) records 70 cm and 2 m at once.
- Turns an antenna rotator (any one Hamlib drives) through the passes, for every satellite or the ones you list, and can share it with Raspberry-SatWX ([how](docs/rotator.md)).
- Checks weekly with the SatNOGS DB whether your satellites are still on the air.
- Learns each RTL-SDR's frequency correction from the passes, picks up a recording that stopped early, and of two overlapping passes keeps the one more likely to decode.
- Optionally shares decoded data frames with the SatNOGS DB.

**The web panel** (nine languages: English, Deutsch, Français, Italiano, Español, Ελληνικά, 中文, हिन्दी, العربية; light or dark)
- **Home:** status, the next passes, the best pass of the day, the newest pictures and the day's map, sun and moon, SSTV events, and, if you switch it on, the space weather (Kp index).
- **Passes:** passes by day with frequency, receiver and gain, as a list or a 24-hour timeline, and a live panel while a pass is recorded (spectra, Doppler, APRS list, SSTV picture, a live map).
- **Captures:** a 30-day overview and every pass by day, filtered by satellite or kind, with a zoomable image viewer, APRS station maps, playable voice and likes from your viewers.
- **Daily map:** a live map of today's passes (the satellites move while in range), and every earlier day with what each pass gave: tap a pass for its details.
- **Statistics:** each satellite's record over 7, 30 or 90 days (passes recorded, decoded, what they gave) and the most liked pictures.
- **Satellites:** a live ground-track map of every satellite the station records, APRS stations live, details and the coming passes.
- **About:** the station and its version, the ISS and its SSTV events, an **Antennas** tab with calculators for ten antennas (3D model, drawing, cut list, printable build sheet, coax connection, gain pattern, feed line and front end), the changes and the sources.
- **Phone app:** install the panel on a phone's home screen, with notifications before a pass and for new pictures (HTTPS).

**The Admin panel** (`/admin/passes`, behind a sign-in)
- **Passes** and **Captures** to delete, and **Settings**: every station setting, in tabs by section ([how](docs/admin_settings.md)).
- **Band scan:** a waterfall and spectrum of four bands or a range you set ([how](docs/band_scan.md)).
- **Interference meter:** watch the number on your phone while you unplug things, until it falls ([how](docs/interference.md)).
- **Reception:** a self-test of each RTL-SDR, a gain sweep that suggests each receiver's gain ([gain](docs/gain.md)), each RTL-SDR's frequency correction and the recordings that ended early.
- **Rotator** (when one is set up): where the antenna points, buttons to point, park and stop it, and the passes it will follow.
- **Analytics:** page views per day and hour, pages, countries on a world map, counted on the Pi.
- **Security:** wrong sign-ins and banned addresses. **Live log:** CPU, temperature, memory, SDR, disk and the station log, live.

**Looking after itself**
- Optional Discord posts for each pass and alerts when the station needs a look ([how](docs/discord.md)).
- A nightly backup to a USB stick or share with a one-command restore ([how](docs/backups.md)).
- The oldest captures deleted when the disk fills up ([pruning](docs/pruning.md)), a daily update check, an optional maintenance reboot.
- Free HTTPS with a Let's Encrypt certificate through DuckDNS ([how](docs/tls_webserver.md)).
- A Cloudflare Tunnel to reach the panel without showing the station's IP address ([how](docs/cloudflare_tunnel.md)).

<details>
<summary><b>The satellites in detail</b></summary>

- **One list:** the `satellites` setting names what is recorded, the ISS like the others
  (`scripts/satellite.sh`, or Admin > Settings). See [satellites](docs/ham_sats.md).
- **Every downlink, every pass:** SSTV pictures (the decoder finds the mode itself and copes with
  weak, drifting signals), APRS stations (Dire Wolf), FM voice and repeaters (only the stretches
  with a signal kept, noise-filtered), pictures and telemetry sent as data. The ISS: APRS 437.825 /
  145.825, SSTV 437.550 / 145.800 during ARISS events, voice 145.800, repeater 437.800
  ([ISS](docs/iss_sstv.md)).
- **One RTL-SDR per band:** `sdr_70cm_device` and `sdr_2m_device`; satellites on both bands (the
  ISS, SONATE-2, IO-86) record both at once. One RTL-SDR records the main band of every pass in
  turn. The 2 m band can borrow Raspberry-SatWX's Meteor antenna on the same Pi (`meteor`).
- **Gain** per receiver (`sdr_gains`) or per satellite or band (`sat_gains`) ([gain](docs/gain.md)).

</details>

## Supported receivers

| Receiver | Amateur satellites | Notes |
|---|:---:|---|
| RTL-SDR (Blog V3/V4, Nooelec and others) | ✅ | The install builds the RTL-SDR Blog drivers; two dongles are told apart by serial |
| SDRplay RSP1, RSP1A, RSP1B, RSP2, RSPduo, RSPdx, RSPdx-R2 | 🧪 | New in 1.25, not yet tried on a real one. Needs SDRplay's API, which the install sets up ([how](docs/sdrplay.md)) |
| Airspy R2, Airspy Mini, MiriSDR (MSi2500) | 🧪 | New in 1.26, not yet tried on a real one. The install sets them up when they are plugged in ([how](docs/airspy_mirisdr.md)) |
| Airspy, HackRF, MiriSDR | ❌ | Not for amateur recordings; [Raspberry-SatWX](https://github.com/holifo/raspberry-satwx) uses them for the weather satellites |

✅ works · 🧪 new, reports welcome · ❌ not used here. More in [two RTL-SDRs](docs/two_rtlsdrs.md) and [hardware](docs/hardware.md).

## Update

One command updates every Raspberry project on the computer (Raspberry-Downlink, Raspberry-SatWX,
Raspberry-AeroLink):

```bash
station-update
```

It installs only what is new, waits for a pass that is being recorded and never reboots;
`station-update --check` only says what is new. The command comes with this version: to get it, update
once with

```bash
cd ~/raspberry-downlink && git pull && ./install_and_upgrade.sh
```

An upgrade shows the station's settings and asks whether to keep them; answer `n` to go through
the questions again. Questions added in a newer version are asked once. With `-y` it keeps them
without asking. About > Station and the footer say when an update is out.

## Files and paths

| What | Where |
|---|---|
| Code, database, settings | `~/raspberry-downlink` (`config/settings.yml`, your answers in `config/settings.local.yml`, `db/panel.db`) |
| Shell settings made by the install | `~/.raspberry-downlink.conf` |
| Log | `/var/log/raspberry-downlink/output.log` |
| Images / recordings | by satellite and day: `/srv/images/amateur/<SAT>/<date>/…`, `/srv/audio/amateur/<SAT>` ([folders](docs/folders.md)) |
| Web panel | `/var/www/wx-new` |

## Documentation

| Topic | Pages |
|---|---|
| **Start here** | [User guide](docs/USER_GUIDE.md) · [the sibling projects](docs/two_projects.md) · [troubleshooting](docs/troubleshooting.md) · [screenshots](docs/webpanel_screenshots.md) · [changelog](CHANGELOG.md) |
| **Station** | [hardware](docs/hardware.md) · [two RTL-SDRs](docs/two_rtlsdrs.md) · [SDRplay](docs/sdrplay.md) · [Airspy and MiriSDR](docs/airspy_mirisdr.md) · [antenna rotator](docs/rotator.md) · [gain](docs/gain.md) · [Trixie](docs/trixie.md) · [what the install changes](docs/install_changes.md) · [where the files are](docs/folders.md) |
| **Satellites** | [satellites](docs/ham_sats.md) · [the ISS](docs/iss_sstv.md) |
| **Web panel** | [Admin settings](docs/admin_settings.md) · [band scan](docs/band_scan.md) · [finding interference](docs/interference.md) · [posting to Discord](docs/discord.md) |
| **Upkeep** | [backups](docs/backups.md) · [pruning](docs/pruning.md) · [HTTPS](docs/tls_webserver.md) · [Cloudflare Tunnel](docs/cloudflare_tunnel.md) |

## Licence

GPL-3.0, as the project it is based on. See [LICENSE](LICENSE).

## Credits

* **holifo (SV5QNF)**: Raspberry-Downlink (Raspberry-LRPT until v1.55 of the first numbering), the rework of raspberry-noaa-v2 for the amateur satellites (and, until the split, METEOR LRPT). Much of the code,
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

* **[Natural Earth](https://www.naturalearthdata.com/)** (public domain): the coastline on the APRS and daily maps.
* **Backup orbit (TLE) sources** when CelesTrak can't be reached, tried in this order: the
  **[TLE API](https://tle.ivanstanojevic.me)** (in NASA's API catalogue), **[AMSAT](https://www.amsat.org/keplerian-elements-res)**'s
  daily file, and the **[SatNOGS DB](https://db.satnogs.org)** (Libre Space Foundation).
* **[predict](https://github.com/kd2bd/predict)** by John Magliacane, KD2BD: pass predictions.
* **[RTL-SDR Blog drivers](https://github.com/rtlsdrblog/rtl-sdr-blog)**: the RTL-SDR driver the install builds.
* **[d3](https://d3js.org)** and **[satellite.js](https://github.com/shashwatak/satellite-js)**: the live map on the Satellites page.
* **[sstv](https://github.com/colaclanth/sstv)**: SSTV decoding (besides the station's own decoder).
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
