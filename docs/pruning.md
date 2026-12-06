## When the disk fills up (automatic)

Since v2.17.0, `scripts/prune_scripts/prune_disk.sh` runs every hour (no cron job to add): when the
disk with the pictures is fuller than `prune_disk_percent` (default 90; 0 = never), it deletes the
oldest captures with all their files, ten at a time, until it is under the limit again. The last
24 hours are never touched; if deleting everything older is still not enough, it removes old
recordings too, and the Discord alert / Home tab warning for a full disk tells you. Each run is in
the Live log; `prune_disk.sh status` shows how full the disk is.

## By age or count (cron)

There is an ability to "prune" images to maintain space on your Raspberry Pi. This can be done one of 2 ways, detailed below.
In either case, to adjust the configurations for these, update the respective parameter in the `config/settings.yml`
file and re-run the `install_and_upgrade.sh` script to propagate your settings *BEFORE* creating the cron jobs.

**NOTE**: Both of these prune scripts delete the associated files and database records for the captures that are in scope.
Make sure this is what you want as once the script has run and the captures are deleted, they will not be recoverable.

They delete each pruned capture's own files (its pictures and thumbnails in its folder under
`/srv/images/meteor/…` or `/srv/images/amateur/…`, see [folders](folders.md)) and then any folder
left empty. `prune_oldest.sh` picks the captures with the oldest pass times (before v2.8.0 it could
delete the newest pictures instead). `prune_older_than.sh` also removes daily maps, amateur daily
maps and time-lapses older than the limit.

## Prune Oldest n Captures

This script, named `scripts/prune_scripts/prune_oldest.sh`, is used to prune the oldest `n` number of captures, where `n` is
configured as the `delete_oldest_n` parameter in `config/settings.yml`. This is an example of a cron job that is
configured to run nightly at midnight using this script:

```bash
# prune oldest n captures
cat <(crontab -l) <(echo "1 0 * * * ~/raspberry-downlink/scripts/prune_scripts/prune_oldest.sh") | crontab -
```

## Prune Captures Older Than n Days

This script, named `scripts/prune_scripts/prune_older_than.sh`, is used to prune all captures older than `n` days old, where
`n` is configured as the `delete_older_than_n` parameter in `config/settings.yml`. This is an example of a cron job
that is configured to run nightly at midnight using this script:

```bash
# prune captures older than n days
cat <(crontab -l) <(echo "1 0 * * * ~/raspberry-downlink/scripts/prune_scripts/prune_older_than.sh") | crontab -
```
