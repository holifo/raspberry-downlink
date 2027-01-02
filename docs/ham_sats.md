# The satellites (SSTV, pictures as data, APRS, FM voice)

Since v1.5.0 the ISS is one satellite among the others: every satellite in the `satellites`
setting is recorded the same way, on every pass, with **all its downlinks**. A satellite that sends
on both 2 m and 70 cm (the ISS, SONATE-2, IO-86) records **both bands at once** when each band has
its own RTL-SDR and antenna. The decoders are the SSTV decoder, Dire Wolf for APRS, the voice
filter for FM voice and repeaters, and data decoders for pictures sent as packets (below).

## The satellites

Checked 31/12/2026 against AMSAT's live lists, SatNOGS DB and CelesTrak. Nanozond-1 and HyperView-1G
were taken out (they re-entered on 20/04/2026 and 18/08/2026); a station whose setting still names
one is not refused, the name is just left out.

**Six-digit NORAD numbers.** Satellites launched since mid-2026 get numbers above 99999 (SO-131 is
101101). Their TLEs carry them in Alpha-5 (`A1101`), which `predict` can't read, so `schedule.sh`
renames them in `tmp/sats.tle` to 90000 plus the last four digits (`91101`) with the checksums
recomputed (`ham_sats.py tidy`). The pages still show the real number.

| Name in the setting | Satellite (callsign) | NORAD | Sends |
|---|---|---|---|
| `ISS` | International Space Station (RS0ISS / NA1SS) | 25544 | 70 cm: APRS 437.825, SSTV 437.550 (Robot 36, ARISS events), cross-band repeater 437.800; 2 m: APRS 145.825, voice and SSTV 145.800 (PD120 at events) |
| `UMKA-1` | UmKA-1 (RS40S) | 57172 | SSTV 437.625 MHz, Robot 36; pictures as data (USP) on the same frequency |
| `VIZARD-METEO` | VIZARD-meteo (RS38S) | 57189 | SSTV 437.825 MHz, Robot 36; USP pictures |
| `SAKHACUBE` | SakhaCube-Cholbon (RS18S) | 67290 | SSTV 437.350 MHz, Robot 36; USP pictures |
| `UTMN-2` | UTMN-2 (RS27S) | 57203 | SSTV 436.125 MHz, Robot 36; USP pictures 436.125 and 435.680 MHz |
| `MONITOR-4` | Monitor-4 (RS57S) | 57182 | SSTV 436.080 MHz, Robot 36; USP pictures |
| `MONITOR-3` | Monitor-3 (RS58S) | 57180 | SSTV 435.290 MHz, Robot 36; USP pictures |
| `LOBACHEVSKY` | Lobachevsky (RS83S) | 67284 | SSTV 436.320 MHz, Robot 36 |
| `QMR-KWT-2` | QMR-KWT-2 (RS95S) | 67291 | SSTV 436.950 MHz, Robot 36; USP pictures; FM repeater on the same frequency when switched on |
| `GALAPAGOS` | GALAPAGOS-UTE-SWSU (HC1PX) | 67279 | SSTV 437.050 MHz, Robot 36 |
| `LUCA` | Luca (RS90S) | 67287 | SSTV 437.180 MHz, Robot 36 (on announced days); USP pictures |
| `JAMX01` | JAMX01 / Jing'an Dream Star (BJ1BJA) | 100470 | SSTV 435.175 MHz, Robot 36 (on announced days, so far mostly over China) |
| `GEOSCAN-2`, `-4`, `-5` | Geoscan-2/4/5 (RS92S2/4/5) | 64890, 64892, 64891 | pictures as data (Geoscan) 436.160 / 435.335 / 436.660 MHz |
| `239ALFEROV` | 239Alferov (RS61S) | 64881 | Geoscan pictures 436.270 MHz |
| `HADES-SA` | HADES-SA / SpinnyONE (SO-127) | 68446 | SSDV 436.875 MHz (GENESIS FSK, 800 or 200 baud) |
| `AO-123` | ASRTU-1 (AO-123) | 61781 | FM repeater 435.400 MHz; SSDV 436.210 MHz (9k6 BPSK) |
| `SO-50` | SaudiSat-1C (SO-50) | 27607 | FM repeater 436.795 MHz |
| `PO-101` | Diwata-2 (PO-101) | 43678 | FM repeater 145.900 MHz (on by schedule) |
| `SO-131` | UNNE-1B / HADES-E2 (SO-131) | 101101 | FM repeater 436.888 MHz (also 200 baud telemetry and APRS digipeats on it) |
| `SONATE-2` | SONATE-2 (DP0SNX) | 59112 | SSTV 145.880 MHz, Martin M1; APRS 145.825 MHz |
| `NO-44` | NO-44 / PCSat (W3ADO-1) | 26931 | APRS 145.825 MHz |
| `IO-86` | LAPAN-A2 (YB0X-1) | 40931 | SSTV 435.880 MHz, PD50 (events); APRS 145.825 MHz. **Only within about 30° of the equator** (6° orbit): never above the horizon from Europe |

