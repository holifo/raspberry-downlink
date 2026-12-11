# Extra: other amateur satellites (SSTV, pictures as data, APRS, FM voice)

Besides the ISS, many amateur satellites send pictures (as SSTV, or as data packets), carry an APRS
digipeater or an FM voice repeater. The station can record them the same way as the ISS: the same
recording (the whole-band recording with `rtl_sdr`, else `rtl_fm`), the same SSTV decoder, Dire
Wolf for APRS, the ISS voice filter for FM repeaters, and data decoders for pictures sent as
packets (below), on the Amateur dongle (2 m ones optionally on the Meteor dongle, below). Like the ISS,
they are an extra: **the Meteors always come first**.

## The satellites

Checked 11/12/2026 against AMSAT's live lists, SatNOGS DB and the operators' pages. Nanozond-1 was
taken out (it re-entered on 20/04/2026); a station whose setting still names it is not refused, the
name is just left out.

**Six-digit NORAD numbers.** Satellites launched since mid-2026 get numbers above 99999 (SO-131 is
101101). Their TLEs carry them in Alpha-5 (`A1101`), which `predict` can't read, so `schedule.sh`
renames them in `tmp/ham.tle` to 90000 plus the last four digits (`91101`) with the checksums
recomputed (`ham_sats.py tidy`). The pages still show the real number.

| Name in the setting | Satellite (callsign) | NORAD | Sends |
|---|---|---|---|
| `UMKA-1` | UmKA-1 (RS40S) | 57172 | SSTV 437.625 MHz, Robot 36; pictures as data (USP) on the same frequency |
| `VIZARD-METEO` | VIZARD-meteo (RS38S) | 57189 | SSTV 437.825 MHz, Robot 36; USP pictures |
| `SAKHACUBE` | SakhaCube-Cholbon (RS18S) | 67290 | SSTV 437.350 MHz, Robot 36; USP pictures |
| `UTMN-2` | UTMN-2 (RS27S) | 57203 | SSTV 436.125 MHz, Robot 36; USP pictures 435.485 MHz |
| `MONITOR-4` | Monitor-4 (RS57S) | 57182 | SSTV 436.080 MHz, Robot 36; USP pictures |
| `MONITOR-3` | Monitor-3 (RS58S) | 57180 | SSTV 435.290 MHz, Robot 36; USP pictures |
| `LOBACHEVSKY` | Lobachevsky (RS83S) | 67284 | SSTV 436.320 MHz, Robot 36 |
| `QMR-KWT-2` | QMR-KWT-2 (RS95S) | 67291 | SSTV 436.950 MHz, Robot 36; USP pictures; FM repeater on the same frequency when switched on |
| `GALAPAGOS` | GALAPAGOS-UTE-SWSU (HC1PX) | 67279 | SSTV 437.050 MHz, Robot 36 |
| `HYPERVIEW-1G` | HyperView-1G (RS66S) | 61772 | USP pictures 436.540 MHz |
| `LUCA` | Luca (RS90S) | 67287 | USP pictures 437.180 MHz |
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
satellites on 05/12/2026).

Not included: **JAMX01** (temporary NORAD number, SSTV frequency differs between AMSAT and SatNOGS),
**BY70-4** and **Marina** (picture formats not published), **Horizon** and **SilverSat** (re-entered),
and IO-86's SSDV (never in view from Europe). `scripts/ham_sat.sh list` prints the catalogue.

### What each pass records

A pass records one **main** downlink, chosen in this order: APRS, SSTV (SSTV first on an event's
days), pictures as data, FM voice. Every other downlink of that satellite that falls inside the
recorded band (2.38 MHz with `rtl_sdr`) is decoded from the same recording: a UmKA-1 pass gives the
SSTV pictures and the USP pictures, an AO-123 pass the repeater's voice and the SSDV pictures.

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

### FM voice repeaters

SO-50, AO-123, PO-101, SO-131 and QMR-KWT-2 (when its repeater is on): the repeater's output is cleaned like the ISS's voice
([ISS voice](iss_sstv.md)) and only the stretches with someone talking are kept; the page plays them.
A repeater pass with nobody talking keeps only its spectrogram.

