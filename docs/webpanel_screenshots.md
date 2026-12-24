# Web panel screenshots

Sample screenshots of every view, with sample passes. They are made by `scripts/dev/make_screenshots.sh`
(dev machine), so they can be refreshed after a change to the web panel.

## Home

The start page (v2.15.0): the station's status, the next pass with a countdown and the ones after it,
the best pass of the day, the newest pictures and the day's map, today's results, sun and moon, notes,
and the space weather when it is switched on.

![Home](assets/screenshots/home.jpg)

<img src="assets/screenshots/home-phone.jpg" alt="Home on a phone" width="390">

## Passes

The station bar, the next-pass card (here while a pass is being recorded) and today's passes.
Tapping a finished pass opens its capture, any other one the Satellites tab. Dark and light mode follow the device unless chosen with the button.

![Passes, dark](assets/screenshots/passes-dark.jpg)

![Passes, light](assets/screenshots/passes-light.jpg)

Today is open; the other days are folded to one line with their passes per satellite and the best
elevation. Times are local, as the note above the list says.

![Passes by day](assets/screenshots/passes-days.jpg)

The same passes as a timeline: each day a 24-hour strip with night and day shaded, every pass a bar at
its time, as tall as its highest elevation, in its satellite's colour:

![Passes, timeline](assets/screenshots/passes-timeline.jpg)

The language menu in the top bar (English, German, French, Italian, Spanish, Greek, Chinese, Hindi, Arabic):

![Language menu](assets/screenshots/language-menu.jpg)

In Greek:

![Passes in Greek](assets/screenshots/passes-greek.jpg)

On a phone:

<img src="assets/screenshots/passes-phone.jpg" alt="Passes on a phone" width="390">

While a pass is being recorded, a live panel appears under the next-pass card: the whole band
and the satellite's channel with the expected Doppler, the signal level, the APRS stations as they
come in (or the SSTV picture being received) and a live map; a pass recorded on both bands
shows the other band too. (Taken with sample data.)

![Live ISS pass](assets/screenshots/live-iss.jpg)

## Satellites

The live ground-track map fills the window. Beside it are the selected satellite's details
(position, look angles from the station, next pass, orbit) and the coming passes. Tapping a pass
draws its track with the AOS and LOS times and selects its satellite.

![Satellites tab](assets/screenshots/satellites.jpg)

The map in full screen:

![Map in full screen](assets/screenshots/map-fullscreen.jpg)

On a phone the details and the list sit under the map:

<img src="assets/screenshots/satellites-phone.jpg" alt="Satellites tab on a phone" width="390">

## About

The About tab, in tabs: **Station** (the station's software: installed version, the daily update
check's result and the command to update when a new version is out, and the credits), **ISS** (its
orbit, amateur radio frequencies and the year's ARISS SSTV events), **Antennas**, **Changes** and
**Sources** (where the facts come from).

![About tab, ISS](assets/screenshots/about-iss.jpg)

The Antennas tab: the calculated antenna as a 3D model with its radiation pattern around it, the
cut list and the hardware to buy. A Feed view shows the coax connection at true size.

![About tab, Antennas](assets/screenshots/about-antennas.jpg)

## ISS APRS

Every ISS pass records its APRS digipeater (437.825 MHz, and 145.825 MHz with a 2 m RTL-SDR). A pass
with packets gets a page with a map of the stations heard and the ISS's track, the list of stations and the
packets as received; while a pass is recorded, the stations also show up live on the Satellites map.

![An ISS APRS pass](assets/screenshots/iss-aprs.jpg)

## Captures

A month's overview of the passes, each satellite in its own colour, then the passes by day with a filter
per satellite and kind:

![Captures](assets/screenshots/captures.jpg)

One capture: the pass details, a download link for its recording, its SSTV pictures, the
spectrograms, the elevation/azimuth graph and the sky track.

![One capture](assets/screenshots/capture.jpg)

Clicking an image opens the viewer (zoom, pan, previous/next):

![Image viewer](assets/screenshots/image-viewer.jpg)

## Statistics

Each satellite's passes, how many gave something and what, over 7, 30 or 90 days, and the pictures your
viewers liked most:

![Statistics](assets/screenshots/statistics.jpg)

## Daily map

A live map of the day's passes around the station. Today the satellites move along their tracks
while in range and the pass in progress is picked by itself; the arrows, the date box and the strip
of days go back to earlier days. Here yesterday's ISS APRS pass is picked: its track, the stations
heard and its result, with the day's other passes in the list.

![Daily map](assets/screenshots/daily.jpg)

## Live log

System dashboard and the station log at `/log`, an Admin tab behind the sign-in (`live_log_public`
opens it to everyone). The sample machine has no RTL-SDR and no temperature sensor.

![Live log](assets/screenshots/live-log.jpg)

![Live log, light](assets/screenshots/live-log-light.jpg)

## Admin

At `/admin/passes` and the tabs beside it, behind the admin sign-in.

![Admin, passes](assets/screenshots/admin-passes.jpg)

![Admin, captures](assets/screenshots/admin-captures.jpg)

**Settings**: every setting of the station, one tab per section; a dot marks a tab with unsaved
changes, and "Find a setting" searches them all ([how](admin_settings.md)).

![Admin, settings](assets/screenshots/admin-settings.jpg)

**Reception**: the self-test of each RTL-SDR and the gain sweep ([gain](gain.md)), with the frequency
checks and the recordings that ended early.

![Admin, reception](assets/screenshots/admin-reception.jpg)

**Rotator** (when one is set up): where the antenna points, a sky to click, and the coming passes with
the ones it will follow ([antenna rotator](rotator.md)).

![Admin, rotator](assets/screenshots/admin-rotator.jpg)
