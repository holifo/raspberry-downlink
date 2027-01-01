# Airspy and MiriSDR receivers

Since v1.26.0 Raspberry-Downlink records with an **Airspy R2 or Mini** and with a **MiriSDR** (the receivers with an
MSi2500 and MSi001 chip, often sold as "SDRplay clones"), alone or beside RTL-SDRs. Both were built against the real
drivers and tested with made-up receivers, **not yet on a real one**: please open an issue and say how yours does.

The Airspy HF+ is not supported: it samples at most 0.9 MHz at a time, and a pass needs 2.4 MHz.

## Setting it up

1. Plug the receiver in.
2. Run `cd ~/raspberry-downlink && git pull && ./install_and_upgrade.sh`. It installs the driver's library and builds our recorder.
   There is nothing to set.

Check it:

```bash
/usr/local/bin/rd1-airspy-rx -l                        # each Airspy's serial number
/usr/local/bin/rd1-mirisdr-rx -l                       # each MiriSDR
~/raspberry-downlink/scripts/satellite.sh              # which receiver each band uses
```

Admin > Reception > **Self-test** records ten seconds and says whether the samples arrive.

### The MiriSDR's driver

The install uses your distribution's `libmirisdr-dev`. If that doesn't work with your receiver, build another one, for example
[libmirisdr-5](https://github.com/ericek111/libmirisdr-5), into `/usr/local` (its own `cmake` and `make install` do that), then
run `./install_and_upgrade.sh` again: a libmirisdr in `/usr/local` is taken before the distribution's.

### MiriSDR or SDRplay RSP1?

On USB they look the same (`1df7:2500`). If the install asks you to accept SDRplay's licence and yours is a MiriSDR, answer
no. When SDRplay's API is on the computer, such a receiver is taken for an RSP1, unless Raspberry-SatWX records with a
MiriSDR.

## Which receiver a band uses

With `sdr_70cm_device` and `sdr_2m_device` empty, RTL-SDRs are taken first and the others only when no RTL-SDR is free.
**To give a band the Airspy or MiriSDR while an RTL-SDR is plugged in, pick it in Admin > Settings**, or write its serial
number. A MiriSDR has none: it is called `MSi2500`, a second one `MSi2500.2`.

One receiver records one band at a time. Of a satellite on both bands it records the main one.

With Raspberry-SatWX on the same computer:

- the receiver that records its Meteor passes is shared, and those passes come first ([two projects](two_projects.md));
- one on its dish (`geo_receiver`, `hrpt_receiver`) is left alone.

## Gain

The gain settings have the same scale as for an RTL-SDR, 0 to 49.6 ([gain](gain.md)). Start at 40, and go down when the
self-test says the level is too high.

| | 49.6 or `max` | In between | 0 |
|---|---|---|---|
| **Airspy** | step 21 of its linearity gain | spread over its 22 steps: 40 is step 17 | its own automatic gain |
| **MiriSDR** | 82 dB of the tuner's 102 | each dB less takes one back: 40 is 72 dB | 60 dB (it has no automatic gain) |

`bias_tee_70cm` and `bias_tee_2m` switch the Airspy's bias tee (4.5 V). Only turn it on for an antenna or LNA that wants power.

The band scan and the gain sweep still need an RTL-SDR.

## When it doesn't work

| What you see | Do this |
|---|---|
| "an Airspy is on USB but not set up" in the log | Run `./install_and_upgrade.sh` |
| The list command shows nothing | `lsusb` must show `1d50:60a1` (Airspy) or `1df7:2500` (MiriSDR). If it does: replug it, or restart the computer once after the install |
| "Failed to open the receiver" | Another program is using it. With a MiriSDR also SDRplay's service: `sudo systemctl stop sdrplay` |
| The log says samples were lost | The USB connection or the computer is too slow: use a port of its own, no hub |
| Passes record, and nothing decodes | Look at the pass's spectrogram. No signal at all: the antenna, its cable or the gain |

For a report: the receiver's model, the output of the list command, and the log of one pass (Admin > Live log).
