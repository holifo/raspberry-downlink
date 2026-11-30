# Two RTL-SDRs

One RTL-SDR records everything, with the Meteors first. A second one lets the ISS and the other
amateur satellites record at the same time as the Meteors, each on its own antenna. This page shows
how to tell the two dongles apart and which settings decide what each one records.

## 1. Give each dongle its own serial number

Two dongles of the same make often have the same serial number (`00000001`), and the order in
which the Pi finds them can change after a reboot. Give each one its own serial, one at a time,
with only that dongle plugged in:

```bash
rtl_test -t                  # lists the connected dongles: index, maker, model, SN
rtl_eeprom -s 1              # this one becomes serial 1 (answer y), then unplug and replug it
```

Then plug in the second dongle alone, run `rtl_eeprom -s 2` and replug it. With both plugged in,
`rtl_test -t` should show `SN: 1` and `SN: 2` (or `00000001` and `00000002`).
`./scripts/switch.sh iss` lists them the same way, with what each one records.

## 2. Tell the station which is which

```bash
cd ~/raspberry-downlink
python3 scripts/tools/settings.py set use_device_string true
python3 scripts/tools/settings.py set meteor_m2_3_sdr_device_id 1    # the Meteors' dongle
python3 scripts/tools/settings.py set meteor_m2_4_sdr_device_id 1
python3 scripts/tools/settings.py set iss_sdr_device 2               # the ISS's dongle ("" = the other one)
./install_and_upgrade.sh
```

- `use_device_string: true` makes SatDump open the Meteors' dongle by its serial. A short serial
  is fine: `1` finds `00000001`. A number that is no dongle's serial is read as an index.
- `iss_sdr_device` can be left empty: the ISS then takes the first dongle the Meteors don't use.
  It also takes an index (`1`), a serial, or part of the model name (`Blog V4`).

The same settings are on **Admin > Settings**.

## 3. Which satellites record on which dongle

| What | Dongle |
|---|---|
| METEOR-M2 3 and M2 4 (137.9 MHz) | the Meteors' dongle |
| The ISS and the 70 cm amateur satellites | the ISS's dongle |
| The 2 m amateur satellites (NO-44, SONATE-2) and the ISS's 2 m voice | the ISS's dongle, or the Meteors' with `sdr_2m: meteor` |

`sdr_2m: meteor` suits a station whose Meteor antenna also hears 2 m (a 137 MHz QFH does, a SAW
filter for 137 MHz would block it) and whose ISS antenna is for 70 cm. Recordings on the Meteors'
dongle follow the Meteors' rules: a Meteor pass always comes first and stops them, and they are
decoded up to that point.

## 4. If a dongle is missing

The choice is made when passes are scheduled and again when each pass starts. With the second
dongle unplugged, the station falls back to one shared dongle with the Meteors first, and the
**Live log** shows the missing dongle in its SDR card.

See also: [receivers](receivers.md), [ISS](iss_sstv.md), [other amateur satellites](ham_sats.md).
