# Where the station keeps its files

Every file has a place by **satellite** and by **day** (below `amateur/`), so no folder fills up
with thousands of pictures and a file browser shows them in order. The weather satellites' files
are Raspberry-SatWX's (`/srv/satwx`) since the split ([two projects](two_projects.md)).

```
/srv/images/                              pictures (served by the web panel at /images/)
├── amateur/
│   ├── ISS/2026-12-03/                    SSTV pictures, APRS map, spectrograms, voice (.m4a/.png/.json)
│   ├── NO-44/2026-12-03/
│   └── SONATE-2/…
├── thumb/                                 the thumbnails, in the same folders
│   └── amateur/ISS/2026-12-03/
├── daily/
│   └── amateur/                           the amateur daily maps (<date>.png, .json, thumb/)
├── live/                                  small status files the web panel reads while passes run
│                                          (iss-live*.json, aprs-live.*, sdr.json, rotator.json, update.json…)
└── station/                               the station photo (About page)

/srv/audio/                               recordings (download links at /recordings/)
└── amateur/
    ├── ISS/                               the ISS passes' audio (.wav, the newest keep_recordings)
    │                                      and data signals (<pass>-<MHz>.cs16, keep_data_recordings)
    │   └── repeater/                      the cross-band repeater channel's audio
    ├── NO-44/
    └── …

/srv/scans/                               band scans (Admin > Band scan, not served)
```

The database stores each capture's place as a path below `/srv/images` (for example
`amateur/ISS/2026-12-03/ISS-20261203-072921`), so moving the files and the
captures together keeps every page working.

## Upgrading from an older version

Step 5 of `install_and_upgrade.sh` runs `scripts/tools/sort_files.py`, which moves the pictures
of every capture (and any left without one) into these folders, updates the database, and moves
the daily maps and status files. It does nothing once everything is in place. To see
what it would do, or to run it by hand:

```bash
cd ~/raspberry-downlink
python3 scripts/tools/sort_files.py /srv/images db/panel.db --dry-run
python3 scripts/tools/sort_files.py /srv/images db/panel.db
```

The amateur daily maps are redrawn by the install (step 7), so their picture links point to the
new folders. The recordings were sorted by satellite in v2.7.2.

## Pruning

`prune_older_than.sh` and `prune_oldest.sh` delete every file of a pruned capture (pictures,
thumbnails, voice, APRS files) and then the satellite and day folders left empty.
