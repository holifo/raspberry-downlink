# SDRplay receivers

Since v1.25.0 Raspberry-Downlink records with an SDRplay RSP (RSP1, RSP1A, RSP1B, RSP2, RSPduo, RSPdx,
RSPdx-R2), alone or beside RTL-SDRs. It was built against SDRplay's API 3.15 and tested with a made-up
receiver, **not yet on a real one**: please open an issue and say how yours does, good or bad.

"SDRplay clones" with an MSi2500/MSi001 chip (MiriSDR) don't work with SDRplay's own API: they have
[their own driver](airspy_mirisdr.md) since v1.26.0.

## Setting it up

SDRplay's API is closed source, so its licence is yours to accept.

- **Raspberry-SatWX already records with the SDRplay on this computer:** the API is there. Update
  Raspberry-Downlink (`station-update`, or `git pull` and `./install_and_upgrade.sh`) and it is found.
- **Raspberry-Downlink alone:** plug the receiver in and run `./install_and_upgrade.sh`. It asks you to accept
  [SDRplay's licence](https://www.sdrplay.com/api/), then downloads API 3.15.2 from sdrplay.com, checks it and
  starts its service (`sdrplay`). If the question doesn't come, set `sdrplay_licence_accepted: true` in
  `config/settings.local.yml`, or in Admin > Settings, and run the install again.

Check it:

```bash
/usr/local/bin/rd1-sdrplay-rx -l                       # serial and model of each SDRplay
~/raspberry-downlink/scripts/satellite.sh              # which receiver each band uses
```

Admin > Reception > **Self-test** records ten seconds and says whether the samples arrive.

## Which receiver a band uses

With `sdr_70cm_device` and `sdr_2m_device` empty, RTL-SDRs are taken first and the SDRplay only when no RTL-SDR is
free. To give a band the SDRplay, pick it in Admin > Settings, or write its serial number.

One SDRplay records one band at a time, an RSPduo too: of a satellite on both bands (the ISS) it records the main one. With
an RTL-SDR beside it, each band has its own.

### One SDRplay for Raspberry-SatWX and Raspberry-Downlink

Downlink sees that the SDRplay is Raspberry-SatWX's and treats it as shared: **the Meteor passes come first.** An
amateur pass that overlaps one is cut 20 seconds before it, or skipped when too little is left.

The antenna matters more than the receiver. A 137 MHz Meteor antenna hears the strong 2 m signals, and little on
70 cm, where most of the satellites are. Put a 70 cm antenna on another socket of the receiver if it has one:

## Antenna sockets

`sdrplay_antennas` chooses the socket for each band, for example `2m=A 70cm=B`. Empty = the receiver's first one.

| Receiver | Sockets |
|---|---|
| RSP1, RSP1A, RSP1B | One: nothing to choose |
| RSP2 | A, B |
| RSPduo | A (tuner 1), B (tuner 2) |
| RSPdx, RSPdx-R2 | A, B, C (C only reaches 200 MHz: 2 m yes, 70 cm no) |

## Gain

The gain settings work as for an RTL-SDR, on the same scale ([gain](gain.md)): `49.6` or `max` is the most
the receiver has, lower numbers take that many dB back, `0` is automatic. When the receiver says it is overloaded, the
recording lowers the gain by itself and the log says so. The gain sweep measures RTL-SDRs only: with an SDRplay start at 40, and go
down when the self-test says the level is too high.

`bias_tee_70cm` and `bias_tee_2m` switch the bias tee of the models that have one. Only turn it on for an antenna or LNA that wants
power. An RSP2 has it on socket B, an RSPdx on B, an RSPduo on tuner 2.

## What still needs an RTL-SDR

The band scan and the gain sweep.

## When it doesn't work

| What you see | Do this |
|---|---|
| "Receiver not found" on the Home page | `/usr/local/bin/rd1-sdrplay-rx -l`. Command not found: run the install. No receiver listed: the next rows |
| `lsusb` shows `1df7:…`, but the list is empty | `sudo systemctl restart sdrplay`, then list again. Before a pass the station does this itself. Still empty: replug it, in another USB port |
| `lsusb` doesn't show `1df7:…` | Cable, port or power |
| The log says samples were lost | The USB connection or the computer is too slow: use a port of its own, no hub |
| Passes record, and nothing decodes | Look at the pass's spectrogram. No signal at all: the antenna or its socket (`sdrplay_antennas`) |

For a report: the receiver's model, the output of the list command, and the log of one pass (Admin > Live log).
