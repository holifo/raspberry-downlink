If you're running into issues, there are some steps you can follow to troubleshoot. Worst case, run the support
script, `~/raspberry-downlink/support.sh`, and paste its output (also saved to `support.log`) into a
[GitHub issue](https://github.com/holifo/raspberry-downlink/issues). The station's own guide has a
[troubleshooting table](USER_GUIDE.md#troubleshooting) for the common cases, including Discord posts.

# Log Output

Everything the station does is in `/var/log/raspberry-downlink/output.log`: open **Live log** in the web panel
(an Admin tab), or run `tail -f /var/log/raspberry-downlink/output.log`. What a pass's job prints besides also goes
to your user's mailbox on the Pi (`mail` reads it), unless `disable_at_mail` is on.

# USB Access Permission

If the log or the job mail shows a message like the following, it likely means
the udev rules put in place by the installer are not active (likely because you have not activated them or, more
specifically, rebooted your Pi after the initial installation). An error will look similar to the following:

```bash
Using device 0: Generic RTL2832U OEM
usb_open error -3
Please fix the device permissions, e.g. by installing the udev rules file rtl-sdr.rules
Failed to open rtlsdr device #0.
```

If you see the above, the best way to handle this is to reboot your Pi so the udev rules put in place by the installer
are activated and any other items requiring the reboot are sufficiently "kicked" for the next pass.

# Reception

The first thing to test is reception, which will validate that the antenna, reception line, reception hardware, and
software are all working correctly. There is a [scripts/testing/test_reception.sh](../scripts/testing/test_reception.sh)
script that can be used to perform broadcast FM capture, allowing for tuning and adjustments. To use this, SSH to your
Raspberry Pi and perform the following:

```bash
cd $HOME/raspberry-downlink/

# specify a frequency to use with the script
./scripts/testing/test_reception.sh 90.3
```

Then, open another terminal either on the Raspberry Pi or on another device that can reach the Pi (on the network)
and perform the following:

```bash
# replace <raspberry_pi_ip> with the IP of your Raspberry Pi
ncat <raspberry_pi_ip> 8073 | play -t mp3 -
```

The frequency used for the `test_reception.sh` script should be heard and can be used for tuning. If you're not hearing
anything, it's possible one of several things is wrong such as driver installation, USB configuration, etc. and a Google
search is likely your next best bet.


If you just want to hear from the pi itself you can plug in headphones to the pi and enter:

```rtl_fm -f 97.3e6 -M wbfm -s 200000 -r 48000 - | aplay -r 48000 -f S16_LE```

Replace 97.3 with a strong local FM station. If you have an FM trap or LNA you may need to remove them from the antenna feed.

# Noise level and interference sources

To find what disturbs a band, use the live meter under **Admin > Interference** ([how](interference.md)).

If you experience strange interference patterns or otherwise a bad reception, it may come from strong FM radio stations,
PC switch-mode power supplies, or nearly anything else. **Admin > Band scan** looks at a band for 2 to 60 minutes with
`rtl_power` and draws a waterfall and an average/peak spectrum with the strongest signals named, on 2 m,
70 cm, the whole VHF range, FM broadcast or a range you set ([how](band_scan.md)). It never runs over a scheduled pass:
a pass that starts stops it, and the partial scan is still drawn.

Thin vertical lines at even distances (every 30 or 60 kHz, for example), on every pass and always at the same
frequencies, come from a switching power supply nearby, not from a satellite. To find it, watch the live spectrum during a
pass, or repeat a short band scan, and unplug one thing at a time: chargers, LED lamps, the router, a monitor, solar
equipment, the station's own power supply. Ferrite rings on the cables and more distance to the antenna help. Since v1.21.0 the station
takes such lines out of the APRS channels; its log then says "steady lines (local interference) taken out".

# Schedule

This project uses [crontab](https://crontab.guru/) to schedule pass collections. To view the schedule of the scheduler,
run `crontab -l`, which will show the frequency of scheduling using the `schedule.sh` script (at 00:01 each
day, and after a boot). This script also downloads the orbits from the internet and creates
[at](https://linux.die.net/man/1/at) jobs for each pass of the next `days_to_schedule_passes` days (7).

If the last day is missing, the Pi may have started with an old time: it has no clock battery. Since v1.17.0 the
station waits after a boot for the time from the network. `timedatectl` shows whether the clock is synchronised, and
`./scripts/schedule.sh` schedules what is missing.

To view the jobs created for each of the passes, execute the `atq` command. This will list all of the jobs and their
respective job ID. You can get specific details about the job (such as the command being executed) by running
`at -c <job_id>`, where `<job_id>` is the ID of the job from the `atq` command you wish to inspect. The time listed is the
start time of the pass.

`atrm <job_id>` will remove a pass.

# Setting Gain

**Admin > Reception > Run the gain sweep** measures each RTL-SDR and suggests its gain; **Use these gains** saves it
(`sdr_gains`, for example `70cm=30 2m=max`). A satellite can have its own in `sat_gains`. A fixed gain is better than
the automatic one, which follows the strongest signal in the band. All of it is in [gain](gain.md).

# Setting PPM

The station learns each RTL-SDR's frequency correction from the passes it records (`auto_ppm`,
see the [user guide](USER_GUIDE.md#frequency-correction)); Admin > Reception > Frequency shows it.
To fix it yourself, measure it with a known signal and put it in `sdr_ppm` (`70cm=-5`, or the
dongle's serial `00000002=-5`). `rtl_test -p` measures the sample rate, which on these dongles is
only a rough guide to the tuning error.

# Pictures and recordings

Pictures are stored in `/srv/images`, one folder per satellite and day (`amateur/<SAT>/<date>/`,
thumbnails the same under `thumb/`), and recordings in `/srv/audio/amateur/<SAT>/` ([folders](folders.md)).
nginx serves them to the web panel. The weather satellites' are Raspberry-SatWX's
([two projects](two_projects.md)).

# Images Not Showing for Captures

If you are missing images for captures you are fairly certain should have produced images (high elevation, for example),
it's possible you may be running into an issue where some versions of `rtl_fm` do not have a Bias-Tee option (`-T`) when
attempting to enable Bias-Tee. This framework specifically installs a version of `rtl_fm` that is compatible with the
Bias-Tee option, but if you are using another distribution that has the binary pre-installed and/or install another version
yourself, it's possible this may be causing the recording to crash when attempting to use the `-T` option if it's not
available in the version being used. To check if your `rtl_fm` version supports the Bias-Tee option, you can run the command
`rtl_fm -h`. This command will display all available flags for your version, which should indicate a `-T` option available if
supported.

It's recommended you use the binary installed with this framework. However, if you must install or use another version and
the version does not support enabling Bias-Tee, there are ways to force Bias-Tee to be on through the SDR drivers for some
SDR devices (see your device official documentation).

# Logs and settings files

Below are some useful commands in a more summary fashion:

* Edit the main configuration file: `nano $HOME/raspberry-downlink/config/settings.yml`
* View the generated configuration (do not edit this one): `less ~/.raspberry-downlink.conf`
* Read the main log file: `less /var/log/raspberry-downlink/output.log`
* List the scheduled passes: `atq`
* Cancel a pass: `atrm <job_id>`
* Location of the tmp directory: `~/raspberry-downlink/tmp/`
* Location of the recordings: the ISS and amateur satellites (`.wav`) in `/srv/audio/amateur/<SAT>`
* Location of the database: `~/raspberry-downlink/db/panel.db`
* Location of the images: `/srv/images` (by satellite and day; see [folders](folders.md))

# Webpanel Expired Certificate

If you have enabled TLS for your webpanel (with `tls_auto` the certificate renews itself; see [HTTPS](tls_webserver.md)) and when visiting your webpanel the browser blocks you due to an expired certificate,
simply re-run the `install_and_upgrade.sh` script. This script has the ability to detect expired certificates (or expiring
within the next 24 hours) and will automatically remediate the problem by creating new certificates and installing them
appropriately. After running this script, you should be able to resume accessing the webpanel, but you will also likely need
to follow the instructions in the [TLS Webserver](tls_webserver.md) document regarding bypassing self-signed blocks in certain
browsers the very first time you access the webpanel since the certificate will be brand new to the browser.

# nginx Debugging Shortcuts

* Access log: `/var/log/nginx/access.log`
* Error log: `/var/log/nginx/error.log`
* PHP is 8.2 on Bookworm and 8.4 on Trixie: use that number below
* FPM log: `/var/log/php8.2-fpm.log`
* Check for PHP-FPM: `sudo ps aux | grep 'php'`
* Check if the FPM service is installed: `sudo systemctl list-unit-files | grep fpm`
* Check if the FPM service is running: `sudo systemctl is-active php8.2-fpm.service`
* Restart FPM service: `sudo systemctl restart php8.2-fpm.service`
* Detailed check on the service: `systemctl status nginx`
* Start service: `sudo systemctl start nginx`
* Check syntax `sudo nginx -t`
* Restart service: `sudo systemctl restart nginx`
* Filter error logs: `tail -f /var/log/nginx/error.log`
* Check if nginx is binding to the ports: `sudo ss -ltnp | grep nginx`
