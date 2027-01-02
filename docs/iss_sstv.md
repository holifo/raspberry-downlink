# The ISS: SSTV pictures, APRS, voice and its repeater

Since v1.5.0 the International Space Station is one satellite among the others: put `ISS` in the
`satellites` setting (Admin > Settings > Satellites, or `scripts/satellite.sh ISS`) and every pass
records **all its downlinks on both bands**. There is no ISS switch, no event dates and no ISS
frequency settings any more; how the satellites are chosen, scheduled and recorded is in
[satellites](ham_sats.md).

| Band | Receiver | Frequencies | Decoded |
|---|---|---|---|
| 70 cm (the main band) | `sdr_70cm_device` | 437.825 APRS · 437.550 SSTV (Robot 36, ARISS's events since 2026) · 437.800 cross-band repeater | APRS live (Dire Wolf), SSTV (live picture and after the pass), the repeater's talking |
| 2 m (at the same time) | `sdr_2m_device` (`meteor` = Raspberry-SatWX's Meteor dongle) | 145.825 APRS · 145.800 voice and SSTV (PD120 at the events before 2026) | APRS, SSTV and the crew's voice, after the pass |

One recording per band, each 2.38 MHz wide (`rtl_sdr` and `iq_fm.py`): the 70 cm one is tuned for
APRS and takes SSTV and the repeater as channels of the same recording; the 2 m one is tuned for
145.825 APRS and takes 145.800 (voice and SSTV) 25 kHz below. The pass keeps everything found:
SSTV pictures from both bands numbered one after the other, one APRS list and map with the
stations from both, the voice and repeater, and a spectrogram per band. With both bands on one
dongle (only one RTL-SDR) a pass records 70 cm only. Without `rtl_sdr` or scipy it falls back to
`rtl_fm` on 437.825 APRS only.

**SSTV events.** A few times a year, during **ARISS** events, the ISS sends SSTV pictures, usually
a series of twelve, one every few minutes. Every ISS pass is decoded for SSTV, so nothing needs to
be set for an event; outside events the SSTV channel just holds nothing. ARISS announces events on
[ariss.org](https://www.ariss.org/) and the [ARISS SSTV blog](https://ariss-sstv.blogspot.com/);
the About tab lists them and the Home tab shows the one that is on or next (Series 36, 31/12/2026 to
08/01/2027, 437.550 MHz, Robot 36).

## Decoding

- **SSTV** (`scripts/image_processors/sstv_decode.py`): for Robot 36 and the PD modes it locks onto
  every line's sync pulse instead of relying on the start code (Robot 36 also tells its
  alternating colour lines apart by their separator tone), fits the pulses' timing (which
  straightens the slant from the receiver's clock error), and reads the pixels between them. A
  picture too weak for that, or full of noise, is looked for by its line rhythm over 80 lines at a time
  (Robot 36, `sstv_weak.py`): the lines that held nothing stay as noise. Its timing and slant are measured from the
  sync pulses, and only the white streaks of the receiver's clicks are repaired: the rest is not smoothed
  away. The 70 cm SSTV channel follows the satellite's Doppler shift and is narrow, so less noise gets in.
- **Fine tuning after the pass** (v1.27.0, `signal_find.py`): the Doppler worked out from the orbit is never
  exact, and the dongle and the satellite are a little off too (3 kHz on the ISS's picture of 02/01/2027).
  The station looks for the signal in the recorded channel, measures where it really was and how it drifted, and
  decodes the SSTV again around it. The log says what it found. This is done with the pass's own samples, which
  are then deleted; the recording kept is the re-centred one. A
  weak pass still gives a picture, and a pass that starts in the middle of a picture gives its
  lower part. Other modes (Robot 72, Martin, Scottie) go to the `sstv` Python package. Pictures
  are `SSTV 1`, `SSTV 2`, … on the pass's page.
- **APRS** ([Dire Wolf](https://github.com/wb2osz/direwolf)): radio amateurs send short position
  and message packets (1200 baud AFSK) and the ISS repeats them (via `RS0ISS` / `ARISS`). The main
  band's packets are decoded live: the **Satellites** map shows each station as a dot with
  its call sign (grey: heard directly, not through the ISS), and each packet is written to the log
  (`APRS heard N0CALL-7 via RS0ISS · 38.25 N 21.73 E · "…"`). After the pass the page has a map of
  the stations and the ISS's track, a table of the stations (call sign linked to aprs.fi, time,
  packets, distance, comment) and the packets as received.
- **Voice** (145.800) and the **cross-band repeater** (437.800, amateurs talking to each other
  through the ISS: they send on 2 m, it repeats them on 70 cm): below.

## Live on the Passes page

While a pass records, the live panel shows the main band (70 cm) as a spectrum and scrolling
waterfall, its anchor channel (±22 kHz) with the expected Doppler shift, the signal level and its
history, the APRS stations so far and the SSTV picture being received (`scripts/live_sstv.sh`
decodes the last 4 minutes about every 30 seconds; it needs a Pi with 4 or more cores), and a live
map of the pass (`/satellite/map?live=ISS`). The other band gets a second row with its own
spectrum, channel and level. `iq_fm.py` writes the spectra once a second (`iss-live-<pid>.json`,
`iss-live-voice.json`), `receive_sat.sh` the descriptions (`iss-live-info.json`,
`iss-live-voice-info.json`); `/passes/isslive` serves them and `assets/js/iss_live.js` draws them.

## Spectrograms

After the pass, `spectrogram.py render-iq` draws for each band:

- the card (`-spectrogram.png`, the other band `-spectrogram-2m.png`): the waterfall of the whole
  band with the anchor frequency and its expected Doppler track from the TLE, and below it the
  level there with the elevation;
- `-full.jpg`: the whole band at full resolution, one pixel per point and row, to zoom into;
- `-channel.jpg`: the anchor channel (APRS), ±12 kHz, with the expected Doppler taken out, so the ISS runs
  straight down the middle and each burst shows clearly;
- `-ch-<MHz>.jpg` (v1.27.0): the same for every other channel of the band, so the SSTV on 437.550 has its own
  picture. A signal found in a channel is framed, with its times and how far off it was; on the card it is a thick
  line beside the channel's track.

The anchor is tuned 264.6 kHz above the dongle's centre, so the dongle's DC spike stays off the
signal. **Every pass keeps its spectrograms**, even when nothing was decoded: it then stays on the
Captures page with the spectrogram as its picture and a note that nothing was decoded. Discord
posts only passes that decoded something.

## Voice

Most of the time nobody is talking; the voice is on during ARISS school contacts (scheduled, a few
a month, each about ten minutes over one area) and when a crew member calls. Only the stretches
with someone talking are kept, noise-filtered, and the pass's page gets a player.

- **Finding the voice** (`image_processors/voice_clean.py`): an FM receiver with no signal gives
  loud hiss that rises with frequency, and a carrier quiets it. The hiss above the voice band
  (about 4.5-7.5 kHz) is measured every 20 ms: 6 dB below its no-signal level starts a carrier,
  under 4 dB ends it; drop-outs under 0.8 s are bridged, bursts under 1.2 s ignored. Speech
  (several harmonics, syllables) is kept; SSTV and data tones and a bare carrier are kept as heard
  only when they last 3 s or more.
- **Noise filtering:** clicks replaced; NBFM de-emphasis; a steep 300-3000 Hz band-pass; spectral
  noise reduction (the noise measured in the pauses between words, removed by a Wiener gain with
  the decision-directed SNR, never by more than 18 dB); the parts without a carrier muted; each
  stretch levelled to about -20 dBFS. Below about 6 dB carrier-to-noise the voice is lost.
- **On the site:** a "Voice heard" box (crew voice) and a "Talking through the ISS's repeater" box:
  a player with the stretches one after another, a button per stretch with its time, and a
  **Noise filter** switch to compare with the unfiltered audio. On a whole-band spectrogram the
  repeater is the drifting trace centred on 437.800, 25 kHz left of the APRS mark.
- **Files:** `<pass>-voice.m4a`, `-voice-raw.m4a`, `-voice.json`, `-voice.png`, and the same with
  `-repeater`; the recordings themselves (`keep_recordings`) are in `/srv/audio/amateur/ISS`,
  `<pass>.wav` for the 70 cm anchor and `<pass>-<MHz>.wav` for each other channel.

## Notes

- **Antennas:** a 70 cm antenna (a QFH or turnstile cut for 437 MHz) on `sdr_70cm_device` and a
  2 m one (a 2 m QFH, or Raspberry-SatWX's 137 MHz QFH with `sdr_2m_device: meteor`, which hears
  2 m when nothing on it filters 2 m out) on `sdr_2m_device`. A 137 MHz LNA with a filter (such as
  the SAWbird NOAA) blocks both ISS bands.
- **Doppler:** up to about ±3.5 kHz on 2 m and ±10 kHz on 70 cm; the channels are wide enough.
- **Gain:** `sdr_gains` per band (`70cm=30 2m=max`) or `sat_gains` (`ISS=36`); see [gain](gain.md).
- **Decode a recording again:** the "Decode again" button on the capture's page (signed in as the admin;
  v1.20.0), or `scripts/redecode.sh`, which lists the kept passes. To try a file without touching the site, `python3 scripts/image_processors/sstv_decode.py
  /srv/audio/amateur/ISS/ISS-<date>-437.550.wav /tmp/sstv` writes `/tmp/sstv-1.png`, `-2.png`, …
