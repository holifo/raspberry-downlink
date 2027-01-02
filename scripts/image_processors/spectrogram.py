#!/usr/bin/env python3
#
# Purpose: draw the spectrogram (waterfall) of an amateur satellite pass recorded by iq_fm.py.
#
# Usage:
#   spectrogram.py render-iq <data.npz> <out.png> <sat_name> <tle_file> <lat> <lon> <min_elev> [mode
#                            [MHZ=NAME[=IQ.cs16]]...]
#
# "render-iq" draws a pass recorded whole-band by iq_fm.py (receive_sat.sh): the
# whole band the dongle saw (2.38 MHz), the satellite's frequency with its expected Doppler track
# from the TLE, and below it the level near that frequency with the elevation; next to the card,
# -spectrogram-full.jpg (the band at full resolution) and -spectrogram-channel.jpg (the channel with
# the Doppler shift taken out), and -spectrogram-ch-<MHz>.jpg for each other channel named (v1.27.0: the
# ISS's SSTV on 437.550 was nowhere to be seen beside its APRS on 437.825), with the signals
# signal_find.py found in them framed. doppler() and full_waterfall() are used by the receive scripts and
# the band scan too.

import datetime
import sys

import numpy as np
import os as _os
sys.path.insert(0, _os.path.dirname(_os.path.abspath(__file__)))
import sat_colours  # noqa: E402

BG, PANEL, GRID, TEXT, DIM, FAINT = '#0a1220', '#07101c', '#1c2d44', '#dbe4ee', '#8fa3b8', '#5d7390'
LOCK = '#5fd38a'

CMAP_STOPS = ['#07101c', '#14284a', '#1f5a8a', '#2fa0a0', '#f2d06b', '#fff6d8']


def colour_lut():
  """256 RGB colours of the waterfall palette (the same as the cards')."""
  stops = np.array([[int(c[i:i + 2], 16) for i in (1, 3, 5)] for c in CMAP_STOPS], dtype=float)
  x = np.linspace(0, 1, 256) * (len(stops) - 1)
  i = np.minimum(x.astype(int), len(stops) - 2)
  f = (x - i)[:, None]
  return (stops[i] * (1 - f) + stops[i + 1] * f).astype(np.uint8)


