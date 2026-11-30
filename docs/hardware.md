# Hardware

What a station needs, and what has been seen to work.

## Raspberry Pi

- **Raspberry Pi 4 or 5** with 2 GB or more is the comfortable choice. A Pi 3 B+ works too, more
  slowly (the daily maps and time-lapses take longer, and two recordings at once keep it busy).
  The live pictures on the Passes page need 4 CPU cores.
- 64-bit Raspberry Pi OS **Bookworm** or **Trixie**.
- A proper power supply (the official one): SDR dongles draw a lot, and under-voltage
  (`Under-voltage detected!` in `dmesg`) gives dropped samples and failed passes.

## Storage

An SD card from a known brand works; the station then keeps its scratch work on a RAM disk
(`storage: sd`). An SSD on USB is faster and lasts longer (`storage: ssd`). Images and recordings
go to `/srv`; the [pruning](pruning.md) settings keep it from filling up.

## Receiver

An **RTL-SDR** (an RTL-SDR Blog V3 or V4 is a safe choice). Airspy, HackRF, SDRplay and MiriSDR
receivers work for the Meteors too ([receivers](receivers.md)). The ISS and the other amateur
satellites need an RTL-SDR, either a second one or the Meteors' own one, shared
([two RTL-SDRs](two_rtlsdrs.md)).

## Antennas

| For | Antenna |
|---|---|
| METEOR-M2 (137.9 MHz) | a QFH or a V-dipole for 137 MHz |
| The ISS's 2 m SSTV and voice, NO-44, SONATE-2 (144–146 MHz) | a 2 m antenna; a 137 MHz QFH hears 2 m reasonably well |
| The ISS's 70 cm SSTV and APRS and the other amateur satellites (435–438 MHz) | a 70 cm or dual-band antenna |

QFH building guides: [John Coppens' QFH calculator](http://jcoppens.com/ant/qfh/index.en.php).

## In the antenna line

- An **LNA** near the antenna (for example a Nooelec SAWbird, powered on its own or by the
  dongle's bias tee: `meteor_m2_3_enable_bias_tee`) helps a lot with long cables.
- A 137 MHz **SAW filter** or filtered LNA blocks strong signals around it, and also the 2 m and
  70 cm satellites: keep it off the dongle that records them.
- An **FM notch filter** helps near FM broadcast transmitters. **Admin > Band scan** shows
  what is around ([band scan](band_scan.md)).
- Low-loss coax (RG-6, LMR-240 or better) for runs over a few metres.