Frequencies and NORAD numbers come from AMSAT's live lists, the SatNOGS DB and gr-satellites'
satellite files (checked 29/11/2026, GALAPAGOS and IO-86 on 01/12/2026, the picture-as-data and FM
satellites on 05/12/2026; all again on 26/12/2026).

Not included: **BY70-4** and **Marina** (picture formats not published), **Horizon** and **SilverSat** (re-entered),
and IO-86's SSDV (never in view from Europe). `scripts/satellite.sh list` prints the catalogue.

### What each pass records

Every downlink of the satellite, on every pass (an SSTV satellite records its SSTV every pass; the
ISS's SSTV only shows up during ARISS events, the rest of the time its APRS, voice and repeater do).
For each band the recording (2.38 MHz wide with `rtl_sdr`) is tuned for one **anchor** downlink,
chosen in this order: APRS, SSTV, pictures as data, FM voice; the band's other downlinks are taken
from the same recording: a UmKA-1 pass gives the SSTV pictures and the USP pictures, an AO-123 pass
the repeater's voice and the SSDV pictures, an ISS pass APRS, SSTV and the repeater on 70 cm and
APRS, voice and SSTV on 2 m. The **main band** is the band of the satellite's first anchor (the
ISS: 70 cm); the other band is recorded at the same time on its own RTL-SDR.

### Pictures sent as data

