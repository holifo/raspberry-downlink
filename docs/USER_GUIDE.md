# Raspberry-Downlink · User guide

A guide to running the station day to day: what it does on its own, what each page of the web
panel shows, the commands you will use, the settings worth knowing, and what to do when something
goes wrong. For installing, see the [README](../README.md). The weather satellites (Meteor, a
geostationary dish) are [Raspberry-SatWX](https://github.com/holifo/raspberry-satwx)'s since the
split (v1.0.0); both can run on one Pi ([two projects](two_projects.md)).

- [How the station works](#how-the-station-works)
- [The web panel](#the-web-panel)
- [The satellites](#the-satellites)
- [Antenna rotator](#antenna-rotator)
- [Backups, alerts and a full disk](#backups-alerts-and-a-full-disk)
- [Posting to Discord](#posting-to-discord)
- [Commands](#commands)
- [Settings worth knowing](#settings-worth-knowing)
- [Frequency correction](#frequency-correction)
- [When a recording stops early](#when-a-recording-stops-early)
- [Statistics](#statistics) and [likes](#likes)
- [Sharing frames with SatNOGS](#sharing-frames-with-satnogs)
- [Troubleshooting](#troubleshooting)
- [Files and paths](#files-and-paths)

---

## How the station works

Everything runs by itself. Once a day the station downloads fresh orbits and schedules the passes
of the satellites you picked (`satellites`, the ISS among them); each pass is
then recorded, decoded and published without anyone touching it.

```mermaid
flowchart LR
    A[CelesTrak, else backups<br/>orbits, daily 00:01] --> B[schedule.sh<br/>passes above 20°]
    B -->|at jobs| C[receive_sat.sh<br/>rtl_sdr, each band]
    C --> D[iq_fm.py<br/>channels, Doppler followed]
    D --> E[SSTV · APRS · voice ·<br/>pictures as data]
    E --> W[Web panel]
    C --> S[Spectrogram<br/>every pass]
    S --> W
    S --> F[Frequency check<br/>ppm learned]
    F -.->|next passes| C
    E -.->|optional| N[SatNOGS DB]
```

| Piece | What it does |
|---|---|
| **Orbits** | `schedule.sh` downloads the satellites' orbits (TLEs) from CelesTrak every night; if CelesTrak can't be reached, from the backups in this order: the TLE API (tle.ivanstanojevic.me), AMSAT's daily file, the SatNOGS DB. If every source fails, it keeps the previous ones. |
| **Scheduling** | Every pass above `min_elevation` (20°) for the next 7 days, as `at` jobs. Overlapping passes on one RTL-SDR: the one more likely to give something stays, from each satellite's record on this station and the pass's height (`clash_rule`). |
| **Recording** | `rtl_sdr` records 2.38 MHz around the satellite on each of its bands at once (70 cm and 2 m, one RTL-SDR per band); `iq_fm.py` demodulates its channels on the way, following the Doppler shift. Without `rtl_sdr` or scipy, `rtl_fm` records the one channel. A recording that stops early is logged with the reason and picked up again for the rest of the pass. |
| **Decoding** | SSTV (the station's own decoder for Robot 36 and the PD modes, plus the `sstv` package), APRS (Dire Wolf), FM voice and repeaters (noise-filtered), pictures sent as data (GENESIS, SSDV, USP, Geoscan). |
| **Every pass** | A whole-band spectrogram, a picture of each channel with the Doppler removed and the signal found in it framed, a sky track and an elevation/azimuth graph; a pass with nothing decoded keeps them too. Where the signal stood out, the station also notes how far off the RTL-SDR's frequency was, and learns its correction ([below](#frequency-correction)). |
| **Web panel** | nginx + PHP on the Pi; public at the station's address. |

## The web panel

| Page | Address | What it shows |
|---|---|---|
| **Home** | `/` or `/home` | Station status (receivers, temperature, disk; red while recording, with a link to the live view), the next pass with a countdown and the five after it, the best pass of the next 24 hours, the newest pictures and today's daily map, today's passes decoded, sunrise, sunset and the moon, the space weather (NOAA SWPC's Kp index, with `space_weather: true`), and notes: station alerts, an update, a satellite gone quiet, ARISS or amateur SSTV events in the next 30 days. At the bottom, **Phone app**: install the panel on your phone's home screen and turn on notifications (needs HTTPS) |
| **Passes** | `/passes` | Station bar (name, grid square, Recording / Waiting), next pass countdown, the live panel while recording, passes grouped by day with frequency, mode, receiver and gain, as a **List** or a **Timeline** |
| **Captures** | `/captures` | The last 30 days (passes, SSTV pictures, APRS stations, voice; a chart with one mark per pass), then the passes by day with filters (a chip per satellite, SSTV, APRS, voice, nothing decoded) |
| **One capture** | click a card | Pass details, the pictures (zoomable viewer), the APRS map, stations and packets, the voice to play, spectrograms, graphs and the recording |
| **Statistics** | `/stats` | Each satellite's passes, decodes and results over 7, 30 or 90 days, and the most liked pictures ([below](#statistics)) |
| **Daily map** | `/daily` | A live map of the day's passes: today every pass, those to come too, with the satellites moving while in range; the arrows, the date box and the strip of days go back to earlier days. Tap a pass on the map or in the list for its result, APRS stations and pictures |
| **Satellites** | `/satellite` | Live map of the satellites the station records (APRS stations live), the selected one's details, the coming passes |
| **Live log** | `/log` | While a pass is recorded, its receiver shows the satellite's name, a link to the pass. CPU, temperature, memory, the RTL-SDRs and what each records, disks, next pass, and the station log live; after signing in to Admin (or `live_log_public`), from the Admin tabs |
| **About** | `/about` | The installed version and the daily update check, credits, a photo of your station if you add one (`./scripts/station_photo.sh`); tabs: Station, ISS (orbit, frequencies, the ARISS SSTV events), Antennas (calculators, a 3D model with the radiation pattern and the feed point up close, matching to 50 Ω, what to buy, and printable build sheets), Changes and Sources |
| **Admin** | `/admin`, or **Admin** at the foot of every page | The station's state at a glance (receivers, results of the last 24 hours, disk space, next pass, what needs a look). Delete passes and captures, **Settings** (every station setting, in tabs; [how](admin_settings.md)), **Band scan** ([how](band_scan.md)), **Interference** (a live meter for finding what disturbs a band; [how](interference.md)), **Rotator** (when one is set up; [how](rotator.md)), **Reception** (a self-test of each RTL-SDR, a gain sweep, frequency checks and recordings that ended early; [gain](gain.md)), **Security** (wrong sign-ins, bans) and **Analytics** (page views, countries); needs the admin password, asked on a sign-in page. Use it over HTTPS ([HTTPS](tls_webserver.md)) |

**On every page:** the language menu (flag, top right: English, Deutsch, Français, Italiano,
Español, Ελληνικά, 中文, हिन्दी, العربية), the palette button for the look (as the device, light, dark, Solarized Light, Nord, Dracula, Gruvbox, or Neon on true black for OLED screens), and the UTC and local
clocks. The browser remembers your language and theme. The top menu names each page; on
a phone or a narrow window it shows icons instead (hold or hover for the name). The footer shows the station's
version, linked to the project on GitHub, and says "vX available" when an update is out.

**Passes page**

- **List or Timeline:** the switch above the passes. The timeline draws each day as a 24-hour strip
  with night, twilight and day shaded and every pass a bar at its time, as tall as its highest
  elevation, in its satellite's colour. The browser remembers which one you used.
- **Each pass** shows, under its times, the frequency and mode it records (e.g. 437.825 APRS) and
  the RTL-SDR it uses (#index and model; an amber chip means it borrows Raspberry-SatWX's Meteor
  dongle, so a Meteor pass comes first).
- **Tap a finished pass** that was captured to open its capture page; **tap any other pass** to
  open it on the Satellites tab with its track drawn and a **Pass details** box (every frequency
  it records, the decoders, receiver, gain, the largest Doppler shift to expect).
- **Live panel** (while a pass is recorded): the whole band and the satellite's channel with its
  Doppler track, the signal level, the APRS stations as they come in or the SSTV picture being
  received, and a live map of the pass. A pass recorded on both bands shows
  the other band in a second row; when two passes record at once it shows the higher one. With an
  [antenna rotator](#antenna-rotator), a small sky shows where the antenna points.

**Satellites page**

- **Map:** the buttons on the map: **+ / −** zoom around the station, the **target** shows the
  whole world, the **pin** zooms to the station's reception area, and the last one is **full
  screen**. Double-click zooms in; Ctrl + wheel zooms with a mouse; pinch on a phone.
- **While a satellite is in range** a panel next to it shows how far through the pass it is,
  its elevation and the time left.
- **Details** of the selected satellite (pick it from the list, or tap a pass): position,
  altitude, speed, direction and elevation from the station, distance, sunlight or shadow, the
  current or next pass, and its orbit (number, period, inclination, height, IDs, downlink, age of
  the orbit data), and what the SatNOGS DB says about it.
- **Coming passes:** tap one to draw its track with its AOS and LOS times.

Tap any picture to open the viewer: zoom with the buttons, the wheel or a pinch, move with a drag,
and step through the pass's pictures with the arrows.

## The satellites

The station records the satellites in the `satellites` setting (Admin > Settings > Satellites),
the ISS like the others: over twenty satellites that send SSTV pictures (the ISS during ARISS
events, the Russian cubesats mostly on 70 cm in Robot 36), pictures as data (SSDV, USP, Geoscan;
the USP/Geoscan decoders need `ham_digital`, which installs GNU Radio), carry an APRS digipeater
(the ISS, NO-44, SONATE-2) or an FM voice repeater (the ISS, SO-50, AO-123, PO-101, SO-131).

- **Every downlink, every pass:** an ISS pass gives its APRS stations, its SSTV pictures during
  events, the crew's voice and its cross-band repeater, noise-filtered, with only the stretches with
  someone talking kept.
- **Both bands at once:** with one RTL-SDR on a 70 cm antenna (`sdr_70cm_device`) and one on a
  2 m antenna (`sdr_2m_device`), a satellite that sends on both (the ISS, SONATE-2, IO-86) records
  both at the same time; a 2 m pass and a 70 cm pass can also record at once. `sdr_2m_device:
  meteor` borrows Raspberry-SatWX's Meteor dongle and antenna on the same Pi (its passes come first).
- **Where to see them:** each satellite in its own colour, the same everywhere, on the Passes page (with a live
  panel while one records), on Captures (filter chips) and on the Satellites tab.
- **The command:** `./scripts/satellite.sh` shows what is recorded and each band's dongle,
  `./scripts/satellite.sh list` every satellite it knows, `./scripts/satellite.sh NO-44` adds one,
  `./scripts/satellite.sh UMKA-1 2026-12-05 2026-12-08` only on an event's days, `--off NAME`
  stops one.
- **Still on the air?** Once a week the station asks SatNOGS DB about them; the Home tab says
  when one has re-entered or a downlink it records is marked inactive (`sat_status_check`).

More in [satellites](ham_sats.md), [the ISS](iss_sstv.md) and [two RTL-SDRs](two_rtlsdrs.md).

## Antenna rotator

With a rotator (any one Hamlib's `rotctld` drives), the station points the antenna at every pass:
it turns to the rise point a minute before, follows the satellite and parks afterwards. **Admin >
Rotator** shows where it points, moves it by hand (click the sky, then **Point**; **Park**; **Stop**)
and lists the coming passes it will follow; the Passes page shows a small sky while it follows one.
To turn it only for some
satellites, list them in *Satellites that use it* (`rotator_sats`, e.g. `SO-50 AO-123`); the others
record without it. One rotator can be shared with Raspberry-SatWX, on this computer or another: when passes overlap, the
higher one gets it (both do when they share less than a minute). Settings in Admin > Settings, *Antenna rotator*; the whole story, and the
commands, in [rotator.md](rotator.md).

## Backups, alerts and a full disk

- **Backups** (v2.17.0): set `backup_dir` to a mounted USB stick or share and the station backs up
  its database, settings and recent pictures every night; `scripts/restore.sh FILE` puts one back
  ([how](backups.md)).
- **Alerts:** every 10 minutes `scripts/alerts.sh` looks for trouble (a missing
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
| Update every Raspberry project on this computer | `station-update` (`--check` only looks) |
| Update only this one, by hand | `cd ~/raspberry-downlink && git pull && ./install_and_upgrade.sh` |
| Change your station's answers | `./install_and_upgrade.sh`, answer `n` to "Keep these settings?" |
| Record a satellite | `./scripts/satellite.sh list`, then `./scripts/satellite.sh NO-44` (every pass) or `./scripts/satellite.sh UMKA-1 2026-12-05 2026-12-08` (those days); `--off NAME` stops it ([how](ham_sats.md)) |
| See the scheduled passes (local time) | `atq \| sort -k6,6n -k3,3M -k4,4n -k5,5` |
| Download orbits and reschedule now | `./scripts/schedule.sh -t` (`-x` redoes the whole schedule) |
| Check whether your satellites are still on the air | `./scripts/sat_status.sh` |
| Decode a pass again (SSTV and data) | the "Decode again" button on the capture's page when signed in, or `./scripts/redecode.sh` to list them, then `./scripts/redecode.sh 1` |
| Move the antenna rotator by hand | `./scripts/rotator.sh goto 180 45`, `park`, `stop`, `status` ([how](rotator.md)) |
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
| `satellites` | "ISS" | The satellites to record, the ISS among them; `NAME@FROM..TO` for some days only ([how](ham_sats.md)) |
| `min_elevation`, `default_gain` | 20, 40 | Lowest pass worth recording; the RTL-SDRs' gain |
| `sdr_70cm_device`, `sdr_2m_device` | "", "" | The RTL-SDR of each band: empty = automatic, a serial, an index, or `meteor` (Raspberry-SatWX's Meteor dongle and antenna) ([two RTL-SDRs](two_rtlsdrs.md)) |
| `sat_sdrs` | "" | A satellite's own RTL-SDR (`SO-50=3`, `ISS/2m=1`) |
| `bias_tee_70cm`, `bias_tee_2m` | false | Bias tee on each band's receiver |
| `sdrplay_licence_accepted`, `sdrplay_antennas` | false, "" | An SDRplay as the receiver: its licence, and the antenna socket of each band (`2m=A 70cm=B`) ([SDRplay](sdrplay.md)) |
| (no setting) | | An Airspy R2 or Mini, or a MiriSDR: plug it in, run the install, and pick it for a band in `sdr_70cm_device` or `sdr_2m_device` ([Airspy and MiriSDR](airspy_mirisdr.md)) |
| `ham_digital` | false | Install GNU Radio and gr-satellites for the pictures sent as data (USP, Geoscan) |
| `sat_gains`, `sdr_gains` | "" | Gain per satellite or band, and per receiver ([gain](gain.md)) |
| `days_to_schedule_passes` | 7 | How far ahead passes are scheduled |
| `keep_recordings` | 5 | How many recordings to keep per satellite (0 = none) |
| `auto_ppm`, `sdr_ppm` | true, "" | Learn each RTL-SDR's frequency correction from the passes; or fix it (`70cm=-5`, `00000002=-5`) ([below](#frequency-correction)) |
| `clash_rule` | history | Two overlapping passes on one RTL-SDR: `history` keeps the one more likely to decode, `elevation` the higher |
| `satnogs_upload`, `callsign` | false, "" | Send the decoded data frames to the SatNOGS DB ([below](#sharing-frames-with-satnogs)) |
| `keep_data_recordings` | 3 | How many passes per satellite keep their data channels' raw signal, for "Decode again" on the capture's page (0 = none) |
| `delete_older_than_n` | 30 | Captures older than this many days are deleted |
| `storage` | sd | What the Pi runs from: `sd` records on a RAM disk to spare the SD card |
| `maintenance_reboot`, `maintenance_hour` | never, 3 | Reboot now and then in a gap between passes |
| `sat_status_check` | true | Ask the SatNOGS DB weekly whether your satellites are still active |
| `rotator_enable`, `rotator_sats` | false, "" | Turn an antenna rotator through the passes; only for these satellites (empty = all) ([rotator](rotator.md)) |
| `station_title`, `lang_setting` | | Name in the station bar; language for visitors who haven't picked one |
| `discord_webhook`, `discord_site_url`, `discord_images`, `discord_sky_track` | , , 2, true | Discord posts ([Discord](discord.md)) |

**The clock.** Passes are scheduled to the second, so the station keeps its clock with ntpsec
(`ntp_server`, a pool by default). A Pi that already runs chrony or openntpd keeps it.
A Raspberry Pi has no clock battery and starts at the time it was switched off, so after a boot the
station waits (up to 10 minutes) for the time from the network before it schedules.

## Frequency correction

An RTL-SDR's crystal is a little off, a few parts per million (ppm): at 437 MHz, 5 ppm puts every
satellite 2.2 kHz away from where the station listens. FM voice and APRS cope with some of that, but
9600-baud data and SSTV get worse, and a dongle warms up and drifts.

So after each pass the station looks at the channel with the Doppler shift taken out and, where the
signal stood out from the noise, notes how far off it was (`freq_offset.py`). Once three passes of
at least two satellites agree on an RTL-SDR, the next recordings use that correction (`rtl_sdr -p`),
the median of the last 20 checks; it keeps learning as the dongle ages. **Admin > Reception >
Frequency** shows each dongle's checks and what it uses. To fix it yourself instead, set
`sdr_ppm` (`70cm=-5`, a serial `00000002=-5`, or `2m=3`); `auto_ppm: false` stops the learning.

## When a recording stops early

A recording can end before the pass does: Raspberry-SatWX took a shared dongle for a Meteor pass,
another pass needed it, the RTL-SDR dropped off USB (cable, power, a hub), or `rtl_sdr` stopped with
an error. The station logs which (a WARN line), waits a moment and records the rest of the pass,
up to three parts joined into one recording; it doesn't fight Raspberry-SatWX or another pass for
the dongle. **Admin > Reception** lists the recordings that ended early with the reason. Many
"left USB" lines point at the cable or the power supply.

## Statistics

The **Statistics** page (`/stats`, public) shows each satellite's record over 7, 30 or 90 days:
passes due and recorded, how many gave something (pictures, APRS, voice or telemetry), what they
gave, and the last success, and below it the most liked pictures of the period. A low share for a weak satellite is normal; it shows where a better
antenna or a preamplifier would help. Links shared in chats and social media show the station's
name and, for a capture, its picture.

## Likes

Viewers can like a capture's pictures with the heart under each one, once per picture per browser
(a random cookie, `rd1_liker`, tells browsers apart; only its hash is stored, with a hash of the
address to stop floods of more than 120 likes in 10 minutes). The Captures list shows each pass's
likes and the Statistics page the most liked pictures. Deleting a capture deletes its likes.

## Sharing frames with SatNOGS

With `satnogs_upload: true` and your `callsign`, the data frames the station decodes (USP, Geoscan,
SSDV) are sent to the [SatNOGS DB](https://db.satnogs.org/) as telemetry, the way other ground
stations share theirs (no account; it sends your callsign, the station's latitude and longitude,
and the frames, and SatNOGS shows them publicly). Off by default. `scripts/redecode_digital.sh --satnogs` sends frames
from a pass decoded again.

## Troubleshooting

| What you see | Why | What to do |
|---|---|---|
| A pass's spectrogram shows no trace | Nothing reached the receiver | Antenna, cable, gain; the pass's elevation; Admin > Reception's self-test |
| A trace, but nothing decoded | The satellite sent nothing that pass (SSTV only during events) or the signal was too weak | Check the satellite's schedule; try another gain (`sat_gains`) |
| "usb_claim_interface error -6" in the log | Another program held the RTL-SDR | The log names it; a band scan or self-test stops for a pass, a recording on the same dongle doesn't |
| No passes scheduled after a new install | The orbit download failed, or `satellites` is empty | `./scripts/satellite.sh ISS`; `./scripts/schedule.sh -t` |
| The last day of the schedule is missing | The Pi started with an old time (before v1.17.0) | Update; `./scripts/schedule.sh` schedules it now; `timedatectl` says whether the time is set |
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
| Recordings | `/srv/audio/amateur/<SAT>/*.wav`, data signals `*.cs16` |
| Orbits | `~/raspberry-downlink/tmp/sats.tle` |
| Shared with Raspberry-SatWX on the same Pi | `~/.ground-station` ([two projects](two_projects.md)) |
| Web panel | `/var/www/wx-new` |
