# Backups

Since v2.17.0 the station backs itself up every night at 02:47 (`scripts/backup.sh`), once you tell
it where to.

## Turning it on

1. Plug in a USB stick (or mount a network share) and note where it is mounted, for example
   `/media/usb`. A backup on the Pi's own SD card is little use: it fails with the card. The backup
   still runs there, and the Live log warns.
2. Set `backup_dir: "/media/usb"` in Admin > Settings (Housekeeping) or `config/settings.yml`.
   The folder must exist and the station's user must be able to write to it.
3. Optional: `backup_keep` (default 7) is how many backups stay; `backup_images_days` (default 2) is
   how many days of pictures each backup holds (0 = only the database and settings).

Try it at once:

```bash
~/raspberry-downlink/scripts/backup.sh
```

## What is in a backup

One file, `raspberry-downlink-<host>-YYYYmmdd-HHMM.tar.gz`, readable by the station's user only
(it holds your settings, the Discord webhook and DuckDNS token included):

| Inside | What |
|---|---|
| `db/panel.db` | the database: every pass, capture and its numbers (copied safely while in use) |
| `config/settings.local.yml` | your answers to the setup questions |
| `config/annotation/` | the label settings and logo |
| `images/…` | the pictures, thumbnails, daily maps and time-lapses of the last `backup_images_days` days, and the station photo |

The newest `backup_keep` stay; older ones are deleted. A failed backup (stick not mounted, full,
read-only) is in the Live log, on the Home tab and, with `discord_alerts`, in Discord.
`scripts/backup.sh status` shows the last result.

## Restoring

On the same Pi after a problem, or on a fresh install on a new SD card:

```bash
cd ~/raspberry-downlink
./scripts/restore.sh /media/usb/raspberry-downlink-mypi-20261206-0247.tar.gz
./install_and_upgrade.sh
```

`restore.sh` shows what the backup holds and asks before changing anything (`-y` skips the
question). It waits while a pass is recording, keeps the current database and settings as
`*.before-restore-<date>`, puts the backup's in their place and adds its pictures (pictures already
there are left as they are). The install then applies the settings and brings an older database up
to date. `--no-images` and `--no-settings` leave those out.

Pictures older than `backup_images_days` are not in the backup: their captures stay listed but
without images. Raise `backup_images_days` if you want more, as far as the stick has room.