Most of these satellites only send pictures **during announced events** (a few days at a time), and
some are switched off for months. Events are announced on
[community.libre.space](https://community.libre.space/) and in AMSAT's weekly news
([ANS](https://www.amsat.org/amsat-news/)).

## Antenna and receiver

- **70 cm** satellites (435–438 MHz) record on the Amateur dongle (`iss_sdr_device`,
  see [ISS SSTV](iss_sstv.md)), which wants a 70 cm antenna. With a second RTL-SDR they record
  alongside the Meteors; with one, an overlapping Meteor pass wins.
- **2 m** satellites (SONATE-2, NO-44, and the ISS when its frequencies are 2 m) follow `sdr_2m`:
  - `iss` (the default): the Amateur dongle too.
  - `meteor`: the **Meteors' RTL-SDR and antenna**. A 137 MHz QFH hears 145 MHz well, as long as
    nothing on that dongle filters it out (a SAW filter or a 137 MHz LNA such as the SAWbird NOAA
    blocks 2 m). The dongle is shared: a 2 m pass overlapping a Meteor pass is not scheduled, a 2 m
    recording ends 20 s before the next Meteor pass, and a Meteor pass stops one still running.
    A 2 m pass and a 70 cm pass can record at the same time, each on its own dongle.
- `scripts/ham_sat.sh` says which dongle each band uses.
- They use the ISS's gain (`iss_sstv_gain`) and minimum elevation (`iss_sstv_min_elevation`, 20°).
- They don't need the ISS switched on.

### Gain per satellite or band

All amateur recordings use `iss_sstv_gain` unless `sat_gains` says otherwise (v2.16.0, Admin >
Settings, or `settings.local.yml`). It is a space-separated list of `NAME=dB` entries, where `NAME`
is a satellite (`ISS`, `UMKA-1`, `SO-50`, …), a band (`2m` for anything below 300 MHz, `70cm` for
the rest), or `ISS-VOICE` for the ISS's 2 m voice recording. A satellite's own entry wins over
its band's, and values are kept between 0 and 50 dB:

```yaml
sat_gains: "2m=36 70cm=44 SO-50=40"
```

The gain used is in the log ("Recording … gain 44 dB"), on the Passes page's plan line and on the
capture's page. A fixed gain is better than the RTL-SDR's automatic gain for satellites: the
automatic gain follows the strongest signal in the band (FM broadcast, pagers), not the satellite.
To find a good value, compare the peak SNR of a few passes at different gains, and run a Band
scan (Admin) to see whether something strong nearby overloads the dongle.

Since v2.23.0 a gain can also be set **per receiver** (`sdr_gains`, e.g. `meteor=max amateur=30`):
everything recorded on that dongle uses it, over a band's entry here; a satellite's own entry here
still wins. Admin > Reception's **gain sweep** suggests the values ([gain](gain.md)).

## Choosing them: the `ham_sats` setting

Names separated by spaces, each either plain or with an event's dates:

```yaml
ham_sats: "NO-44 SONATE-2 UMKA-1@2026-12-05..2026-12-08"
```

- **plain** (`NO-44`): every pass. A satellite with APRS records its APRS; an SSTV-only one records
  SSTV on every pass and keeps only the passes that gave a picture.
- **with dates** (`UMKA-1@2026-12-05..2026-12-08`): SSTV on those (local) days only, both included.
- A satellite with both (SONATE-2) records **SSTV during its events and APRS on its other passes**
  when it is listed both plain and with dates.
- Empty (the default) records none.

Set it on Admin > Settings ("Other amateur satellites"), or with the command below.

## The command

```bash
scripts/ham_sat.sh                                  # what is recorded now and next
scripts/ham_sat.sh list                             # every satellite it knows
scripts/ham_sat.sh NO-44                            # every pass of NO-44
scripts/ham_sat.sh UMKA-1 2026-12-05 2026-12-08     # an SSTV event
scripts/ham_sat.sh --off UMKA-1 2026-12-05          # drop only that event
scripts/ham_sat.sh --off UMKA-1                     # drop UMKA-1 altogether
scripts/ham_sat.sh --off all                        # none
```

Names are not case-sensitive. Each change is saved in `config/settings.local.yml` and the passes
are scheduled again. It refuses while a pass is being recorded.

## How it works

1. **Orbits:** `schedule.sh` downloads each listed satellite's orbit from CelesTrak by NORAD number
   into `tmp/ham.tle` (the ones CelesTrak lacks from the TLE API, AMSAT, then the SatNOGS DB). A
   satellite with no orbit keeps its previous one, or isn't scheduled.
2. **Scheduling:** `schedule_captures.sh NAME receive_iss.sh tmp/ham.tle` for each one; passes
   outside their dates (or with nothing to record) are skipped. A pass that starts the same second
   as another pass is skipped too (the database keys passes by their start).
3. **Overlaps:** passes are compared per dongle. On the Meteor dongle (one RTL-SDR, or 2 m with
   `sdr_2m: meteor`) Meteor passes win. Among the others, the ISS wins over another satellite,
   then the higher pass wins.
4. **Recording and decoding:** `receive_iss.sh` tunes the satellite's main downlink and decodes
   like an ISS pass, plus the other downlinks in the band (above). Every pass records the whole band the dongle sees (2.38 MHz, with
   `rtl_sdr`), on the Meteor dongle too, so each one gets a spectrum: live on the Passes page and
   as the pass's spectrogram. A Meteor pass that starts stops a recording on its dongle, which is
   then decoded up to that point. Robot 36 (and PD) pictures show live on the Passes page; Martin
   M1 (SONATE-2) is decoded only after the pass. Without `rtl_sdr` or scipy the recording falls
   back to `rtl_fm`: the live panel then has the map and the packets or picture, no spectrum.
5. **Nothing decoded:** the pass is forgotten (no row, no files), so a quiet satellite leaves no
   trace.

## On the site

- Pink rows on the Passes page, a pink live panel while one is recorded (the whole band and the
  satellite's channel with the expected Doppler, the signal level, a live map of that satellite,
  the SSTV picture or the APRS stations), pink capture cards with a filter chip on Captures. When
  two are recorded at once (a 2 m one on the Meteor dongle and a 70 cm one on the Amateur dongle), the
  panel shows the one that started first; the ISS always takes it.
- The **Satellites** tab has them on its map: a smaller pink marker and label, with the
  footprint and track while the satellite is above the horizon or one of its passes is shown, and
  one legend line with the next one to rise. Their passes are in the list (tap one for its track),
  and "Other sats" beside the M2 3 / M2 4 / ISS tabs picks one for its details (position, next
  pass, orbit, downlink). Tapping one of their rows on the Passes page opens it there.
- SSTV passes: the pictures, like the ISS. APRS passes: the map of the stations heard and the
  packet list. Pictures as data: a "Pictures sent as data" box (frames and pictures per channel)
  and the pictures in the grid. FM repeaters: the voice player.
- Discord posts, when Discord is set up, like the ISS's.
