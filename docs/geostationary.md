# Geostationary weather satellites (extra)

Since v2.21.0 the station can also receive one **geostationary** weather satellite's LRIT or HRIT
broadcast (public issue #8). These satellites stay over one point of the equator, so a small dish
pointed at one of them once receives it all day: full-disk pictures of the Earth, several times an
hour to every few hours depending on the satellite, in several channels, plus colour composites.

It is an extra, like the ISS. The Meteor passes are not affected: the dish has its own receiver.

## The satellites

SatDump 1.2.3 decodes these. One satellite at a time: one dish points at one satellite.

| Satellite | Position | Broadcasts | Notes |
|---|---|---|---|
| ELEKTRO-L5 | 76.0° E | LRIT 1691.0 MHz, HRIT 1691.0 MHz | launched 12/2/2026; Europe, Africa, Asia |
| ELEKTRO-L4 | 165.8° E | LRIT, HRIT 1691.0 MHz | the Pacific |
| ELEKTRO-L3 | 14.5° W | LRIT, HRIT 1691.0 MHz | moved there in 2026 (Europe, Africa, the Atlantic); check that it is sending |
| GK-2A | 128.2° E | LRIT 1692.14 MHz, HRIT 1695.4 MHz | Korea, East Asia, Australia; HRIT needs 6 MS/s |
| GOES-19 | 75.2° W | HRIT 1694.1 MHz | GOES-East, the Americas |
| GOES-18 | 137.2° W | HRIT 1694.1 MHz | GOES-West, the Pacific and the Americas |
| FY-4A | 123.5° E | LRIT 1697 MHz, HRIT 1679 MHz | China |
| FY-4B | 105.0° E | LRIT 1697 MHz | China |

A satellite must be at least about 5° above your horizon. See which ones you can receive, and where
to point the dish:

```bash
scripts/geo.sh list
```

From Athens, for example, ELEKTRO-L5 is at azimuth 115°, elevation 21°, and ELEKTRO-L3 at azimuth
232°, elevation 31°; the others are below the horizon or too low.

Positions change now and then (a satellite is moved or retired). The list is in
`scripts/tools/geo_sats.py`; check WMO OSCAR or the operator's news when one doesn't answer.

## What you need

- **A dish** with a 1.7 GHz feed: 60 cm to 1 m is enough for LRIT and for GOES HRIT; Elektro and
  GK-2A HRIT want 1 m or more. A grid dish, an old satellite TV dish with a helical or patch feed,
  or a ready-made 1.7 GHz kit all work. Fix it firmly: the beam is only a few degrees wide.
- **An LNA at the dish**, for 1.7 GHz (a "GOES" LNA with a filter is best). Power it through the
  cable with the receiver's bias tee (`geo_bias_tee: true`) or its own supply.
- **A receiver of its own**: an RTL-SDR (Blog V3/V4 or similar) other than the Meteors' and the
  ISS's, or an Airspy, HackRF, SDRplay or MiriSDR. An RTL-SDR takes every LRIT and GOES, Elektro
  and FY-4A HRIT; GK-2A HRIT needs 6 MS/s (Airspy Mini, R2, HackRF, SDRplay).

## Setting it up

```bash
scripts/geo.sh ELEKTRO-L5 lrit     # receive ELEKTRO-L5's LRIT from now on
scripts/geo.sh                     # what it is doing: dish direction, receiver, signal, newest set
scripts/geo.sh --off               # stop
```

or Admin > Settings > Weather satellites. The settings (`config/settings.yml`):

| Setting | What |
|---|---|
| `geo_sat` | the satellite (empty = off) |
| `geo_mode` | `lrit` or `hrit` (a satellite with one broadcast uses that) |
| `geo_receiver` | `rtlsdr`, `airspy_mini`, `airspy_r2`, `hackrf`, `sdrplay` or `mirisdr` |
| `geo_sdr_device` | which RTL-SDR: its serial, part of it or of the model name, or its index; empty = the first one the Meteors and the ISS don't use. One of theirs is refused. |
| `geo_gain` | dB (RTL-SDR 0-49) |
| `geo_bias_tee` | power the LNA through the cable |
| `geo_interval` | minutes between the picture sets kept (0 = every one) |
| `geo_keep_days` | days they are kept |

Aim the dish with a compass (remember magnetic declination) and the elevation from
`scripts/geo.sh`, then turn it slowly while watching the signal: `scripts/geo.sh` prints SatDump's
SNR and whether the decoder is locked, and so does the line at the top of the weather half's Passes,
Captures and Satellites pages (updated every 30 s). A few dB of SNR with the decoder locked is enough.

## How it works

- **`rd1-geo` service** (`scripts/receive_geo.sh`, installed and started by the install): while
  `geo_sat` is set it runs `satdump live <pipeline> tmp/geo/<SAT>-<mode> …` without stop, with
  SatDump's web server on 127.0.0.1:8092 for the signal; with `geo_sat` empty it only reads the
  settings again every minute. A change of setting restarts SatDump. SatDump's own messages go to
  `tmp/geo/satdump.log` (kept under 20 MB); the station log gets starts, stops and problems.
- **Collector** (`scripts/geo_collect.sh`, cron every 10 minutes): a picture set that hasn't
  changed for 15 minutes is finished. It is converted to JPG (at most 4096 px a side), with
  thumbnails, saved as `/srv/images/geo/<SAT>/<date>/<SAT>-<YYYYmmdd-HHMMSS>-<name>.jpg` and listed
  as a capture (`sat_type` 2). Sets closer together than `geo_interval` are dropped, and so is
  everything else SatDump writes (LRIT files, unknown images, text), after an hour. Sets older than
  `geo_keep_days` are deleted.
- **Web panel:** the satellite is one more weather satellite, like the Meteors (the site only
  separates weather from amateur satellites). Its full disks are listed with the Meteor passes in
  Captures, with a filter chip of their own and small blue marks in the 30-day overview; each one's
  page has its channels and composites. The Satellites map shows it as a blue diamond over the
  equator with the area that can see it, and the weather half's Passes, Captures and Satellites
  pages have a line with the dish's state, signal and direction. The Home tab shows the newest full
  disk and a warning when the dish stops receiving. The Live log shows the dish's RTL-SDR, Admin >
  Captures can delete the sets, and Admin > Settings has the dish under "Weather satellites".

## Not tested on the air

Tested here with SatDump 1.2.3's output layout (from its source) on a made-up picture tree, the
settings, the service script's commands and the web pages; not yet with a real dish. Reports
are welcome on GitHub.
