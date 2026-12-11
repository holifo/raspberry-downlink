# Raspberry-Downlink · User guide

A guide to running the station day to day: what it does on its own, what each page of the web
panel shows, the commands you will use, the settings worth knowing, and what to do when something
goes wrong. For installing, see the [README](../README.md). The weather satellites (Meteor, a
geostationary dish) are [Raspberry-SatWX](https://github.com/holifo/raspberry-satwx)'s since the
split (v1.0.0); both can run on one Pi ([two projects](two_projects.md)).

- [How the station works](#how-the-station-works)
- [The web panel](#the-web-panel)
- [The ISS and the other amateur satellites](#the-iss-and-the-other-amateur-satellites)
- [Backups, alerts and a full disk](#backups-alerts-and-a-full-disk)
- [Posting to Discord](#posting-to-discord)
- [Commands](#commands)
- [Settings worth knowing](#settings-worth-knowing)
- [Troubleshooting](#troubleshooting)
- [Files and paths](#files-and-paths)

---

## How the station works

Everything runs by itself. Once a day the station downloads fresh orbits and schedules the passes
of the ISS (with `iss_sstv` on) and of the amateur satellites you picked (`ham_sats`); each pass is
then recorded, decoded and published without anyone touching it.

```mermaid
flowchart LR
    A[CelesTrak, else backups<br/>orbits, daily 00:01] --> B[schedule.sh<br/>passes above 20°]
    B -->|at jobs| C[receive_iss.sh<br/>rtl_sdr, whole band]
    C --> D[iq_fm.py<br/>channels, Doppler followed]
    D --> E[SSTV · APRS · voice ·<br/>pictures as data]
    E --> W[Web panel]
    C --> S[Spectrogram<br/>every pass]
    S --> W
```

| Piece | What it does |
|---|---|
| **Orbits** | `schedule.sh` downloads the satellites' orbits (TLEs) from CelesTrak every night; if CelesTrak can't be reached, from the backups in this order: the TLE API (tle.ivanstanojevic.me), AMSAT's daily file, the SatNOGS DB. If every source fails, it keeps the previous ones. |
| **Scheduling** | Every pass above `iss_sstv_min_elevation` (20°) for the next 7 days, as `at` jobs. Overlapping passes on one RTL-SDR: the ISS first, then the higher one. |
| **Recording** | `rtl_sdr` records 2.38 MHz around the satellite; `iq_fm.py` demodulates its channels on the way, following the Doppler shift. Without `rtl_sdr` or scipy, `rtl_fm` records the one channel. |
| **Decoding** | SSTV (the station's own decoder for Robot 36 and the PD modes, plus the `sstv` package), APRS (Dire Wolf), FM voice and repeaters (noise-filtered), pictures sent as data (GENESIS, SSDV, USP, Geoscan). |
| **Every pass** | A whole-band spectrogram, the channel with the Doppler removed, a sky track and an elevation/azimuth graph; a pass with nothing decoded keeps them too. |
| **Web panel** | nginx + PHP on the Pi; public at the station's address. |

## The web panel

| Page | Address | What it shows |
|---|---|---|
| **Home** | `/` or `/home` | Station status (receivers, temperature, disk; red while recording, with a link to the live view), the next pass with a countdown and the five after it, the best pass of the next 24 hours, the newest pictures and today's daily map, today's passes decoded, sunrise, sunset and the moon, the space weather (NOAA SWPC's Kp index, with `space_weather: true`), and notes: station alerts, an update, ARISS or amateur SSTV events in the next 30 days. At the bottom, **Phone app**: install the panel on your phone's home screen and turn on notifications (needs HTTPS) |
| **Passes** | `/passes` | Station bar (name, grid square, Recording / Waiting), next pass countdown, the live panel while recording, passes grouped by day with frequency, mode, receiver and gain |
| **Captures** | `/captures` | The last 30 days (passes, SSTV pictures, APRS stations, voice; a chart with one mark per pass), then the passes by day with filters (ISS, other satellites, SSTV, APRS, voice, nothing decoded) |
| **One capture** | click a card | Pass details, the pictures (zoomable viewer), the APRS map, stations and packets, the voice to play, spectrograms, graphs and the recording |
| **Daily map** | `/daily` | A day's tracks, the APRS stations heard and the SSTV pictures on one map |
| **Satellites** | `/satellite` | Live map of the satellites the station records (APRS stations live), the selected one's details, the coming passes |
| **Live log** | `/log` | CPU, temperature, memory, the RTL-SDRs and what each records, disks, next pass, and the station log live; after signing in to Admin (or `live_log_public`), from the Admin tabs |
| **About** | `/about` | The installed version and the daily update check, credits, a photo of your station if you add one (`./scripts/station_photo.sh`); tabs: Station, ISS (orbit, frequencies, the year's ARISS SSTV events), Antennas (calculators and build sheets), Changes and Sources |
| **Admin** | `/admin/passes` (type it) | Delete passes and captures, the ISS switch, **Settings** (every station setting, in tabs; [how](admin_settings.md)), **Band scan** ([how](band_scan.md)), **Reception** (a self-test of each RTL-SDR and a gain sweep; [gain](gain.md)), **Security** (wrong sign-ins, bans) and **Analytics** (page views, countries); needs the admin password, asked on a sign-in page. Use it over HTTPS ([HTTPS](tls_webserver.md)) |

**On every page:** the language menu (flag, top right: English, Deutsch, Français, Italiano,
Español, Ελληνικά, 中文, हिन्दी, العربية), the moon / sun button for dark mode, and the UTC and local
clocks. The browser remembers your language and theme. The top menu has an icon for each page; on
a phone it shows only the icons (hold or hover for the name). The footer shows the station's
version, linked to the project on GitHub, and says "vX available" when an update is out.

**Passes page**

- **Each pass** shows, under its times, the frequency and mode it records (e.g. 437.825 APRS) and
  the RTL-SDR it uses (#index and model; an amber chip means it borrows Raspberry-SatWX's Meteor
  dongle, so a Meteor pass comes first).
- **Tap a finished pass** that was captured to open its capture page; **tap any other pass** to
  open it on the Satellites tab with its track drawn and a **Pass details** box (every frequency
  it records, the decoders, receiver, gain, the largest Doppler shift to expect).
- **Live panel** (while a pass is recorded): the whole band and the satellite's channel with its
  Doppler track, the signal level, the APRS stations as they come in or the SSTV picture being
  received, and a live map of the pass. An ISS pass recorded on both bands shows the 2 m band too.

**Satellites page**

- **Map:** the buttons on the map: **+ / −** zoom around the station, the **target** shows the
  whole world, the **pin** zooms to the station's reception area, and the last one is **full
  screen**. Double-click zooms in; Ctrl + wheel zooms with a mouse; pinch on a phone.
- **While a satellite is in range** a panel next to it shows how far through the pass it is,
  its elevation and the time left.
- **Details** of the selected satellite (M2 3 / M2 4 tabs, or the pass you tapped): position,
  altitude, speed, direction and elevation from the station, distance, sunlight or shadow, the
  current or next pass, and its orbit (number, period, inclination, height, IDs, downlink, age of
  the orbit data).
- **Coming passes:** tap one to draw its track with its AOS and LOS times.

Tap any picture to open the viewer: zoom with the buttons, the wheel or a pinch, move with a drag,
and step through the pass's pictures with the arrows.

## The ISS and the other amateur satellites

During ARISS events (a few times a year) the ISS sends slow-scan TV pictures: in 2026 on
437.550 MHz FM in Robot 36, before that on 145.800 MHz FM in PD120. `iss_sstv_frequency` sets
which one is recorded (437.550 by default); the decoder finds the mode itself.
The station records the ISS's passes above 20° and decodes the pictures (`scripts/receive_iss.sh`);
the RTL-SDR is chosen with `iss_sdr_device` (empty = automatic). It is off by default:
turn it on with the switch on Admin > Passes or `scripts/switch.sh iss on` (`iss_sstv`). It needs
an RTL-SDR; a pass where nothing was decoded keeps its spectrogram.

- **Where to see them:** violet **ISS** cards on the Captures page (filter chip **ISS**), each with
  its pictures (`SSTV 1`, `SSTV 2`, …), the sky track and the recording (`.wav`). ISS passes are in
  the pass list in violet, and the Satellites tab shows the ISS on the map with its own tab.
- **Between events, APRS** (`iss_aprs`, on by default): outside the `iss_sstv_dates` window (or on
  every pass when it is empty) the pass is recorded on the APRS frequency (437.825 MHz) instead and Dire Wolf decodes the
  APRS packets the ISS relays. The stations heard show live on the Satellites map while the pass is
  recorded, and the capture has a map of them, a station list and the packets.
- **For an SSTV event:** `./scripts/iss_event.sh 2026-12-01 2026-12-04 70cm` (first and last
  day; `2m` for 145.800 MHz). After the last day the ISS goes back to APRS by itself;
  `./scripts/iss_event.sh` shows what it records now. With `iss_aprs: false` only the event's
  days are recorded (or every pass, for SSTV, when no event is set).
- **Voice** (`iss_voice`): with a second RTL-SDR, every ISS pass also records the ISS's FM voice
  (145.800 MHz). Only the stretches with someone talking are kept, noise-filtered; the pass's page
  plays them, with a switch to hear them unfiltered. The cross-band repeater (437.800 MHz, radio
  amateurs talking through the ISS) is taken from the Amateur dongle's whole-band recording too
  (`iss_repeater_frequency`). Turn it on in Admin > Settings ("ISS voice").
- **Turn it off:** `./scripts/switch.sh iss off`, or the switch on Admin > Passes.

More in [ISS SSTV](iss_sstv.md).

**Other amateur satellites** (`ham_sats`, none by default): over twenty satellites that send SSTV
pictures (mostly 70 cm, Robot 36, during announced events), pictures as data (SSDV, USP, Geoscan;
the USP/Geoscan decoders need `ham_digital`, which installs GNU Radio), carry an APRS digipeater
(NO-44, SONATE-2) or an FM voice repeater (SO-50, AO-123, PO-101) record the same way on the Amateur dongle (the 2 m ones on Raspberry-SatWX's Meteor dongle and
antenna with `sdr_2m: meteor`, when it runs on the same Pi), in pink on the site. `./scripts/ham_sat.sh list` shows
them, `./scripts/ham_sat.sh NO-44` records every pass of one,
`./scripts/ham_sat.sh UMKA-1 2026-12-05 2026-12-08` an event's days, `--off NAME` stops one. More
in [other amateur satellites](ham_sats.md).

## Backups, alerts and a full disk

- **Backups** (v2.17.0): set `backup_dir` to a mounted USB stick or share and the station backs up
  its database, settings and recent pictures every night; `scripts/restore.sh FILE` puts one back
  ([how](backups.md)).
- **Alerts:** every 10 minutes `scripts/alerts.sh` looks for trouble (failing passes, a missing
  receiver, a full disk, heat, under-voltage, old orbits, the HTTPS certificate). The Home tab shows
  it; with a Discord webhook it is posted too ([how](discord.md#alerts)).
- **Full disk:** with `prune_disk_percent` (default 90) the oldest captures are deleted hourly
  whenever the image disk is fuller than that ([how](pruning.md)).

## Posting to Discord

The station can post every pass that made pictures (SSTV, pictures sent as data) or heard APRS stations to a Discord channel. It is off until you give it
a webhook.

```mermaid
flowchart LR
    P[Pass decoded] --> D[Capture saved<br/>on the site]
    D --> M[Message:<br/>satellite, time, elevation,<br/>direction, link]
    D --> I[Pictures or APRS map<br/>+ sky track]
    M --> W((Discord<br/>webhook))
    I --> W
    W --> C[Your channel]
```

**Turn it on**

1. In Discord: open the channel, then **Edit Channel → Integrations → Webhooks → New Webhook →
   Copy Webhook URL**.
2. On the Pi: `cd ~/raspberry-downlink && ./install_and_upgrade.sh`. An upgrade asks the Discord
   question once; later, answer `n` to "Keep these settings?" to reach it. Paste the URL, then give
   the web panel's address as seen from the internet (for the link in each post) or `-` for none.
3. Check it: `./scripts/push_discord.sh --test` posts a test message.

**What gets posted:** one message per pass, after the capture is on the site:

- satellite, local and UTC time, maximum elevation, direction, length
- station name and a link to the capture's page
- the pictures: `discord_images` (default 2), SSTV first, then pictures sent as data; an APRS pass
  posts its map of the stations heard
- the sky track (`discord_sky_track`)

Images over Discord's 10 MB limit are sent smaller. Only new passes are posted by themselves.

**Post earlier captures:** `./scripts/discord_post.sh -l` lists the newest 20 with their numbers.
Then post some with `./scripts/discord_post.sh 123 124`, the newest few with `--last 3`, or a whole
day with `--today` or `--day 2026-11-14`. It asks before posting (`-y` doesn't).

**Keep the webhook private:** anyone who has it can post in your channel. The install keeps it in
`config/settings.local.yml` (not in git); the log never shows it. If it leaks, delete the webhook in
Discord and make a new one.

**Turn it off:** run the install, answer `n` to "Keep these settings?" and `-` to the webhook
question.

More in [discord.md](discord.md).

## Commands

Run them on the Pi as your normal user (not with `sudo`).

| To… | Run |
|---|---|
| Update the station | `cd ~/raspberry-downlink && git pull && ./install_and_upgrade.sh` |
| Change your station's answers | `./install_and_upgrade.sh`, answer `n` to "Keep these settings?" |
| Turn the ISS on or off | `./scripts/switch.sh iss on` / `off` (or the switch on Admin > Passes) |
| Record an SSTV event | `./scripts/iss_event.sh 2026-12-01 2026-12-04 70cm` ([ISS](iss_sstv.md)) |
| Record another amateur satellite | `./scripts/ham_sat.sh list`, then `./scripts/ham_sat.sh NO-44` (every pass) or `./scripts/ham_sat.sh UMKA-1 2026-12-05 2026-12-08` (an event); `--off NAME` stops it ([how](ham_sats.md)) |
| See the scheduled passes (local time) | `atq \| sort -k6,6n -k3,3M -k4,4n -k5,5` |
| Download orbits and reschedule now | `./scripts/schedule.sh -t` (`-x` redoes the whole schedule) |
| Redraw the amateur daily maps | `./scripts/amateur_day.sh --all` |
| Check the receiver's drivers | `./scripts/tools/verification_tool/verification.sh quick` |
| Show a photo of your station on About | copy it to the Pi, then `./scripts/station_photo.sh ~/station.jpg "Turnstile on the roof"`; `--remove` takes it off |
| Send a test post to Discord | `./scripts/push_discord.sh --test` |
| Post earlier captures to Discord | `./scripts/discord_post.sh -l` to list them, then `./scripts/discord_post.sh 123`, `--last 3` or `--today` |
| Follow the log | `tail -f /var/log/raspberry-downlink/output.log` (or open `/log`) |

**Station photo:** the script turns the photo upright, shrinks it to 1600 px and removes all of
its metadata (camera details and any GPS position, since the About page is public).

## Settings worth knowing

Settings live in `config/settings.yml`; your install answers are in `config/settings.local.yml` and
win over it. After changing either, run `./install_and_upgrade.sh`. Or use **Admin > Settings** in
the web panel: it saves to the same `settings.local.yml` and applies most settings at once
([how](admin_settings.md)). Before installing on a Pi that does other jobs too, read
[what the install changes](install_changes.md).

| Setting | Default | What it does |
|---|---|---|
| `iss_sstv` | false | Record the ISS's passes ([ISS](iss_sstv.md)) |
| `iss_sstv_frequency` | 437.550 | ISS SSTV downlink: 437.550 (70 cm, 2026's events) or 145.800 (2 m) |
| `iss_sstv_dates`, `iss_sstv_min_elevation`, `iss_sstv_gain` | "", 20, 40 | SSTV event days, lowest pass, gain |
| `iss_aprs`, `iss_aprs_frequency` | true, 437.825 | Outside the SSTV dates, record the ISS's APRS digipeater |
| `iss_voice`, `iss_voice_frequency`, `iss_repeater_frequency` | false, 145.800, 437.800 | Keep the ISS's FM voice and its cross-band repeater, noise-filtered ([voice](iss_sstv.md#voice)) |
| `ham_sats` | "" | The other amateur satellites to record ([how](ham_sats.md)) |
| `ham_digital` | false | Install GNU Radio and gr-satellites for the pictures sent as data (USP, Geoscan) |
| `sat_gains`, `sdr_gains` | "" | Gain per satellite or band, and per receiver ([gain](gain.md)) |
| `iss_sdr_device`, `sdr_2m` | "", iss | Which RTL-SDR records the amateur satellites; `sdr_2m: meteor` lets the 2 m ones borrow Raspberry-SatWX's Meteor dongle and antenna ([two RTL-SDRs](two_rtlsdrs.md)) |
| `iss_bias_tee` | false | Bias tee on the amateur RTL-SDR |
| `days_to_schedule_passes` | 7 | How far ahead passes are scheduled |
| `keep_recordings` | 5 | How many recordings to keep per satellite (0 = none) |
| `delete_older_than_n` | 30 | Captures older than this many days are deleted |
| `storage` | sd | What the Pi runs from: `sd` records on a RAM disk to spare the SD card |
| `maintenance_reboot`, `maintenance_hour` | never, 3 | Reboot now and then in a gap between passes |
| `station_title`, `lang_setting` | | Name in the station bar; language for visitors who haven't picked one |
| `discord_webhook`, `discord_site_url`, `discord_images`, `discord_sky_track` | , , 2, true | Discord posts ([Discord](discord.md)) |

**The clock.** Passes are scheduled to the second, so the station keeps its clock with ntpsec
(`ntp_server`, a pool by default). A Pi that already runs chrony or openntpd keeps it.

## Troubleshooting

| What you see | Why | What to do |
|---|---|---|
| A pass's spectrogram shows no trace | Nothing reached the receiver | Antenna, cable, gain; the pass's elevation; Admin > Reception's self-test |
| A trace, but nothing decoded | The satellite sent nothing that pass (SSTV only during events) or the signal was too weak | Check the satellite's schedule; try another gain (`sat_gains`) |
| "usb_claim_interface error -6" in the log | Another program held the RTL-SDR | The log names it; a band scan or self-test stops for a pass, a recording on the same dongle doesn't |
| No passes scheduled after a new install | The orbit download failed, or nothing is switched on | `./scripts/switch.sh iss on` or add `ham_sats`; `./scripts/schedule.sh -t` |
| No Discord post after a pass | No webhook, a wrong one, or Discord refused it | `./scripts/push_discord.sh --test`; the log says why |
| The install stops at step 1 | A capture is running, or a tracked file was edited on the Pi | Wait for the pass; `git status` shows the edited file |

More in [troubleshooting.md](troubleshooting.md).

## Files and paths

| What | Where |
|---|---|
| Code, database, settings | `~/raspberry-downlink` (`config/`, `db/panel.db`) |
| Shell settings made by the install | `~/.raspberry-downlink.conf` |
| Log | `/var/log/raspberry-downlink/output.log` |
| Pass pictures | `/srv/images/amateur/<SAT>/<date>/` (thumbnails the same under `/srv/images/thumb/`); see [folders](folders.md) |
| Daily maps | `/srv/images/daily/amateur` |
| Status files for the live panels | `/srv/images/live` |
| Recordings | `/srv/audio/amateur/<SAT>/*.wav` (the ISS repeater channel in `/srv/audio/amateur/ISS/repeater`) |
| Orbits | `~/raspberry-downlink/tmp/iss.tle`, `tmp/ham.tle` |
| Shared with Raspberry-SatWX on the same Pi | `~/.ground-station` ([two projects](two_projects.md)) |
| Web panel | `/var/www/wx-new` |
