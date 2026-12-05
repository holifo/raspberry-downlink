# METEOR-M2 LRPT reception

METEOR-M2 3 and METEOR-M2 4 send LRPT: 72k (or 80k) symbols per second OQPSK, about 120 kHz wide,
on 137.9 MHz (both satellites; they have also used 137.1 MHz at times). Each satellite sends three of its six MSU-MR channels at
a time, so the composites a pass can make depend on what it sends.

## How a pass is received

1. `scripts/schedule.sh` schedules each pass above the minimum elevation with `at`.
2. At AOS, `scripts/receive_meteor.sh` runs `satdump live meteor_m2-x_lrpt` (SatDump 1.2.3). SatDump
   demodulates and decodes the signal live, writes the decoded frames (`.cadu`) and, after LOS, builds
   the products: every MSU-MR composite its channels allow, corrected and map-projected.
3. During the pass SatDump's built-in web server (127.0.0.1:8091) is polled once a second for the
   spectrum, SNR and decoder lock: the Passes page shows them live, and they become the pass's
   spectrogram.
4. After the pass the images are rotated on northbound passes, annotated with the station panel,
   turned into JPEGs and thumbnails in `/srv/images/meteor/<SAT>/<date>/`, and added to the
   database with the pass graphs. A capitals map of the whole pass is drawn too (a Lambert conic
   map with grid, coastlines, borders, capitals and the station), and the day's daily map and
   time-lapse are redrawn.
5. The `.cadu` of the newest `keep_recordings` passes is kept in `/srv/audio/meteor` for offline
   re-processing:

   ```bash
   satdump meteor_m2-x_lrpt cadu <file>.cadu <output folder>
   ```

## Channels and the images they give

| Channel | Wavelength | What it sees |
|---|---|---|
| 1 | 0.6 µm (red) | sunlight on clouds and land |
| 2 | 0.9 µm (near infrared) | sunlight; vegetation is bright here |
| 3 | 1.7 µm | sunlight; ice and snow are dark here, water clouds bright |
| 4 | 3.8 µm | heat and sunlight; works at night |
| 5 | 10.8 µm | heat: cloud-top temperature |
| 6 | 12 µm | heat |

Channels 1 to 3 need sunlight; a night pass that sends only those is black. In December 2026
METEOR-M2 3 sends 1, 2, 3 (since 04/12/2026) and METEOR-M2 4 sends 1, 2, 4. The log of each pass
says "Channels sent: …". A night pass with only daylight channels shows a moon and "Night pass: the
satellite sends only daylight channels" instead of a failure.

**Every image the channels allow is made by itself.** SatDump makes each of its composites whose
channels the pass sent, and images from a channel that is black (a daylight channel at night) are
deleted (`drop_dark_images`). Then `scripts/image_processors/channel_products.py`
(`channel_products`, on by default) looks at which channels were sent and which carry a picture,
and makes every one of its own images those channels allow. The log says what it found, e.g.
"channels sent 1,2,4, with a picture 1,2,4; made: day cloud phase (3.7 um)", and which images
weren't possible and why. A capture's page shows the channels in its head (Channels 1 2 3).

| Image | Channels | When |
|---|---|---|
| Natural Colour, enhanced; Snow and ice; Cloud phase; Vegetation (NDVI) | 1, 2, 3 | daytime |
| Day cloud phase (3.7 µm) | 1, 4 | daytime |
| Coldest cloud tops (`rain_images`) | 4 | night |

All are scaled to the pass itself (the METEORs send no calibration):

- **Natural Colour, enhanced**: channels 3, 2, 1 each stretched to the pass, sharper and more
  colourful than SatDump's AVHRR 3a21. Snow, ice and ice clouds cyan, water clouds white, vegetation
  green, desert tan. It is the card picture of a daytime pass when it exists.
- **Snow and ice**: the same picture with the bright surfaces that are dark at 1.7 µm (snow, sea ice,
  ice clouds) marked cyan.
- **Cloud phase**: bright clouds by what they are made of: ice tops violet and blue, water clouds
  yellow and orange.
- **Day cloud phase (3.7 µm)**: for passes with channels 1 and 4 (METEOR-M2 4): ice cloud tops
  pink to magenta, water clouds, desert and warm land yellow to green, sea blue. At 3.7 µm warm
  ground and water clouds are bright (heat plus reflected sunlight), cold ice tops dark.
- **Vegetation (NDVI)**: greenness of the land from channels 1 and 2, cloud and water masked with
  channel 3. With channels 1 and 2 alone it isn't made: on a METEOR-M2 4 pass they came out so
  alike that the Sahara scored greener than the Sahel.

The daily maps and time-lapse use MSA by day (channel 1, so both satellites) and MCIR at night
(channel 4, so METEOR-M2 4 only while M2-3 sends 1, 2, 3).
