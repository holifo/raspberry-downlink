# Finding local interference

Switching power supplies, LED lamps, chargers, solar inverters and long USB or network cables near the antenna put steady
signals on the bands, often a whole row of them at equal distances. One that falls into a satellite's
channel covers it: the pass is recorded, but weak packets and pictures don't decode.

## The warning

After every pass the station looks for steady signals inside the channels it recorded. A satellite's own signal moves
with its Doppler shift and comes and goes, so it doesn't count. When the middle value of a frequency's last three passes
(at least two) is 15 dB over the noise or more, the **Home page** says which frequency and which
satellites it covers. The warning goes by itself when the next passes are clean. The log has a line for each pass too.

## The meter

Open **Admin > Interference** on your phone.

1. Tap **2 m** or **70 cm**. The station listens with that band's own receiver and antenna.
2. The big number is the strength of the steady signals over the whole band, in dB over the noise, once a second. About 1
   is clean. Tick **Sound** to hear it: a high tone is strong, a low one is clean, so you don't need to look.
3. Unplug one thing and wait three seconds. If the number doesn't change, go on with the next one. A whole room at once, at
   the fuse box, is quicker to start with. Don't switch off the station itself or your router.
4. When the number falls, you have found it. Another power supply, a clip-on ferrite on its cable
   or a few metres more between it and the antenna usually solves it.

Below the number are the last two minutes, the band as it is now, and the steady signal inside each
satellite's channel, next to what its last passes saw. "Noise itself" shows when a thing raises the whole floor instead of making single lines.

The station's own computer, its power supply and its USB cables can be the source as well. Then the number doesn't fall
whatever you unplug: try another power supply for it, and ferrites on the USB cables.

The meter stops after 15 minutes, and always a minute before the next pass on that receiver. It can't start while
a pass is being recorded with it. A receiver shared with Raspberry-SatWX or Raspberry-AeroLink is borrowed: a
Meteor pass comes first, and AeroLink goes on afterwards.

In a terminal: `echo '{"band": "2m"}' | ~/raspberry-downlink/scripts/noise_meter.sh start`, and
`~/raspberry-downlink/scripts/noise_meter.sh stop`.
