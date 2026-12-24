# Two RTL-SDRs

One RTL-SDR records every satellite's main band in turn. With one per band (a 70 cm one and a
2 m one, each on its own antenna), every satellite that sends on both bands (the ISS, SONATE-2,
IO-86) records both at once, and a 2 m pass and a 70 cm pass can record at the same time. This
page shows how to tell the dongles apart and which settings decide what each one records. On a Pi that also runs
[Raspberry-SatWX](https://github.com/holifo/raspberry-satwx) (the weather satellites), its Meteor
dongle is its own; see [two projects](two_projects.md).

## 1. Give each dongle its own serial number

Two dongles of the same make often have the same serial number (`00000001`), and the order in
which the Pi finds them can change after a reboot. Give each one its own serial, one at a time,
with only that dongle plugged in:

```bash
rtl_test -t                  # lists the connected dongles: index, maker, model, SN
rtl_eeprom -s 2              # this one becomes serial 2 (answer y), then unplug and replug it
```

Then plug in the other dongle alone, run `rtl_eeprom -s 3` and replug it. With both plugged in,
`rtl_test -t` should show both serials. `./scripts/satellite.sh` says which band records on which.

## 2. Tell the station which is which

```bash
cd ~/raspberry-downlink
python3 scripts/tools/settings.py set sdr_70cm_device 2     # the dongle on the 70 cm antenna
python3 scripts/tools/settings.py set sdr_2m_device 3       # the dongle on the 2 m antenna
./install_and_upgrade.sh
```

Both can be left empty: the station then takes the first dongle Raspberry-SatWX doesn't use for
70 cm and the second for 2 m. They also take an index (`1`), part of the model name (`Blog V4`), or
`meteor` (Raspberry-SatWX's Meteor dongle and antenna, below). The same settings are on
**Admin > Settings > Receiver**, as lists of the connected dongles by serial.

## 3. Which satellites record on which dongle

| What | Dongle |
|---|---|
| Every 70 cm downlink (the ISS's APRS, SSTV and repeater, the 70 cm satellites) | `sdr_70cm_device` |
| Every 2 m downlink (the ISS's voice, SSTV and APRS on 145.800 / 145.825, NO-44, SONATE-2, PO-101) | `sdr_2m_device` |
| One satellite on a dongle of its own | `sat_sdrs`, e.g. `SO-50=4` or `ISS/2m=3` |

`sdr_2m_device: meteor` suits a Pi that runs Raspberry-SatWX too, whose Meteor antenna also hears
2 m (a 137 MHz QFH does, a SAW filter for 137 MHz would block it). Recordings on that dongle follow
the Meteors' rules: a Meteor pass always comes first and stops them, and they are decoded up to
that point.

## 4. If a dongle is missing

The choice is made when passes are scheduled and again when each pass starts. With a dongle
unplugged, both bands fall to the one left (the main band only), and the **Live log** shows the
missing dongle in its SDR card.

With an [antenna rotator](rotator.md) carrying only one of the two antennas (say a 70 cm Yagi, the 2 m
antenna fixed), list the satellites that need it in `rotator_sats`; the others record without turning it.

See also: [satellites](ham_sats.md), [ISS](iss_sstv.md), [gain](gain.md).
