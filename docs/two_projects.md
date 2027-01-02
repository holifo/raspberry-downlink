# The sibling projects: Raspberry-SatWX, Raspberry-Downlink and Raspberry-AeroLink

Until December 2026 one project, **Raspberry-Downlink** (v2.x), recorded everything: the Meteor
weather satellites, a geostationary dish and the amateur satellites. It is now two, and a third,
Raspberry-AeroLink, listens to aircraft:

| Project | Records | Repository |
|---|---|---|
| **Raspberry-SatWX** | Meteor-M LRPT (137.9 MHz), a geostationary satellite's LRIT / HRIT (1.7 GHz, on a dish) | [holifo/raspberry-satwx](https://github.com/holifo/raspberry-satwx) |
| **Raspberry-Downlink** | The ISS (SSTV, APRS, voice, the repeater) and the other amateur satellites (SSTV, APRS, FM repeaters, pictures sent as data) | [holifo/raspberry-downlink](https://github.com/holifo/raspberry-downlink) |
| **Raspberry-AeroLink** | Aircraft data messages: VDL Mode 2 (near 137 MHz) and classic ACARS (near 131 MHz) | [holifo/raspberry-aerolink](https://github.com/holifo/raspberry-aerolink) |

Each one is a complete station: install only the one you want, on its own Pi, or several on the
same Pi.

## On their own Pis

Nothing to set up: each project uses its own RTL-SDRs and knows nothing of the other.

One thing they can share across two computers: an **antenna rotator**. Plugged into one of them,
it is driven by `rotctld` there; each project points at that computer and at the other's web panel,
and the higher pass gets it when two overlap. Each project can limit it to some satellites
([rotator.md](rotator.md)).

## Both on one Pi

Install both, one after the other, each from its own clone:

```bash
cd ~ && git clone https://github.com/holifo/raspberry-satwx && cd raspberry-satwx && ./install_and_upgrade.sh
cd ~ && git clone https://github.com/holifo/raspberry-downlink && cd raspberry-downlink && ./install_and_upgrade.sh
```

They stay out of each other's way:

| | Raspberry-SatWX | Raspberry-Downlink |
|---|---|---|
| Folder | `~/raspberry-satwx` | `~/raspberry-downlink` |
| Settings | `~/.raspberry-satwx.conf` | `~/.raspberry-downlink.conf` |
| Pictures and recordings | `/srv/satwx/images`, `/srv/satwx/audio` | `/srv/images`, `/srv/audio` |
| Log | `/var/log/raspberry-satwx/output.log` | `/var/log/raspberry-downlink/output.log` |
| Web panel | nginx site `satwx` (`/var/www/satwx`); port 8080 when the other has 80 | nginx site `default` (`/var/www/wx-new`) |
| Scheduled passes | its own `at` jobs and database | its own `at` jobs and database |
| Cron jobs | named `Raspberry-SatWX: …` | Raspberry-Downlink's own |

`station-update` updates every project on the computer, one after the other (`--check` only looks).

The setup questions suggest a free web panel port; HTTPS (`tls_auto`) and a Cloudflare Tunnel are
set up per project, each with its own name and port.

### The RTL-SDRs

Both projects run as the same user and meet in `~/.ground-station`:

- `claims-satwx.json`, `claims-downlink.json`: the dongles (serial numbers) each one records with.
  Each picks its own automatically from the rest, or by serial in its settings.
- `satwx-passes.json`: the Meteor passes Raspberry-SatWX has scheduled, and its dongle.
  `satwx-live.json`: a Meteor recording holding that dongle now.
- `downlink-passes.json`: Raspberry-Downlink's passes, each with the serial numbers of the RTL-SDRs it uses
  (v1.13.0), so Raspberry-AeroLink pauses only for the passes that need its dongle.
- `holds/<pid>`: a Raspberry-Downlink recording on Raspberry-SatWX's dongle.
- `recording/<project>-<pid>.json`: a pass being recorded now, and `site-<project>.json`: each project's web address. With
  them "Recording now" on either web panel links to the running passes of both (Raspberry-Downlink v1.30.0, Raspberry-SatWX v1.22.0).

For those links to work from outside your home network, `web_server_name` in each project must be that project's own public
address (for example `downlink.example.net` and `satwx.example.net`); with a named Cloudflare tunnel its hostname is used
instead. At home they work without it. When the address isn't known, the satellite is named without a link.

With two dongles there is nothing to share: one for the Meteors (and the dish, if any, on a third),
one or two for the amateur satellites (one per band). With Raspberry-Downlink's
`sdr_2m_device: meteor` its 2 m recordings borrow the Meteor dongle and antenna: such a recording is cut short or skipped before a Meteor pass, and a Meteor
pass that starts stops such a recording (Meteor passes come first, as they always did).

An **SDRplay**, **Airspy** or **MiriSDR** that Raspberry-SatWX records with is shared too: when no RTL-SDR is free, Raspberry-Downlink
records with it between the Meteor passes, and stops 20 seconds before the next one ([SDRplay](sdrplay.md)).

### Raspberry-AeroLink on the same Pi

[Raspberry-AeroLink](https://github.com/holifo/raspberry-aerolink) can listen on the 2 m or Meteor dongle
and antenna between the passes. It reads `downlink-passes.json` and `satwx-passes.json`, lets go of the
dongle two minutes before a pass that needs it and starts again after it. A 70 cm pass on another dongle
doesn't stop it. With a dongle of its own it never pauses. Its folder is `~/raspberry-aerolink` and its
web panel gets the next free port.

Maintenance reboots, re-processing and band scans wait for both projects' passes.

## From Raspberry-Downlink v2.x

A Pi that ran Raspberry-Downlink v2.x (weather and amateur together) keeps everything:

- Updating Raspberry-Downlink to v1.0.0 (amateur only; its releases start again at 1.0.0, tagged
  `sep-1.0.0`, since its old v1.x tags exist) installs Raspberry-SatWX beside it when the
  station records the Meteors or a dish.
- Raspberry-SatWX's install then brings the weather part over, once
  (`scripts/tools/import_from_downlink.py`): the settings (station, receiver, Meteor, dish, labels,
  maps, admin login), the Meteor and geostationary captures (database rows, pictures, recordings,
  daily maps, time-lapses) and the station photo. Raspberry-Downlink's database is copied to
  `panel.db.before-satwx-<date>` first. Meteor and the dish are then switched off in
  Raspberry-Downlink, and its Meteor jobs removed.
- Raspberry-SatWX's web panel gets a port of its own (8080 when Raspberry-Downlink has 80). Open
  it in the router, or reach it through a Cloudflare Tunnel, if it should be seen from outside.

Removing one project (its `~/.sw1_utils/sw1_uninstall.sh` or `~/.rd1_utils/rd1_uninstall.sh`)
leaves the other one and the software both use (nginx, PHP, predict, the RTL-SDR driver).