def pool_cols(a, cols):
  """Max-pool the columns of a down to about `cols`, so a narrow signal survives on a card."""
  k = max(1, a.shape[1] // cols)
  n = a.shape[1] // k * k
  return a[:, :n].reshape(a.shape[0], -1, k).max(axis=2) if k > 1 else a


def full_name(out_file, what):
  """<base>-spectrogram.png -> <base>-spectrogram-<what>.jpg"""
  return (out_file[:-4] if out_file.lower().endswith(('.png', '.jpg')) else out_file) + '-' + what + '.jpg'


def nice_step(span, want):
  """A round tick step (1, 2 or 5 x 10^n) giving about `want` ticks over span."""
  raw = span / max(want, 1)
  p = 10 ** np.floor(np.log10(raw))
  for m in (1, 2, 5, 10):
    if m * p >= raw:
      return m * p
  return 10 * p


def full_waterfall(data, x_vals, x_label, x_fmt, times, out_file, title, colour, marks=(), xscale=1, spans=()):
  """The waterfall at full resolution: one pixel per frequency point (xscale pixels with
  xscale > 1), one pixel row per spectrum row, newest at the bottom; frequency ticks on top,
  local times on the left, a title line. Written with Pillow (fast at 8192 points wide).
  data: rows x points in dB (NaN = no data, drawn as the background). marks: (x value, label).
  spans: (time from, time to, x from, x to, label) of a signal found: a frame and its label."""
  from PIL import Image, ImageDraw, ImageFont
  data = np.asarray(data, dtype=np.float32)
  ok = np.isfinite(data)
  lo, hi = (np.percentile(data[ok], 5), np.percentile(data[ok], 99.8)) if ok.any() else (0, 1)
  idx = np.clip((np.nan_to_num(data, nan=lo) - lo) / max(hi - lo, 1e-6) * 255, 0, 255).astype(np.uint8)
  rgb = colour_lut()[idx]
  rgb[~ok] = (7, 16, 28)
  if xscale > 1:
    rgb = np.repeat(rgb, xscale, axis=1)
  h, w = rgb.shape[:2]
  try:
    font = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', 15)
    bold = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 22)
  except OSError:
    font = bold = ImageFont.load_default()
  left, top, pad = 70, 110, 14
  img = Image.new('RGB', (w + left + pad, h + top + pad), BG)
  img.paste(Image.fromarray(rgb), (left, top))
  dr = ImageDraw.Draw(img)
  dr.text((left, 10), title, fill=colour, font=bold)
  dr.text((left, 40), x_label, fill=DIM, font=font)
  # frequency ticks
  x0, x1 = float(x_vals[0]), float(x_vals[-1])
  step = nice_step(x1 - x0, max(4, w // 180))
  v = np.ceil(x0 / step) * step
  while v <= x1:
    px = left + (v - x0) / (x1 - x0) * (w - 1)
    dr.line([(px, top - 8), (px, top - 1)], fill=DIM, width=1)
    lab = x_fmt(v)
    tw = dr.textlength(lab, font=font)
    dr.text((px - tw / 2, top - 28), lab, fill=TEXT, font=font)
    v += step
  ends = [0, 0]                       # two label rows: a label that would overlap goes on the other
  for xv, lab in sorted(marks):
    if x0 <= xv <= x1:
      px = left + (xv - x0) / (x1 - x0) * (w - 1)
      for y in range(top, top + h, 12):
        dr.line([(px, y), (px, min(y + 5, top + h))], fill=FAINT, width=1)
      if lab:
        tw = dr.textlength(lab, font=font)
        lx = min(px + 4, left + w - tw)
        row = 0 if lx >= ends[0] + 6 else (1 if lx >= ends[1] + 6 else 0)
        dr.text((lx, top - 50 - 20 * row), lab, fill=colour, font=font)
        ends[row] = lx + tw
  # time ticks: every minute (every 2 or 5 on long images)
  if len(times) > 1:
    t0, t1 = float(times[0]), float(times[-1])
    per = max(1, int(nice_step((t1 - t0) / 60, max(3, h // 120))))
    m = (int(t0 // 60) + 1) * 60
    while m <= t1:
      if (m // 60) % per == 0:
        py = top + (m - t0) / (t1 - t0) * (h - 1)
        dr.line([(left - 8, py), (left - 1, py)], fill=DIM, width=1)
        lab = datetime.datetime.fromtimestamp(m).astimezone().strftime('%H:%M')
        dr.text((6, py - 9), lab, fill=TEXT, font=font)
      m += 60
  for ta, tb, xa, xb, lab in spans:             # a signal found: corners round it, and its label under it
    if len(times) < 2:
      break
    py = [top + (min(max(v, times[0]), times[-1]) - times[0]) / (times[-1] - times[0]) * (h - 1) for v in (ta, tb)]
    px = [min(max(left + (v - x0) / (x1 - x0) * (w - 1), left + 2), left + w - 3) for v in (xa, xb)]
    for x, sx in ((px[0], 1), (px[1], -1)):
      for y, sy in ((py[0] - 4, 1), (py[1] + 4, -1)):
        dr.line([(x + 26 * sx, y), (x, y), (x, y + 26 * sy)], fill=TEXT, width=3)
    tw = dr.textlength(lab, font=font)
    lx = min(max((px[0] + px[1]) / 2 - tw / 2, left + 4), left + w - tw - 4)
    ly = py[1] + 12 if py[1] + 36 < top + h else py[0] - 34
    dr.rectangle([lx - 5, ly - 2, lx + tw + 5, ly + 20], fill=BG)
    dr.text((lx, ly), lab, fill=TEXT, font=font)
  img.save(out_file, quality=88, optimize=True)
  return img.size


def elevation(tle_file, sat_name, lat, lon, times):
  try:
    import ephem
    lines = [l.strip() for l in open(tle_file) if l.strip()]
    i = lines.index(sat_name)
    sat = ephem.readtle(lines[i], lines[i + 1], lines[i + 2])
    gs = ephem.Observer()
    gs.lat, gs.lon, gs.elevation = str(lat), str(lon), 0
    out = []
    for t in times:
      gs.date = ephem.Date(datetime.datetime.fromtimestamp(t, datetime.timezone.utc).replace(tzinfo=None))
      sat.compute(gs)
      out.append(np.degrees(float(sat.alt)))
    return np.array(out)
  except Exception:
    return None


def doppler(tle_file, sat_name, lat, lon, times, freq_hz):
  """Expected Doppler shift (Hz) of freq_hz for each time, from the TLE (None when unknown)."""
  try:
    import ephem
    lines = [l.strip() for l in open(tle_file) if l.strip()]
    i = lines.index(sat_name)
    sat = ephem.readtle(lines[i], lines[i + 1], lines[i + 2])
    gs = ephem.Observer()
    gs.lat, gs.lon, gs.elevation = str(lat), str(lon), 0
    out = []
    for t in times:
      gs.date = ephem.Date(datetime.datetime.fromtimestamp(t, datetime.timezone.utc).replace(tzinfo=None))
      sat.compute(gs)
      out.append(-float(sat.range_velocity) / 299792458.0 * freq_hz)
    return np.array(out)
  except Exception:
    return None


def render_iq(data_file, out_file, sat_name, tle_file, lat, lon, min_elev, mode='', channels=()):
  import matplotlib
  matplotlib.use('Agg')
  import matplotlib.pyplot as plt
  import matplotlib.dates as mdates
  from matplotlib.colors import LinearSegmentedColormap
  from matplotlib.patches import FancyBboxPatch

  plt.rcParams.update({'font.family': 'DejaVu Sans', 'font.size': 9, 'text.color': TEXT,
                       'axes.labelcolor': DIM, 'xtick.color': DIM, 'ytick.color': DIM})
  d = np.load(data_file)
  t, fft = d['t'], d['fft'].astype(np.float32)
  rate, center, target = float(d['rate']), float(d['center_hz']), float(d['target_hz'])
  nbin = fft.shape[1]
  f_mhz = (center + (np.arange(nbin) - nbin / 2) * rate / nbin) / 1e6
  # the dongle's DC spike in the middle (a few points wide at 8192): take its neighbours' level
  mid, w = nbin // 2, max(1, nbin // 2048)
  for k in range(mid - w, mid + w + 1):
    fft[:, k] = (fft[:, mid - w - 1] + fft[:, mid + w + 1]) / 2
  lo, hi = np.percentile(fft, 5), np.percentile(fft, 99.8)
  colour = sat_colours.colour(sat_name)

  local = [datetime.datetime.fromtimestamp(x).astimezone() for x in t]
  start, end = local[0], local[-1]
  tz = start.tzinfo
  dop = doppler(tle_file, sat_name, lat, lon, t, target)
  el = elevation(tle_file, sat_name, lat, lon, t)

  # level near the ISS frequency (its Doppler track +/-12 kHz) above the band's median
  floor = np.median(fft, axis=1)
  track = target + (dop if dop is not None else np.zeros(len(t)))
  level = []
  for i, f in enumerate(track):
    k = np.abs(f_mhz * 1e6 - f) <= 12e3
    level.append(float(fft[i, k].max() - floor[i]) if k.any() else 0.0)
  level = np.array(level)

  # full resolution: the whole band, and the ISS channel with the Doppler shift taken out
  label = '{}  ·  {}{}'.format(sat_name, start.strftime('%d/%m/%Y %H:%M'), '  ·  ' + mode if mode else '')
  try:
    full_waterfall(fft, f_mhz, 'Frequency (MHz)  ·  {:.0f} Hz a point  ·  a row every {:.1f} s'.format(
                   rate / nbin, float(np.median(np.diff(t))) if len(t) > 1 else 1), lambda v: '{:.2f}'.format(v),
                   t, full_name(out_file, 'full'), label + '  ·  whole band', colour,
                   marks=[(target / 1e6, '{:.3f}'.format(target / 1e6))])
  except Exception as e:
    print('Full-resolution spectrogram not written: %s' % e)
  # every channel with its Doppler taken out, and the signals found in it (signal_find.py, v1.27.0)
  tracks = []
  if 'zoom' in d.files and len(d['zt']) > 1:
    try:
      found = channel_waterfall(d, tle_file, sat_name, lat, lon, target, full_name(out_file, 'channel'), label, colour)
      tracks.append((target, found))
    except Exception as e:
      print('Channel spectrogram not written: %s' % e)
  done = {round(target)}
  for hz, what, iq in channels:
    if round(hz) in done or abs(hz - center) > 0.48 * rate:
      continue
    done.add(round(hz))
    try:
      found = other_channel(t, fft, f_mhz, tle_file, sat_name, lat, lon, hz, what, iq,
                            full_name(out_file, 'ch-%.3f' % (hz / 1e6)), label, colour)
      tracks.append((hz, found))
    except Exception as e:
      print('Spectrogram of %.3f MHz not written: %s' % (hz / 1e6, e))

  png = out_file.lower().endswith('.png')
  fig = plt.figure(figsize=(6.4, 9.0), dpi=160)
  if png:
    fig.patch.set_alpha(0)
    fig.patches.append(FancyBboxPatch((0.004, 0.003), 0.992, 0.994, transform=fig.transFigure,
                                      boxstyle='round,pad=0,rounding_size=0.02',
                                      facecolor=BG, edgecolor='#22344d', linewidth=1.2, zorder=-10))
  else:
    fig.patch.set_facecolor(BG)
  fig.text(0.06, 0.972, sat_name, fontsize=15, fontweight='bold', color=colour, va='top')
  fig.text(0.94, 0.972, 'Spectrogram' + (' · ' + mode if mode else ''), fontsize=10, color=DIM,
           va='top', ha='right')
  fig.text(0.06, 0.937, '{}  ·  {}–{}  ·  {:.3f} MHz'.format(start.strftime('%a %d/%m/%Y'),
           start.strftime('%H:%M'), end.strftime('%H:%M %Z'), target / 1e6), fontsize=10, color=TEXT, va='top')
  fig.text(0.06, 0.910, 'whole band {:.2f}–{:.2f} MHz ({:.2f} MS/s)  ·  peak {:.0f} dB over the floor'.format(
           f_mhz[0], f_mhz[-1], rate / 1e6, float(level.max()) if len(level) else 0), fontsize=9.5,
           color=DIM, va='top')

  ax = fig.add_axes([0.13, 0.36, 0.80, 0.52])
  ax.set_facecolor(PANEL)
  cmap = LinearSegmentedColormap.from_list('rd1', ['#07101c', '#14284a', '#1f5a8a', '#2fa0a0',
                                                   '#f2d06b', '#fff6d8'])
  tnum = mdates.date2num(local)
  ax.imshow(pool_cols(fft, 1000), aspect='auto', cmap=cmap, vmin=lo, vmax=hi, interpolation='antialiased',
            extent=[f_mhz[0], f_mhz[-1], tnum[-1], tnum[0]])
  ax.yaxis_date(tz)
  ax.yaxis.set_major_formatter(mdates.DateFormatter('%H:%M', tz=tz))
  ax.set_xlabel('Frequency (MHz)')
  for sp in ax.spines.values():
    sp.set_color('#2a3a50')
  ax.axvline(target / 1e6, color=FAINT, linewidth=0.6, linestyle=(0, (3, 4)))
  if dop is not None:
    ax.plot(track / 1e6 + 0.03, tnum, color=colour, linewidth=0.9, alpha=0.7, linestyle=(0, (2, 3)))

  for hz, found in tracks:                       # the other channels' tracks, and where a signal was found
    dd = doppler(tle_file, sat_name, lat, lon, t, hz)
    if dd is None:
      continue
    if abs(hz - target) >= 500:
      ax.plot((hz + dd) / 1e6 + 0.03, tnum, color=colour, linewidth=0.7, alpha=0.45, linestyle=(0, (1, 4)))
    for b in found:
      k = (t >= b['start']) & (t <= b['end'])
      if k.any():
        ax.plot((hz + dd[k]) / 1e6 + 0.03, tnum[k], color=colour, linewidth=2.6, solid_capstyle='butt')
        ax.annotate('{:.3f}'.format(hz / 1e6), ((hz + dd[k][0]) / 1e6 + 0.045, tnum[k].mean()), color=TEXT,
                    fontsize=8, va='center', bbox={'facecolor': BG, 'edgecolor': 'none', 'alpha': 0.8, 'pad': 1.5})

  bx = fig.add_axes([0.13, 0.065, 0.80, 0.175])
  bx.set_facecolor(PANEL)
  for sp in bx.spines.values():
    sp.set_color('#2a3a50')
  bx.grid(color=GRID, linewidth=0.7)
  bx.plot(local, level, color=colour, linewidth=1.4)
  bx.set_ylabel('Level (dB)')
  bx.set_ylim(0, max(10, float(level.max()) * 1.15 if len(level) else 10))
  bx.set_xlim(local[0], local[-1])
  bx.xaxis.set_major_formatter(mdates.DateFormatter('%H:%M', tz=tz))
  if el is not None:
    ex = bx.twinx()
    ex.plot(local, el, color='#9fd3ff', linewidth=1, linestyle=(0, (2, 2)), alpha=0.8)
    ex.axhline(min_elev, color=FAINT, linewidth=0.6, linestyle=(0, (3, 4)))
    ex.set_ylim(0, 90)
    ex.set_yticks([0, 30, 60, 90])
    ex.set_ylabel('Elevation (°)', color=DIM)
    for sp in ex.spines.values():
      sp.set_visible(False)
  fig.text(0.13, 0.268, '—', color=colour, fontsize=10, va='center', fontweight='bold')
  fig.text(0.16, 0.268, 'level at the {} frequency (Doppler-corrected)   '.format(sat_name), color=DIM, fontsize=8.5, va='center')
  if dop is not None:
    fig.text(0.13, 0.292, '- -', color=colour, fontsize=9, va='center')
    fig.text(0.175, 0.292, 'expected Doppler track (drawn just right of the signal)', color=DIM,
             fontsize=8.5, va='center')
  if el is not None:
    fig.text(0.70, 0.268, '- -', color='#9fd3ff', fontsize=9, va='center')
    fig.text(0.745, 0.268, 'elevation', color=DIM, fontsize=8.5, va='center')
  fig.savefig(out_file, facecolor='none' if png else BG)
  plt.close(fig)


CHANNEL_SPAN = 12e3      # the channel picture: +/-12 kHz around the ISS frequency after the Doppler


def channel_waterfall(d, tle_file, sat_name, lat, lon, target, out_file, label, colour):
  """The ISS channel (iq_fm.py's zoom rows, 43 Hz a point, a row every 0.2 s) with the expected
  Doppler shift from the TLE taken out, so the ISS's signal runs straight down the middle:
  +/-CHANNEL_SPAN, each point drawn 2 pixels wide. Returns the signals found in it."""
  zt, zoom = d['zt'], d['zoom'].astype(np.float32)
  zr = float(d['zoom_rate']) if 'zoom_rate' in d.files else 44100.0
  n = zoom.shape[1]
  f = (np.arange(n) - n / 2) * zr / n                      # offset from the ISS frequency (Hz)
  # the middle point is the ISS frequency itself (not the dongle's DC): nothing to patch
  dop = doppler(tle_file, sat_name, lat, lon, zt, target)
  if dop is None:
    dop = np.zeros(len(zt))
  step = zr / n
  grid = np.arange(-CHANNEL_SPAN, CHANNEL_SPAN + step / 2, step)
  # a point is valid only inside the channel filter's pass band (+/-19.8 kHz)
  out = np.full((len(zt), len(grid)), np.nan, np.float32)
  for i in range(len(zt)):
    src = grid + dop[i]
    ok = np.abs(src) <= 0.9 * zr / 2
    out[i, ok] = np.interp(src[ok], f, zoom[i])
  found = find_signals(out, grid, zt)
  full_waterfall(out, grid / 1e3, 'Offset from the ' + sat_name + ' frequency {:.3f} MHz after the expected Doppler (kHz)'
                 '  ·  {:.0f} Hz a point  ·  a row every {:.1f} s'.format(target / 1e6, step,
                 float(np.median(np.diff(zt)))), lambda v: '{:+g}'.format(v), zt, out_file,
                 label + '  ·  ' + sat_name + ' channel', colour, marks=[(0, '')], xscale=2, spans=frames(found))
  return found


def find_signals(rows, grid, times):
  """signal_find.py's transmissions in a channel; none when it can't be used (no scipy)."""
  try:
    import signal_find
    return signal_find.bursts(rows, grid, times)
  except Exception as e:
    print('Signals not looked for: %s' % e)
    return []


def frames(found):
  out = []
  for b in found:
    a, z = (datetime.datetime.fromtimestamp(b[k]).strftime('%H:%M:%S') for k in ('start', 'end'))
    o = b['offset_hz']
    out.append((b['start'], b['end'], (o - b['half_hz']) / 1e3, (o + b['half_hz']) / 1e3,
                'signal {}–{}  ·  {:+.1f} kHz'.format(a, z, o / 1e3)))
  return out


def other_channel(t, fft, f_mhz, tle_file, sat_name, lat, lon, hz, what, iq, out_file, label, colour):
  """Another channel of the recording with the expected Doppler taken out (v1.27.0): from its own samples when
  they were kept (iq: signal_find.py's .cs16, 43 Hz a point), else from the whole band's rows (290 Hz a point)."""
  if iq and _os.path.exists(iq) and _os.path.getsize(iq) > 44100 * 4 * 5:
    import freq_offset
    rows, f = freq_offset.rows_from_iq(iq)
    times = t[0] + np.arange(len(rows)) * 0.2
    keep = np.abs(f) <= CHANNEL_SPAN
    out, grid, scale = rows[:, keep], f[keep], 2
  else:
    step = float(f_mhz[1] - f_mhz[0]) * 1e6
    grid = np.arange(-CHANNEL_SPAN, CHANNEL_SPAN + step / 2, step)
    dop = doppler(tle_file, sat_name, lat, lon, t, hz)
    if dop is None:
      dop = np.zeros(len(t))
    out = np.array([np.interp(hz + grid + s, f_mhz * 1e6, r, left=np.nan, right=np.nan) for s, r in zip(dop, fft)], np.float32)
    times, scale = t, 13
  found = find_signals(out, grid, times)
  full_waterfall(out, grid / 1e3, 'Offset from {:.3f} MHz after the expected Doppler (kHz)  ·  {:.0f} Hz a point  ·  '
                 'a row every {:.1f} s'.format(hz / 1e6, float(grid[1] - grid[0]), float(np.median(np.diff(times)))),
                 lambda v: '{:+g}'.format(v), times, out_file, '{}  ·  {}  ·  {:.3f} MHz'.format(
                   label.split('  ·  ')[0] + '  ·  ' + label.split('  ·  ')[1], what, hz / 1e6),
                 colour, marks=[(0, '')], xscale=scale, spans=frames(found))
  print('{:.3f} MHz: {}'.format(hz / 1e6, '; '.join(s[4] for s in frames(found)) or 'no signal found'))
  return found


def main():
  a = sys.argv
  if len(a) >= 9 and a[1] == 'render-iq':
    channels = [(float(c[0]) * 1e6, c[1], c[2] if len(c) > 2 else '') for c in (x.split('=') for x in a[10:])]
    render_iq(a[2], a[3], a[4], a[5], a[6], a[7], float(a[8]), a[9] if len(a) > 9 else '', channels)
  else:
    print(__doc__ if __doc__ else 'see the header of this file for usage')
    print('usage: spectrogram.py render-iq <data.npz> <out.png> <sat_name> <tle_file> <lat> <lon> <min_elev> [mode [MHZ=NAME[=IQ.cs16]]...]')
    sys.exit(1)


if __name__ == '__main__':
  main()
