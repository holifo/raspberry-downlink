# Hardware

What a station needs, and what has been seen to work.

## Raspberry Pi

- **Raspberry Pi 4 or 5** with 2 GB or more is the comfortable choice. A Pi 3 B+ works too, more
  slowly (two whole-band recordings at once keep it busy). The live SSTV picture on the Passes
  page needs 4 CPU cores.
- 64-bit Raspberry Pi OS **Bookworm** or **Trixie**.
- A proper power supply (the official one): SDR dongles draw a lot, and under-voltage
  (`Under-voltage detected!` in `dmesg`) gives dropped samples and failed passes.

## Storage

An SD card from a known brand works; the station then keeps its scratch work on a RAM disk
(`storage: sd`). An SSD on USB is faster and lasts longer (`storage: ssd`). Images and recordings
go to `/srv`; the [pruning](pruning.md) settings keep it from filling up.

## Receiver

An **RTL-SDR** (an RTL-SDR Blog V3 or V4, or a Nooelec, is a safe choice); best two, one for each
band ([two RTL-SDRs](two_rtlsdrs.md)). An **SDRplay** RSP works too since v1.25.0
([how](sdrplay.md)), and an **Airspy** R2 or Mini and a **MiriSDR** since v1.26.0 ([how](airspy_mirisdr.md)). The Airspy HF+ and HackRF are used by [Raspberry-SatWX](https://github.com/holifo/raspberry-satwx) for the weather satellites.

## Antennas

| For | Antenna |
|---|---|
| The ISS's 70 cm SSTV and APRS and the other amateur satellites (435–438 MHz) | a 70 cm satellite antenna: a turnstile, QFH, eggbeater or Lindenblad; a small Yagi by hand |
| The ISS's 2 m voice, NO-44, SONATE-2 (144–146 MHz) | a 2 m antenna, or a dual-band one; a 137 MHz QFH hears 2 m reasonably well |

The **About > Antennas** tab calculates these, draws them to scale and prints a build sheet.

QFH building guides: [John Coppens' QFH calculator](http://jcoppens.com/ant/qfh/index.en.php).

A small Yagi on an **antenna rotator** follows the passes by itself: the station drives any rotator
Hamlib knows (SPID, Yaesu with GS-232, K3NG, SatNOGS, …), for every satellite or only the ones you list
([rotator](rotator.md)).

## In the antenna line

- An **LNA** near the antenna for the band you record (powered on its own or by the dongle's bias
  tee: `bias_tee_70cm`, `bias_tee_2m`) helps a lot with long cables. For the satellites that send
  data at 9600 baud (Geoscan, USP, AO-123) it is close to a must: their packets need about 6 dB more
  than APRS or SSTV, and without one a station sees the bursts in the spectrogram but decodes no
  frame. A 70 cm LNA with a filter in front of it, at the antenna, keeps strong nearby signals out.
- A 137 MHz **SAW filter** or filtered LNA (for the Meteors) blocks the 2 m and 70 cm satellites:
  keep it off the dongle that records them.
- An **FM notch filter** helps near FM broadcast transmitters. **Admin > Band scan** shows
  what is around ([band scan](band_scan.md)).
- Low-loss coax (RG-6, LMR-240 or better) for runs over a few metres.
