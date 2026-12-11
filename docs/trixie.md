# Raspberry Pi OS Trixie

Raspberry-Downlink runs on Raspberry Pi OS **Bookworm** and **Trixie** (Debian 12 and 13), 64-bit. The
install picks the right package names for each:

| | Bookworm | Trixie |
|---|---|---|
| PHP | 8.2 | 8.4 |
| VOLK headers | `libvolk2-dev` | `libvolk-dev` |
| ncurses headers | `libncurses-dev` | `libncurses-dev` |
| RTL-SDR driver | RTL-SDR Blog packages | RTL-SDR Blog packages |
| Image label | Pillow | Pillow |
| predict | in `software/` | in `software/` on a Pi; built from source on a 64-bit PC |

## SatDump

Raspberry-Downlink doesn't install SatDump since v1.2.0: it records with the RTL-SDR tools and
decodes with its own scripts, and the maps' coastline is kept with the project
(`scripts/image_processors/maps/`). Raspberry-SatWX, the weather half, brings SatDump and its
packages for both releases when it is installed.

Systems built on Debian, such as Linux Mint Debian Edition 7 ("Gigi", on Trixie), count as their
Debian release: every check uses `DEBIAN_CODENAME` from `/etc/os-release` when it is there.

The arm64 package was built with this script on a Raspberry Pi 3 B+ running Trixie (it took most
of a day, with `-j 1` at the end), and the amd64 one on LMDE 7.

## Moving a station from Bookworm to Trixie

Raspberry Pi recommends a fresh install rather than upgrading Bookworm to Trixie in place: put Trixie on a
new card and
install the station again. To keep the captures and settings, copy these off the old card first and
back after the install:

- `~/raspberry-downlink/config/settings.local.yml` (your answers; private)
- `~/raspberry-downlink/db/panel.db` (the capture list)
- `/srv/images` and `/srv/audio/amateur` (images and recordings)


## Not done yet

- **Tested on a real Trixie Pi:** the changes were tested on Bookworm-like systems, the web panel on
  PHP 8.4, and the SatDump build script on Ubuntu; the first Trixie install is the first full test.
- **A 64-bit PC (amd64) on Trixie:** the bundled `predict` package for amd64 needs ncurses 5, which
  Trixie doesn't have, so the install builds `predict` 2.2.5 from
  [its author's repository](https://github.com/kd2bd/predict) into a package instead (a few
  seconds). Its pass times match the bundled packages'.
