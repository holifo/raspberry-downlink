# Extra: ISS SSTV pictures and APRS

The station is a METEOR-M2 LRPT station; the ISS is an extra that uses the receiver between Meteor
passes and never takes a Meteor pass's place.

A few times a year, during **ARISS** events, the International Space Station sends slow-scan TV
(SSTV) pictures, usually a series of twelve, one every few minutes:

- **437.550 MHz FM in Robot 36** (70 cm): ARISS's 2026 events (April, May and October)
- **145.800 MHz FM in PD120** (2 m; sometimes PD180 or PD90): the events before 2026

Set `iss_sstv_frequency` to the event's frequency (437.550 by default); the decoder finds the mode
itself. Between Meteor passes the station records the ISS's
passes and decodes those pictures. ARISS announces the events on [ariss.org](https://www.ariss.org/)
and on the [ARISS SSTV blog](https://ariss-sstv.blogspot.com/).

It is **off by default**; turn it on with the switch on Admin > Passes or
`scripts/switch.sh iss on` (below). Between events it records the ISS's APRS digipeater instead
(below). A pass where nothing was decoded leaves nothing behind, so you only see the ISS on the
site when something was received.

Other amateur satellites (UmKA-1, NO-44, SONATE-2, …) can be recorded the same way, on the
same RTL-SDR: see [other amateur satellites](ham_sats.md).

## Both bands, every downlink (v2.23.0)

With the whole-band recording (`rtl_sdr` and `python3-scipy`, both installed), every ISS pass
takes **all** its downlinks at once, whatever the date:

| Band | Receiver | Frequencies | Decoded |
|---|---|---|---|
| 70 cm | the Amateur dongle (`receive_iss.sh`) | 437.825 APRS · 437.550 SSTV · 437.800 repeater | APRS live (Dire Wolf), SSTV (live picture and after the pass), the repeater's talking (`iss_voice`) |
| 2 m | the 2 m RTL-SDR (`iss_voice.sh`; `sdr_2m: meteor` = the Meteor dongle) | 145.800 voice and SSTV · 145.825 APRS | SSTV and APRS after the pass, the voice (`iss_voice`) |

One recording per band: the 70 cm one is tuned for APRS and takes SSTV and the repeater as
channels of the same 2.38 MHz; the 2 m one is tuned for 145.800 and takes APRS 25 kHz above. The
pass keeps everything found: SSTV pictures from both bands numbered one after the other, one
APRS list and map with the stations from both, the voice and the spectrograms of both bands. Its
card shows the pictures and the stations; the Passes page's live panel shows the APRS list and
the SSTV picture side by side. `iss_sstv_dates` no longer decides SSTV or APRS for these passes
(it still marks the event on the Home tab). Without `rtl_sdr` or scipy the old way below applies:
one frequency per pass.

The 70 cm SSTV and APRS channels are `iss_sstv_frequency` and `iss_aprs_frequency` when they are
70 cm frequencies (else 437.550 and 437.825); on 2 m SSTV and voice share `iss_voice_frequency`
(145.800) and APRS is 145.825. Gains: see [gain](gain.md) (`sdr_gains`).

## How it works

1. **Orbit:** `schedule.sh` downloads the ISS's orbit from CelesTrak (NORAD 25544; if CelesTrak fails, the TLE API, then AMSAT, then the SatNOGS DB) with the Meteor
   orbits, into `tmp/iss.tle`. A failed download keeps the previous one.
2. **Scheduling:** every ISS pass whose highest point is above `iss_sstv_min_elevation` (20°) is
   scheduled with `at`, like the Meteor passes, and shows in the pass list in violet. With
   `iss_aprs: false` and `iss_sstv_dates` set, only the passes between those dates are (with APRS
   on, every pass is, and the dates decide SSTV or APRS).
3. **One RTL-SDR or two** (`iss_sdr_device`, chosen automatically): the ISS records with an
   RTL-SDR. When the station has **two or more**, the ISS gets one the Meteors don't use and
   **both record at the same time**: overlapping passes are all kept and nothing is cut short.
   When there is **only one**, it is shared and **Meteor has priority**, at every step:
   - **Scheduling:** when an ISS pass overlaps a Meteor pass, the Meteor pass is kept and the ISS
     pass dropped, however high the ISS pass is (`select_best_overlapping_passes.py`).
   - **Before recording:** an ISS recording ends 20 s before the next Meteor pass starts; with
     less than a minute left it is skipped. It also waits up to a minute for a Meteor capture
     that is still running, then gives up.
   - **During recording:** a Meteor pass that starts while the ISS is still being recorded stops
     that recording and takes the SDR (the pictures received so far are still decoded).

   The choice is made when passes are scheduled and again when each ISS pass starts, so an
   unplugged second dongle simply falls back to the shared rules. `scripts/switch.sh iss` lists
   the connected RTL-SDRs (index, maker, model, serial) and says which one the ISS uses.

   **Which dongle the Meteors use.** By default the Meteors take the first RTL-SDR (index 0) and
   the ISS another one. The order is the order the Pi finds them in, so to tie the Meteors to one
   dongle (the one on the QFH) use its serial number (since v1.40.1):

   ```bash
   cd ~/raspberry-downlink
   python3 scripts/tools/settings.py set use_device_string true
   python3 scripts/tools/settings.py set meteor_m2_3_sdr_device_id 00000004   # the serial
   python3 scripts/tools/settings.py set meteor_m2_4_sdr_device_id 00000004   #   switch.sh shows
   ./install_and_upgrade.sh
   ```

   Raspberry-SatWX's SatDump then opens that dongle by its serial, and the ISS automatically takes the other one.
   The two dongles need different serials (`rtl_eeprom -d N -s NEWSERIAL` can change one).
   A serial can be written short: `1` finds `00000001` (since v1.41.1; the station turns it into
   the full serial before starting SatDump). A number that is no dongle's serial is read as an index.
4. **Recording** (SSTV; APRS is below): `receive_iss.sh` records the pass on `iss_sstv_frequency` with `rtl_fm`
   (48 kHz wide, which covers the ISS's Doppler shift: about ±3.5 kHz on 2 m, ±10 kHz on 70 cm)
   as audio at 11025 Hz, with the gain `iss_sstv_gain`.
5. **Decoding:** `scripts/image_processors/sstv_decode.py` finds the pictures in the audio. For
   Robot 36 and the PD modes it locks onto every line's sync pulse instead of relying on the
   start code (Robot 36 also tells its alternating colour lines apart by their separator tone), fits
   the pulses' timing (which straightens the slant from the receiver's clock error), and reads
   the pixels between them. That way a weak or noisy pass still gives a picture, and a pass that
   starts in the middle of a picture gives its lower part. Other modes (Robot 72, Martin, Scottie)
   go to the `sstv` Python package, which the install adds on 64-bit systems.
6. **On the site:** a pass with pictures becomes a capture (violet **ISS** card on the Captures
   page, with a filter chip), its pictures as `SSTV 1`, `SSTV 2`, … and the sky track, plus the
   recording (`.wav` in `/srv/audio/amateur/ISS`, kept like the Meteor recordings) for decoding again with any SSTV program.
   The Satellites tab shows the ISS on the map and has an ISS tab with its position and next pass.
   With Discord set up, the pictures are posted too.

## Turning it on or off

The ISS is an extra and is off by default. Switch it (or the Meteor captures) any time, without
running the whole install:

- **On the website:** Admin > Passes (`/admin/passes`, behind the admin login) has a Meteor and an
  ISS switch at the top. A change is refused while a pass is being recorded and for two minutes
  after the last change, only clicks made on the station's own pages count, and each change is
  written to the Live log. The web server may run only `switch.sh --web meteor|iss on|off`, as
  the station's user (`/etc/sudoers.d/030_www-data-switch`). While the site has no HTTPS, the admin
  password travels unencrypted; see [tls_webserver.md](tls_webserver.md).
- **On the Pi:**

  ```bash
  ~/raspberry-downlink/scripts/switch.sh iss on       # schedule the ISS's passes
  ~/raspberry-downlink/scripts/switch.sh iss          # its status and the connected RTL-SDRs
  ~/raspberry-downlink/scripts/switch.sh iss off      # no ISS passes, the ISS leaves the web panel
  ~/raspberry-downlink/scripts/switch.sh meteor off   # no Meteor passes (both satellites)
  ~/raspberry-downlink/scripts/switch.sh              # what is on
  ```

The choice is kept in `config/settings.local.yml`, so later installs keep it. The setup questions
also ask "Also record the ISS's SSTV pictures (extra)" (asked once on an upgrade). A recording
already running finishes.

## An SSTV event in one command

When ARISS announces an SSTV event, give its dates and band; the station records SSTV pictures
on the ISS's passes between those dates, then goes back to APRS by itself when the event is over:

```bash
~/raspberry-downlink/scripts/iss_event.sh 2026-12-01 2026-12-07 70cm   # 437.550 MHz (2m = 145.800)
~/raspberry-downlink/scripts/iss_event.sh                              # what the ISS records now and next
~/raspberry-downlink/scripts/iss_event.sh --off                        # no event: APRS on every pass
```

- **No mode to choose:** every SSTV recording is decoded both as PD (PD 90/120/180, the 2 m events
  before 2026) and as Robot 36 (ARISS's 2026 events on 70 cm).
- The band can also be an exact frequency in MHz (`145.800`); without one the SSTV frequency stays
  as set. The ISS is switched on if it was off.
- The dates and band are saved like the other settings (`iss_sstv_dates`, `iss_sstv_frequency` in
  `config/settings.local.yml`, also on Admin > Settings), and the passes are scheduled again.
- Both decoders come with the install: Dire Wolf (the `direwolf` package) for APRS, and the
  station's own `sstv_decode.py` for the pictures.

## Between events: APRS (`iss_aprs`)

Most of the year the ISS sends no pictures, but its **APRS digipeater** is on almost all the
time: radio amateurs send short position and message packets (1200 baud AFSK), and the ISS repeats
them on the same frequency (via `RS0ISS` / `ARISS`). With `iss_aprs: true` (the default) the
station records those passes instead.

**Which frequency:** since 2026 ARISS runs the APRS radio on **437.825 MHz** (70 cm, in the Service
Module); for years before that it was **145.825 MHz** (2 m). Set `iss_aprs_frequency` to the one
[ARISS's station status](https://www.ariss.org/current-status-of-iss-stations.html) lists (default
437.825), for example with `python3 scripts/tools/settings.py set iss_aprs_frequency 145.825` and
then `./install_and_upgrade.sh`.


- **Which mode:** inside the `iss_sstv_dates` window a pass is recorded for SSTV pictures; outside
  it (or always, when `iss_sstv_dates` is empty) for APRS. **So for an ARISS event, set
  `iss_sstv_dates`** to the event's days.
- **Decoding:** `rtl_fm` on `iss_aprs_frequency` feeds [Dire Wolf](https://github.com/wb2osz/direwolf)
  (the `direwolf` package), which writes each packet to a log as it is heard. `rtl_fm`'s own
  "Tuned to" line in the log shows a frequency 252 kHz higher (438.077 MHz for 437.825): it tunes
  the dongle to one side to keep its DC spike off the signal, and still listens on the ISS
  frequency. Since v1.46.0 the log says so on the line before.
- **Live map:** while a pass is recorded, the **Satellites** map shows each station heard so far as
  a violet dot with its call sign (grey: heard directly, not through the ISS), and a box at the
  bottom left counts them. The map asks the station (`/passes/aprs`) every 5 seconds.
- **Live log:** each packet is also written to the station log as it is decoded, e.g.
  `APRS heard N0CALL-7 via RS0ISS · 38.25 N 21.73 E · "Mobile via ARISS"` (`(direct)` when it
  wasn't relayed by the ISS), so the Live log follows the pass too.
- **After the pass:** a capture with a map of the stations and the ISS's track, a table of the
  stations (call sign linked to aprs.fi, time, packets, distance, comment) and the packets as
  received. The Captures card says "N APRS". Discord posts the map. The audio is kept as a
  `.wav` like the SSTV recordings (`keep_recordings`).
- Passes where nothing was decoded leave no trace, as with SSTV.
- **Antenna:** on 437.825 MHz a 70 cm antenna (or a dual-band 2 m/70 cm one) hears far more than a
  2 m QFH, which is a poor match at 70 cm. Doppler moves the signal by up to about ±10 kHz on
  70 cm; the recording's 48 kHz bandwidth covers it. Packets are short, so expect a handful of
  stations on a good pass, more over Europe at weekends.

Set `iss_aprs: false` to record only SSTV (then every pass is an SSTV pass when `iss_sstv_dates`
is empty, as before v1.31.0).

## Whole-band spectrogram (two RTL-SDRs)

When the ISS has its own RTL-SDR (two dongles), every ISS pass records the whole band the dongle
sees, 2.38 MHz around the ISS frequency, instead of the narrow `rtl_fm` channel. `rtl_sdr` streams
the raw samples to `scripts/image_processors/iq_fm.py`, which:

- FM-demodulates the ISS frequency on the way (the same audio as before, at 22 050 Hz) for Dire
  Wolf (APRS) or the SSTV decoder, so decoding works as it did;
- keeps a spectrum of the whole band every 0.5 s (8192 points, 290 Hz each) and one of the ISS
  channel every 0.2 s (±22 kHz, 1024 points, 43 Hz each).

After the pass, `spectrogram.py render-iq` draws three pictures:

- `-spectrogram.png`, the card: the waterfall of the whole band (time down, frequency across),
  the ISS frequency with its expected Doppler track from the TLE, and below it the level at the
  ISS frequency with the elevation;
- `-spectrogram-full.jpg` (v1.44.0): the whole band at full resolution, one pixel per point
  and per row (about 8,300 pixels wide), to zoom into in the image viewer;
- `-spectrogram-channel.jpg` (v1.44.0): the ISS channel, ±12 kHz, with the expected Doppler
  shift from the TLE taken out, so the ISS runs straight down the middle and each APRS burst or
  SSTV picture shows clearly (43 Hz a point drawn 2 pixels wide, a row every 0.2 s). A dongle
  frequency error moves the line sideways but keeps it straight.

The ISS frequency is tuned 264.6 kHz above the dongle's centre, so the dongle's DC spike stays
off the signal.

**Live on the Passes page** (v1.43.0): while such a pass records, an "ISS live" panel shows the
whole band as a spectrum and scrolling waterfall, the ISS channel (±22 kHz) with the expected
Doppler shift drawn on its waterfall, the signal level and its history, and then either the APRS
stations Dire Wolf has decoded so far (APRS) or the FM audio from 0 to 3 kHz as a waterfall, where
SSTV's 1200 Hz sync and 1500–2300 Hz picture tones show as a steady pattern (SSTV). `iq_fm.py`
writes `iss-live.json` once a second and `receive_iss.sh` writes `iss-live-info.json` (mode,
times, the Doppler track); `/passes/isslive` serves both, and `assets/js/iss_live.js` draws them.

**Live map and live SSTV picture** (v1.50.0): below the spectra, the ISS on a small live map
(`/satellite/map?live=ISS`, the pass drawn and fitted to the frame, with the APRS stations heard)
sits beside the APRS list, or on an SSTV pass beside the picture being received:
`scripts/live_sstv.sh` decodes the last 4 minutes of the audio recorded so far about every 30
seconds (`sstv_decode.py --no-fallback`, PD and Robot 36, at the lowest priority) and shows the
newest picture, growing line by line, with its mode and line count. Like the Meteor live picture
it needs a Pi with 4 or more cores; the finished pictures still come after the pass.

**Every pass keeps its spectrogram**, even when nothing was decoded: the pass then stays on the
Captures page with the spectrogram as its picture and a note that nothing was decoded (with one
dongle, an ISS pass without pictures or packets is still left out). Discord posts only passes
that decoded something.

With one RTL-SDR (shared with the Meteors) nothing changes: the ISS records with `rtl_fm` and has
no spectrogram. The wide recording needs `python3-scipy` (the install adds it); without it the
station falls back to `rtl_fm`. On a Pi 4 the processing takes well under half of one core.

## Voice

With `iss_voice: true` every ISS pass also records the ISS's FM voice downlink (`iss_voice_frequency`,
145.800 MHz) on a second RTL-SDR, at the same time as the pass's SSTV or APRS. Most of the time
nobody is talking; the voice is on during ARISS school contacts (scheduled, a few a month, each
about ten minutes over one area) and when a crew member calls. Only the stretches with someone
talking are kept, noise-filtered, and the pass's page gets a player.

- **Which RTL-SDR:** the one the frequency's band uses. With `sdr_2m: meteor`, 145.800 goes to the
  Meteor dongle and its 137 MHz antenna (which hears 2 m when nothing on it filters 2 m out),
  while the pass itself records 70 cm on the Amateur dongle. The Meteor dongle is shared,
  so Meteor passes come first: the voice recording waits for a Meteor capture to finish, ends 20 s
  before the next Meteor pass, and a Meteor pass stops it. When the voice would need the dongle the
  pass itself uses (one RTL-SDR, or SSTV on 145.800), the voice isn't recorded.
- **Recording:** started by `receive_iss.sh` (`scripts/iss_voice.sh`). Since v2.6.0 it records
  the whole band the dongle sees (2.38 MHz around 145.800, `rtl_sdr` + `iq_fm.py`, like the pass's
  own 70 cm recording), so the 2 m band is **live on the Passes page too**: the ISS panel gets a
  second row, "2 m band · ISS voice", with the band, the voice channel with its expected Doppler,
  and the signal level (someone talking shows as a wide trace on the Doppler line). The pass's page
  gets a 2 m spectrogram (`-spectrogram-2m.png`, with its full-resolution band and the voice
  channel with the Doppler removed), whether or not anyone talked. Without `rtl_sdr` or scipy it
  falls back to `rtl_fm -M fm -s 32000 -r 16000` (48 kHz wide on 70 cm), audio only. Two
  whole-band recordings at once take noticeably more of a Pi 4's processor during ISS passes.
- **Finding the voice** (`image_processors/voice_clean.py`): an FM receiver with no signal gives
  loud hiss that rises with frequency, and a carrier quiets it. The hiss above the voice band
  (about 4.5-7.5 kHz) is measured every 20 ms: 6 dB below its no-signal level starts a carrier,
  under 4 dB ends it; drop-outs under 0.8 s are bridged, bursts under 1.2 s ignored. Each carrier is
  then sorted: SSTV and data tones (most of the energy in one narrow peak) and a carrier with
  nothing on it (no level changes) are left out; speech (several harmonics, syllables) is kept.
- **Noise filtering:** clicks (FM "popcorn" near the noise threshold) are replaced; NBFM
  de-emphasis (6 dB/octave from 300 Hz); a steep 300-3000 Hz band-pass (hum, CTCSS and the hiss
  above speech gone); spectral noise reduction, with the noise measured in the pauses between words
  and removed by a Wiener gain with the decision-directed SNR, which avoids the warbling "musical
  noise" of plain spectral subtraction, never by more than 18 dB; the parts of a stretch without a
  carrier muted; then each stretch levelled to about -20 dBFS with a soft peak limiter. On test
  recordings (speech through a simulated FM channel) the noise in the pauses dropped by about 20 dB
  and the speech came out closer to the original at every signal level. Below about 6 dB
  carrier-to-noise the voice is lost in the noise and isn't kept.
- **On the site:** the pass's page gets a "Voice heard" box: a player with the stretches one after
  another (AAC, about 40 kbit/s), a button per stretch with its time, and a **Noise filter**
  switch that plays the same stretches unfiltered to compare. A card shows the pass's timeline
  (voice, tones, carrier) and the cleaned voice's spectrogram; the Captures card says "voice". A
  pass with voice stays on the site even when nothing else was decoded, with the voice card as its
  picture; a pass without leaves no voice files.
- **The cross-band repeater** (`iss_repeater_frequency`, 437.800 MHz): radio amateurs talking to
  each other through the ISS (they transmit on 2 m, the ISS repeats them on 70 cm). It needs no
  dongle of its own: with two RTL-SDRs the Amateur dongle records the whole 70 cm band it sees
  (2.38 MHz wide, see [Whole-band spectrogram](#whole-band-spectrogram-two-rtl-sdrs)), and
  `iq_fm.py --extra` demodulates 437.800 from that recording beside the pass's own APRS or SSTV
  frequency (about 13 % more processing; within 40 kHz of the pass's frequency it is taken from an
  already narrowed stage). The audio goes through the same voice finding and filtering, and the
  pass's page gets a second box, "Talking through the ISS's repeater". On a whole-band spectrogram
  the repeater is the drifting trace centred on 437.800, 25 kHz left of the APRS mark: the Doppler
  shift is only about ±10 kHz, so a trace centred there is not APRS on 437.825.
- **Files:** `<pass>-voice.m4a`, `-voice-raw.m4a` (unfiltered), `-voice.json` (the stretches) and
  `-voice.png` in the images folder, and the same with `-repeater` for the repeater; deleting the
  capture deletes them too.

## Settings

| Setting | Default | What it does |
|---|---|---|
| `iss_sstv` | false | Record and decode the ISS's passes |
| `iss_sstv_dates` | "" | Only between these dates, `"YYYY-MM-DD YYYY-MM-DD"` (an ARISS event); empty = every pass |
| `iss_sstv_min_elevation` | 20 | Lowest maximum elevation of a pass worth recording |
| `iss_sstv_frequency` | 437.550 | The downlink to record (MHz): 437.550 (70 cm) or 145.800 (2 m), whichever the event uses |
| `iss_sstv_gain` | 40 | The RTL-SDR's gain for the ISS |
| `iss_aprs` | true | Between SSTV events (outside `iss_sstv_dates`), record the ISS's APRS digipeater |
| `iss_aprs_frequency` | 437.825 | The ISS's APRS frequency (MHz): 437.825 (70 cm, since 2026) or 145.825 (2 m) |
| `iss_voice` | false | Also record the ISS's FM voice on every ISS pass, on a second RTL-SDR (see [Voice](#voice)) |
| `iss_voice_frequency` | 145.800 | The voice downlink (MHz): 145.800 (crew and school contacts) |
| `iss_repeater_frequency` | 437.800 | The cross-band repeater's downlink (MHz), taken from the whole-band recording; 0 = not recorded |
| `iss_sdr_device` | "" | Which RTL-SDR records the ISS: empty = automatic (a second one if there is one), or an index, a serial or part of the model name |
| `iss_bias_tee` | false | Bias tee on the ISS's own RTL-SDR (with a shared one the Meteor M2 3 setting is used) |

Change them in `config/settings.yml` and run `./install_and_upgrade.sh`; to drop passes already
scheduled, run `./scripts/schedule.sh -x` afterwards.

## Notes

- **Which SDR:** the recording uses `rtl_fm`, so it needs an RTL-SDR. It can be a second dongle
  beside an Airspy, HackRF or SDRplay that records the Meteors; with no RTL-SDR connected the
  ISS isn't scheduled (the log says so).
- **Choosing the dongle** (`iss_sdr_device`): leave it empty to choose automatically, or give an
  index (`1`), a serial number (`00000002`; set one with `rtl_eeprom -s 00000002` so two
  identical dongles can be told apart) or part of the model name (`Blog V4`). The ISS's own
  dongle has its own bias tee setting, `iss_bias_tee`; a shared one uses the Meteor M2 3 settings.
  Give the second dongle its own antenna for the ISS (2 m or 70 cm), or a splitter if both share one.
- **Antenna:** a **2 m QFH** (cut for 145.8 MHz) is the antenna this documentation assumes for the
  ISS: right for 2 m events, and it still receives the Meteors at 137.9 MHz. A QFH cut for
  137 MHz also hears 145.8 MHz, a little weaker. On 437.55 MHz (70 cm) either QFH is much weaker,
  so a 70 cm event may only decode on high passes, unless you add a 70 cm antenna.
- **Filtered LNA:** a 137 MHz LNA with a filter (such as the Nooelec SAWbird NOAA) on the dongle
  that records the ISS blocks both ISS bands. Give the ISS a dongle and antenna without it.
- **Two antennas, one per band:** with `sdr_2m: meteor`, 2 m recordings (the ISS on 145.800 /
  145.825, and the 2 m [amateur satellites](ham_sats.md)) use the Meteor dongle and 137 MHz
  antenna, shared with the Meteors (they come first), while 70 cm stays on the Amateur dongle, which
  can then carry a 70 cm antenna. Each recording goes by its own frequency. When only one of the
  ISS's frequencies is 2 m, its passes are scheduled as 70 cm ones, and a 2 m one that overlaps a
  Meteor pass is cut short or stopped when the Meteor pass starts.

- **Which frequency:** ARISS announces each event on [ariss.org](https://www.ariss.org/), the
  [ARISS SSTV gallery](https://ariss-usa.org/ARISS_SSTV/) and its social media. Set it with
  `scripts/iss_event.sh FROM TO 2m|70cm` ([above](#an-sstv-event-in-one-command)).
- **With one SDR, every pass costs SDR time,** about ten minutes, but never a Meteor pass. If you'd rather record
  only during announced events, put the event's dates in `iss_sstv_dates`.
- **Decode a recording again:** `python3 scripts/image_processors/sstv_decode.py
  /srv/audio/amateur/ISS/ISS-<date>.wav /tmp/sstv` writes `/tmp/sstv-1.png`, `-2.png`, …