- **USP** (the Space-π cubesats) and **Geoscan**: 9k6 GMSK frames demodulated by
  [gr-satellites](https://github.com/daniestevez/gr-satellites) with each satellite's file; the
  JPEG file transfers are put together with [SatsDecoder](https://github.com/baskiton/SatsDecoder)'s
  image receivers.
- **AO-123** SSDV: gr-satellites (CCSDS frames, file `config/satyaml/ASRTU-1-SSDV.yml`), then
  [ssdv](https://github.com/daniestevez/ssdv).
- **HADES-SA** (GENESIS framing, AMSAT-EA): the station's own demodulator
  (`scripts/image_processors/genesis.py`, after AMSAT-EA's decoder): frequency tracking, both
  speeds, descrambling, every packet checked by ssdv's Reed-Solomon before it is used.
- Pictures are saved as `<pass>-DIGI_n.jpg` with `<pass>-digital.json` (frames and pictures per
  channel); the raw frames are kept beside the recording (`.kss`, `.ssdv`). A picture is partial
  when packets were lost.
- gr-satellites needs GNU Radio, about 700 MB with the build tools, and the first install builds it
  (about 30 minutes on a Pi 4). That part is the setting **`ham_digital`** (on/off; HADES-SA's own
  decoder, ssdv and SatsDecoder are always installed and small). Without it USP, Geoscan and AO-123
  SSDV channels are skipped.
- **Telemetry** (v1.1.0): the USP and Geoscan frames also carry each satellite's housekeeping data.
  SatsDecoder reads it during the same run and `<pass>-digital.json` gets a `tlm` part per channel:
  for each message type its count, the newest values with SatsDecoder's labels, each number's range
  over the pass, and the satellite's clock when it sends one. The pass's page shows them as tables
  under "Pictures sent as data". The values are shown as the satellite sends them; the station
  doesn't check or calibrate them. Telemetry of the other satellites (GALAPAGOS's AX.25, AO-123's
  BPSK beacon, SONATE-2's on 437.025, HADES-SA's GENESIS telemetry, whose layout is not published)
  is not decoded.
- **Morse** (v1.29.0): Morse in a data channel is read and shown on the pass's page, as it was heard (`_` = a letter that couldn't
  be read). Geoscan-2 sends about a minute of it: its callsign twice, then short readings such as `VB83` and `TBP19`.
  What each one means is the satellite team's: the station doesn't interpret them.
- **Packets off their frequency** (v1.28.0): the Doppler worked out from the orbit is never exact, and the receiver
  and the satellite add their own error. After the pass the packets are found in the channel and decoded a second time
  around their real frequency; the log says where they were and how many packets that added.
- **Decoding a pass again** (v1.8.0; since v1.20.0 also with the "Decode again" button on the capture's
  page, when you are signed in as the admin): the raw signal of each data channel (44 100 samples/s,
  complex int16, the input the decoders take) is kept as `/srv/audio/amateur/<SAT>/<pass>-<MHz>.cs16`
  for the newest `keep_data_recordings` passes of each satellite (3; about 120 MB for an 11-minute
  pass; 0 keeps none). `scripts/redecode_digital.sh` lists them, with how many frames each gave;
  `scripts/redecode_digital.sh N` (or the pass's name, or `--last`) decodes that pass again and
  replaces its data pictures, telemetry and row on the site, unless they were better before. Use it after changing the gain or the
  antenna wiring, after an update of gr-satellites, or when a pass's spectrogram shows the
  satellite's packets but nothing was decoded. A pass deleted from the site loses its signal too.

### FM voice repeaters

The ISS (crew voice on 145.800, the cross-band repeater on 437.800), SO-50, AO-123, PO-101, SO-131
and QMR-KWT-2 (when its repeater is on): the voice is cleaned ([voice](iss_sstv.md#voice)) and only
the stretches with someone talking, or a signal of a few seconds, are kept; the page plays them.
A repeater pass with nobody talking keeps only its spectrogram.

Most of these satellites only send pictures **during announced events** (a few days at a time), and
some are switched off for months. Events are announced on
[community.libre.space](https://community.libre.space/) and in AMSAT's weekly news
([ANS](https://www.amsat.org/amsat-news/)).

## Antenna and receiver: one RTL-SDR per band

| Setting | What it is |
|---|---|
| `sdr_70cm_device` | The RTL-SDR on the 70 cm antenna (430–440 MHz). Empty = automatic: the first one Raspberry-SatWX doesn't use. |
| `sdr_2m_device` | The RTL-SDR on the 2 m antenna (144–146 MHz). Empty = automatic: the second one Raspberry-SatWX doesn't use (the first when there is only one). |
| `sat_sdrs` | A satellite's own RTL-SDR, over its band's: `NAME=DONGLE` or `NAME/2m=DONGLE`, `NAME/70cm=DONGLE`, space-separated. Empty = the bands'. |
| `bias_tee_70cm`, `bias_tee_2m` | Power an LNA at that antenna through the coax. |

A dongle is a serial number (`2`, `00000002`), an index, part of the model name (`Blog V4`), or
`meteor`: **Raspberry-SatWX's Meteor RTL-SDR and antenna** on the same Pi. A 137 MHz QFH hears
145 MHz well, as long as nothing on that dongle filters it out (a SAW filter or a 137 MHz LNA such
as the SAWbird NOAA blocks 2 m). That dongle is shared: a pass overlapping a Meteor pass is not
scheduled on it, a recording on it ends 20 s before the next Meteor pass, and a Meteor pass stops
one still running (decoded up to that point).

Admin > Settings lists the connected dongles by serial for both band settings. Both bands on one
dongle (one RTL-SDR, or both settings naming the same one) is fine: each pass then records its main
band only. `scripts/satellite.sh` says which dongle each band uses; [two RTL-SDRs](two_rtlsdrs.md)
shows how to tell them apart.

The minimum elevation is `min_elevation` (20°): a pass whose highest point is lower is not recorded.

### Gain

`default_gain` (40 dB) is used unless one of these says otherwise (Admin > Settings, or
`settings.local.yml`):

- `sdr_gains`, per receiver (v2.23.0): `70cm=30 2m=max`, an RTL-SDR's serial, or `amateur` (any of
  this station's). Everything recorded on that dongle uses it. Admin > Reception's **gain sweep**
  suggests the values ([gain](gain.md)).
- `sat_gains`, per satellite or band (v2.16.0): `NAME=dB` entries, `NAME` a satellite (`ISS`,
  `UMKA-1`, `SO-50`, …) or a band (`2m` below 300 MHz, `70cm` the rest). A satellite's own entry
  wins over everything; a band's entry here is used when `sdr_gains` says nothing for the dongle.

```yaml
sdr_gains: "70cm=30 2m=max"
sat_gains: "SO-50=40"
```

The gain used is in the log ("Recording … gain 30 dB"), in the pass details on the Satellites tab
and on the capture's page. A fixed gain is better than the RTL-SDR's automatic gain for satellites:
the automatic gain follows the strongest signal in the band (FM broadcast, pagers), not the
satellite. Run a Band scan (Admin) to see whether something strong nearby overloads a dongle.

## Choosing them: the `satellites` setting

Names separated by spaces, each either plain or with dates:

```yaml
satellites: "ISS NO-44 SONATE-2 UMKA-1@2026-12-05..2026-12-08"
```

- **plain** (`NO-44`): every pass.
- **with dates** (`UMKA-1@2026-12-05..2026-12-08`): only on those (local) days, both included
  (a satellite that sends only during announced events).
- Empty records none.

Before v1.5.0 the ISS had its own switch and settings (`iss_sstv`, `iss_sstv_dates`, `iss_aprs`,
`iss_voice`, the frequencies, `iss_sdr_device`, `sdr_2m`) and the others were in `ham_sats`. The
install moves them: the list becomes `satellites` (with `ISS` first when the ISS was on),
`iss_sdr_device` becomes `sdr_70cm_device`, `sdr_2m: meteor` becomes `sdr_2m_device: meteor`,
`iss_sstv_min_elevation` and `iss_sstv_gain` become `min_elevation` and `default_gain`. The ISS's
event dates are no longer needed: every ISS pass records SSTV too.

Set it on Admin > Settings ("Satellites"), or with the command below.

## The command

```bash
scripts/satellite.sh                                # what is recorded, and each band's dongle
scripts/satellite.sh list                           # every satellite it knows
scripts/satellite.sh ISS                            # every pass of the ISS
scripts/satellite.sh UMKA-1 2026-12-05 2026-12-08   # only those days
scripts/satellite.sh --off UMKA-1 2026-12-05        # drop only those dates
scripts/satellite.sh --off UMKA-1                   # drop UMKA-1 altogether
scripts/satellite.sh --off all                      # none
```

Names are not case-sensitive. Each change is saved in `config/settings.local.yml` and the passes
are scheduled again. It refuses while a pass is being recorded.

## How it works

1. **Orbits:** `schedule.sh` downloads each listed satellite's orbit from CelesTrak by NORAD number
   into `tmp/sats.tle` (the ones CelesTrak lacks from the TLE API, AMSAT, then the SatNOGS DB). A
   satellite with no orbit keeps its previous one, or isn't scheduled.
2. **Scheduling:** `schedule_captures.sh NAME receive_sat.sh tmp/sats.tle` for each one; passes
   outside their dates are skipped. A pass that starts the same second as another pass is skipped
   too (the database keys passes by their start).
3. **Overlaps:** passes are compared per main-band dongle (`sat-sdr.json`); of two that overlap
   the one more likely to give something stays: each satellite's share of decoded passes on this
   station over 60 days, weighed with the pass's height (`clash_rule: history`; `elevation` keeps
   the higher one). Raspberry-SatWX's Meteor passes always win on its dongle. A pass's other
   band isn't compared: when a pass starts, its main band takes the dongle from another pass's
   second band, which then ends early and is decoded up to that point.
4. **Recording:** `receive_sat.sh` records the main band and, at the same time, the other band on
   its own dongle (when there is a second one), each the whole 2.38 MHz with `rtl_sdr`; a dongle
   that is busy or missing leaves that band out. With an [antenna rotator](rotator.md), a second job
   turns the antenna for the satellites that use it (`rotator_sats`). Without `rtl_sdr` or scipy it falls back to
   `rtl_fm` on the main band's anchor only. Each dongle records with its learned frequency
   correction ([user guide](USER_GUIDE.md#frequency-correction)); a recording that stops early is
   logged with its reason and the rest of the pass recorded after it.
5. **Decoding:** every channel of both bands: SSTV pictures (numbered on across the bands), APRS
   from both bands on one map, voice and repeaters, data pictures and telemetry. Each band gets its
   spectrogram (`-spectrogram.png`, the other band `-spectrogram-2m.png` or `-spectrogram-70cm.png`).
6. **Frequency check:** where a band's signal stood out, how far it sat from where the orbit put
   it is noted for that dongle (Admin > Reception > Frequency).
7. **Nothing decoded:** the pass keeps its spectrogram; a pass with no recording at all leaves
   nothing behind.

## Still on the air?

Satellites fall silent and re-enter. Once a week (Monday 06:13, setting `sat_status_check`) the
station asks [SatNOGS DB](https://db.satnogs.org) about every satellite in `satellites` and compares
its transmitters with the downlinks it records. The Home tab then says when a satellite has
re-entered or is marked dead, or when a downlink it records is marked inactive (the ISS's SSTV,
on only during events, is left out of that); the Satellites tab's details have a "SatNOGS DB" line
for each satellite. Nothing changes by itself: take a satellite off your list with
`./scripts/satellite.sh --off NAME` if you agree. `./scripts/sat_status.sh` checks now.

## On the site

- Rows on the Passes page, each satellite (the ISS too) in its own colour, the same on every page, a live panel while one is recorded
  (the whole band and the satellite's channel with the expected Doppler, the signal level, a live
  map of that satellite, the SSTV picture or the APRS stations, and a second row for the other
  band), capture cards with a filter chip per satellite on Captures. When two passes are recorded at once the
  panel shows the higher one.
- The **Satellites** tab has them on its map: a marker and label in the satellite's colour, with the
  footprint and track while the satellite is above the horizon or one of its passes is shown, and
  one legend line with the next one to rise. Their passes are in the list (tap one for its track),
  and the list above the details picks one (position, next pass, orbit, downlink, and what SatNOGS
  DB says about it). Tapping a row on the Passes page opens it there, with what the pass
  will record: each downlink, and each band's RTL-SDR, gain and bias tee.
- SSTV passes: the pictures, like the ISS. APRS passes: the map of the stations heard and the
  packet list. Pictures as data: a "Pictures sent as data" box (frames and pictures per channel)
  and the pictures in the grid. FM repeaters: the voice player.
- Discord posts, when Discord is set up.
