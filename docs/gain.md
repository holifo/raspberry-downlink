# Gain: per receiver, and finding the best one

Every recording sets its RTL-SDR's gain itself (a fixed gain: the automatic one follows the
strongest signal in the band, FM broadcast or pagers, not the satellite). Since v2.23.0 the gain
can be set **per receiver**, and a **gain sweep** suggests the value for each one.

## Gain per receiver (`sdr_gains`)

Admin > Settings > Receiver, "Gain per receiver", or in `settings.local.yml`:

```yaml
sdr_gains: "70cm=30 2m=max"
```

Space-separated `WHICH=dB` entries. `WHICH` is:

The station's dongles have these names, the same as on Admin > Live log, Reception and Band scan:

- `70cm`, `2m`: each band's dongle (`sdr_70cm_device`, `sdr_2m_device`); on a dongle that records
  both bands the recording's band decides
- `amateur`: any of this station's dongles (`iss` still works)
- `meteor`: Raspberry-SatWX's Meteor dongle on the same Pi, for a band that borrows it
  (`sdr_2m_device: meteor`); its own Meteor passes use Raspberry-SatWX's setting
- an RTL-SDR's serial (`00000002`, or `2`) or index: wins over its role's entry

`dB` is 0 to 49.6, or `max` (49.6, the R820T / R828D's top step). Everything recorded on that
receiver uses it: every satellite's
recording on it (over `default_gain` and a band's `sat_gains` entry), the band scan and the
self-test. A satellite's own `sat_gains` entry (`SO-50=40`) still wins, for
the odd satellite that needs something else. Empty = the satellites' own gains, as before.

The gain used is in the log ("gain 30 dB"), on the Passes page's plan line and on each capture.

## The gain sweep (Admin > Reception)

An **SDRplay**, **Airspy** or **MiriSDR** takes the same numbers ([SDRplay's gain](sdrplay.md#gain), [the others'](airspy_mirisdr.md#gain)).

**Run the gain sweep** records two seconds at each gain step from 0.9 to 49.6 dB on every RTL-SDR,
tuned to its own band (436.5 MHz for the 70 cm dongle, 145.9 MHz for the 2 m one), about 40
seconds a dongle. Run it when no satellite is passing: it waits for nothing, and it is refused
while a dongle records or a pass of its is due within two minutes.

What it measures, per step: the noise floor (the median of the spectrum), the overall level and
how many samples clip. How it chooses:

- It starts at 0.9 dB, not 0: for `rtl_sdr` a gain of 0 means *automatic* gain, which made the
  first sweeps (v2.23.0–v2.23.2) measure the dongle's own noise far too loud and suggest too much
  gain. Run it again if you used one of those.
- At low gain the noise you see is the dongle's own (its converter's). Once the antenna's noise
  (the sky, an LNA) reaches the converter, the floor rises dB for dB with the gain. From there on
  more gain makes every signal and the noise louder together: nothing gained, and strong signals
  nearby (FM, pagers, a neighbour's transmitter) start to overload the dongle and spread.
- **The suggestion is the lowest step where the floor stands 6 dB over the dongle's own.** The
  dongle's noise then costs well under 1 dB of signal-to-noise.
- **Never a step that overloads**: more than 0.05 % of the samples clipping, or the level within
  12 dB of full scale. Those show red on the graph.
- A dongle whose floor never rises 6 dB (no LNA, a short or weak antenna) gets the highest step that
  doesn't overload.

The page draws the floor against the gain for each dongle, with the suggestion ringed, and gives
the matching `sdr_gains` line with a **Use these gains** button (it saves the setting like Admin >
Settings; the next passes use it). Check a few passes' quality on the same page afterwards.

With an LNA on the dongle (a SAWbird), the suggestion is usually 20-30 dB: the LNA already lifts
the antenna's noise well over the dongle's, and `max` mostly adds overload. Without one it is
usually near the top.

From SSH: `scripts/selftest.sh sweep`, then `scripts/selftest.sh status` (JSON; the log has a
line "Gain sweep: … suggested sdr_gains: …").
