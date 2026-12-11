# Web panel screenshots

Sample screenshots of every view, with sample passes and real METEOR-M2 imagery decoded by SatDump
from the verification tool's test recording. They are made by `scripts/dev/make_screenshots.sh`
(dev machine), so they can be refreshed after a change to the web panel.

## Home

The start page (v2.15.0): the station's status, the next pass with a countdown and the ones after it,
the best pass of the day, the newest pictures and daily maps, today's results, sun and moon, notes,
and the space weather when it is switched on.

![Home](assets/screenshots/home.jpg)

<img src="assets/screenshots/home-phone.jpg" alt="Home on a phone" width="390">

## Passes

The station bar, the next-pass card (here while a pass is being recorded) and today's passes.
Tapping a pass opens it on the Satellites tab. Dark and light mode follow the device unless chosen with the button.

![Passes, dark](assets/screenshots/passes-dark.jpg)

![Passes, light](assets/screenshots/passes-light.jpg)

The bar under the menu switches the whole site between the **weather** satellites (the Meteors)
and the **amateur** ones (the ISS and the other amateur satellites, when the station records them):
Passes, Captures, Satellites and About then show only that half. The choice is remembered.

![Passes, amateur satellites](assets/screenshots/passes-amateur.jpg)

Today is open; the other days are folded to one line with their passes per satellite and the best
elevation. Times are local, as the note above the list says.

![Passes by day](assets/screenshots/passes-days.jpg)

The language menu in the top bar (English, German, French, Italian, Spanish, Greek, Chinese, Hindi, Arabic):

![Language menu](assets/screenshots/language-menu.jpg)

In Greek:

![Passes in Greek](assets/screenshots/passes-greek.jpg)

On a phone:

<img src="assets/screenshots/passes-phone.jpg" alt="Passes on a phone" width="390">

While a pass is being recorded, a live decode panel appears under the next-pass card: SatDump's
spectrum and waterfall, the SNR, the Viterbi and frame-sync locks, the BER, the Reed-Solomon
corrections and the frequency offset, updated every second. The constellation is estimated from
the SNR, because SatDump 1.2.3 does not share its real one. Once frames are coming in, a
**live picture** of what has been decoded so far appears too, updated about every 45 seconds
(`live_preview`). (Taken with sample data: a locked pass and the picture of an earlier one.)

![Live decode panel](assets/screenshots/live-decode.jpg)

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

The About tab, in four tabs: **Station** (the station's software: installed version, the daily
update check's result and the command to update when a new version is out, and the credits),
**Meteor-M** (the two satellites this station receives, a timeline of every launch and plan, the
LRPT signal and the instruments), **ISS** as an extra (its orbit, amateur radio frequencies and the
year's ARISS SSTV events) and **Sources** (where the facts come from).

![About tab](assets/screenshots/meteor.jpg)

## ISS APRS

Between ARISS SSTV events the ISS extra records the ISS's APRS digipeater (437.825 MHz). Each pass
gets a page with a map of the stations heard and the ISS's track, the list of stations and the
packets as received; while a pass is recorded, the stations also show up live on the Satellites map.

![An ISS APRS pass](assets/screenshots/iss-aprs.jpg)

## Captures

Captures grouped by day:

![Captures](assets/screenshots/captures.jpg)

The amateur half: a month's overview of the ISS and other amateur satellite passes, then the passes by day.

![Captures, amateur satellites](assets/screenshots/captures-amateur.jpg)

One capture: the pass details, a download link for its recording, every image SatDump made, the
spectrogram, the elevation/azimuth graph and the sky track.

![One capture](assets/screenshots/capture.jpg)

Clicking an image opens the viewer (zoom, pan, previous/next):

![Image viewer](assets/screenshots/image-viewer.jpg)

## Daily map

Each day's day and night maps and its time-lapse, newest day open, older days folded with a
summary and thumbnails.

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

**Reception**: the frequency correction, the gain that decodes best, where across the sky the
signal is lost, the self-test and the gain sweep ([gain](gain.md)).

![Admin, reception](assets/screenshots/admin-reception.jpg)
