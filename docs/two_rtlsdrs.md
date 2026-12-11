# Two RTL-SDRs

One RTL-SDR records every amateur pass in turn. A second one lets every ISS pass listen on 70 cm and
2 m at once (SSTV, APRS and voice on both bands), each on its own antenna. This page shows how to
tell the dongles apart and which settings decide what each one records. On a Pi that also runs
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
`rtl_test -t` should show both serials. `./scripts/switch.sh iss` lists them, with what each records.

## 2. Tell the station which is which

```bash
cd ~/raspberry-downlink
python3 scripts/tools/settings.py set iss_sdr_device 2     # the Amateur dongle ("" = automatic)
./install_and_upgrade.sh
```

`iss_sdr_device` can be left empty: the station then takes the first dongle Raspberry-SatWX
doesn't use. It also takes an index (`1`), a serial, or part of the model name (`Blog V4`). The
same setting is on **Admin > Settings**.

## 3. Which satellites record on which dongle

| What | Dongle |
|---|---|
| The ISS and the 70 cm amateur satellites | the Amateur dongle |
| The ISS's 2 m band (voice, SSTV and APRS on 145.800 / 145.825) | the other dongle, when there is one |
| The 2 m amateur satellites (NO-44, SONATE-2) | the Amateur dongle, or Raspberry-SatWX's Meteor dongle with `sdr_2m: meteor` |

`sdr_2m: meteor` suits a Pi that runs Raspberry-SatWX too, whose Meteor antenna also hears 2 m (a
137 MHz QFH does, a SAW filter for 137 MHz would block it). Recordings on that dongle follow the
Meteors' rules: a Meteor pass always comes first and stops them, and they are decoded up to that
point.

## 4. If a dongle is missing

The choice is made when passes are scheduled and again when each pass starts. With a dongle
unplugged, the station records on the one left, and the **Live log** shows the missing dongle in
its SDR card.

See also: [ISS](iss_sstv.md), [other amateur satellites](ham_sats.md), [gain](gain.md).
