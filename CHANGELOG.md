# Changelog

## Raspberry-Downlink v1.30.0 (2027-01-02)

### Added
- **A small "Admin" link at the foot of every page**, beside the version. It opens the admin panel, after the sign-in as before.
  The top menu stays without it.
- **The station at a glance, at the top of the admin panel.** One line says in colour whether all is well, with four small tiles
  under it: the receivers, how many passes of the last 24 hours gave a result (beside the 30-day average), the disk space and the
  next pass. Anything that needs a look is listed below them, each with a link to where it is dealt with.
- **"Recording now" opens the pass.** On Home the label carries the satellite's name and opens its live panel. When
  Raspberry-SatWX records on the same computer at the same time, its pass has a label of its own that opens it there. The
  receivers on the Live log and "Now" in the admin panel link to the pass too. From outside your home network the link to
  Raspberry-SatWX needs each project's `web_server_name` to be its own public address ([two projects](docs/two_projects.md)).

### Fixed
- In the dark theme the "Recording now" label was white on light red and hard to read.
- `/admin` alone opens the admin panel; it said that the page doesn't exist.

## Raspberry-Downlink v1.29.1 (2027-01-02)

### Fixed
- **Decoding a data channel could hang** when the installed gr-satellites doesn't know the satellite: the search for its
  description went through all of `/usr` and followed folders linked to themselves. It now looks only where Python
  packages are.

## Raspberry-Downlink v1.29.0 (2027-01-02)

### Added
- **The Morse the satellites send is read.** Some of the picture data satellites key their callsign and a few readings between
  their packets. The station finds it in the recorded channel after the pass and shows the text on the pass's page, with when it
  was sent. First read from Geoscan-2's passes of 02/01/2027: "RS92S2 VB83 IB0 IS0 TBP19 ID3 TMP22 TSP20 QS0". A letter that
  can't be read is shown as `_`. Such a pass now counts as decoded, also when no packet came through.
- "Decode again" reads it from recordings already kept.

## Raspberry-Downlink v1.28.0 (2027-01-02)

### Added
- **Picture data is decoded around its real signal too** (Geoscan-2/4/5, 239Alferov, AO-123 and the USP satellites). After the pass
  the station finds the packets in the channel, even single ones of 0.06 s, moves them to its middle, filters off the noise
  beside them and decodes again. The packets of both decodings count, so nothing that decoded before is lost. HADES-SA's
  decoder already followed its signal.
- In simulations with the signal 2.2 kHz off, 20 single packets at 9600 baud give 18 instead of 3, and at 4800 baud 18
  instead of none. A very weak signal still can't be read: for that the antenna and an LNA count ([docs/hardware.md](docs/hardware.md)).
- The log says where the signal was and how many packets this added. "Decode again" does it for recordings already kept.

## Raspberry-Downlink v1.27.0 (2027-01-02)

### Added
- **The signal is found after the pass** (`signal_find.py`). The Doppler worked out from the orbit is never exact: on the ISS
  pass of 02/01/2027 the SSTV was up to 3 kHz off. The station now measures where the signal was and how it drifted,
  and demodulates the SSTV channel again around it. In a simulation a weak picture goes from 160 to all 240 lines; a clear one
  stays the same.
- **Every channel has its own picture with the Doppler removed**, and the signals found are framed with their times. Before,
  only the anchor channel had one: an ISS pass showed its APRS on 437.825 and nothing of the SSTV on 437.550. On the
  spectrogram the channels have their tracks, thick where a signal was found.

### Fixed
- An SSTV picture with a strong signal could lose its first lines (26 of 240 on that pass) and end in noise.
- The green stripe along the right edge, and most white streaks: the timing is measured from the sync pulses, and
  only the receiver's clicks are repaired.
- A noisy Robot 36 picture is read by the decoder for weak signals also when most of its sync pulses were clear.

"Decode again" on a capture's page gives the last three to recordings already kept.

## Raspberry-Downlink v1.26.0 (2027-01-01)

### Added
- **Airspy R2, Airspy Mini and MiriSDR (MSi2500) receivers** ([docs/airspy_mirisdr.md](docs/airspy_mirisdr.md)), on their own or
  beside RTL-SDRs, asked for in public discussion #18. Plug one in and run the install: it sets up the driver and there is
  nothing to choose, unless an RTL-SDR is plugged in too (then pick the receiver in Admin > Settings).
  - A MiriSDR uses your distribution's driver, or your own libmirisdr in `/usr/local` when there is one.
  - Gain, bias tee, passes, the live panel, the self-test, the interference meter and the Live log know them. The band scan
    and the gain sweep still need an RTL-SDR.
  - Beside Raspberry-SatWX its Meteor receiver is shared, and a receiver on its dish is left alone (an SDRplay too).
  - Built against the real drivers and tested with made-up receivers, **not yet on real ones**: reports are welcome.

## Raspberry-Downlink v1.25.1 (2027-01-01)

### Fixed
- **No ISS pass scheduled ("No orbit for ISS in … sats.tle") when CelesTrak could not be reached.** The first backup source,
  the TLE API, on some days gives for the ISS an orbit worked out ahead, dated days in the future, which the
  pass calculator (`predict`) refuses. Such an orbit is now left out and the next source (AMSAT, then the SatNOGS DB) is asked.
  A station that already has one replaces it at its next scheduling; the update does that.

### Changed
- When a satellite gets no passes, the log says why: its orbit can't be used, `predict` doesn't start, or the
  satellite doesn't rise at the station's position.

## Raspberry-Downlink v1.25.0 (2027-01-01)

### Added
- **SDRplay receivers** (RSP1, RSP1A, RSP1B, RSP2, RSPduo, RSPdx, RSPdx-R2; [docs/sdrplay.md](docs/sdrplay.md)), on their own
  or beside RTL-SDRs. Passes, the live panel, the self-test, the interference meter, the Live log and
  Admin > Settings know them.
  - **With Raspberry-SatWX on the same SDRplay** there is nothing to set: update, and Downlink finds it. The Meteor
    passes come first, and Downlink records the satellites between them.
  - Without Raspberry-SatWX the install asks you to accept SDRplay's licence, then downloads their API from sdrplay.com.
  - New settings `sdrplay_licence_accepted` and `sdrplay_antennas` (the antenna socket for each band: `2m=A 70cm=B`).
  - The band scan and the gain sweep still need an RTL-SDR.
  - Built against SDRplay's API 3.15 and tested with a made-up receiver, **not yet on a real SDRplay**: reports are welcome.

### Changed
- The log and the pages say "receiver" where they said "RTL-SDR" and mean either kind.

## Raspberry-Downlink v1.24.0 (2027-01-01)

### Added
- **Five colour themes**: Solarized Light, Nord, Dracula, Gruvbox and Neon. Neon is made for OLED screens: a true black
  page, whose pixels are off, with thin glowing lines in cyan, magenta and green; the maps turn black too. The palette
  button at the top of every page opens the menu, where "As the device", Light and Dark are still first. Each browser
  keeps its own choice. Raspberry-SatWX and Raspberry-AeroLink get the same five.

### Fixed
- A satellite without orbit data yet sat as a coloured dot in the top left corner of the live map.

## Raspberry-Downlink v1.23.0 (2027-01-01)

Every page was measured on a phone, a tablet and a computer, light and dark, in English, Greek, German and Arabic.

### Fixed
- **About a hundred texts had lost their translations** in v1.3.0, so parts of the Passes page, the Live log, the maps and
  the picture viewer were in English in every language. They are back, and a test now finds a missing text.
- **Small grey text, links, buttons and tags are darker** (lighter in the dark look): every text now has enough contrast.
- On a phone: the install command in Admin > Settings ran off the screen; satellite names and times lay on top of each
  other in Admin > Passes and Admin > Captures; wide tables in Admin > Reception and Security widened the page;
  the legend of the satellite map lay under its buttons; receiver names in the Live log were cut to one letter.
- On a tablet the Admin menu made the page wider than the screen in the longer languages.
- In Arabic: the switches in Admin > Settings were hard to tap, the logo at the bottom was broken, and the coloured dots
  touched the names.
- A page opened while a pass was being saved could show "database is locked". It now waits a moment.

## Raspberry-Downlink v1.22.0 (2027-01-01)

### Added
- **Interference meter** (Admin > Interference, [docs/interference.md](docs/interference.md)). A big live number on your
  phone shows how strong the steady signals on 2 m or 70 cm are. Unplug one thing after another: when the number falls, you
  have found the source. A tone can follow the number. The meter makes way for every pass.
- **A warning on the Home page** when a steady signal covers a satellite's frequency, with the frequency, the
  satellites and its strength. Every pass is checked; two passes are needed before it warns.
- **The site serves its own page files** (Bootstrap, jQuery, the icons, the maps and the 3D view). It looks
  right when other sites are down, and visitors' browsers no longer ask other sites for them.

### Fixed
- Words in an address (`/home?lang=x`) could replace the page's own texts.
- On a phone, the Admin menu now shows the tab you are on.

## Raspberry-Downlink v1.21.0 (2027-01-01)

### Added
- **APRS under local interference.** A power supply near the antenna can put steady lines on fixed frequencies. One
  beside 145.825 MHz took the FM receiver over for whole passes, so weaker packets of every 2 m satellite were lost. Such lines
  are now taken out of the APRS channels before decoding. In a test with a line like that, 21 packets
  decoded instead of none. The log names the channel and how much was taken out.
- A page that doesn't exist, or a deleted capture, now answers with a proper "Page not found" in the site's own look.

### Fixed
- **Systems with a decimal comma** (Czech, German, French and others). The gain was written as 49,6, which the database refused,
  so a pass was recorded but never appeared on the site. Dates of scheduled jobs could not be read back
  either. Found by Boubik (pull request 19).

## Raspberry-Downlink v1.20.1 (2027-01-01)

### Fixed
- **ISS pictures damaged by a recording that couldn't keep up.** Since v1.19.0 the ISS's SSTV channel follows
  the Doppler shift, and the way that was worked out took a third more processor time. On a slower
  computer the recording lost about 15 % of the signal, in pieces of a few hundredths of a second, which breaks a
  picture's lines. The correction now costs next to nothing, channels far from the main one are worked out on another
  processor core, and up to 20 s of signal waits in memory when the computer is busy.
- The log says so when samples were lost, and how many.

## Raspberry-Downlink v1.20.0 (2026-12-31)

### Added
- **Decode again, on each capture's page.** When you are signed in as the admin, the page has a button
  that runs what was saved of the pass through the decoders again: the SSTV channels' audio
  (`keep_recordings`) and the raw signal of the channels with pictures and telemetry sent as data
  (`keep_data_recordings`). The site is updated by itself. Pictures are replaced only by a result at
  least as good. Visitors don't see it, and it waits while a pass is being recorded.
- `scripts/redecode.sh` does the same from the command line. `redecode_digital.sh` is now its data-only form.

### Fixed
- A pass whose data was decoded again counted as the newest for `keep_recordings`, so a newer pass
  could lose its recording early.

## Raspberry-Downlink v1.19.0 (2026-12-31)

### Added
- **Weak SSTV pictures are found.** On 31/12 the ISS sent its holiday pictures and the station
  decoded nothing, though the spectrogram showed them: the decoder needs to recognise single sync
  pulses, and of that picture's 240 only 9 stood out of the noise. Robot 36 pictures are now also looked for by
  their line rhythm, over 80 lines at a time. They come out noisy, with little smoothing, so that text stays
  as sharp as it can.

