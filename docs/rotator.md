# Antenna rotator

Raspberry-SatWX and Raspberry-Downlink can point an antenna on a rotator at every pass: it turns
to where the satellite rises a little before the pass starts, follows it across the sky, and
parks afterwards. One rotator can be shared by both projects, on one computer or on two.

Any rotator that [Hamlib](https://hamlib.github.io/)'s `rotctld` drives works: SPID Rot1Prog /
Rot2Prog / MD-01, a Yaesu G-5500 or G-450 with a GS-232 controller or a K3NG one in GS-232 mode,
and many more (`rotctl -l` lists them). The projects talk to `rotctld` over the network, so the
rotator can be plugged into either computer.

## Set it up

1. **On the computer the rotator is plugged into**, in Admin > Settings, *Antenna rotator*:
   - *Rotator plugged in here*: its Hamlib model number from `rotctl -l` (for example 603 for a
     Yaesu GS-232B, 901 for a SPID Rot2Prog, 903 for a SPID MD-01, 1 for Hamlib's dummy rotator to try it out).
   - *Serial port* and *Serial speed*: where its controller is plugged in. A name from
     `/dev/serial/by-id/` keeps working after the USB cable is moved.
   - Run `./install_and_upgrade.sh`: it installs Hamlib and starts `rotctld` as the service
     `ground-station-rotctld` (port 4533), one for both projects.
2. **In each project that should use it**:
   - *Point the antenna*: on.
   - *Satellites that use it*: empty for every satellite, or a list such as `SO-50 AO-123`
     (in Raspberry-SatWX a dash stands for the space in a name: `METEOR-M2-3`). The other
     satellites record as usual without turning the antenna.
   - *rotctld address*: `127.0.0.1` on the computer the rotator is plugged into, else that
     computer's address on your home network.
   - *Raspberry-SatWX* or *Raspberry-Downlink* (the other project's web panel): its address, for
     example `http://192.168.1.20` or, on the same computer, `http://127.0.0.1:8080`. Set it in
     both projects when both use the rotator.
3. Open **Admin > Rotator**, click the sky and press **Point** to check that it turns the right
   way. If its north is off, set *Azimuth correction*.

`rotctld` listens on the home network, without a password, so that the other computer can
reach it: don't forward its port (4533) at the router.

## What it does before, during and after a pass

- Each scheduled pass of a satellite that uses the rotator gets a second job, *Point early by* seconds (60) before it starts. It
  reads which passes compete for the rotator (below), turns to the rise point and then sends the
  satellite's position every second, whenever it has moved more than *Move every* degrees (2).
- **Crossing the rotator's stop.** A pass that crosses the point where the rotator cannot turn
  further (usually north) is followed without a swing when the rotator has overlap (*Azimuth from*
  below 0 or *Azimuth to* above 360, for example -180 to 540), or, with *Elevation up to* 180, by
  tipping over the top. Otherwise it swings round once where the pass crosses the stop.
- **Afterwards** it parks at *Park position* ("0 0", or "0 90" to point up), unless this
  project's next pass for the rotator starts within five minutes: then it stays, and turns to that
  pass's rise point. *Point early by* 120 gives a slow rotator two minutes.
- **Stop** in Admin > Rotator stops it at once and ends the pass it follows; the recording goes on.

## Sharing it

Each web panel lists the passes that use the rotator in the next 36 hours at `/rotator/plan`; a
satellite left off *Satellites that use it* never takes the rotator from another one. Before a pass, the
station reads the other project's list and its own, and follows the pass only if it beats every
pass it overlaps (from the early pointing to 30 seconds after the end):

1. the higher maximum elevation wins,
2. then the earlier start,
3. then the project, then the satellite's name.

Both stations work it out from the same two lists, so they always agree, without talking to
each other during a pass. Within one project the same rule picks between two satellites at once
(Raspberry-Downlink can record two). A pass that loses still records, with the antenna wherever
the winner points it. If the other project's web panel cannot be reached, the station goes ahead.

Admin > Rotator lists the coming passes of both projects and which ones it will follow, or why not. During
a pass the Passes page shows a small sky with the pass, the satellite and where the antenna
points.

## Commands

```bash
scripts/rotator.sh status          # where it points, what it is doing (JSON)
scripts/rotator.sh goto 180 45     # point by hand (refused while it follows a pass)
scripts/rotator.sh park
scripts/rotator.sh stop
scripts/rotator.sh plan            # the coming passes of both projects and which get it
```

The tracker writes to the project's log (the Live log) and its state to `live/rotator.json`.
