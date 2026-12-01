# Extra: other amateur satellites (SSTV and APRS)

Besides the ISS, a few amateur satellites send SSTV pictures or carry an APRS digipeater. The
station can record them the same way as the ISS: the same recording (`rtl_fm`, or the whole-band
recording with two RTL-SDRs), the same SSTV decoder and the same APRS decoder (Dire Wolf), on the
ISS's RTL-SDR (2 m ones optionally on the Meteors', below). Like the ISS, they are an extra: **the
Meteors always come first**.

## The satellites

| Name in the setting | Satellite (callsign) | NORAD | Sends |
|---|---|---|---|
| `UMKA-1` | UmKA-1 (RS40S) | 57172 | SSTV 437.625 MHz, Robot 36 |
| `VIZARD-METEO` | VIZARD-meteo (RS38S) | 57189 | SSTV 437.825 MHz, Robot 36 |
| `SAKHACUBE` | SakhaCube-Cholbon (RS18S) | 67290 | SSTV 437.350 MHz, Robot 36 |
| `UTMN-2` | UTMN-2 (RS27S) | 57203 | SSTV 436.125 MHz, Robot 36 |
| `MONITOR-4` | Monitor-4 (RS57S) | 57182 | SSTV 436.080 MHz, Robot 36 |
| `MONITOR-3` | Monitor-3 (RS58S) | 57180 | SSTV 435.290 MHz, Robot 36 |
| `LOBACHEVSKY` | Lobachevsky (RS83S) | 67284 | SSTV 436.320 MHz, Robot 36 |
| `QMR-KWT-2` | QMR-KWT-2 (RS95S) | 67291 | SSTV 436.950 MHz, Robot 36 |
| `GALAPAGOS` | GALAPAGOS-UTE-SWSU (HC1PX) | 67279 | SSTV 437.050 MHz, Robot 36 |
| `SONATE-2` | SONATE-2 (DP0SNX) | 59112 | SSTV 145.880 MHz, Martin M1; APRS 145.825 MHz |
| `NO-44` | NO-44 / PCSat (W3ADO-1) | 26931 | APRS 145.825 MHz |
| `IO-86` | LAPAN-A2 (YB0X-1) | 40931 | SSTV 435.880 MHz, PD50 (events); APRS 145.825 MHz. **Only within about 30° of the equator** (6° orbit): never above the horizon from Europe |

Frequencies and NORAD numbers come from AMSAT's live lists and the SatNOGS DB (checked
29/11/2026; GALAPAGOS and IO-86 added on 01/12/2026 from AMSAT's image list, public issue #7).

Not included from that list: **JAMX01** (launched August 2026, still on a temporary NORAD number,
and its SSTV frequency differs between AMSAT (435.175) and SatNOGS (435.075)), and the **SSDV**
satellites (AO-123, the Geoscan ones, HyperView-1G, …): SSDV is a digital packet format that needs
its own demodulator per satellite, not an SSTV decoder. They are kept in `SATS` in `scripts/tools/ham_sats.py`; `scripts/ham_sat.sh list`
prints them.

Most of these satellites only send pictures **during announced events** (a few days at a time), and
some are switched off for months. Events are announced on
[community.libre.space](https://community.libre.space/) and in AMSAT's weekly news
([ANS](https://www.amsat.org/amsat-news/)).

## Antenna and receiver

- **70 cm** satellites (435–438 MHz) record on the ISS's RTL-SDR (`iss_sdr_device`,
  see [ISS SSTV](iss_sstv.md)), which wants a 70 cm antenna. With a second RTL-SDR they record
  alongside the Meteors; with one, an overlapping Meteor pass wins.
- **2 m** satellites (SONATE-2, NO-44, and the ISS when its frequencies are 2 m) follow `sdr_2m`:
  - `iss` (the default): the ISS's RTL-SDR too.
  - `meteor`: the **Meteors' RTL-SDR and antenna**. A 137 MHz QFH hears 145 MHz well, as long as
    nothing on that dongle filters it out (a SAW filter or a 137 MHz LNA such as the SAWbird NOAA
    blocks 2 m). The dongle is shared: a 2 m pass overlapping a Meteor pass is not scheduled, a 2 m
    recording ends 20 s before the next Meteor pass, and a Meteor pass stops one still running.
    A 2 m pass and a 70 cm pass can record at the same time, each on its own dongle.
- `scripts/ham_sat.sh` says which dongle each band uses.
- They use the ISS's gain (`iss_sstv_gain`) and minimum elevation (`iss_sstv_min_elevation`, 20°).
- They don't need the ISS switched on.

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
3. **Overlaps:** passes are compared per dongle. On the Meteors' dongle (one RTL-SDR, or 2 m with
   `sdr_2m: meteor`) Meteor passes win. Among the others, the ISS wins over another satellite,
   then the higher pass wins.
4. **Recording and decoding:** `receive_iss.sh` tunes the satellite's SSTV or APRS frequency and
   decodes like an ISS pass. Every pass records the whole band the dongle sees (2.38 MHz, with
   `rtl_sdr`), on the Meteors' dongle too, so each one gets a spectrum: live on the Passes page and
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
  two are recorded at once (a 2 m one on the Meteors' dongle and a 70 cm one on the ISS's), the
  panel shows the one that started first; the ISS always takes it.
- The **Satellites** tab has them on its map: a smaller pink marker and label, with the
  footprint and track while the satellite is above the horizon or one of its passes is shown, and
  one legend line with the next one to rise. Their passes are in the list (tap one for its track),
  and "Other sats" beside the M2 3 / M2 4 / ISS tabs picks one for its details (position, next
  pass, orbit, downlink). Tapping one of their rows on the Passes page opens it there.
- SSTV passes: the pictures, like the ISS. APRS passes: the map of the stations heard and the
  packet list.
- Discord posts, when Discord is set up, like the ISS's.
