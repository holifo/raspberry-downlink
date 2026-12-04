# Where the station keeps its files

Since v2.8.0 every file has a place by **category** (weather = Meteor, amateur = the ISS and the
other amateur satellites), then by **satellite** and by **day**, so no folder fills up with
thousands of pictures and a file browser shows them in order.

```
/srv/images/                              pictures (served by the web panel at /images/)
├── meteor/
│   ├── METEOR-M2-3/2026-12-03/            one pass's pictures: METEOR-M2-3-20261203-072921-*.jpg/png
│   └── METEOR-M2-4/2026-12-03/
├── amateur/
│   ├── ISS/2026-12-03/                    SSTV pictures, APRS map, spectrograms, voice (.m4a/.png/.json)
│   ├── NO-44/2026-12-03/
│   └── SONATE-2/…
├── thumb/                                 the thumbnails, in the same folders
│   ├── meteor/METEOR-M2-3/2026-12-03/
│   └── amateur/ISS/2026-12-03/
├── daily/
│   ├── meteor/                            the weather daily maps (<date>-day.jpg, -night.jpg, .json)
│   │   ├── thumb/
│   │   ├── timelapse/                     the daily time-lapses (.webm, .mp4, poster, .json)
│   │   └── frames/                        time-lapse frames (kept 7 days)
│   └── amateur/                           the amateur daily maps (<date>.png, .json, thumb/)
├── live/                                  small status files the web panel reads while passes run
│                                          (live.json, iss-live*.json, aprs-live.*, sdr.json, update.json…)
└── station/                               the station photo (About page)

/srv/audio/                               recordings (download links at /recordings/)
├── meteor/                                Meteor frames (.cadu, the newest keep_recordings)
│   └── products/                          what the daily map is drawn from (2 days)
└── amateur/
    ├── ISS/                               the ISS passes' audio (.wav, the newest keep_recordings)
    │   └── repeater/                      the cross-band repeater channel's audio
    ├── NO-44/
    └── …

/srv/scans/                               band scans (Admin > Band scan, not served)
```

The database stores each capture's place as a path below `/srv/images` (for example
`meteor/METEOR-M2-3/2026-12-03/METEOR-M2-3-20261203-072921`), so moving the files and the
captures together keeps every page working.

## Upgrading from an older version

Step 5 of `install_and_upgrade.sh` runs `scripts/tools/sort_files.py`, which moves the pictures
of every capture (and any left without one) into these folders, updates the database, and moves
the daily maps, time-lapses and status files. It does nothing once everything is in place. To see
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