### Changed
- **SSTV is recorded with less noise.** Its channel now follows the satellite's Doppler shift and is
  +/-9 kHz wide instead of +/-20 kHz, for every satellite that sends SSTV. In a simulated pass a picture that gave
  nothing before now comes out whole. (145.800 MHz, which also carries the crew's voice, stays as it was.)

## Raspberry-Downlink v1.18.2 (2026-12-31)

### Fixed
- **The install where sudo asks for a password.** It stopped at Ansible with *sudo: a password is
  required* (Debian on a PC or in WSL; Raspberry Pi OS usually doesn't ask). It now asks for the password once, at the
  start, and hands it to Ansible without writing it anywhere. Where sudo needs no password nothing changes.
- The verification tool no longer misses `/srv/audio/meteor`, a folder that is Raspberry-SatWX's.

## Raspberry-Downlink v1.18.1 (2026-12-31)

### Changed
- **The ISS's holiday SSTV event** (ARISS Series 36, 31/12/2026 to 08/01/2027, 437.550 MHz, Robot 36) is
  on the Home tab and in About > ISS. Nothing to set: every ISS pass is decoded for SSTV.
- About > ISS no longer says that the next event is not announced while one is on or coming, and its list
  no longer says "this year", as it goes on over the new year.
- The satellites checked again with SatNOGS DB and AMSAT: all still in orbit, no frequency changed.

## Raspberry-Downlink v1.18.0 (2026-12-31)

### Changed
- **The rotator follows both of two passes that share less than a minute** (public discussion #15).
  Until now the lower one got no rotator at all, even for a few seconds' overlap. Now it follows the
  first pass to its end, then turns to the second. Admin > Rotator shows it. Longer overlaps
  still go to the higher pass. With a rotator shared with Raspberry-SatWX, passes of the two projects
  do this once both have the new rule.

## Raspberry-Downlink v1.17.1 (2026-12-26)

### Changed
- **The satellite list, checked against AMSAT, SatNOGS DB and CelesTrak:**
  - **JAMX01** added (SSTV 435.175 MHz, Robot 36, on announced days, so far mostly over China). It now
    has its permanent NORAD number, 100470. Add it to *Satellites* to record it.
  - **Luca** also sends SSTV (437.180 MHz, Robot 36): its passes now decode it.
  - **UTMN-2**'s pictures as data are looked for on 436.125 and 435.680 MHz, not 435.485.
  - **HyperView-1G** removed: it re-entered on 18/08/2026. A setting that still names it keeps working;
    the name is left out.

### Fixed
- A re-entered satellite still named in *Satellites that use it* (rotator) or in the RTL-SDR per
  satellite setting no longer stops you from saving them.

## Raspberry-Downlink v1.17.0 (2026-12-24)

### Added
- **Choose the satellites that use the antenna rotator** (public issue #13). *Satellites that use
  it* in Admin > Settings, *Antenna rotator* (`rotator_sats`, for example `SO-50 AO-123`): only
  their passes turn the antenna; the others record as usual without it and never take the rotator
  from a pass that needs it, in this project or in Raspberry-SatWX. Admin > Rotator says which
  passes are left out. Empty, as before, means every satellite.

### Fixed
- **The last day missing from the schedule** (public issue #12). A Raspberry Pi has no clock battery:
  switched off overnight, it starts with yesterday evening's time, and the scheduling run at boot
  then covered yesterday and today only. v1.15.1's check didn't see that, since such a clock is not
  behind the station's own files. After a boot the station now also waits, up to 10 minutes, until
  the time is set from the network; without a network it schedules with the time it has.
- `support.sh` lists the scheduled passes again (it looked for the recorder's name before v1.5.0).
- About > ISS no longer tells you to set `iss_sstv_frequency`, which v1.5.0 removed: every ISS pass
  is decoded for SSTV.

### Changed
- **Docs brought up to date** with v1.16.1: the README, the user guide and every page in `docs/`
  (the timeline, Statistics, likes, the rotator, the filters per satellite, the settings tabs, the
  Discord posts, sign-in bans, troubleshooting), and new screenshots.

## Raspberry-Downlink v1.16.1 (2026-12-24)

### Fixed
- **No sideways scrolling between phone and desktop width** (576-1080 px): the menu's labels, the
  clocks and the language menu didn't fit, so the menu shows its icons there, as on phones.

## Raspberry-Downlink v1.16.0 (2026-12-24)

### Added
- **Antenna rotator.** With a rotator that Hamlib's rotctld drives (SPID, Yaesu GS-232, K3NG and
  many more), the station points the antenna at every pass: it turns to where the satellite rises
  a minute before the pass, follows it, and parks afterwards. A pass across the rotator's stop is
  followed without a swing when it has overlap or can tip over the top. Settings in Admin >
  Settings, *Antenna rotator*; with *Rotator plugged in here* the install runs rotctld on this
  computer. See docs/rotator.md.
- **One rotator for both projects.** Raspberry-SatWX can use the same rotator, on this computer or another:
  each web panel lists its coming passes at `/rotator/plan`, and when passes overlap the higher
  one gets the rotator. Both stations work that out on their own, so they always agree.
- **Admin > Rotator:** where the antenna points, a sky to click for a direction, Point, Park and
  Stop, and the coming passes of both projects with the ones it will follow.
- **On the Passes page,** while it follows a pass: a small sky with the pass, the satellite and
  where the antenna points.

## Raspberry-Downlink v1.15.1 (2026-12-24)

### Fixed
- **Scheduling right after a boot.** A computer without a battery-backed clock (a Raspberry Pi)
  starts at the time it last saved and only sets the right time from the network a little later.
  The scheduling run at boot could start in that gap (a log line dated 12/12 between lines of
  23/12, public issue #12), and with a clock days behind it would put passes in the wrong days or
  in the past. It now waits, up to 10 minutes, until the clock has caught up with the station's own
  files, and logs it; if the clock is still behind it schedules nothing and says so.

## Raspberry-Downlink v1.15.0 (2026-12-24)

### Added
- **Still on the air?** Once a week the station asks SatNOGS DB about every satellite you record and
  compares its transmitters with the downlinks the station listens to. The Home tab says when a
  satellite has re-entered or is marked dead, or when a downlink you record is marked inactive (the
  ISS's SSTV, on only during events, is left out); the Satellites tab's details have a "SatNOGS DB"
  line per satellite. Nothing is changed by itself. Setting `sat_status_check` (on); run it now with
  `./scripts/sat_status.sh`. It sends nothing about the station: two small requests per satellite.

### Changed
- The web panel test now opens every page in a real browser and fails on a script error, so a page
  that looks fine but whose script stops (public issue #12) is caught before a release.
- Docs: the colour notes describe v1.12.0's one colour per satellite.

## Raspberry-Downlink v1.14.0 (2026-12-24)

### Added
- **One command updates every project:** `station-update` finds Raspberry-Downlink, Raspberry-SatWX
  and Raspberry-AeroLink on the computer and installs those with something new. `--check` only
  looks. Each install puts the command in `/usr/local/bin`; it never reboots.

### Fixed
- **The live panel works again** (issue #12). Since v1.12.0 it stayed at "Waiting for the receiver"
  with empty spectra and no Doppler during every pass. The recordings themselves were not affected.
- **An update waits for a pass again.** Since v1.5.0 the install no longer noticed its own recordings
  and could start in the middle of one.

## Raspberry-Downlink v1.13.0 (2026-12-23)

### Changed
- **Raspberry-AeroLink keeps listening through passes that don't need its RTL-SDR.** The shared pass
  list now names the RTL-SDRs each pass records with, so a 70 cm satellite no longer pauses it on the
  2 m one.
- **The texts name your machine.** "This Pi" is only said on a Raspberry Pi; elsewhere it is the
  hardware's name, such as "this BRIX", or "this PC", in all languages. The install's summary shows
  the model.

## Raspberry-Downlink v1.12.0 (2026-12-23)

### Changed
- **Every satellite alike, the ISS too.** The ISS no longer has its own violet while the others
  share one pink: each satellite now has its own colour from one palette, by its place in your
  satellite list (an old capture of a satellite no longer listed gets one from its name). The same
  colour is used on every page, the maps, the live panel and the drawn pictures (sky tracks,
  spectrograms, APRS and day maps, voice cards).
- **Filters per satellite.** Captures has one chip per satellite on the page instead of "ISS" and
  "Other sats"; the legends of Passes, the timeline, the Captures chart and the Daily map list each
  satellite; a day's summary counts passes per satellite.
- **Satellites page:** one list of all satellites (no separate ISS tab); the map shows each
  satellite the same way (marker, footprint while above the horizon), and APRS stations heard on any
  satellite's pass.
- When two passes record at once, the Passes page shows the higher one (it preferred the ISS).
- The Antennas tab's presets are the two satellite bands (70 cm, 2 m) instead of three ISS
  frequencies; the live panel's title no longer says "ISS".

## Raspberry-Downlink v1.11.2 (2026-12-23)

### Security
- **The admin password can't be guessed offline any more.** The forms on public pages carried a
  token made from the admin login, so anyone could try passwords against it without the bans
  noticing. Tokens and sign-in cookies are now signed with a random secret made on your station.
  **Everyone has to sign in once more after the update. Change the admin password if it was short
  or used elsewhere** (`./install_and_upgrade.sh`, answer n to "Keep these settings?").
- **Without an admin password nobody can sign in.** An empty one used to be accepted.

### Fixed
- **The uninstall** keeps nginx, PHP and the RTL-SDR driver when Raspberry-AeroLink is on the same Pi,
  as it does for Raspberry-SatWX.

## Raspberry-Downlink v1.11.1 (2026-12-22)

### Fixed
- **The Lindenblad in 3D.** About › Antennas showed only the four tilted wires in the 3D view, as
  the classic Lindenblad the gain pattern is worked out from. It now shows the parasitic version as
  you build it: the fed vertical dipole in the middle, the coax at its centre gap (centre to the
  top half, braid to the bottom half, in the Feed view) and the four wires in a lighter metal,
  labelled as not connected.

## Raspberry-Downlink v1.11.0 (2026-12-22)

### Added
- **Likes on the pictures.** Viewers can like each picture of a capture with the heart under it,
  once per picture per browser (tap again to take it back). The Captures list shows each pass's
  likes and the Statistics page the most liked pictures of the period. The browser is known by a
  random cookie (only its hash is kept); likes come only from the station's own pages, not from
  bots, and at most 120 in 10 minutes from one address. Deleting a capture deletes its likes.

## Raspberry-Downlink v1.10.0 (2026-12-22)

### Added
- **Timeline view on the Passes page**, as in Raspberry-SatWX: a List / Timeline switch shows each
  day as a 24-hour strip with night, twilight and day shaded, every pass a bar at its time, as
  high as its maximum elevation, coloured by satellite (ISS violet, the others pink) and marked
  decoded, nothing decoded or scheduled. A red line moves with the time and a pass being recorded
  pulses; tap a bar to open the pass. The choice is remembered in the browser.

## Raspberry-Downlink v1.9.0 (2026-12-22)

### Added
- **Frequency correction learned from the passes.** After each pass the station looks where the
  signal sat once the Doppler shift is taken out; an RTL-SDR whose crystal is a few ppm off shows
  every satellite too high or too low (5 ppm is 2.2 kHz at 437 MHz). Once three passes of two
  satellites agree, the next recordings use that correction (`rtl_sdr -p`), and it keeps learning.
  Settings `auto_ppm` (on) and `sdr_ppm` (a fixed correction per band or dongle). Admin >
  Reception > Frequency shows each dongle's checks.
- **A recording that stops early is picked up again.** When a band's recording ends before the
  pass does, the log says why (Raspberry-SatWX took the dongle, another pass, the RTL-SDR left USB,
  an rtl_sdr error) and the rest of the pass is recorded, up to three parts joined into one
  recording. Admin > Reception lists them.
- **Statistics page** (`/stats`, in the menu): each satellite's passes due, recorded and decoded
  over 7, 30 or 90 days, what they gave and the last success; the same table in Admin > Reception.
- **SatNOGS DB:** with `satnogs_upload` and your `callsign`, the decoded data frames (USP,
  Geoscan, SSDV) are shared with the SatNOGS DB as telemetry. Off by default.
  `redecode_digital.sh --satnogs` sends a pass decoded again.
- **Link previews:** a link to the station shared in a chat shows its name and description, and a
  capture's link its picture.
- `scripts/dev/test_decoders.py`: the frequency check on a real GEOSCAN-5 recording and on made-up
  signals, the correction's learning, the overlap rule and a GENESIS picture (also in CI).

### Changed
- **Overlapping passes:** of two passes on one RTL-SDR, the one more likely to give something now
  stays: each satellite's share of decoded passes on this station over 60 days, weighed with the
  pass's height (`clash_rule: history`, the default; `elevation` keeps the higher one, as before).
  The passes are rescheduled once after the update.
- Docs: frequency correction, early stops, statistics and SatNOGS in the user guide; why a 70 cm
  LNA matters for the 9600-baud satellites (hardware); `rtl_test -p` replaced in troubleshooting.

## Raspberry-Downlink v1.8.0 (2026-12-19)

### Added
- **Decode a data pass again** (`scripts/redecode_digital.sh`): the raw signal of each pass's data
  channels (Geoscan, USP, SSDV: the pictures and telemetry sent as data) is now kept as
  `<pass>-<MHz>.cs16` beside its recordings, for the newest passes of each satellite (setting
  `keep_data_recordings`, 3; about 120 MB for an 11-minute pass). Run the script without arguments
  for the list, with a number to decode that pass again, e.g. after changing the gain: its data
  pictures, telemetry and row on the site are replaced, its SSTV, APRS and voice stay.

### Changed
- `prune_disk.sh` also removes old kept data signals when the disk is still too full.

## Raspberry-Downlink v1.7.0 (2026-12-18)

### Added
- **The antenna in 3D** (About > Antennas): the calculated antenna as a model you can turn, zoom
  and view from the top, front or side, with its sizes labelled and its radiation pattern drawn
  around it as a coloured balloon. Drag to turn, pinch or Ctrl+wheel to zoom, full screen, and
  a slow turn. The flat drawing is one tab away.
- **The feed point up close:** a Feed view at true size shows where the coax's centre conductor
  and braid go, the gap between the halves and, on crossed antennas, the phasing line to the
  second element.
- **Matching to 50 Ω** under Connecting the coax: the feed point's impedance, what the coax sees
  directly or through a quarter-wave matching section (with the section's impedance, coax and
  length), the SWR and the signal lost to the mismatch.
- **Coax type picker** under every velocity factor setting: solid PE, foam PE, PTFE or air-spaced,
  with typical cable names.
- **Also to buy:** the hardware beside the cut list (mast, hub, insulators, connectors, ferrites,
  bolts, junction box, sealing), also on the printed sheet.
- **Wide view** (screens 992 px and wider): the model or drawing across the whole page, the
  settings below.

### Fixed
- The texts of the turnstile, eggbeater, Lindenblad, Yagi and crossed-V antennas, their coax steps
  and their pattern hints were missing from the language files (lost in v1.3.0's clean-up) and
  showed in English; they are back, in all nine languages.

## Raspberry-Downlink v1.6.0 (2026-12-18)

### Changed
- **The Daily map is a live map.** Today it shows every pass of the day on a zoomable map around
  the station, those still to come too (dashed): a satellite in range moves along its track with
  its reception area, and the pass in progress is picked by itself. The arrows, the date box and
  the strip of days go back to earlier days, with what each pass gave: tap a pass, on the map or
  in the list, for its time, elevation, result, APRS stations (on the map), voice and pictures,
  and a link to its capture. The day's SSTV pictures and the old map picture follow below.
- The amateur daily map job saves each pass's ground track, so past days are drawn from what was
  recorded; a pass without one (to come, or nothing recorded) is drawn from its orbit.

## Raspberry-Downlink v1.5.1 (2026-12-17)

### Fixed
- **Admin > Settings said "A pass is being recorded" on every save.** Its check still used the
  name of v1.4.0's ISS recorder, which v1.5.0 renamed, so it matched every process; it now looks
  for `receive_sat.sh` and saves when nothing is recording.
- **The amateur daily map wasn't redrawn after each pass** since the split (it waited for a
  `daily_map` setting that went with the weather half); it was only redrawn by the install.

### Changed
- The Passes page and a pass's details on the Satellites tab name each RTL-SDR by its serial, like
  Admin > Settings (`SN 3 Blog V4`); its USB position (`#0`) is in the tooltip.

## Raspberry-Downlink v1.5.0 (2026-12-17)

**One list of satellites, one RTL-SDR per band.** Tagged `sep-1.5.0`.

### Changed
- **The ISS is a satellite like the others.** One setting, `satellites`, names everything recorded
  (`ISS NO-44 UMKA-1@2026-12-05..2026-12-08 …`); the ISS switch on Admin > Passes, `iss_sstv`,
  `iss_sstv_dates`, the ISS frequency settings, `iss_aprs`, `iss_voice` and `ham_sats` are gone.
- **Every pass records every downlink** of the satellite: the ISS's APRS (437.825 and 145.825),
  SSTV (437.550 and 145.800; decoded on every pass, so nothing needs setting for an ARISS event),
  crew voice (145.800) and cross-band repeater (437.800); the other satellites' SSTV, APRS, voice
  and pictures as data, as before.
- **One RTL-SDR per band:** `sdr_70cm_device` and `sdr_2m_device` (empty = automatic, a serial, an
  index, part of the model name, or `meteor` for Raspberry-SatWX's Meteor dongle and antenna),
  `sat_sdrs` for a satellite's own dongle (`SO-50=3`, `ISS/2m=1`), `bias_tee_70cm` and
  `bias_tee_2m`. Admin > Settings > Receiver lists the dongles by serial for both bands.
- **Both bands at once:** a satellite with 2 m and 70 cm downlinks (the ISS, SONATE-2, IO-86)
  records both at the same time when each band has its own dongle; the pass keeps the SSTV
  pictures of both (numbered on), one APRS map with the stations of both, the voice, and a
  spectrogram per band (`-spectrogram-2m` or `-spectrogram-70cm` for the other band). The Passes
  page's live panel shows the other band in a second row, and the Satellites tab's pass details
  list each band's RTL-SDR, gain and bias tee.
- **Overlaps:** of two passes overlapping on one dongle the higher one stays, the ISS included. A
  pass's main band takes its dongle from another pass's second band.
- `min_elevation` and `default_gain` replace `iss_sstv_min_elevation` and `iss_sstv_gain`;
  `sdr_gains` takes `70cm=` and `2m=` (and the recording's band decides on a dongle that has both).
- `scripts/satellite.sh` replaces `ham_sat.sh`, `switch.sh` and `iss_event.sh`; it also shows each
  band's dongle. `receive_sat.sh` records every satellite (`receive_iss.sh` and `iss_voice.sh` are
  gone; `receive_iss.sh` stays as a wrapper for passes scheduled before the update).

### Upgrading
- The install moves the old settings in `settings.local.yml`: the list becomes `satellites` (with
  `ISS` first when the ISS was on), `iss_sdr_device` becomes `sdr_70cm_device`, `sdr_2m: meteor`
  becomes `sdr_2m_device: meteor`, the ISS's minimum elevation and gain become `min_elevation` and
  `default_gain`, `iss_bias_tee` sets both bias tees. Check Admin > Settings > Receiver afterwards:
  with a 2 m antenna on a dongle of its own, pick it as the 2 m RTL-SDR.
- The passes are scheduled again once, with the orbits in `tmp/sats.tle`.

## Raspberry-Downlink v1.4.0 (2026-12-12)

- **Admin > Settings lists the RTL-SDRs by serial number.** "Amateur dongle" (`iss_sdr_device`)
  is a drop-down of the RTL-SDRs on the Pi (on USB now, or in the last schedule's list), each
  shown as serial · model · role, plus Automatic. "2 m satellites' RTL-SDR" (`sdr_2m`) names its
  two choices by the dongle each means instead of iss / meteor. Leaving a drop-down alone saves
  nothing. To stop sharing a dongle with Raspberry-SatWX, set `sdr_2m` to the amateur dongle.

## Raspberry-Downlink v1.3.1 (2026-12-12)

- **Fixed:** the Captures page lost its styling in v1.3.0 (grey square filter buttons and day
  heads, the day's thumbnails not folding), and a few other rules went with it (the satellite
  status colours on About, folding on the Daily map). The clean-up of unused CSS had cut some
  comments in half, so the browser skipped the rules after them.

## Raspberry-Downlink v1.3.0 (2026-12-11)

**A clean-up after the split.** Tagged `sep-1.3.0`.

### Changed
- Admin > Passes has one switch, the ISS ("Records every ISS pass: SSTV pictures during ARISS
  events, the APRS stations it relays, the crew's voice and its cross-band repeater"); it no longer
  speaks of Meteor passes. In Admin > Settings it is "Record the ISS", and the gain and minimum
  elevation settings say they are for every amateur satellite.
- Admin > Reception shows the gains each satellite decoded at, the self-test and the gain sweep.
  The frequency correction and horizon map, which were worked out from Meteor passes, are gone.
- Every page is the amateur half only: the Weather / Amateur bar code, the Meteor live panel, the
  weather daily maps and time-lapses, the Meteor-M tab, the station warning for failed Meteor passes
  and the weather image legend are gone from the web panel. Weather captures left from before the
  split are listed only on Admin > Captures (marked Weather), to delete.
- The map page is `sat-map.html` and its orbit file `orbits.tle` (the install moves the old one).
- Only the RTL-SDR drivers are installed: the Airspy, HackRF, MiriSDR and SDRplay tasks are gone,
  and the install no longer removes Raspberry-SatWX's Mirics blacklist on a shared Pi. The setup
  questions, the install summary and the verification tool know RTL-SDRs only.
- Packages that were only for SatDump or the weather images are no longer installed (gmic, jq, the
  GL, Fortran, OpenBLAS, TIFF, Xft, VOLK development packages, pyproj); already installed ones stay.
- Band scan: the Meteor band preset is gone (Raspberry-SatWX's dongle is never scanned here).
- Station alerts no longer have an empty "failed passes" check; the overlap selector compares
  amateur passes only; the spectrogram script keeps only the whole-band drawing.
- About 380 unused language strings and the weather CSS are removed; the docs no longer describe
  the Meteors as this station's own.

### Updating
- Nothing to do: run the install as usual. The ISS switch's sudo rule loses its Meteor commands.

## Raspberry-Downlink v1.2.0 (2026-12-11)

**No more SatDump.** Tagged `sep-1.2.0`.

### Changed
- Raspberry-Downlink doesn't install SatDump any more. It records with the RTL-SDR tools and decodes
  with its own scripts; SatDump was only there for the coastline on the APRS and daily maps. That
  coastline (Natural Earth, public domain, simplified to about 1 km: 2.6 MB) now comes with the
  project (`scripts/image_processors/maps/`). A new install is about 130 MB smaller and needs no
  SatDump package or build for its release.
- Gone with it: the SatDump packages in `software/`, the SatDump build scripts, SatDump's settings,
  the SDRplay API and plugin tasks, and the SatDump checks of the verification tool.
- The install waits for a running ISS or amateur pass (and Raspberry-SatWX's Meteor pass on the
  same Pi) before it starts.
- The receivers table says the other receivers are not supported for amateur recordings yet.

### Updating
- A Pi with Raspberry-SatWX: nothing changes, SatWX keeps SatDump.
- A Pi with only Raspberry-Downlink keeps the SatDump it installed before; remove it with
  `sudo apt remove satdump && rm -rf ~/.config/satdump` if you like. The uninstall removes it too.

## Raspberry-Downlink v1.1.0 (2026-12-11)

**Telemetry from the picture satellites.** Tagged `sep-1.1.0`.

### Added
- The Space-π (USP) and Geoscan cubesats send their housekeeping telemetry in the same data
  channel as their pictures. The station now reads it with SatsDecoder while it puts the pictures
  together: power, temperatures, radio, attitude, with SatsDecoder's own labels. A pass's page shows
  a folded table per message type: the newest values, and the range where a value changed during
  the pass. The log names how many messages were decoded. Satellites: UMKA-1, VIZARD-METEO,
  SAKHACUBE, UTMN-2, MONITOR-4, MONITOR-3, QMR-KWT-2, HYPERVIEW-1G, LUCA, GEOSCAN-2/4/5, 239ALFEROV.
- A pass with telemetry and no picture now counts as decoded.

### Fixed
- The upgrade from 2.x stopped at step 4 ("Script permissions (receive_meteor.sh)"): the task now
  lists `receive_iss.sh`.
- The install falls back to the public Raspberry-SatWX repository when the private one can't be
  cloned (a deploy key opens one repository only).

## Raspberry-Downlink v1.0.0 (2026-12-11)

**The split: amateur satellites only.** Tagged `sep-1.0.0` (the numbering starts again; the tags
`v1.x` still name the releases before 2.0). The weather satellites moved to a project of their own,
**[Raspberry-SatWX](https://github.com/holifo/raspberry-satwx)** (Meteor LRPT and the geostationary
dish, with every page, map and tool they had). Raspberry-Downlink keeps the ISS (SSTV, APRS, voice,
the repeater) and the other amateur satellites. See [two projects](docs/two_projects.md).

### Updating a station from 2.x
- A station that records Meteor or a dish: the install offers to set up Raspberry-SatWX beside it
  (`~/raspberry-satwx`, cloned from the same GitHub account, its own web panel on port 8080 when
  this one has 80). Raspberry-SatWX's install takes the weather settings, captures, recordings,
  daily maps and time-lapses with it, once; this station's database is copied to
  `panel.db.before-satwx-<date>` first. Answer no and the weather captures stay in the database
  but nothing weather is recorded any more.
- The old geostationary service (`rd1-geo`) and its cron job are removed; SatDump stays installed
  (the APRS and daily maps use its map data), and its composite config is left to Raspberry-SatWX.

### Two projects on one Pi
- Both run as the same user and share `~/.ground-station`: which RTL-SDR each one records with,
  Raspberry-SatWX's Meteor passes and the recording in progress, this project's passes.
- Each schedules and removes only its own `at` jobs.
- With `sdr_2m: meteor` the 2 m satellites still borrow the Meteor dongle and antenna: a recording
  is cut short or skipped before Raspberry-SatWX's next Meteor pass, and its Meteor pass stops one
  still running. Maintenance reboots wait for both projects' passes.
- Band scan, the self-test and the gain sweep leave Raspberry-SatWX's dongle alone.

### Changed
- The site is the amateur half only: no Weather / Amateur bar, Home without the Meteor tiles,
  Admin > Passes with the ISS switch only, Admin > Settings without the weather sections.
- Orbits: only the ISS's and the amateur satellites' (no Meteor TLEs, no `orbit.tle`).
- Setup questions: no receiver, Meteor gains, bias tee or image-label questions.
- Logo tagline "ISS · SSTV · APRS · AMATEUR SATELLITES"; README, user guide and docs rewritten for
  the amateur station; screenshots remade.

### Removed (now Raspberry-SatWX's)
- Meteor recording and re-processing, the daily weather maps and time-lapses, the image label,
  the channel, rain and capitals images, the geostationary dish, the receivers other than
  RTL-SDR, and the upgrade from raspberry-noaa-v2, with their settings and docs.

## Raspberry-Downlink v2.24.0 (2026-12-11)

Satellites and modes checked again (AMSAT's live lists, SatNOGS DB, ARISS, WMO OSCAR, 11/12/2026).

- **New: SO-131** (UNNE-1B / HADES-E2, AMSAT-EA, launched 01/10/2026): FM repeater on 436.888 MHz,
  recorded and cleaned like the other repeaters. Add `SO-131` to `ham_sats`.
- **QMR-KWT-2:** its FM repeater (436.950 MHz, switched on for announced days) is recorded in the same
  pass as its SSTV and USP pictures.
- **Six-digit NORAD numbers:** satellites launched since mid-2026 have numbers above 99999 (Alpha-5 in
  TLEs, `A1101`), which `predict` can't read. The orbit download accepts them and renames them in
  `tmp/ham.tle` (90000 + the last four digits, checksums recomputed); pages show the real number.
- **Removed: Nanozond-1** (re-entered 20/04/2026). A setting that still names it is accepted; the
  name is left out.
- **ISS SSTV events:** Series 33 (2–6 October) and Series 35 (9–16 November) added; Series 34 was
  437.550 MHz only (not 145.800).
- About's Meteor-M facts re-checked (M2-3 and M2-4 operational, M2-5 still planned for 2027 or later).

## Raspberry-Downlink v2.23.4 (2026-12-11)

### Changed
- **README and docs refreshed:** the README links to a live station, shows the live decode panel,
  and "What is new" covers all of 2.23; the docs call the dongles Meteor, Amateur and LRIT
  throughout, describe Admin > Settings's tabs and the gain sweep's 0.9 dB start, and the
  screenshots page has Admin > Settings, Admin > Reception and a live decode panel again. A broken
  link in troubleshooting is fixed.
- **Screenshots remade** from the current web panel (`make_screenshots.sh` now also takes
  `live-decode`, `admin-settings` and `admin-reception`).
- **Code tidied:** unused imports and variables removed (Python checked with ruff, the shell
  scripts with shellcheck), `validate_yaml.py` rewritten (same output, closes its files),
  `schedule.sh` explains an unknown option instead of ignoring it.

## Raspberry-Downlink v2.23.3 (2026-12-10)

### Fixed
- **Gain sweep suggested too much gain.** Its first step was gain 0, which `rtl_sdr` takes as
  *automatic* gain, so the "dongle's own noise" it measured against was far too loud and every
  suggestion came out several dB high (on one station 37.2 and 44.5 dB where about 25 and 34 dB
  were right). The sweep now starts at 0.9 dB. Run it again on Admin > Reception and use its new
  suggestion.
- **An amateur pass whose RTL-SDR was in use recorded nothing and then failed to decode** (`usb_claim_interface
  error -6`, "Recorded 0 s of audio", a Python traceback from the SSTV decoder). Before recording,
  `receive_iss.sh` and `iss_voice.sh` now wait up to 45 s for the dongle to be free and log which
  program holds it (`rtlsdr_list.py holders INDEX`); a pass whose dongle stays busy, or whose
  recording comes back empty, is shown on the Passes page as "SDR busy" instead of being decoded.
  The SSTV decoder no longer fails on an empty recording.

## Raspberry-Downlink v2.23.2 (2026-12-10)

### Changed
- **The dongles are named Meteor, Amateur and LRIT** on Admin > Live log, Reception (gain sweep)
  and Band scan (were Meteor, ISS and Geostationary dish), and in Admin > Settings ("Amateur
  dongle", "LRIT dongle"). `sdr_gains` takes the same names: `meteor=max amateur=30 lrit=40`; the
  old `iss=` and `geo=` keep working, and the gain sweep now suggests the new names.

## Raspberry-Downlink v2.23.1 (2026-12-10)

### Changed
- **Admin > Settings in tabs.** The sections (Station, Receiver, Weather satellites, Amateur
  satellites, Images, Image label, Maps, Web panel, Discord, Housekeeping) are tabs now, one shown
  at a time: a list on the left on wide screens, a scrolling strip on phones. A dot marks a tab with
  unsaved changes (red: an error), the page opens on the tab with an error or the one used last
  (`#station`, `#amateur`, … in the address open that tab), and "Find a setting" still searches every
  section. One Save button saves the changes of all tabs.

## Raspberry-Downlink v2.23.0 (2026-12-10)

### Added
- **Gain per receiver** (`sdr_gains`, [gain](docs/gain.md)): `meteor=max iss=30`, or an RTL-SDR's
  serial. Every recording on that receiver uses it (the Meteors, the ISS, the other amateur
  satellites, the ISS's 2 m band, the band scan, the self-test), over the satellites' own gains; a
  satellite's own `sat_gains` entry still wins.
- **Gain sweep** (Admin > Reception): two seconds at each gain step on every RTL-SDR; suggests the
  lowest gain where the antenna's noise stands 6 dB over the dongle's own, never one that
  overloads, with a graph per dongle and a button to save the suggested `sdr_gains`.
  `scripts/selftest.sh sweep` from SSH.
- **The ISS on both bands, every downlink at once**: on 70 cm APRS (live), SSTV and the repeater
  from one recording; on 2 m voice, SSTV and APRS from the second RTL-SDR, every pass whatever the
  date. One pass keeps the pictures of both bands and one APRS list and map
  ([ISS](docs/iss_sstv.md)). The live panel shows the APRS list and the SSTV picture together.

### Fixed
- An amateur satellite starting while an ISS pass was still being decoded showed up in the
  Passes page's live panel as the ISS for minutes: a pass now gives up the panel when its
  recording ends. The panel's "no picture yet" text no longer speaks of the ISS for another satellite.
- HADES-SA (GENESIS): the "frames" count was sync words found in noise (2,583 in a pass): it now
  counts packets with their training bytes, split into telemetry and picture packets, with the
  baud rate heard, shown on the capture's page.
- A channel taken from the full-rate recording (now the 70 cm SSTV channel, 10 kHz from the middle)
  has the dongle's DC offset taken out first.
- Re-processing a Meteor pass keeps the gain it was recorded with.

## Raspberry-Downlink v2.22.0 (2026-12-07)

### Added
- **Cloudflare Tunnel** ([how](docs/cloudflare_tunnel.md)): setting `cloudflare_tunnel` (`off`,
  `quick`, `named`). The install puts in `cloudflared` from Cloudflare's apt repository and the
  service `rd1-cloudflared`, which connects out to Cloudflare, so visitors reach the web panel
  without seeing the station's IP address and no router port has to be open. `quick` gives a free
  random `*.trycloudflare.com` address to try it; `named` uses your own hostname on a domain in
  Cloudflare, with the tunnel's token (asked by the setup questions, kept in
  `config/settings.local.yml` and `/etc/rd1-cloudflared/env` only).
- nginx takes the visitor's address from Cloudflare's `CF-Connecting-IP` header, only for
  connections from the Pi itself, so bans, Analytics and countries keep working; the admin pages'
  HTTPS redirect is skipped for visits through the tunnel.
- Admin > Security shows the tunnel: off, connected (with the address and connections) or not
  running. `scripts/cloudflare.sh` shows the same from SSH.
- Setting `off` removes the service again; so does the uninstall.

## Raspberry-Downlink v2.21.1 (2026-12-07)

### Changed

- **A geostationary satellite is one more weather satellite.** The site now only separates weather
  from amateur satellites: the dish's full disks are listed with the Meteor passes in Captures
  (with a filter chip of their own and small blue marks in the 30-day overview), and the separate
  Geostationary view is gone.
- The **Satellites map** shows the geostationary satellite as a blue diamond over the equator, with
  the area that can see it and a legend line (receiving, dish direction).
- The weather half's **Passes, Captures and Satellites** pages show a line with the dish's state,
  signal and direction; the weather tab under the menu names the satellite next to METEOR-M2.
- **Admin > Settings** has two satellite sections, **Weather satellites** (the Meteors and the dish)
  and **Amateur satellites** (the ISS and the others); Admin > Captures lists the full disks under
  Weather.

## Raspberry-Downlink v2.21.0 (2026-12-07)

### Added

- **Geostationary weather satellites** (extra, public issue #8). A small dish with a 1.7 GHz LNA,
  pointed at one of them, gets full-disk pictures of the Earth all day: ELEKTRO-L5, ELEKTRO-L4,
  ELEKTRO-L3, GK-2A, GOES-19, GOES-18, FY-4A or FY-4B, their LRIT or HRIT broadcast, decoded by
  SatDump 1.2.3. It needs a receiver of its own (an RTL-SDR other than the Meteors' and the ISS's,
  or an Airspy, HackRF, SDRplay or MiriSDR); the Meteor passes are not affected.
  - `scripts/geo.sh list` shows which satellites are in your sky and where to point the dish
    (azimuth and elevation); `scripts/geo.sh ELEKTRO-L5 lrit` starts one, `scripts/geo.sh` shows the
    signal and the newest pictures, `scripts/geo.sh --off` stops. Also in Admin > Settings >
    Geostationary dish (settings `geo_sat`, `geo_mode`, `geo_receiver`, `geo_sdr_device`,
    `geo_gain`, `geo_bias_tee`, `geo_interval`, `geo_keep_days`).
  - A new service, `rd1-geo`, runs SatDump without stop while a satellite is set (and only checks
    the settings once a minute while none is). Every 10 minutes the finished picture sets become
    captures: every channel and SatDump's colour composites, one set per `geo_interval` minutes
    (60 by default), kept `geo_keep_days` days (7).
  - **Captures > Geostationary** in the weather half: the dish's signal (SNR, decoder lock) and
    direction, a 7-day overview and each full disk with its pictures. The Home tab shows the newest
    one and a warning when the dish stops receiving; the Live log and Admin > Captures know it too.
  - Not tested with a real dish yet: reports are welcome. See [geostationary](https://github.com/holifo/raspberry-satwx/blob/main/docs/geostationary.md).

### Changed

- The Meteor checks (the maintenance reboot, re-processing, the 2 m satellites' wait, the Live
  log's "recording") now look for SatDump's Meteor pipeline only, so the dish's SatDump, which runs
  all day, doesn't count as a pass.

## Raspberry-Downlink v2.20.2 (2026-12-07)

### Fixed

- **HTTPS through DuckDNS asks for your DuckDNS name** (public issue #10). The install asked for
  the e-mail address and token but never for `web_server_name`, so on a station that kept the
  example value the HTTPS step stopped with "tls_auto needs web_server_name". The install now asks
  for it right after the HTTPS question (`mystation` is enough; `.duckdns.org` is added), once on an
  upgrade. [HTTPS](docs/tls_webserver.md) shows how to set it without the questions.

## Raspberry-Downlink v2.20.1 (2026-12-06)

### Changed

- **The Live log is only in the Admin panel.** It is no longer in the top menu, even when you
  are signed in; open it from the Admin tabs (Admin > Live log), which now show above it. The
  Home tab's status button opens it only for the admin, Passes for everyone else.

## Raspberry-Downlink v2.20.0 (2026-12-06)

### Added

- **Repeat offenders are banned.** 10 wrong admin sign-ins from one address within 15 minutes
  ban it, and each new ban lasts longer: 15 minutes, 6 hours, 7 days, then 30 days. An address
  banned from the internet gets nothing from the site; one on the home network is only kept from
  signing in, for 15 minutes at most. **Admin > Security** lists the wrong sign-ins (kept 30 days)
  and the bans, with a button to lift one.
- **Security headers** on every page: HSTS over HTTPS (browsers then always use HTTPS for the
  station's name), a Content-Security-Policy (only the site's own files and the CDNs it uses may
  load scripts and styles; no plug-ins, no framing by other sites, forms post only to the site),
  and a Permissions-Policy (no camera, microphone or location).

### Changed

- **The Live log needs the Admin sign-in.** It leaves the top menu until you sign in, and the
  Home tab's status button opens Passes instead. The station status on the Home tab stays public.
  Setting `live_log_public` (off) opens it to everyone again.
- Page analytics no longer count your own views while you're signed in to Admin.

## Raspberry-Downlink v2.19.1 (2026-12-06)

### Fixed

- The install no longer lets the web panel's plain port be the same as the HTTPS port: with both on
  443, nginx refused to start ("no ssl_certificate is defined … in sites-enabled/default") and the
  web panel went offline. The setup question now refuses that answer, and the install stops before
  touching nginx, saying which port to change.

## Raspberry-Downlink v2.19.0 (2026-12-06)

### Added

- **Countries in Admin > Analytics**: a world map shaded by views and a list with flags, the
  home network on its own line. The country is looked up on the Pi in DB-IP's free IP to
  Country Lite list (CC BY 4.0), which `scripts/geoip_update.sh` downloads (about 20 MB) when the
  install finds it missing and then on the 4th of each month; only the two-letter code is kept with
  a view, and no visitor address is sent anywhere. Only with `page_analytics`; views from before the
  update have no country.
- **Sign out of Admin.** The admin pages now sign in on their own page (`/admin/login`) instead of
  the browser's password box, which browsers can't forget until they close. **Sign out** is at the
  right end of the admin tabs. "Keep me signed in" lasts 30 days on that device, otherwise 12 hours.
  Changing the admin password signs every browser out. The wrong-password limit (10 tries in 15
  minutes per address) stays.

## Raspberry-Downlink v2.18.0 (2026-12-06)

### Fixed

- **Meteor captures since v2.17.0 were missing from the site.** v2.17.0 added three database
  columns, but the update script didn't apply that change on stations, so every Meteor pass from
  then on made its pictures and then failed to save its row: the Captures page didn't list it and
  the pass stayed scheduled. The install now adds the columns and, in step 5, gives those passes
  their rows back from the pictures on disk (and redraws the daily maps). A syntax check now fails
  when a database change isn't in the update script's list.

### Added

- **Admin > Analytics** (`/admin/analytics`): who looks at the web panel. Views and visitors per
  day (7, 30, 90 or 180 days), the time of day, the most viewed pages and captures, where visitors
  came from, the share from the internet and from home, devices, browsers and languages. Counted
  in the station's own database: no address is stored and nothing is sent anywhere; a visitor is
  counted once a day and can't be followed from day to day; the admin pages, bots and link previews
  are left out; views older than 180 days go by themselves, and the page can delete them all.
  Setting `page_analytics` (on; Admin > Settings, Housekeeping).
- The docs say how to change the admin password.

## Raspberry-Downlink v2.17.3 (2026-12-06)

### Changed

- **Passes page:** tapping a finished pass that was captured opens its capture page (pictures,
  spectrogram, recording). Upcoming passes, and past ones without a capture, still open the
  Satellites tab with the pass's track drawn. The row's tooltip says which.

## Raspberry-Downlink v2.17.2 (2026-12-06)

### Fixed

- **Pictures didn't load** after v2.17.0: the pages link each picture by its path on disk
  (`/srv/images/…`), which the old nginx rule happened to serve because it matched `/images/`
  anywhere in an address. The tightened rule only matched addresses starting with `/images/`;
  `/srv/images/` and `/srv/videos/` are now served too, still as prefixes only.

## Raspberry-Downlink v2.17.1 (2026-12-06)

### Fixed

- **HTTPS done for you:** the install stopped at "Certificate there?" with "Permission denied":
  lego keeps its certificate folder readable by root only, and the check didn't run as root.
- **DuckDNS token question:** the token is no longer shown on the screen while you type or paste
  it (like the password), and stray control characters from a paste are dropped.

## Raspberry-Downlink v2.17.0 (2026-12-06)

### Security

- **Admin pages:** the login is checked in constant time, and after 10 wrong logins within 15
  minutes from one address that address gets "Too many wrong logins" for 15 minutes (each wrong
  login is logged with its address). Every admin form now carries a token made from the admin
  login and the date as well as the same-site check, so a page on another site can't make a
  logged-in browser delete or change anything. Deleting one pass or capture is a form now, not a
  link. Admin pages are never cached.
- **Pages:** sent with `X-Frame-Options`, `X-Content-Type-Options` and `Referrer-Policy`; PHP errors
  go to the log instead of the page (the test server still shows them).
- **nginx:** no folder listings (`autoindex off`), no dot files, no server version; the leftover
  `/upload` location (it listed `/srv/audio`) is gone; `/images/`, `/videos/` and `/recordings/` are
  matched as prefixes only.
- **sudo:** `www-data` may run `atrm` only as the station user (it was as any user, root included).

### Added

- **HTTPS done for you** (setting `tls_auto`): with a DuckDNS name the install gets a free Let's
  Encrypt certificate through DuckDNS's DNS check (no port to open for it; Debian's `lego`),
  renews it daily from root's cron and serves HTTPS. The setup questions ask once for the e-mail
  address and the DuckDNS token (kept in `settings.local.yml` and `/etc/rd1-tls`, root only). With
  HTTPS on, plain-HTTP admin pages redirect to HTTPS (`tls_public_port` when the router forwards
  another port). The install summary shows the certificate's end date
  ([how](docs/tls_webserver.md)).
- **Nightly backups** (`backup_dir`, `backup_keep`, `backup_images_days`): the database, settings
  and the last days' pictures as one file on a USB stick or share at 02:47;
  `scripts/restore.sh FILE` puts one back ([how](docs/backups.md)). Replaces the old
  `scripts/tools/db_backup.sh`.
- **Station alerts** (`discord_alerts`): every 10 minutes `scripts/alerts.sh` checks for 3 failed
  Meteor passes in a row, a missing RTL-SDR, a disk 95 % full, a Pi at 80 °C, under-voltage, orbits
  over two days old and the HTTPS certificate; each problem is posted to Discord once, daily while
  it lasts and when fixed, and shows on the Home tab ([how](docs/discord.md#alerts)).
- **Pruning by free space** (`prune_disk_percent`, default 90): hourly, the oldest captures go
  while the image disk is fuller than that; the last day is never touched ([how](docs/pruning.md)).
- **Admin > Reception:** the frequency correction (PPM) to set, measured on every Meteor pass from
  SatDump's carrier loop less the Doppler shift; the gain that decodes best per satellite (median
  quality and SNR of passes above 25°, decoded share for the amateur ones); a horizon map of where
  across the sky the Meteor decoder holds lock, with the lowest elevation that decodes per
  direction; and a ten-second **self-test** of each RTL-SDR (samples arriving, level, clipping,
  strong signals nearby). New database columns `freq_offset`, `ppm` and `sky` (migration 15),
  filled from this version's passes on.
- **Phone app:** the panel can be installed on a phone's home screen (icon, full screen, quick
  start, the last pages offline) and, on the Home tab, notifications before a pass (5–30 min) and
  for new pictures, while the panel is open in a tab or as the app. Needs HTTPS.
- **Checks on GitHub:** every push to the public repo runs `scripts/dev/check_syntax.sh` (shell,
  PHP, Python, JavaScript, JSON, the settings against their schema) and the web panel test.

### Changed

- Admin tabs scroll sideways on a phone instead of widening the page.
- `docs/tls_webserver.md` rewritten; new `docs/backups.md`; alerts in `docs/discord.md`; disk-space
  pruning in `docs/pruning.md`.

## Raspberry-Downlink v2.16.0 (2026-12-06)

### Added

- **Gain per amateur satellite or band:** new setting `sat_gains` (Admin > Settings, next to the
  ISS gain), a space-separated list of `NAME=dB`, where `NAME` is a satellite (`ISS`, `UMKA-1`,
  `SO-50`, …), a band (`2m`, `70cm`) or `ISS-VOICE` for the ISS's 2 m voice recording; a
  satellite's own entry wins over its band's. Empty (the default) keeps `iss_sstv_gain` for all,
  as before. The gain used goes in the log line "Recording …", on the capture and in the pass plan
  on the Passes page and the Satellites tab ([how](docs/ham_sats.md#gain)).
- **Screenshots of the Home tab** in the README and [the screenshots page](docs/webpanel_screenshots.md).

## Raspberry-Downlink v2.15.0 (2026-12-06)

### Added

- **Home tab**, the new start page (`/` and `/home`, first in the menu): the station at a glance,
  for weather and amateur satellites together.
  - **Station status:** receivers, temperature, disk and uptime, amber or red when a receiver is
    missing, the Pi runs hot or the disk is almost full, and "Recording now" with a link to the
    live view during a pass.
  - **Next pass** with a countdown (a progress bar while it records) and the five passes after it;
    each opens its track on the Satellites tab.
  - **Best pass in the next 24 hours**, the highest one.
  - **Latest pictures:** the newest weather and amateur capture and today's daily maps.
  - **Today:** passes decoded per half, and the Meteors' signal quality over 7 days.
  - **Sun and moon** at the station: sunrise, sunset, twilight, the moon's phase, how much of it is
    lit and the next full or new moon (worked out on the Pi).
  - **Notes:** the last 3 Meteor passes failed, an update is available or pulled but not
    installed, an ARISS or amateur-satellite SSTV event in the next 30 days, a Meteor sending
    daylight channels only.
  - **Space weather** (new setting `space_weather`): NOAA SWPC's planetary K index now, its
    highest in the last 24 hours and the forecast for the next 24, fetched once an hour by
    `scripts/space_weather.sh` from services.swpc.noaa.gov. It reads both the old and the 2026 file
    layout. **Off by default:** turn it on in Admin > Settings (Housekeeping) if you want the Pi to
    fetch it.
- The top menu keeps its seven items on one line on every screen size.

## Raspberry-Downlink v2.14.1 (2026-12-06)

### Fixed

- **Admin > Captures:** long satellite names (VIZARD-METEO, LOBACHEVSKY, GEOSCAN-2, …) and the
  SSTV/APRS label ran into the date. The name column is wider, a name that still doesn't fit ends
  with "…" (the full name shows on hover), and phones now show the satellite name too.

## Raspberry-Downlink v2.14.0 (2026-12-06)

### Added

- **Admin > Captures lists every capture**, with All / Weather / Amateur filters and their counts.
  Before, only the Meteor captures were listed, so ISS and other amateur satellite captures could
  not be deleted from the web panel. SSTV and APRS captures carry a small label.

### Changed

- **Deleting a capture removes all of its files:** pictures and thumbnails in the satellite's
  folders, the recording (Meteor `.cadu`, the ISS's and amateur satellites' `.wav`, the repeater
  `.wav`, `.kss`/`.ssdv` data), the kept Meteor product and time-lapse frame, then the folders left
  empty. The new `scripts/delete_captures.sh` does it as the station user (a new command in the
  web panel's sudo rule; the install adds it), because those folders aren't the web server's. The
  day's daily map is redrawn afterwards. From SSH: `scripts/delete_captures.sh ID…`.
- Bulk delete now checks that the form came from the web panel itself, like the other admin forms,
  and the page keeps the filter and page you were on.

## Raspberry-Downlink v2.13.1 (2026-12-06)

### Changed

- **Passes page:** each pass's line also shows the gain (and "Bias tee" when it is on). On phones
  the line keeps to the frequency, receiver and gain, so it no longer runs into the elevation bar;
  the mode is in the pass details.
- **Satellites tab:** long values in the satellite details (the downlink list) wrap instead of
  making the box scroll sideways.

## Raspberry-Downlink v2.13.0 (2026-12-06)

### Added

- **What each pass records, on the Passes page:** under its times every pass shows its frequency and
  mode (137.900 LRPT, 437.825 APRS, 436.080 SSTV Robot 36, …) and the RTL-SDR it uses (index and
  model; amber when it shares the Meteors' dongle).
- **Pass details on the Satellites tab:** tapping a pass (there or on the Passes page) opens a box
  beside the map with its times, maximum elevation, where it rises, its status and a link to the
  capture, every frequency it records or decodes from the same recording with the decoder, the
  receiver (model and serial, own or shared), gain and bias tee, the recording (SatDump live or the
  whole-band rtl_sdr recording) and the largest Doppler shift to expect.
- The scheduler stores this for each pass (`scripts/tools/pass_plan.py`, database column
  `predict_passes.plan`); the update reschedules once so the passes already scheduled get it.

## Raspberry-Downlink v2.12.2 (2026-12-05)

### Fixed

- The Satellites tab's details box stayed on "Loading map…" (both halves) since v2.12.0: the new
  pictures-as-data downlink text read a list that the page hands over as an object, and the script
  stopped there.

## Raspberry-Downlink v2.12.1 (2026-12-05)

### Fixed

- A night pass whose images were all dropped (METEOR-M2 3 now sends only daylight channels 1, 2, 3)
  logged two `convert: unable to open image` errors when the northbound rotation found nothing to
  turn. It now skips quietly.
- `scripts/ham_sat.sh status` shows the status, the same as `scripts/ham_sat.sh` with nothing after it.

## Raspberry-Downlink v2.12.0 (2026-12-05)

### Added

- **More amateur satellites, and pictures sent as data** ([other amateur satellites](docs/ham_sats.md)).
  The catalogue grows from twelve to twenty-three:
  - **SSDV**: HADES-SA (SO-127), decoded by the station's own GENESIS demodulator (both speeds,
    every packet checked by SSDV's error correction), and AO-123's 9k6 SSDV.
  - **USP pictures** of the Space-π cubesats (UmKA-1, VIZARD-meteo, SakhaCube, UTMN-2, Monitor-3/4,
    QMR-KWT-2, Nanozond-1, HyperView-1G, Luca) and **Geoscan pictures** (Geoscan-2/4/5,
    239Alferov), through gr-satellites and SatsDecoder.
  - **FM voice repeaters**: SO-50, AO-123 and PO-101, noise-filtered like the ISS's voice, only the
    stretches with someone talking kept.
  - A pass decodes every downlink of its satellite inside the recorded band: a UmKA-1 pass gives
    both its SSTV and its data pictures, an AO-123 pass its repeater voice and its SSDV.
- **"Pictures sent as data"** on a capture's page (frames and pictures per channel), a legend row,
  and the downlinks in the Satellites tab's details.
- **`ham_digital`** setting: installs GNU Radio and builds gr-satellites (about 700 MB with the
  build tools, about 30 minutes on a Pi 4) for the USP, Geoscan and AO-123 pictures. Off by default;
  HADES-SA, SSTV, APRS and voice don't need it.

### Not tested on the air

The decoders were tested with simulated signals (HADES-SA: all 31 packets of a picture down to
5 dB SNR) and synthetic frames; please report a pass that should have given a picture.

## Raspberry-Downlink v2.11.0 (2026-12-05)

### Added

- **Every image the channels allow, by itself.** Each Meteor pass now checks which channels it
  sent and which carry a picture, and makes every extra image those channels allow; the log says
  what was made and what wasn't possible and why
  (e.g. "channels sent 1,2,4, with a picture 1,2,4; made: day cloud phase (3.7 um)").
- **Day cloud phase (3.7 µm)** for passes with channels 1 and 4 (METEOR-M2 4): ice cloud tops pink
  to magenta, water clouds, desert and warm land yellow to green, sea blue.
- **The channels a pass sent** on its page (Channels 1 2 3; daylight channels amber, infrared
  red), stored with the pass. Older passes show the channels whose images are still there.

## Raspberry-Downlink v2.10.0 (2026-12-05)

### Added

- **Channel images** (`channel_products`, on by default; [Meteor](https://github.com/holifo/raspberry-satwx/blob/main/docs/meteor.md)). METEOR-M2 3 now
  sends channels 1, 2 and 3 (since 04/12/2026), and channel 3 (1.7 µm) tells ice from water. Every
  daytime pass with it gets four more images, each scaled to the pass itself (not calibrated):
  - **Natural Colour, enhanced**: channels 3, 2, 1 sharper and more colourful than AVHRR 3a21; the
    card picture of a daytime pass when there is one.
  - **Snow and ice**: snow, sea ice and ice clouds marked cyan.
  - **Cloud phase**: ice tops (cirrus, storm anvils) violet and blue, water clouds yellow and orange.
  - **Vegetation (NDVI)**: greenness of the land, brown to deep green, clouds and sea masked.
  The image legend explains them in all 9 languages.
- **"Channels sent"** in each Meteor pass's log.

### Changed

- **A night pass that sends only daylight channels** (1 to 3) no longer counts as a failure. The
  Passes page shows a moon and "Night pass: the satellite sends only daylight channels", the
  capture page says the pass was decoded but is black at night, and these passes don't set off the
  "station not receiving" warning. Before, such a pass said "Decoded too briefly for a picture".

### Fixed

- **METEOR-M2 3's daytime passes are back in the time-lapse.** A frame needed channel 4; a day
  pass now gets an MSA frame from channel 1, and a night pass without channel 4 is left out.
- **The Passes page shows why a pass failed in words** ("No signal heard", …). Since v1.40.0 it
  showed the internal code (`no_signal`) because the texts were defined where the pass rows
  couldn't see them.

## Raspberry-Downlink v2.9.1 (2026-12-05)

### Changed

- **Docs brought up to date** with the GIS look, the folders and `reprocess_all.sh`: the README
  (daily map and capitals map, "Re-processing a pass"), the user guide's settings table
  (`capitals_map_style`), [folders](docs/folders.md), [pruning](docs/pruning.md) (what the prune
  scripts delete now), [troubleshooting](docs/troubleshooting.md), [Meteor](https://github.com/holifo/raspberry-satwx/blob/main/docs/meteor.md) and
  [what the install changes](docs/install_changes.md).
- **The image legend's "Capitals map" line** describes the GIS look (it still said north up with
  green capitals), in all 9 languages.
- **New screenshots** of every page. The daily maps, the time-lapse and the capitals map in them
  are real GIS maps; the capture page shows a pass that decoded.

## Raspberry-Downlink v2.9.0 (2026-12-05)

### Changed

- **Daily maps and time-lapses in the GIS look** (`map_projection: gis`, the new default). They
  look like the capitals map: a Lambert conic map with a red latitude/longitude grid, white
  coastlines, orange borders, capitals in yellow and the station as a red cross. The daily maps
  are cut to the day's passes. Every time-lapse frame covers the same area (`animation_area`) at
  about 1 km a pixel, so the frames still line up. `equal_earth` and `equirectangular` keep the
  older look. The Daily map page's "About these maps" describes the new projection, and the image
  legend's "Capitals map" line now describes the GIS look (it still said north up with green
  capitals).

### Added

- **`scripts/reprocess_all.sh`** redoes everything the station still has data for, with the
  current settings: every kept recording is decoded again and its capture replaced, then the
  daily maps, the time-lapses (every frame projected again) and the amateur daily maps are
  redrawn. It asks once (`-y` doesn't) and waits for passes, so it can be left running.

### Fixed

- **Time-lapse frames of a day pass** were drawn with the night composite since v2.8.0, because
  the day/night lookup still used the old flat file names.

## Raspberry-Downlink v2.8.2 (2026-12-05)

### Fixed

- **Good Meteor passes were saved as "no images" since v2.8.0.** After the pictures moved into
  their folders, `receive_meteor.sh` still looked for them in the images folder itself. Each such
  pass got the red "decoded too briefly" note, its spectrogram as the card picture, and no Discord
  post or daily map. The images themselves were all made and shown. The check now looks in the
  pass's own folder.
- **The install repairs those captures** (step 5, `scripts/tools/repair_meteor_rows.py`). Meteor
  captures marked "no images" that do have images get their image count, card picture and status
  back, and the failure note is cleared. Passes that really made no images are left alone. When
  any are repaired, the daily maps are redrawn for the days whose data is still kept (2 days).

## Raspberry-Downlink v2.8.1 (2026-12-04)

### Changed

- **The capitals map has a new look** (`capitals_map_style: gis`, the default). It shows the
  whole pass on a Lambert conic map with a red latitude/longitude grid, white coastlines, orange
  borders, the capitals in yellow and the station as a red cross. The station's label panel goes
  on it like on every other image. `capitals_map_style: classic` keeps the old north-up map with
  the capitals in green. The map is drawn by `scripts/image_processors/gis_map.py` from
  SatDump's projection of the pass, using the Natural Earth files that come with SatDump.

## Raspberry-Downlink v2.8.0 (2026-12-04)

### Changed

- **Every file in its folder, by category, satellite and day** ([folders](docs/folders.md)).
  Pictures no longer pile up in one folder: a Meteor pass's go to
  `/srv/images/meteor/<SAT>/<date>/`, the ISS's and the amateur satellites' to
  `/srv/images/amateur/<SAT>/<date>/`, with the thumbnails in the same folders under
  `/srv/images/thumb/`. The weather daily maps, time-lapses and their frames are in
  `/srv/images/daily/meteor/` (beside `daily/amateur/`), and the small status files the live panels
  read are in `/srv/images/live/`.
- The install (step 5) moves everything already there and updates the captures in the database,
  once; `scripts/tools/sort_files.py --dry-run` shows what it would do.
- Pruning deletes all of a capture's files (voice and APRS files too) and the folders left empty.

### Fixed

- `prune_oldest.sh` deleted the newest pictures (`-mtime -N`) instead of the pruned captures' files.

## Raspberry-Downlink v2.7.2 (2026-12-04)

### Changed

- **Recordings sorted by satellite.** The ISS's and amateur satellites' audio no longer sits in
  the Meteor folder: each satellite has its own folder, `/srv/audio/amateur/<SAT>/` (for example
  `ISS`, `NO-44`, `SONATE-2`), and the ISS repeater channel is in `/srv/audio/amateur/ISS/repeater/`.
  `/srv/audio/meteor` keeps only the Meteor frames (`.cadu`) and the daily-map products. The
  install moves recordings already there, and `keep_recordings` now counts per satellite.
  Download links on the pass pages follow (`/recordings/amateur/<SAT>/…`).

## Raspberry-Downlink v2.7.1 (2026-12-03)

### Fixed

- **ISS voice and repeater: signals the filter didn't judge to be speech are now kept.** A
  transmission of 3 s or more that the voice filter took for tones, data or a bare carrier was
  thrown away, so a pass with someone clearly on the ISS repeater could still say "nobody
  talking". Such stretches are now kept as heard (without the noise filter) and marked "tones or
  data" or "signal, no clear speech" on the pass's page. Every signal found is written to the log
  with what the filter made of it.
- The repeater channel's audio is now kept like the pass recording (`keep_recordings`, in
  `/srv/audio/meteor/repeater/`), so a pass can be listened to or decoded again.

## Raspberry-Downlink v2.7.0 (2026-12-02)

### Added

- **Five more antennas in the About page's Antennas calculator**, each with a to-scale drawing,
  cut list, print sheet, gain pattern and coax wiring:
  - **Turnstile** (crossed dipoles fed 90° apart through a quarter-wave line, drooping legs,
    optional reflector).
  - **Eggbeater** (two crossed full-wave loops, K5OE's design, 93 Ω phasing line).
  - **Parasitic Lindenblad** (AA2TX's design scaled to your frequency: one driven dipole and four
    tilted wires, circular all round, strongest low down).
  - **Hand-held Yagi** (3 to 7 elements, with the pattern drawn for the elevation you point it at).
  - **Crossed V over a screen**, marked **experimental**: an AI-suggested idea, shown with a warning
    that nobody has built or measured it.
- The coax section explains the phasing line for the crossed antennas: which end goes where, and
  which way round gives right-hand circular (Meteor) and how to swap it.
- The pattern model handles a reflector or ground screen (as a perfect, infinite screen).

## Raspberry-Downlink v2.6.0 (2026-12-01)

### Added

- **Both bands live on ISS passes.** The ISS's 2 m voice (145.800 MHz), recorded at the same time
  as its 70 cm APRS or SSTV on the other receiver, is now recorded over the whole band like the
  70 cm one, so the Passes page's ISS panel shows it live in a second row, "2 m band · ISS voice":
  the band, the voice channel with its expected Doppler, and the signal level with its history.
  The main row is tagged 70 cm. The pass's page also gets a 2 m spectrogram (with its
  full-resolution band and the voice channel with the Doppler removed), whether or not anyone
  talked, and the amateur image legend explains it. Without `rtl_sdr` or scipy the voice is
  recorded as before (audio only). Two whole-band recordings at once take noticeably more of a
  Pi 4's processor during ISS passes. Tested with a simulated 2.38 MS/s recording of speech on
  145.800 MHz: the live files came and went with the recording, the voice was found (2 stretches)
  and the 2 m spectrogram drawn; not tested on the air.

## Raspberry-Downlink v2.5.1 (2026-12-01)

### Fixed

- **"About the images" on ISS and amateur-satellite pages** showed METEOR's channels and
  composites, none of which an amateur pass has. Those pages (one capture, and Captures in the
  Amateur half) now have their own short legend: the spectrograms (with a note that the bright
  line in the middle is the receiver's centre spike, not a signal), the satellite channel, SSTV
  pictures, the APRS map, voice, sky track and elevation graph, marking the ones the pass has.
  Meteor pages keep the full legend. New text in all nine languages.

## Raspberry-Downlink v2.5.0 (2026-12-01)

### Added

- **Two more SSTV satellites** for `ham_sats`, from AMSAT's list of image-transmitting satellites
  (public issue #7, thanks Eelco): `GALAPAGOS` (GALAPAGOS-UTE-SWSU, HC1PX, NORAD 67279, 437.050 MHz
  Robot 36) and `IO-86` (LAPAN-A2, NORAD 40931, SSTV 435.880 MHz PD50 during its events, APRS
  145.825 MHz). IO-86 flies a 6° orbit, so it is only heard within about 30° of the equator, not
  from Europe. The PD50 decoding was checked with a test picture (all 256 rows, colours right).
  Left out: JAMX01 (still on a temporary NORAD number, and its SSTV frequency differs between
  AMSAT and SatNOGS) and the SSDV satellites, which need a digital demodulator per satellite
  rather than an SSTV decoder. `docs/ham_sats.md` lists them.

## Raspberry-Downlink v2.4.1 (2026-12-01)

### Fixed

- **SDRplay receivers: "Could not find a handler for source type : sdrplay!"** right after
  "SDRPlay API is ready!", which still lost passes on RSP stations. SatDump 1.2.3's SDRplay plugin
  asked SDRplay's service for its receivers once, without locking the API, and gave up when the
  service had none to list at that moment: just after it was started, or just after the check
  the station runs before each pass had let go of the receiver. The install now builds the plugin
  with a fix of ours (`ansible/roles/common/files/rd1_sdrplay_plugin.patch`): it locks the API
  around listing and opening the receiver, as SDRplay's documentation asks, and asks again for up
  to about 15 seconds before giving up. Reproduced and tested with SatDump 1.2.3 and a stand-in for
  SDRplay's library (receiver listed only after a few seconds, or only with the API locked): the old
  plugin stopped with exactly this message, the new one found the receiver and opened it. Not
  tested here on SDRplay hardware. Run `./install_and_upgrade.sh` after `git pull` so the plugin is
  rebuilt (its marker file then ends in `+rd1.1`).

## Raspberry-Downlink v2.4.0 (2026-11-30)

### Added

- **Connecting the coax**, for each antenna on the Antennas tab: a close-up drawing of the feed
  point (centre conductor in copper, braid in grey) showing where each goes, numbered steps with the
  lengths for your frequency (stripping, the tap height of a J-pole, the half of a QFH's large loop
  that is the feeder itself), and tiles for the feed impedance, whether it needs a choke or balun,
  the size of a quarter-wave sleeve choke, the longest bare lead and what a multimeter should read
  between centre and braid (open for dipoles and the ground plane, a short for the J-pole and QFH).
  A J-pole or QFH is a DC short, so a red warning appears when the front end is set to a bias tee
  with no LNA in between. The build sheet gets the drawing and the steps as a checklist. QFH
  feeding after John Coppens ON6JC and G4ILO.

## Raspberry-Downlink v2.3.0 (2026-11-30)

### Added

- **Gain and direction** on the Antennas tab: where each antenna hears best, worked out from the
  dimensions you entered. A sky map seen from above (zenith in the middle, horizon at the edge,
  coloured by gain), a side view and a top view at any elevation, with the right-hand circular
  (RHCP) gain that a satellite pass sees and the total gain. Tiles give the strongest direction and
  the gain overhead, at 30° and at 10°, with a note on what the pattern means for that antenna.
  The dipole can be shown mounted horizontally or vertically. It is computed from the ideal current
  on each wire in free space (a half-wave dipole comes out at the textbook 2.15 dBi; the QFH as a
  wide RHCP dome of about 5 dBic overhead), so real antennas differ by a few dB. The build sheet
  gets a page with the three plots.

## Raspberry-Downlink v2.2.0 (2026-11-30)

### Added

- **Antenna calculators**, an extra on the About page (new **Antennas** tab, in both the Weather
  and the Amateur half). Five receiving antennas: V-dipole, half-wave dipole, ground plane, J-pole
  and QFH (quadrifilar helix, with John Coppens' formulas). Type a frequency or tap a preset taken
  from your station's own settings (Meteor 137.9 MHz, ISS SSTV, ISS APRS, 2 m), and the drawing
  (to scale, with its dimensions) and the cut list change as you type, in metric or imperial.
  **Print / PDF** gives a one-page build sheet: drawing, cut list with tick boxes, design values
  and notes, plus the short parts drawn at full size (1:1) to mark a rod against, and a 100 mm
  ruler to check that it was printed at 100 %. The choices are remembered in the browser. The QFH
  formulas are John Coppens ON6JC's (jcoppens.com), credited on the tab, in Sources and in the README.
- **Feed line & front end**, under the antenna calculators: everything between the antenna and the
  SDR. Pick the coax (RG-174, RG-58, LMR-195, H-155, Aircell 7, RG-213, Ecoflex 10, LMR-400) and its
  length, the connector at the antenna, adapters, an LNA (SAWbird NOAA, SAWbird+ 2m or your own,
  at the antenna or at the SDR, bias tee or separate power), a filter (FM broadcast stop or a
  band-pass) and the SDR's noise figure. A diagram of the chain shows each part's dB and the running
  total, with the coax loss at your frequency (from published loss tables), the loss in front of
  the first amplifier, the system noise figure and how much the LNA improves the signal-to-noise
  ratio, and bars comparing no LNA, an LNA at the SDR and one at the antenna. A red warning appears
  when the LNA's or a filter's passband blocks the frequency (a SAWbird NOAA in front of a 70 cm
  QFH, for example). Advice for the band, the bias tee (with this station's setting names),
  connectors and weatherproofing follows, and the build sheet gets a page with the chain and a
  checklist.

## Raspberry-Downlink v2.1.0 (2026-11-30)

### Added

- **A daily map for the amateur satellites.** The Daily map page now has an Amateur half too: one
  map per day with the ground track of every ISS and other amateur satellite pass the station
  recorded (dashed when nothing was decoded), the APRS stations heard and your station, next to the
  day's SSTV pictures, with a chip per pass (SSTV pictures, APRS stations, voice) that opens its
  capture. The map is redrawn after each amateur pass; the update draws it for the days you already
  have. `scripts/amateur_day.sh [YYYY-MM-DD|--all]` redraws by hand.

## Raspberry-Downlink v2.0.1 (2026-11-30)

### Fixed

- **The Amateur half of the site could not be opened.** On the Pi, nginx hands the page to PHP
  without the `?cat=amateur` part of the address, so the Weather / Amateur bar always showed the
  weather satellites (and the Daily map could keep reloading itself). The choice is now read from
  the page's address itself. The test server now behaves like nginx, so this is checked.

## Raspberry-Downlink v2.0.0 (2026-11-30)

### Added

- **Weather / Amateur for the whole site.** A bar under the menu switches between the weather
  satellites (the Meteors) and the amateur extras (the ISS and the other amateur satellites).
  Passes, Captures, Satellites and About then show only that half: its passes, next-pass card and
  live panel, its captures, its satellites on the map with their details, and its About tab. The
  choice is remembered in the browser; `?cat=weather` or `?cat=amateur` on any page picks one. The
  bar shows once the station records an amateur satellite (or has amateur captures); a weather-only
  station looks as before. The Daily map belongs to the weather half.

### Changed

- **No links to the old names any more.** The update moves what is still under an old name, as
  before, and at the end removes the links that v1.58.0 and v1.59.0 left: `~/raspberry-lrpt`,
  `~/.raspberry-lrpt.conf` and `/var/log/raspberry-lrpt`. Passes still scheduled with the old
  folder are scheduled again first, and cron lines that still name it are rewritten. Use
  `~/raspberry-downlink` from now on.
- The Captures page's own Weather / Amateur tabs are gone: the bar under the menu does it.

### Removed

- `scripts/iss_sstv.sh` (use `scripts/switch.sh iss on|off`) and the unused
  `scripts/image_processors/histogram.sh`.

Update as usual: `cd ~/raspberry-downlink && git pull && ./install_and_upgrade.sh` (a station still
on a version before v1.58.0: `cd ~/raspberry-lrpt` the first time).

## Raspberry-Downlink v1.59.1 (2026-11-30)

### Changed

- **Issue templates rewritten** for this project (they were raspberry-noaa-v2's): a Problem
  template asking for the version, computer, OS, receiver, antenna/LNA, which satellites, the Live
  log lines and the support output; a shorter Feature request template.
- **`support.sh`** runs from any folder (`~/raspberry-downlink/support.sh`), prints the version, OS,
  receiver and SatDump version, lists the ISS and amateur-satellite jobs as well as the Meteor ones,
  shows the receiver/dongle settings from `settings.local.yml` too, and prints the Git address
  without any user name or token instead of the whole `.git/config`. `support.log` is ignored by Git.

## Raspberry-Downlink v1.59.0 (2026-11-30)

### Changed

- **Every file and name the station uses now says Raspberry-Downlink**, like the project and the
  folder (v1.58.0). The update moves each one by itself and leaves a link at the old name where
  something might still look there:
  - the settings file `~/.raspberry-lrpt.conf` → `~/.raspberry-downlink.conf`
  - the log folder `/var/log/raspberry-lrpt` → `/var/log/raspberry-downlink`
  - the utilities `~/.rl1_utils` → `~/.rd1_utils` (`rd1_uninstall.sh`, `rd1_backup_restore.sh`)
  - the station's internal prefix `rl1` → `rd1`, including its sudo rules and SatDump's rain
    colour table
- Your browser keeps its saved theme, language and filters: they are carried over to the new names
  on the first visit.
- Nothing to do beyond the usual update:
  `cd ~/raspberry-downlink && git pull && ./install_and_upgrade.sh` (or `~/raspberry-lrpt`, which
  leads to the same folder).

## Raspberry-Downlink v1.58.0 (2026-11-30)

### Added

- **An RTL-SDR on another computer** ([issue #6](https://github.com/holifo/raspberry-downlink/issues/6)):
  new receiver `rtltcp`, with the server's address in the new setting `rtltcp_address`
  (`host:port`, asked by the install, or Admin > Settings). Each capture then records through
  SatDump's rtl_tcp source with the usual gain, PPM and bias tee settings; no more editing
  `receive_meteor.sh` after every update. The Live log, the install summary and the verification
  tool check that the server answers. See [receivers](https://github.com/holifo/raspberry-satwx/blob/main/docs/receivers.md#an-rtl-sdr-on-another-computer-rtl_tcp).
- **A reboot now and then, between passes** ([issue #5](https://github.com/holifo/raspberry-downlink/issues/5)):
  new settings `maintenance_reboot` (`never` by default, `daily`, `weekly` or `monthly`, counted
  from the last boot) and `maintenance_hour` (3). From that hour, the station waits for 20 minutes
  with no pass, capture, map, install or band scan and then reboots; the passes are scheduled
  again at boot. `scripts/maintenance.sh status` says what it would do now.

### Changed

- **The folder is now `~/raspberry-downlink`**, like the project. The install moves an existing
  `~/raspberry-lrpt` there by itself and leaves `~/raspberry-lrpt` as a link to it, so the passes
  already scheduled and old commands keep working; the passes are then scheduled again from the new
  folder. The settings file (`~/.raspberry-lrpt.conf`) and the log folder keep their names. New
  installs clone into `~/raspberry-downlink`. Update this one time as before:
  `cd ~/raspberry-lrpt && git pull && ./install_and_upgrade.sh`; from then on
  `cd ~/raspberry-downlink && git pull && ./install_and_upgrade.sh`.

## Raspberry-Downlink v1.57.4 (2026-11-30)

### Changed

- **The repository is now github.com/holifo/raspberry-downlink** (it was raspberry-lrpt; GitHub
  redirects the old address, and issues and history moved with it). The install points an
  existing station's clone at the new address by itself; the folder stays `~/raspberry-lrpt`.

## Raspberry-Downlink v1.57.3 (2026-11-30)

### Fixed

- An amateur satellite's capture page and spectrogram named the ISS ("ISS channel", "the ISS's
  receiver"); they now name the pass's satellite.

## Raspberry-Downlink v1.57.2 (2026-11-30)

### Fixed

- **SDRplay:** when SatDump stops at once with "Could not find a handler for source type :
  sdrplay!" (right after "SDRPlay API is ready!"), the capture now restarts SDRplay's service and
  starts SatDump again for the rest of the pass (twice at most). The log says "trying again (1/2)".

## Raspberry-Downlink v1.57.1 (2026-11-30)

### Fixed

- **2 m amateur satellite passes right after a Meteor pass were skipped** with
  `sdr_2m: meteor`: they waited for the whole Meteor processing (many minutes) instead of only the
  recording. They now start as soon as the receiver is free. The ISS voice recorder too.
- A pass that could not be recorded now says why on the Passes page ("the Meteor recording still
  had the SDR" or "no RTL-SDR found").

## Raspberry-Downlink v1.57.0 (2026-11-29)

### Added

- **Captures in two tabs:** **Weather** (the Meteors) and **Amateur** (the ISS and the other
  amateur satellites), each with its own pages and filters.
- **A 30-day overview** on each tab: totals (passes, with images, average and best signal
  quality; or SSTV pictures, APRS stations and passes with voice) and a chart with one mark per
  pass, placed in time and coloured by satellite. Passes that gave nothing are marked under the
  axis. Tap a mark to open its pass.
- **A spectrogram for every pass:** a Meteor pass that gives no images, and an amateur satellite
  pass with nothing decoded, now keep their page with the spectrogram and the sky track. On the
  Captures page they sit folded under their day with the reason, so the results stay in front. A
  new "No images" / "Nothing decoded" filter shows only them. On the Passes page the ✗ of such a
  pass links to its page.
- Amateur cards show how many pictures or stations they have, and a microphone when voice was heard.

## Raspberry-Downlink v1.56.0 (2026-11-29)

### Changed

- **New name: Raspberry-Downlink** (it was Raspberry-LRPT), because the station now records the
  ISS and other amateur satellites besides the Meteors. A new logo (the Meteor satellite with the
  ISS on its orbit and its downlink), and the new name in the page titles, the footer, the About
  page, the README, the docs and the install's messages. Folders, settings files and commands stay
  the same, so an update needs nothing extra. Browsers ask for the admin login once more (its
  realm has the new name).
- The Satellites tab is now "Live satellite tracking", as it shows every satellite the station
  records.

### Removed

- The old rtl_power scanning scripts in `scripts/testing/` (Admin > Band scan replaces them), an
  unused template tool, an unused tooltip script and picture, and unused translations.

### Docs

- New: [two RTL-SDRs](docs/two_rtlsdrs.md) (replaces the old, partly wrong device-ID page) and a
  current [hardware](docs/hardware.md) page. Every doc is now linked from the README.
- The reception test (`scripts/testing/test_reception.sh`) uses `test_sdr_device_id`.

## Raspberry-LRPT v1.55.0 (2026-11-29)

### Added

- The other amateur satellites have the same live panel as the ISS on the Passes page: the whole
  band and the satellite's channel with the expected Doppler, the signal level, a live map of the
  pass, and the APRS stations or the SSTV picture as they come in.
- Every amateur satellite pass now records the whole band, also the 2 m ones on the Meteor
  receiver (`sdr_2m: meteor`), so each gets a spectrum live and a spectrogram afterwards. A
  Meteor pass still comes first: it stops the recording, which is decoded up to that point.
- Satellites tab: the amateur satellites are on the map (pink, smaller; footprint and track while
  above the horizon or when one of their passes is shown), in the legend and the pass list, and
  "Other sats" beside the tabs shows one's details (position, next pass, orbit, downlink).
  Tapping one of their passes on the Passes page opens it there.

### Changed

- Two passes recorded at once: the live panel shows the one that started first; the ISS always
  takes it. Each pass keeps its own spectra file.

## Raspberry-LRPT v1.54.1 (2026-11-29)

### Fixed

- Passes page: the next-pass card of an amateur satellite (NO-44, MONITOR-4, …) now has the pink
  colour; it was drawn in METEOR-M2 3's amber.

## Raspberry-LRPT v1.54.0 (2026-11-29)

- **The ISS's cross-band repeater, recorded from the same recording.** On a station with two
  RTL-SDRs, the ISS's dongle already records the whole 70 cm band it sees. Now `iq_fm.py` also
  demodulates the repeater's downlink from that recording, beside the pass's own APRS or SSTV,
  with no extra dongle. That downlink (437.800 MHz, new setting `iss_repeater_frequency`, 0 = off)
  is where radio amateurs talk to each other through the ISS.
- **Kept only when people are talking**, with the same voice finding and noise filter as the ISS
  voice on 145.800.
- **On the pass's page:** a second player, "Talking through the ISS's repeater", with the same
  stretch buttons and noise-filter switch. Only one player plays at a time.
- Found on a real pass (29/11/2026, 18:07): a trace centred on 437.800 MHz, 25 kHz from the APRS
  frequency. The Doppler shift is only ±10 kHz, so it wasn't APRS, and the APRS decoder didn't
  hear it.

## Raspberry-LRPT v1.53.0 (2026-11-29)

- **ISS voice, recorded and playable on the site.** New setting `iss_voice` (Admin > Settings,
  "ISS voice"; off by default) with `iss_voice_frequency` (145.800 MHz, or 437.800 for the
  cross-band repeater). Every ISS pass then also records the ISS's FM voice on a second RTL-SDR,
  at the same time as its SSTV or APRS. With `sdr_2m: meteor` that is the Meteors' dongle and
  antenna, and Meteor passes still come first.
- **Only the talking is kept, with the noise filtered out** (`image_processors/voice_clean.py`):
  - the carrier is found by how much it quiets the receiver's hiss above the voice band
  - SSTV/data tones and a carrier with nothing on it are left out
  - clicks are removed, then de-emphasis, a steep 300-3000 Hz band-pass, and Wiener noise
    reduction measured in the pauses between words (no warbling "musical noise")
  - levelled to the same loudness
  - on test recordings the noise between words dropped by about 20 dB
- **On the pass's page:** a "Voice heard" player with a button per stretch (its time and length),
  a **Noise filter** switch to hear the same stretches unfiltered, and a card with the pass's
  timeline and the voice's spectrogram. Captures cards say "voice". A pass with voice stays on
  the site even when nothing else was decoded; a pass without keeps no voice files.
- Needs a second RTL-SDR: when the voice would need the dongle the pass itself is using, it isn't
  recorded. See [ISS SSTV, Voice](docs/iss_sstv.md#voice).

## Raspberry-LRPT v1.52.2 (2026-11-29)

- **Passes page:** long satellite names (MONITOR-3, SAKHACUBE, QMR-KWT-2) no longer run into the
  times on phones: they are set a little smaller and wrap onto a second line. The day summaries
  now count the other amateur satellites in their own pink colour, after M2 3, M2 4 and the ISS.

## Raspberry-LRPT v1.52.1 (2026-11-29)

- **New satellites show up right after an update.** The scheduler used to keep the passes it had
  already planned when the following days were already scheduled, so satellites added by an
  update or a setting (the other amateur satellites, `sdr_2m`, the switches) only appeared days
  later. It now notices when the list of satellites to record has changed and schedules every
  pass again, once.

## Raspberry-LRPT v1.52.0 (2026-11-29)

- **2 m satellites can use the Meteor antenna.** New setting `sdr_2m` (Admin > Settings,
  "2 m satellites' RTL-SDR"):
  - `iss` (the default): everything records on the ISS's RTL-SDR, as before.
  - `meteor`: the 2 m satellites (SONATE-2, NO-44, and the ISS on 145.800 / 145.825 MHz) record
    on the Meteors' RTL-SDR and antenna, while the 70 cm ones stay on the ISS's RTL-SDR, which can
    then have a 70 cm antenna. This needs nothing on the Meteor dongle that filters out 2 m (a SAW
    filter or a 137 MHz LNA).
- The Meteors still come first on their dongle: a 2 m pass that overlaps a Meteor pass is not
  scheduled, and a Meteor pass stops a 2 m recording that is still running. A 2 m pass and a
  70 cm pass can now record at the same time, each on its own dongle; a Meteor pass stops only the
  recording on its own dongle.
- `scripts/ham_sat.sh` and the Live log's receiver card show which dongle each band uses.

## Raspberry-LRPT v1.51.0 (2026-11-29)

- **Other amateur satellites, like the ISS.** The station can now record ten more satellites on
  the ISS's RTL-SDR, the same way it records the ISS:
  - **SSTV pictures** from UmKA-1, VIZARD-meteo, SakhaCube, UTMN-2, Monitor-4, Monitor-3,
    Lobachevsky and QMR-KWT-2 (70 cm, Robot 36) and SONATE-2 (145.880 MHz, Martin M1)
  - **APRS** through the digipeaters of NO-44 (PCSat) and SONATE-2 (145.825 MHz)
- Choose them with the new setting `ham_sats` (Admin > Settings, "Other amateur satellites"; none
  by default) or the new command `scripts/ham_sat.sh`: `list`, `NO-44` for every pass,
  `UMKA-1 2026-12-05 2026-12-08` for an event's days, `--off NAME` to stop one. Most of these
  satellites send pictures only during announced events, so a pass with nothing decoded leaves
  nothing behind.
- They don't need the ISS switched on. The Meteors still come first; among the others, the ISS
  comes before them. With two RTL-SDRs they record alongside the Meteors.
- On the site they are pink: pass rows, the live panel (with a live map of that satellite),
  capture cards with their own filter chip on Captures, and their APRS maps.
- Seven of them are on 70 cm: a 2 m antenna hears them poorly, and a 137 MHz filter blocks them.
  See [other amateur satellites](docs/ham_sats.md).

## Raspberry-LRPT v1.50.3 (2026-11-26)

- **SDRplay: a lost receiver no longer loses the pass.** When SDRplay's service has lost the
  receiver, SatDump says "Could not find a handler for source type : sdrplay" and the pass ends at
  once. Each capture now checks first that SatDump finds the receiver; if it doesn't, it restarts
  SDRplay's service and looks again, and the log says what it found or what to do next (replug
  the receiver, or check its cable). Run `./install_and_upgrade.sh` once after updating: it adds
  the permission for that restart.
- With `use_device_string: true`, an SDRplay device ID that isn't a receiver number (SatDump
  numbers them 0, 1, …, not by serial) gave the same error; the capture now uses the first
  receiver and says so in the log.

## Raspberry-LRPT v1.50.2 (2026-11-26)

- **ISS SSTV decoding fixed.** On a pass with PD pictures the decoder could also save a
  "Robot 36" picture of pure noise: by chance, some of the PD picture's sync pulses lined up
  like Robot 36 lines. Such pictures are now recognised (their lines don't resemble each other,
  unlike any real picture, even a noisy one) and left out. A pass that has pictures in two PD
  modes, such as PD120 and PD180, now gets both; before, only the more common one was decoded.

## Raspberry-LRPT v1.50.1 (2026-11-26)

- **The Satellites tab is no longer experimental.** The live map, the satellite details and the
  pass tracks are now always on, and the `experimental_features` setting is gone (from the
  settings file and from Admin > Settings). A station that still has it in its own settings
  keeps working; the line is simply ignored.

## Raspberry-LRPT v1.50.0 (2026-11-26)

- **Live map in the live decode panels.** While a Meteor pass is recorded, the Passes page's live
  decode panel shows the satellite on a small live map, with the pass's track from AOS to LOS
  fitted to the frame, next to the live picture. The ISS live panel has the same map, with the
  APRS stations heard so far, next to the list of stations, or next to the SSTV picture.
- **Live SSTV picture.** On an SSTV pass with the ISS on its own RTL-SDR, the panel shows the
  picture being received, decoded from the last four minutes of audio about every 30 seconds
  (on a Pi with 4 or more cores, at the lowest priority). The finished pictures still come after
  the pass.

## Raspberry-LRPT v1.49.0 (2026-11-25)

- **Band scan: live waterfall.** While a scan runs, its box on Admin > Band scan shows the
  waterfall so far, redrawn about every 15 seconds; tap it to see it full size. The drawing runs at
  low priority, so it never slows the recording or a pass on the other dongle.
- Frequency labels that sit close together on the waterfalls (such as 145.800 and 145.825) no
  longer overlap.

## Raspberry-LRPT v1.48.0 (2026-11-25)

- **Band scan: a manual range.** Next to the five bands, Admin > Band scan now takes any range from
  24 to 1766 MHz, up to 300 MHz wide, with a resolution from 250 Hz to 100 kHz a point or set
  automatically. The station's known frequencies inside the range are marked.

## Raspberry-LRPT v1.47.0 (2026-11-25)

- **Band scan** in the admin pages (`/admin/scan`): look at one of five bands with one of the
  station's RTL-SDRs for 2 to 60 minutes. The bands are the Meteor band, the 2 m amateur band,
  the 70 cm satellite band, a VHF overview (108–175 MHz) and the FM broadcast band. Each scan
  gives a full-resolution waterfall, the average and peak spectrum, and a list of the strongest
  signals with their width, named when they are known ones. The pictures are shown only on that
  page, behind the admin login; the web server does not serve them. A scan is refused when a pass
  needs that dongle during it, and a pass that starts anyway stops it. Run the install once after
  updating: it adds the permission and the folder the scans need.

## Raspberry-LRPT v1.46.0 (2026-11-25)

- **An ARISS SSTV event in one command** ([issue #3](https://github.com/holifo/raspberry-lrpt/issues/3)):
  `scripts/iss_event.sh 2026-12-01 2026-12-07 70cm` (or `2m`) records SSTV pictures on the ISS's
  passes between those dates, then goes back to APRS by itself. With no argument it shows what
  the ISS records now and next, and `--off` removes the event. No SSTV mode needs choosing: every
  recording is decoded as PD and as Robot 36.
- **Clearer ISS log:** `rtl_fm`'s "Tuned to" line shows a frequency 252 kHz above the ISS's
  (438.077 MHz for APRS on 437.825). It tunes the dongle to one side to keep its DC spike off the
  signal, and still listens on the ISS frequency; the log now says so.
- The ISS guide has a section on SSTV events, and a note that a filtered 137 MHz LNA blocks the
  ISS on both bands. APRS stays on 437.825 MHz by default, the frequency ARISS lists as active;
  `iss_aprs_frequency` sets 145.825 when ARISS moves back to 2 m.

## Raspberry-LRPT v1.45.1 (2026-11-25)

- **A new install no longer stays without passes** ([issue #2](https://github.com/holifo/raspberry-lrpt/issues/2)).
  The scheduler now downloads the orbits (TLEs) by itself whenever they are missing, broken or
  over a day old, not only when asked with `-t`. A first install whose download failed now fixes
  itself at the next boot, instead of waiting for the nightly run. When nothing is scheduled,
  the install's summary says how to retry.
- The User guide has a new **Orbits (TLEs)** section: when they are downloaded, from where, and
  the commands to force a download, redo the schedule and check the orbit data.

## Raspberry-LRPT v1.45.0 (2026-11-25)

- **More backup sources for the orbits (TLEs).** When CelesTrak can't be reached, the station now
  tries the TLE API (tle.ivanstanojevic.me, listed in NASA's API catalogue), then AMSAT's daily
  file, then the SatNOGS DB, for the Meteors and the ISS. None needs an account. Every TLE line
  must now carry the right satellite number and pass its checksum before it is used. If every
  source fails, the previous orbits are kept, as before. `satnogs_tle.py` is now `backup_tle.py`.

## Raspberry-LRPT v1.44.0 (2026-11-24)

- **Sharper spectrograms.** Every spectrogram card is now drawn larger (1024 × 1440), and a
  full-resolution waterfall sits next to it on the capture page, to zoom into in the image viewer.
  - **Meteor:** SatDump's spectrum has 4096 points instead of 1024 (250 Hz each) and is sampled
    twice a second instead of once.
  - **ISS** (two RTL-SDRs): the whole band has 8192 points instead of 2048 (290 Hz each), a row
    every 0.5 s; its full picture is about 8,300 pixels wide. A new **ISS channel** picture shows
    ±12 kHz around the ISS frequency at 43 Hz and 0.2 s per row with the Doppler shift taken out,
    so the ISS runs straight down the middle and each APRS burst or SSTV picture stands out.
  - Spectrogram rows are now timed by the samples received, so the first seconds are no longer
    bunched together. The processing costs about the same as before.

## Raspberry-LRPT v1.43.0 (2026-11-24)

- **ISS live panel on the Passes page** (with two RTL-SDRs, when the ISS has its own). While an
  ISS pass records, the page shows the whole 2.38 MHz band as a spectrum and scrolling waterfall,
  the ISS channel (±22 kHz) with the expected Doppler shift drawn on its waterfall, the signal
  level and its history, and then for APRS the stations decoded so far, or for SSTV the FM audio
  (0–3 kHz) as a waterfall where the sync and picture tones show while a picture is being sent.
  It sits under the Meteor live panel, and both show when they record together. Tested with
  recorded APRS played through at real speed. The texts are in all nine languages.

## Raspberry-LRPT v1.42.0 (2026-11-24)

- **ISS: a whole-band spectrogram of every pass** (with two RTL-SDRs, when the ISS has its own).
  The ISS's dongle now records the full 2.38 MHz it can see with `rtl_sdr`; the new
  `iq_fm.py` FM-demodulates the ISS frequency on the way (APRS and SSTV decode as before, now
  from 22 050 Hz audio) and keeps a spectrum a second. Each pass gets a spectrogram: the whole
  band, the ISS frequency with its expected Doppler track, and the level at the ISS frequency
  with the elevation. Passes where nothing was decoded now stay on the Captures page with their
  spectrogram and a note. One RTL-SDR shared with the Meteors keeps the narrow `rtl_fm`
  recording. Tested with simulated APRS through a ±10 kHz Doppler sweep: every packet decoded,
  the same as from the clean audio.
- The install adds `python3-scipy`. The Live log counts `rtl_sdr` as the ISS dongle recording.

## Raspberry-LRPT v1.41.1 (2026-11-24)

- **RTL-SDR serials can be written short.** A dongle setting of `1` now finds the dongle with
  serial `00000001` (the Meteors' `meteor_m2_x_sdr_device_id` with `use_device_string`, and
  `iss_sdr_device`). Before SatDump starts, the station turns the setting into the connected
  dongle's full serial, which SatDump needs exactly, and logs a warning when no dongle matches.
  A plain number no longer matches part of a model name ("3" found "RTL2838").

## Raspberry-LRPT v1.41.0 (2026-11-23)

- **About > Changes.** A new tab on the About page lists what changed in each release of the
  station software, newest first: the three newest are open, the rest fold, and the version this
  station runs is marked "installed". It shows the last 40 releases and links to the full
  history on GitHub. The install copies `CHANGELOG.md` next to the web panel for it
  (`/about#changes` opens the tab directly).

## Raspberry-LRPT v1.40.6 (2026-11-23)

- **RTL-SDR: the kernel's DVB-T driver is unloaded at install.** The blacklist only took effect at
  the next boot (and an initramfs could still load the driver early). A dongle that driver had
  touched streamed no samples, so SatDump recorded a whole pass on a flat spectrum. The install now
  unloads it right away and rebuilds the initramfs when the blacklist changes.
- **"No samples" failure reason.** A pass where the SDR sent nothing at all (no spectrum changes,
  no frames, SatDump ran the full time) is now marked "Receiver problem: no samples from the SDR"
  on the Passes page, with a WARN in the log saying what to check.
- The log's "Recording …" line names the satellite (it printed the install folder).

## Raspberry-LRPT v1.40.5 (2026-11-23)

- **Passes page: Meteor first when two passes record at once.** With the ISS on its own RTL-SDR,
  an ISS pass and a Meteor pass can record together; the "Recording now" card showed whichever
  started first. It now shows the Meteor pass, the same one as the Live decode panel below it.

## Raspberry-LRPT v1.40.4 (2026-11-23)

- **Live log: the dongle list now appears after an install.** The scheduler stopped early when
  every pass was already scheduled (as on a re-install), before it wrote the list of RTL-SDRs
  (`sdr.json`) and the ISS's dongle (`iss-sdr.json`). Both are now written first, on every run.

## Raspberry-LRPT v1.40.3 (2026-11-23)

- **Admin > Passes: no false conflicts with two RTL-SDRs.** When the ISS has its own dongle it
  records alongside the Meteors, and the Passes page already knew that, but Admin > Passes still
  marked an ISS pass during a Meteor pass (or the next pass after it) as a conflict. Both pages
  now read `iss-sdr.json` the same way (`Pass::issOwnSdr()`).

## Raspberry-LRPT v1.40.2 (2026-11-23)

- **Live log: every RTL-SDR.** With two or more dongles the SDR card lists each one with what it
  records (Meteor, ISS, or not used) and whether it is connected, recording or missing; before,
  it showed only the first one found. The scheduler saves the list (`sdr.json`, from
  `scripts/tools/rtlsdr_list.py roles`), and switching the ISS off updates it.

## Raspberry-LRPT v1.40.1 (2026-11-23)

- **Fix for Debian Trixie: every pass was a night pass.** `sun.py`, which works out the sun's
  elevation for each pass (and so whether it is a day or night pass), used the `envbash` package,
  which needs the `pipes` module that Python 3.13 no longer has. It crashed on every call, so
  passes were all treated as night passes. `sun.py` now reads the station's position itself and
  `envbash` is no longer installed; the verification tool now checks that `sun.py` works.
- **Two RTL-SDRs: the Meteors can use a dongle by its serial number.** With `use_device_string:
  true`, `meteor_m2_3_sdr_device_id` / `meteor_m2_4_sdr_device_id` take the dongle's serial (as
  `scripts/switch.sh iss` lists it, leading zeros kept), which SatDump 1.2.3 uses to open it; the
  ISS then takes the other dongle. Before, these settings only took a number. See
  `docs/iss_sstv.md`.

## Raspberry-LRPT v1.40.0 (2026-11-23)

- **Pass quality.** Every Meteor pass now gets a quality score: how much of the time the satellite
  was above the minimum elevation that the decoder was locked (0–100 %), worked out from the
  spectrogram recorder's SNR and lock data, with the peak and average SNR and the lock time. It is
  shown on the Passes list, on each capture card and capture page, and in a **Signal quality**
  chart at the top of the Captures page (one bar per pass of the last 30 days, with the average),
  so the effect of gain, antenna or cable changes can be seen. Re-processing a recording keeps the
  pass's numbers. Database update 10 adds the columns; older passes have no quality.
- **Why a pass gave nothing.** A pass with no images now records the reason (no signal heard,
  signal too weak to decode, decoded too briefly, receiver problem), shown under the pass on the
  Passes page (database update 11).
- **Station warning.** When the last 3 Meteor passes all gave nothing, a red box at the top of the
  Passes page lists them with their reasons and what to check.
- **Time-lapse in the daily maps' style:** MSA by day and MCIR at night instead of 3.9 µm infrared.
  New frames use it; `./scripts/animation.sh --redo --all` redraws the kept ones.
- Tests: the web panel test now also catches PHP "Deprecated" notices.

## Raspberry-LRPT v1.39.3 (2026-11-22)

- The **Coldest cloud tops** legend was upside down on northbound passes: the station turns those
  passes' images 180° after the legend is drawn. It is now drawn upside down in the opposite
  corner for them (`cold_tops.py --flip`), so it ends up upright in the top-left corner.

## Raspberry-LRPT v1.39.2 (2026-11-22)

- The **Capitals map** now shows the **whole pass** instead of a fixed area around Greece. SatDump
  projects onto a box wide enough for any pass heard at the station, and the new
  `scripts/image_processors/crop_to_swath.py` cuts it down to the pass. `capitals_map_area` is now
  empty by default; set it to "west east south north" to draw a fixed area instead.

## Raspberry-LRPT v1.39.1 (2026-11-22)

- The clocks in the top bar showed their last minute digit cut off on some phones (narrow screens
  hid the seconds by clipping the text, which clipped too much with a wider font). The seconds are
  now a separate part that narrow screens hide, so hh:mm always shows whole.

## Raspberry-LRPT v1.39.0 (2026-11-22)

- **Daily maps look the same day and night:** the day map is now MSA and the night map MCIR (the
  clouds over SatDump's colour picture of the Earth), instead of AVHRR 221 and 3.9 µm IR. Passes
  that overlap are **blended with no seams**: the pass that saw a spot nearer the middle of its
  swath counts most, fading into the next, instead of the newest pass covering the others with a
  hard edge. Borders, coastlines, capitals and the station are drawn once on top
  (`scripts/image_processors/blend_layers.py`). Redraw the kept days with
  `scripts/daily_map.sh --all`.
- **Capitals map** for every pass (setting `capitals_map`, area `capitals_map_area`, default
  15–35° E, 33–46° N): the pass projected north up onto the area, with the borders and the capital
  cities in green; MSA by day, MCIR at night. Skipped when the pass covers little of the area or
  its line times are wrong. In the image legend.
- **City names are green** on every projected image and map (SatDump's `default_cities_color`,
  set by the install).
- **Night thumbnails are greyscale infrared** (10.8 µm, else 3.9 µm, else channel 4) instead of
  MCIR.

## Raspberry-LRPT v1.38.1 (2026-11-22)

- No more false "Could not copy TLE file for the web panel map" warning when the ISS is off: the
  map's orbit file was written every time, but the line that adds the ISS orbit ended with "false"
  when there was nothing to add, and that was logged as a failed copy.

## Raspberry-LRPT v1.38.0 (2026-11-22)

- **Rain images.** Two kinds, both estimates rather than measurements:
  - **Rain Likelihood** (10.8 µm, and 3.7 µm at night): SatDump composites in the station's own
    colours, from cloud-top temperature: green (light rain possible, below −15 °C) through yellow,
    orange and red to magenta (storms, below −60 °C), plain IR elsewhere. SatDump makes them only
    when the satellite sends its calibration data. The METEORs have not been sending it (SatDump
    says "Calibration is disabled"), so these appear by themselves once it comes back.
  - **Coldest cloud tops** (night passes, now): the pass's coldest clouds in green, yellow and red
    from channel 4, relative to the rest of the pass. Tall, cold-topped clouds are where showers and
    storms are likely. The picture says it is relative and not a rain measurement.
  - Setting `rain_images` (on); both are in the night image order and the image legend.

## Raspberry-LRPT v1.37.4 (2026-11-22)

- **Verification tool: no false "not installed".** On a Pi that also has 32-bit (armhf) copies of a
  package (left over from older raspberry-noaa-v2 installs), the package check got one status per
  copy and reported `pkg-config`, `libxft-dev`, `libxft2` and `zlib1g-dev` as missing although they
  were installed. It now passes when any copy is installed.

## Raspberry-LRPT v1.37.3 (2026-11-22)

- **ISS APRS passes no longer leave processes running.** Each APRS pass starts a small log reader
  for the packets; the command meant to stop it never matched (the `+` in `tail -n +1` counts as a
  pattern character), so the reader and two copies of `receive_iss.sh` stayed behind after every
  pass. They made the Meteor/ISS switches and the settings page answer "A pass is being recorded"
  when nothing was. The reader now also ends by itself when the recording script ends.
- `scripts/telemetry.json`, an old upstream file that SatDump overwrites, is no longer tracked,
  so `git pull` no longer warns about it.

## Raspberry-LRPT v1.37.2 (2026-11-22)

- **No more broken thumbnail on night passes.** When none of the night thumbnail images was made
  (for example a pass whose satellite clock was off, so MCIR and the maps were left out, and whose
  sunlight images were dropped as empty), the capture had no card picture. The station now falls
  back to any corrected image, IR first. The default night list also gained
  `3.9_um_Shortwave_IR_(Uncalibrated)_corrected` and `MSU-MR_Channel_4_corrected`.

## Raspberry-LRPT v1.37.1 (2026-11-22)

- **Spectrogram: no striped band at the end.** When a pass ends, SatDump stops receiving but
  takes a minute or two to make the images, and meanwhile its web server keeps answering with the
  last spectrum. The spectrogram recorded those repeats as new rows, which showed as vertical
  stripes after the end of the pass. It now leaves out a spectrum identical to the one before,
  stops after 10 of them, and trims any at the end when drawing.
- The install's "Another install is already running" message no longer lists its own check
  among the running processes.

## Raspberry-LRPT v1.37.0 (2026-11-22)

- **New: Admin > Settings.** Every station setting on one page (`/admin/settings`), in ten
  sections with the rarely used ones folded under "Advanced", a search box and a Save bar that
  counts your changes. Saving checks every value, keeps it in `config/settings.local.yml` (so
  updates keep it) and applies most settings at once; changes to the schedule reschedule the
  passes. Settings only the install can apply (receiver, web ports, HTTPS, NTP, location, ...) are
  saved and marked "waiting for the install" until you run `./install_and_upgrade.sh`. The admin
  password, admin login and Discord webhook stay SSH-only. See
  [Admin > Settings](docs/admin_settings.md). **This page has not had a security review: use it at
  your own risk, preferably over HTTPS.**
- **Blank night images are no longer kept.** At night the channels that need sunlight (1-3) are
  empty, so MSA, AVHRR 221, MSU-MR 124, Natural Color and the channel 1-3 images came out white or
  yellow. After each pass the station now checks each channel's picture and deletes every image
  made from an empty one; dawn and dusk passes with some sunlight keep theirs. Setting
  `drop_dark_images` (on).
- **Safer settings files.** Text settings (station name, location, image lists, NTP server, ...)
  are now quoted in the shell settings and escaped in the web panel's settings, so an apostrophe
  in the station name no longer breaks the web panel.
- **Notice: use at your own risk.** The README and the About page now say that this software
  has not had a security review.
- Settings no SatDump station used are gone: `show_sun_elevation`, `show_pass_direction` and the
  nine old map and projection options (`meteor_create_*`, `meteor_map_*`, `meteor_draw_*`).
  `image_annotation_location` now only takes the nine positions, and `lang_setting` accepts Hindi.

## Raspberry-LRPT v1.36.10 (2026-11-22)

- **Old clean-up steps removed.** The install no longer looks for files left by much older
  versions of the station, and the docs and changelog no longer mention them.

## Raspberry-LRPT v1.36.9 (2026-11-22)

- **The uninstaller asks before removing shared software.** `rl1_uninstall.sh` now asks
  whether to remove the web server (nginx and PHP) and the RTL-SDR driver package, which other
  programs may use; Enter keeps them. With nginx kept, the web panel's site goes and your own
  site comes back if the install saved a copy. It also leaves your other cron jobs alone and
  removes all of the station's sudo rules and its logrotate file.
- **New page: [what the install changes on your Pi](docs/install_changes.md)**: everything it
  removes, replaces, blocks and adds, and when.

## Raspberry-LRPT v1.36.8 (2026-11-22)

- **The install asks before replacing your own website.** The web panel uses nginx's `default`
  site. If the Pi already serves its own site there, the install now shows it and asks
  "Replace it with the web panel?" (default no). Yes keeps a copy as
  `default.before-raspberry-lrpt-<date>`; no stops before anything is changed. A Pi with nginx's
  untouched sample page, or an earlier web panel, is not asked.
- **The install no longer checks for or removes remote-access programs** you may have installed.

## Raspberry-LRPT v1.36.7 (2026-11-22)

- **The install leaves more of your Pi alone.** It no longer switches off or removes any of the
  Pi's own network protection, so a Pi that does other jobs keeps its own setup.

## Raspberry-LRPT v1.36.6 (2026-11-22)

- **The install no longer replaces your own time service** (issue #1). Installing ntpsec, which
  keeps the station's clock, removed chrony, so a Pi that was also a GPS stratum-1 NTP server lost
  it. If chrony or openntpd is installed, the install now leaves the time service alone and says
  so; `ntp_server` is then not used. The install summary and the verification tool show and check
  the service you have.

## Raspberry-LRPT v1.36.5 (2026-11-22)

- **About page in tabs.** About now has four tabs: **Station** (version, update check and credits),
  **Meteor-M**, **ISS** (when the ISS is switched on) and **Sources**, so each part fits on one
  screen instead of one long page. Links can open a tab directly: `/about#meteor`, `/about#iss`,
  `/about#sources`; the footer's "update available" note opens the Station tab.
- **A photo of your station on About.** `./scripts/station_photo.sh photo.jpg "QFH on the roof"`
  puts a picture of your station at the top of the Station tab (tap it to see it full size).
  The script turns it upright, shrinks it and removes all its metadata, including any GPS
  position, because the page is public. `--caption` changes the caption and `--remove` takes it
  off. The clean-up of old images leaves it alone.
- **Link to the project on GitHub.** The footer's "Raspberry-LRPT vX" on every page now links to
  the public repository (github.com/holifo/raspberry-lrpt), and About this software has a line
  pointing there for the code, updates and issue reports.

## Raspberry-LRPT v1.36.4 (2026-11-21)

- **Icons in the top menu.** Every menu item now has an icon next to its name. On phones the menu
  shows the icons only, so it fits on one line with room to spare; the name appears when you hover
  over an icon and is read out by screen readers.

## Raspberry-LRPT v1.36.3 (2026-11-21)

- **About is now the last item in the top menu**, after Live log.

## Raspberry-LRPT v1.36.2 (2026-11-21)

- **SDRplay: the service is restarted after the API is installed.** On a station where the service
  had been failing, it started on its own half-way through the API install and then found no
  receiver, so passes stopped after a second with "Could not find a handler for source type :
  sdrplay". The install now reloads the udev rules and restarts the service whenever it installs
  the API or changes the service. A station that already hit this needs `sudo systemctl restart
  sdrplay` once (or a reboot).

## Raspberry-LRPT v1.36.1 (2026-11-21)

- **Install no longer fails on the old PHP repository.** Stations that came from raspberry-noaa-v2
  still had its sury PHP repository in apt's sources, although this project uses Debian's own PHP.
  When that mirror was in the middle of an update, apt refused to refresh and the install stopped at
  "System packages". The install now removes the left-over entry.

## Raspberry-LRPT v1.36.0 (2026-11-21)

- **About tab, with an update check.** The Sat info tab is now **About** (`/about`; old `/meteor`
  links still work). At the top it shows the station's software: the installed version, the latest
  version on GitHub, when it was last checked and, when a new version is out, the command to update.
  Further down are the credits and the Meteor-M and ISS information as before. The station looks for
  a new version once a day and after each install (`scripts/update_check.sh`, a `git fetch` only:
  it never updates itself). When an update is out, the footer of every page says "vX available" and
  links to About. Turn it off with `update_check: false`. On phones the menu shows an ⓘ icon for
  About, so all six items still fit.
- **SDRplay: fixed the API service failing to start** ("sdrplay (stopped)" in the install summary).
  On a station where SDRplay's own installer had been run before, the install found the API library,
  skipped installing the API and started a service program that wasn't there. The install now checks
  for the service program too and installs the API when either is missing.

## Raspberry-LRPT v1.35.0 (2026-11-21)

- **Live picture while a Meteor pass records.** The live decode panel on the Passes page now shows
  a small picture of what has been decoded so far, updated about every 45 seconds: channel 2 by day,
  infrared at night, north up, with its line count. It appears a minute or two into the pass, once
  frames are coming in, and grows as the satellite crosses the sky. Each update decodes the frames
  received so far at the lowest priority and stops SatDump before its slow products step, so it
  takes a few seconds and never gets in the way of the live decode. It is on by default
  (`live_preview`) and skips itself on a Pi with fewer than 4 cores. On phones the picture comes
  right after the spectrum.

## Raspberry-LRPT v1.34.0 (2026-11-21)

- **ISS with one SDR or two, chosen automatically.** With two or more RTL-SDRs the ISS now gets
  its own dongle and records at the same time as the Meteor passes: overlapping passes are all
  kept and nothing is cut short. With one, it works as before: Meteor passes come first, and the
  ISS records when the dongle is free (SSTV on event dates, APRS otherwise). The choice is made
  when passes are scheduled and again when each ISS pass starts, so an unplugged second dongle
  just falls back to the shared rules.
- **Choose the ISS dongle** with the new `iss_sdr_device` setting: empty for automatic, or an
  index, a serial number or part of the model name (e.g. `Blog V4`). `iss_bias_tee` sets the bias
  tee on the ISS's own dongle. `scripts/switch.sh iss` lists the connected RTL-SDRs (index, maker,
  model, serial) and says which one the ISS uses.
- The ISS can now run on a station whose Meteor receiver is an Airspy, HackRF or SDRplay, with an
  RTL-SDR beside it for the ISS.
- The Passes page no longer marks an ISS pass during a Meteor pass as a conflict when the ISS has
  its own dongle.
- **Fix:** with overlapping passes, an ISS pass between two overlapping Meteor passes made the
  scheduler keep both Meteors (the second then found the SDR busy). Each pass is now compared with
  the last pass that was kept.

## Raspberry-LRPT v1.33.0 (2026-11-21)

- **ISS APRS on its new frequency, 437.825 MHz.** ARISS moved the ISS's APRS packet radio from
  2 m (145.825 MHz) to 70 cm (437.825 MHz) in 2026, so the station's APRS recordings heard nothing.
  APRS passes are now recorded on 437.825 MHz, and the frequency is a new setting,
  `iss_aprs_frequency`, in case ARISS moves it again (check ariss.org's station status). The web
  panel, the Discord posts and the APRS maps show the frequency in use. On 70 cm a 2 m QFH hears
  little: a 70 cm or dual-band antenna works much better.

## Raspberry-LRPT v1.32.4 (2026-11-21)

- **Faster orbit (TLE) updates when CelesTrak can't be reached.** Before downloading, the scheduler
  pinged www.celestrak.org and logged "waiting for DNS resolution" every 5 s for a whole minute on
  networks that block ping, then spent up to 5 more minutes retrying CelesTrak before it turned to
  the SatNOGS backup. It now only checks that the name resolves (celestrak.org or db.satnogs.org),
  tries CelesTrak three times with short timeouts, and moves on to SatNOGS in about a minute and a
  half at most.

## Raspberry-LRPT v1.32.3 (2026-11-20)

- **Install fix for Trixie stations that have Debian's own SatDump.** Debian 13 ships SatDump 1.2.2
  as two packages, `satdump` and `satdump-data`. If they were installed, the install stopped at
  "Packages and SatDump" with `trying to overwrite '/usr/include/satdump/…', which is also in
  package satdump-data`. The install now removes any SatDump package that is not the one it brings
  (Debian's, or the old 2.x alpha) before installing SatDump 1.2.3. Just run the update again.

## Raspberry-LRPT v1.32.2 (2026-11-19)

- Removed the `enable_coronal` setting that v1.32.1 left behind in `config/settings.yml`; it no
  longer did anything.

## Raspberry-LRPT v1.32.1 (2026-11-19)

- **Removed two leftovers from raspberry-noaa-v2 on the Passes page:** the satvis 3D globe
  (`enable_satvis`, an outside site in a frame; the Satellites tab is the station's own live map)
  and the NASA coronal mass ejection pictures (`enable_coronal`, which fetched three large images
  from NASA on every visit). Their settings, web panel code, styles and translations are gone. An
  `enable_satvis` or `enable_coronal` line left in your `settings.local.yml` is simply ignored.

## Raspberry-LRPT v1.32.0 (2026-11-19)

- **Image label: choose its look.** The station label on capture images was always light grey and
  70% see-through. Now you can set:
  - `annotation_style`, a look for each purpose: `light` (the classic, for daytime colour images),
    `dark` (navy with white text, for night and IR images), `auto` (light for daytime passes, dark
    at night), `white` (a clean card for sharing and printing), `black` (to match the black band of
    `extend_for_annotation`) or `clear` (no panel, outlined text, covering as little of the picture
    as possible)
  - `annotation_transparency`: 0 (solid) to 100 (no panel); text and logo stay solid
  - `annotation_background`, `annotation_text_colour`, `annotation_border_colour`: your own
    `#rrggbb` colours over the style's

  The quickest way is the new `scripts/label.sh` (e.g. `scripts/label.sh auto 60`,
  `scripts/label.sh text '#f2b33d'`, `scripts/label.sh preview`); it keeps the choice in
  `config/settings.local.yml`. Nothing changes until you choose: the default is the classic label.
  See [the label docs](https://github.com/holifo/raspberry-satwx/blob/main/docs/annotation.md#choosing-a-look).
- `scripts/tools/settings.py set` keeps text settings as typed (a colour like `#3a2600` was read as
  a YAML comment) and checks values against the settings schema before saving them.

## Raspberry-LRPT v1.31.7 (2026-11-19)

- **Image label: no empty field.** The third line of the label on every image read
  `Direction: Northbound |  | Gain: 48`: the `{enhancement}` value between the two bars was a
  leftover from raspberry-noaa-v2 that the Meteor scripts never fill in. It is gone from the label
  (`annotation.yml`), the docs and the annotation script, so the line now reads
  `Direction: Northbound | Gain: 48`. If you keep your own `annotation.yml`, remove `| {enhancement}` from it.

## Raspberry-LRPT v1.31.6 (2026-11-19)

- **Satellites map: a pass now ends when the recording ends.** The Passes tab and the recording
  use the pass from horizon to horizon (as the schedule predicts it), but the map's progress panel
  only counted the part above the minimum elevation (15°), so it showed a pass as finished a few
  minutes early while the Passes tab still counted down. The map now uses the same horizon-to-horizon
  window for the progress panel, "In range", the satellite details and "Next pass"; passes that never
  reach the minimum elevation (which the station doesn't record) are still left out.

## Raspberry-LRPT v1.31.5 (2026-11-19)

- **ISS APRS: every packet in the Live log.** While an ISS APRS pass is recorded, each packet
  Dire Wolf decodes is now written to the station log straight away, so the Live log follows the
  pass as well as the Satellites map: call sign, whether it came through the ISS (or was heard
  directly), its position and its comment, e.g.
  `APRS heard N0CALL-7 via RS0ISS · 38.25 N 21.73 E · "Mobile via ARISS"`.

## Raspberry-LRPT v1.31.4 (2026-11-19)

- **Orbits: the SatNOGS DB is the backup when CelesTrak can't be reached.** `schedule.sh` still
  downloads the Meteor and ISS orbits (TLEs) from CelesTrak first. If that fails after its tries,
  it now asks the SatNOGS DB (Libre Space Foundation; no account needed), and only keeps
  yesterday's orbits when both fail. The log says which source was used.
- **SatDump no longer downloads its own orbits at every start.** Once its copy was a day old,
  SatDump 1.2.3 tried to download CelesTrak's whole satellite list when a recording started, and
  when CelesTrak couldn't be reached it retried 10 times, about 2 minutes each. That could hold a
  pass's recording back by up to 20 minutes, so the satellite was gone by the time it started. The
  station already gives SatDump its orbits, so the install now turns SatDump's own download off
  (`~/.config/satdump/settings.json`). Run the install to get this.

## Raspberry-LRPT v1.31.3 (2026-11-19)

- **Docs: troubleshooting for SDRplay receivers** in `docs/receivers.md`: how to check that the
  receiver is seen (USB, SDRplay's service, the plugin, a probe), whether a pass recorded a signal
  (SNR and sync in the log), a 10-second test recording that shows whether the receiver delivers
  samples or is overloaded, and the antenna-side causes (an LNA that needs the bias tee, the antenna
  socket, gain). Learned from the first RSP1A stations.

## Raspberry-LRPT v1.31.2 (2026-11-19)

- **Live log: the SDR card now finds every supported receiver.** It only looked for an RTL-SDR,
  so an SDRplay, Airspy, HackRF or MiriSDR always showed "not detected", even when it was plugged
  in and working. It now looks for the station's own receiver (the one chosen in the setup
  questions) by its USB ids, the same ones the install checks.
- **Live log: your receiver's driver errors are shown.** SatDump logs an "Error loading" line for
  every SDR driver a station doesn't use, and the console hid those lines for all receivers but
  the RTL-SDR. It now hides them only for the drivers you don't use, so a missing SDRplay, Airspy
  or HackRF driver shows up.

- **Satellites tab: the ISS's downlink now lists APRS too** (145.825 MHz), next to the SSTV
  frequency, when ISS APRS is on.

## Raspberry-LRPT v1.31.1 (2026-11-19)

- **SatDump is the only decoder.** The `meteor_decoder` setting is gone; a line left in your own
  settings is simply ignored.
- **ISS switch text:** on Admin > Passes the ISS switch now says it records SSTV pictures during
  ARISS events and APRS on the other passes (in all nine languages).
- **Docs** brought up to date for ISS APRS (user guide, hardware, README credits: Dire Wolf).

## Raspberry-LRPT v1.31.0 (2026-11-19)

- **ISS APRS between SSTV events, with a live map.** Most of the year the ISS sends no SSTV
  pictures, but its APRS digipeater is on: radio amateurs' position and message packets, repeated
  on 145.825 MHz. With the ISS extra on, passes outside the `iss_sstv_dates` window (or every pass
  when it is empty) are now recorded for APRS and decoded with Dire Wolf (new `direwolf` package):
  - **live:** while a pass is recorded, the Satellites map shows each station heard so far as a dot
    with its call sign, and a box counts them (updated every 5 seconds)
  - **after the pass:** a capture page with a map of the stations and the ISS's track, a table of
    stations (call sign linked to aprs.fi, time, packets, distance) and the packets as received; the
    Captures card says "N APRS"; Discord posts the map
  - passes where nothing was decoded leave no trace, as with SSTV
  - new setting `iss_aprs` (true); `false` records SSTV only, as before. For an ARISS SSTV event,
    set `iss_sstv_dates` to its days. Texts in all nine languages.

## Raspberry-LRPT v1.30.3 (2026-11-17)

- **New top menu order:** Passes · Captures · Daily map · Satellites · Sat info · Live log. What
  comes next first, then the station's pictures, then the satellites, and the station log last
  (Captures and Daily map used to come after Satellites and Sat info). On phones the short labels
  follow the same order: Passes · Captures · Map · Sats · Info · Log.

## Raspberry-LRPT v1.30.2 (2026-11-16)

- **The checks after a first install no longer report hundreds of false failures.** On a new
  Trixie Pi the verification tool said "Failing tests 239" for an install that had worked. Its
  list of file modes was an old snapshot from raspberry-noaa-v2, with files that no longer exist
  (old SatDump debs, old templates) and modes that a group-writable system (umask 002,
  as on Raspberry Pi OS Trixie) never matches. Now:
  - it checks the paths that matter (settings file 600, database, folders), accepts an extra
    group-write bit, and checks that every script git marks executable is executable
  - a package counts only when it is really installed (it used to pass names apt merely knew of),
    and the list matches what the install puts on (`libncurses-dev`, `libvolk-dev` on Trixie)
  - the web panel test uses the station's own port and HTTPS setting, and says what it got
    (it tried port 80 and showed SatDump's last log line as the reason)
  - NTP's file is `/etc/ntpsec/ntp.conf`; a program that is missing fails clearly
  - `build_permissions_list.sh` (it copied the upstream author's home folder) is gone

## Raspberry-LRPT v1.30.1 (2026-11-16)

- **Fix: the SDRplay install failed** at "SDRplay API installed" with
  *cd: /tmp/sdrplay_api: No such file or directory*. SDRplay's 3.15.2 installer did not unpack
  with `--noexec --target`. It is now unpacked with `--tar xf` (the way the Arch Linux package
  does it), with the old way as a fallback. The library is found wherever it lands, and if both
  ways fail the install shows the installer's own message and what it unpacked.

## Raspberry-LRPT v1.30.0 (2026-11-16)

- **"About this software" on the Sat info page:** a box at the bottom (with an "About" jump link at
  the top) says who made Raspberry-LRPT and that it was made with the help of AI: much of the code,
  documentation and translations were written by Claude, Anthropic's AI assistant (most recently
  Claude Opus 5.5, through Claude Code), to holifo's instructions, and tested on a working station.
  It also notes that AI can make mistakes and asks people to report them on GitHub. In all nine
  languages.

## Raspberry-LRPT v1.29.2 (2026-11-16)

- **Fix: the install failed on Trixie** at "Packages and SatDump" with *Dependency is not
  satisfiable: libhdf5-hl-100t64|libhdf5-hl-100|libhdf5-103|libhdf5-100*. Both Trixie SatDump
  packages (arm64 and amd64) link to HDF5 1.14, which Trixie ships as `libhdf5-310` and
  `libhdf5-hl-310`, but their dependency list (copied by SatDump's build from its settings for
  older releases) named the older packages. The list now names the Trixie ones, plus four
  libraries SatDump's core links to and the list left out (TIFF, curl, OpenCL, OpenMP). The
  programs inside the packages are unchanged.
- `scripts/tools/fix_satdump_deb_depends.sh FILE.deb` does this fix, and `build_satdump_deb.sh`
  now runs it after building, so a package you build yourself installs too.

## Raspberry-LRPT v1.29.1 (2026-11-16)

- **Trixie on a Raspberry Pi now installs straight away:** the SatDump 1.2.3 package for Trixie on
  arm64 (`software/satdump_1.2.3-0b654b4ec_trixie_arm64.deb`, built on a Raspberry Pi 3 B+ with
  `build_satdump_deb.sh`) is now in the repository, next to the amd64 one. There is no need to
  build SatDump on the Pi first any more.

## Raspberry-LRPT v1.29.0 (2026-11-16)

- **On/off switches on the website:** Admin > Passes now has two switches at the top, one for the
  Meteor captures (METEOR-M2 3 and M2 4 together) and one for the ISS extra. A switch takes effect
  straight away: off removes that satellite's scheduled passes, on schedules them again (Meteor
  keeps priority over the ISS). Safeguards: the admin login, only clicks from the station's own
  pages, refused while a pass is being recorded and for two minutes after the last change, each
  change written to the Live log. The web server may run only those four switch commands (a sudo
  rule), nothing else. Texts in all nine languages.
- **The same from the Pi:** `scripts/switch.sh meteor|iss on|off` (no argument shows what is on).
  `scripts/iss_sstv.sh` from v1.28.0 still works.
- **The ISS is now off by default** (`iss_sstv: false`); Meteor stays on. Turn the ISS on with its
  switch. An upgrade's setup question about the ISS now suggests "no".

## Raspberry-LRPT v1.28.0 (2026-11-16)

- **On/off switch for the ISS extra:** `scripts/iss_sstv.sh on|off` turns ISS SSTV on or off
  straight away, without the whole install: it saves the choice, updates the station's settings and
  the web panel, removes the ISS's scheduled passes (off) or schedules them again with Meteor
  first (on). Without an argument it says whether it is on. The setup questions now ask "Also
  record the ISS's SSTV pictures (extra)" too (once on an upgrade; RTL-SDR stations only).

## Raspberry-LRPT v1.27.0 (2026-11-16)

- **The Meteor-M tab is now "Sat info"** (still at `/meteor`, short label "Info" on phones), with
  the ISS added under the Meteor-M series as an extra: its card (launch, years in orbit, crewed
  since, NORAD/COSPAR, orbit, callsigns RS0ISS/NA1SS, the planned 2030 deorbit, a link to the map),
  its amateur radio (SSTV on 437.550 MHz Robot 36 or 145.800 MHz PD120, the frequency this station
  records, the voice repeater, APRS and crew voice), the year's ARISS SSTV events, and the sources.
  The ISS part shows only with `iss_sstv` on. All texts in the nine languages.

## Raspberry-LRPT v1.26.0 (2026-11-16)

- **ISS SSTV on 70 cm, in Robot 36.** ARISS's 2026 events (April, May, October) sent their pictures
  on 437.550 MHz FM in Robot 36, not on 145.800 MHz in PD120. New setting `iss_sstv_frequency`
  (437.550 by default; 145.800 for a 2 m event); the gain default is now 40.
- **Robot 36 decoder:** `sstv_decode.py` now also locks onto Robot 36's 9 ms line syncs, tells
  its alternating colour lines apart by their separator tone (by majority, so a noisy line can't
  swap the colours), and straightens the slant like the PD decoder. Tested through a simulated
  70 cm FM channel with ±9 kHz Doppler and clock error: full, correctly coloured pictures down to
  weak signals, and two pictures two minutes apart in one pass. One recording can hold both
  families; the decoder finds the mode itself.
- The website's ISS texts (Passes legend, capture page note, image legend, Satellites details) show
  the frequency in use.

## Raspberry-LRPT v1.25.1 (2026-11-16)

- **SatDump for Trixie PCs:** `software/` now has the SatDump 1.2.3 package for Trixie on 64-bit
  PCs (`satdump_1.2.3-0b654b4ec_trixie_amd64.deb`, built with `build_satdump_deb.sh` on Linux Mint
  Debian Edition 7), so a Trixie PC installs without building it. Trixie Raspberry Pis still build
  theirs once (arm64).

## Raspberry-LRPT v1.25.0 (2026-11-16)

- **ISS SSTV pictures.** During ARISS events the ISS sends slow-scan TV pictures on 145.800 MHz FM.
  Between Meteor passes the station now records the ISS's passes (above 20°) with `rtl_fm` and
  decodes them (`scripts/receive_iss.sh`); a Meteor pass always wins an overlap. On by default;
  a pass with no pictures leaves nothing behind. RTL-SDR only. See [docs/iss_sstv.md](docs/iss_sstv.md).
  - **Decoder** (`scripts/image_processors/sstv_decode.py`): for PD120, PD180, PD90 and the other
    PD modes it locks onto every line's sync pulse and fits their timing, so weak, noisy or
    drifting passes still give straight, correctly coloured pictures, and a pass that starts
    mid-picture gives its lower part. Tested through a simulated noisy FM channel with Doppler and
    clock error. Other modes go to the `sstv` Python package (installed on 64-bit systems).
  - **Website:** ISS captures are violet cards on the Captures page (filter chip **ISS**, picture
    count), with the pictures, the sky track, a note about ARISS and the recording (`.wav`). ISS
    passes are in the pass list in violet; the Satellites tab shows the ISS on the map (its own
    track and footprint) and has an ISS tab. "Best pass" stays a Meteor pass.
  - **Settings:** `iss_sstv` (true), `iss_sstv_dates` (only between two dates, e.g. an announced
    event; empty = every pass), `iss_sstv_min_elevation` (20), `iss_sstv_gain` (30).
  - **Meteor always has priority:** an overlapping ISS pass is not scheduled (whatever its
    elevation), an ISS recording ends 20 s before the next Meteor pass (skipped with under a minute
    left), and a Meteor pass that finds an ISS recording running stops it and takes the SDR.
  - Discord posts include the ISS's pictures.
  - `select_best_overlapping_passes.py` no longer fails when `atq` is empty, and the scripts that
    check for a running capture match only the capture scripts themselves.

## Raspberry-LRPT v1.24.2 (2026-11-16)

- **Debian-based systems:** the install, the SatDump build script, the upgrade script, the
  histogram and the uninstaller now use Debian's own release name (`DEBIAN_CODENAME`) when the
  system has one, so Linux Mint Debian Edition 7 ("Gigi") counts as Trixie. Before, the SatDump
  build named its package `…_gigi_…` and the install didn't accept the system.
- **SatDump build on a small `/tmp`:** where `/tmp` is a RAM disk with less than 4 GB free (Trixie),
  `build_satdump_deb.sh` builds in `~/.cache` instead of stopping (`TMPDIR` still chooses).

## Raspberry-LRPT v1.24.1 (2026-11-15)

- **Trixie on a 64-bit PC:** the bundled amd64 `predict` package needs ncurses 5, which Trixie
  doesn't have, so there the install builds `predict` 2.2.5 from its author's repository
  (github.com/kd2bd/predict, pinned commit) into a package. Its pass predictions match the
  bundled packages' to the second. Raspberry Pis and Bookworm keep the bundled packages.

## Raspberry-LRPT v1.24.0 (2026-11-15)

- **Raspberry Pi OS Trixie (Debian 13)**, as well as Bookworm. The install picks each release's
  package names: PHP 8.4 on Trixie (8.2 on Bookworm) with the matching nginx socket,
  `libvolk-dev`, `libncurses-dev`, envbash on both; `libatlas-base-dev` is
  gone. The web panel was tested on PHP 8.4: every page, no deprecation warnings.
- **SatDump on Trixie:** `scripts/tools/build_satdump_deb.sh` builds the same SatDump 1.2.3 commit
  as the Bookworm package, once, on a Trixie Pi (about an hour) into
  `software/satdump_<version>_trixie_<arch>.deb`. Until a station has it, the install stops at
  step 1 and says so. See [docs/trixie.md](docs/trixie.md).
- **The image label is drawn with Pillow** instead of wkhtmltoimage (which Trixie dropped). It looks
  the same: logo, station and pass details on a 70% transparent panel with rounded corners. The
  layout is now `config/annotation/annotation.yml` (logo, two columns of lines with `{setting}`
  values, font) instead of the HTML template; if you had changed `annotation.html.j2`, move the text
  there. See [docs/annotation.md](https://github.com/holifo/raspberry-satwx/blob/main/docs/annotation.md). wkhtmltopdf is no longer installed.
- **RTL-SDR Blog driver as packages:** the install builds the RTL-SDR Blog driver (RTL-SDR Blog V4
  support) with its own Debian packaging into `librtlsdr0` and `rtl-sdr` .debs from a pinned
  commit and installs them with apt (the `1:` epoch keeps them over Debian's librtlsdr). It
  replaces the osmocom build in `/usr/local`, which the install removes, and the old trick of
  deleting Debian's library files.
- The install's summary checks the station's own receiver on USB (not only RTL-SDRs) and the
  PHP-FPM service of whichever PHP is installed.

### Upgrade

```bash
cd ~/raspberry-lrpt && git pull && ./install_and_upgrade.sh
```

Bookworm stations need nothing else: the install swaps the RTL-SDR driver for the packages (about
a minute) and the labels look the same.

## Raspberry-LRPT v1.23.0 (2026-11-15)

- **All of raspberry-noaa-v2's receivers again:** besides RTL-SDR and Airspy (Mini, R2, HF+
  Discovery), the HackRF One, SDRplay RSPs and MSi2500/MSi001 (MiriSDR) receivers. The install
  asks for the receiver from a numbered list, suggests a gain for it and checks its range, and
  sets up only what that receiver needs: RTL-SDR's osmocom tools and blacklist, the Airspy or
  HackRF tools and udev rules, the Mirics kernel drivers blacklisted for MiriSDR and SDRplay. See
  [docs/receivers.md](https://github.com/holifo/raspberry-satwx/blob/main/docs/receivers.md).
- **SDRplay:** after you accept SDRplay's licence in the setup questions, the install downloads
  SDRplay's API 3.15.2 from sdrplay.com (checked against its SHA-256), installs it with its
  udev rules and the `sdrplay` service, and builds SatDump's SDRplay plugin on the Pi (the
  SatDump package has none). Built and tested without an SDRplay receiver: the plugin builds and
  SatDump loads it, so the first real pass is its first test.
- The gain setting is passed the way each receiver understands it: HackRF LNA then VGA, SDRplay
  IF gain (LNA state 5), MiriSDR in 10 dB steps; the Airspy HF+ uses automatic gain.
  `sdr_extra_options` adds SatDump options to every capture (e.g. `--amp`, `--lna_gain 20`).
- **Upgrade from raspberry-noaa-v2:** `scripts/tools/upgrade_from_noaa_v2.sh` moves a
  raspberry-noaa-v2 station over: its settings (location, receiver, gains, web login, the Meteor
  Discord webhook) and its Meteor captures. It stops the old jobs, moves the NOAA captures and the
  old folder to a backup folder and runs the install. On an older system, `--export` saves the
  station to a file and `--import` loads it on a fresh Bookworm. See
  [docs/upgrade_from_noaa_v2.md](https://github.com/holifo/raspberry-satwx/blob/main/docs/upgrade_from_noaa_v2.md).
- The verification tool checks the drivers of the station's receiver.
- An existing install is now recognised by `~/.raspberry-lrpt.conf`, so stations without an
  RTL-SDR aren't treated as a first install.

### Upgrade

```bash
cd ~/raspberry-lrpt && git pull && ./install_and_upgrade.sh
```

Nothing to change for an existing RTL-SDR or Airspy station.

## Raspberry-LRPT v1.22.1 (2026-11-15)

- Docs: the README's install text mentions the optional Discord webhook and that an upgrade asks
  newly added questions once; `docs/troubleshooting.md` points to this project's GitHub issues
  instead of upstream's Discord server.

## Raspberry-LRPT v1.22.0 (2026-11-15)

- **Post earlier captures to Discord:** `./scripts/discord_post.sh` posts captures already on the
  site, the same way new passes are posted: by number (`-l` lists the newest 20), the newest N
  (`--last N`), or a whole day (`--today`, `--day YYYY-MM-DD`). It asks first (`-y` doesn't),
  posts oldest first and skips captures whose images are gone.
- Posts leave out the direction or length when the pass record doesn't have them.

## Raspberry-LRPT v1.21.1 (2026-11-15)

- User guide: a **Posting to Discord** section (how to turn it on and off, what gets posted, keeping
  the webhook private, with a diagram) and a troubleshooting row for missing posts.

## Raspberry-LRPT v1.21.0 (2026-11-15)

- **Posting to Discord** is back, as an option: each pass that made images is posted to a
  Discord channel through a webhook, with a short message (satellite, local and UTC time, maximum
  elevation, direction, day or night, station name, a link to the capture's page), the pass's best
  images (`discord_images`, default 2, picked from the day or night thumbnail list) and the sky
  track (`discord_sky_track`). Images over Discord's 10 MB limit are posted smaller. Off until a
  webhook is given ([docs/discord.md](docs/discord.md)).
- The install asks for the webhook (and the web panel's public address for the link) once on an
  upgrade, and keeps it in `config/settings.local.yml`, not in git. `~/.raspberry-lrpt.conf` is now
  readable by the station user only (mode 600). The log never shows the webhook.
- `./scripts/push_discord.sh --test` posts a test message.

## Raspberry-LRPT v1.20.0 (2026-11-15): first public release

A Raspberry Pi ground station for METEOR-M2 3 and M2 4 (LRPT, 137.9 MHz), decoding live with
SatDump 1.2.3. An LRPT-only rework of [raspberry-noaa-v2](https://github.com/jekhokie/raspberry-noaa-v2).

- **Install:** one script (`install_and_upgrade.sh`) with setup questions for your station
  (name, location, receiver, gains, bias tee, web port, admin login, SD card or SSD), Ansible with
  compact output, database migrations, web panel deploy and scheduling. Raspberry Pi OS Bookworm
  64-bit; RTL-SDR or Airspy (Mini, R2, HF+ Discovery).
- **Every pass:** scheduled above 15° from CelesTrak orbits, recorded day and night, decoded live,
  every MSU-MR composite the channels allow (corrected and map-projected, with capital cities),
  a grey image per channel, a label with your station's details, a spectrogram, a sky track and an
  elevation/azimuth graph. The decoded frames of the last passes are kept for offline
  re-processing (`scripts/reprocess_meteor.sh`).
- **Daily map:** each day's passes projected onto one map (daytime AVHRR 221 and night-time
  3.9 µm IR), Equal Earth projection, plus a time-lapse of the day's passes over a chosen area.
- **Web panel** in nine languages, light or dark:
  - Passes: next-pass countdown, passes by day, and a live decode panel while recording
    (spectrum, waterfall, SNR, Viterbi and frame-sync locks, BER).
  - Satellites: live ground-track map with coverage, day/night shading and pass progress, the
    selected satellite's details and the coming passes.
  - Meteor-M: the series, every launch and the planned ones.
  - Captures: foldable days, filters and a zoomable image viewer, with a legend of every image.
  - Daily map, Live log (system dashboard and the station log), Admin.
