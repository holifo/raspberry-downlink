#!/usr/bin/env python3
"""
Draw a pass as a "GIS" map: the whole swath on a conformal (Lambert conic) projection with a
lat/lon grid, white coastlines, orange borders, capitals in yellow, the station as a red cross
and, with --text, lines of text in red at the bottom left (capitals_map_style: gis; the
station's label panel is added afterwards like on every image).

Usage:
  gis_map.py IN OUT --bounds W N E S --qth LAT LON [--text LINE]... [--km-per-px 2.5]

  IN       SatDump's equirectangular projection of the pass, drawn WITHOUT overlays (transparent
           outside the swath), covering the box W N E S (degrees, the outer edges of the pixels)
  OUT      .png or .jpg
  --text   optional: a line of red text at the bottom left (repeat for more lines)
  --extent swath (default): the swath's extent plus a margin; box: the whole of W N E S, so
           every picture of one area comes out the same size (the time-lapse frames)

The map is the swath's extent plus a margin, projected with pyproj, sampled bilinearly from IN in
strips of rows; the overlays come from SatDump's Natural Earth files and are drawn at twice the
size and scaled down, so the lines are smooth. Prints one line; writes nothing when the swath
covers under 3 % of IN.
"""
import argparse
import json
import math
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from pyproj import Transformer

MAPS = '/usr/share/satdump/resources/maps/'
FONT = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
FONT_B = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
GRID = (150, 22, 22)
BORDER = (214, 120, 40)
COAST = (255, 255, 255)
CITY = (255, 228, 0)
QTH = (255, 30, 30)
TEXT = (235, 32, 32)


def parse_args():
  p = argparse.ArgumentParser()
  p.add_argument('src')
  p.add_argument('dst')
  p.add_argument('--bounds', nargs=4, type=float, required=True, metavar=('W', 'N', 'E', 'S'))
  p.add_argument('--qth', nargs=2, type=float, metavar=('LAT', 'LON'))
  p.add_argument('--text', action='append', default=[])
  p.add_argument('--extent', choices=('swath', 'box'), default='swath')
  p.add_argument('--km-per-px', type=float, default=2.5)
  p.add_argument('--max-px', type=int, default=3000)
  p.add_argument('--quality', type=int, default=90)
  return p.parse_args()


def shp_lines(path, box):
  """Polylines (lon list, lat list) of a polyline/polygon shapefile that touch box (W, S, E, N)."""
  w, s, e, n = box
  out = []
  try:
    data = open(path, 'rb').read()
  except OSError:
    return out
  pos = 100
  while pos + 8 <= len(data):
    clen = struct.unpack('>i', data[pos + 4:pos + 8])[0] * 2
    rec = data[pos + 8:pos + 8 + clen]
    pos += 8 + clen
    if len(rec) < 44 or struct.unpack('<i', rec[:4])[0] not in (3, 5):
      continue
    x0, y0, x1, y1 = struct.unpack('<4d', rec[4:36])
    if x1 < w or x0 > e or y1 < s or y0 > n:
      continue
    nparts, npts = struct.unpack('<2i', rec[36:44])
    parts = list(struct.unpack('<%di' % nparts, rec[44:44 + 4 * nparts])) + [npts]
    pts = struct.unpack('<%dd' % (2 * npts), rec[44 + 4 * nparts:44 + 4 * nparts + 16 * npts])
    for a, b in zip(parts[:-1], parts[1:]):
      out.append((pts[2 * a:2 * b:2], pts[2 * a + 1:2 * b:2]))
  return out


def main():
  a = parse_args()

  west, north, east, south = a.bounds
  Image.MAX_IMAGE_PIXELS = None
  src = np.asarray(Image.open(a.src).convert('RGBA'), dtype=np.uint8)
  h, w = src.shape[:2]
  rx, ry = (east - west) / w, (north - south) / h
  mask = src[:, :, 3] > 0
  cover = mask.mean()
  if cover < 0.03 and a.extent == 'swath':
    print('GIS map: the pass covers %.1f %% of the area, nothing drawn' % (cover * 100))
    return 0

  if a.extent == 'box':
    # the whole area: its edges, densely, so the projected outline is the box's
    t = np.linspace(0, 1, 60)
    pl = np.r_[west + (east - west) * t, np.full(60, east), east - (east - west) * t, np.full(60, west)]
    pt = np.r_[np.full(60, north), north - (north - south) * t, np.full(60, south), south + (north - south) * t]
  else:
    # the swath's outline points (every 8th row's first and last pixel) in lon/lat
    rows = np.nonzero(mask.any(axis=1))[0][::8]
    pl, pt = [], []
    for r in rows:
      c = np.nonzero(mask[r])[0]
      for col in (c[0], c[-1]):
        pl.append(west + (col + 0.5) * rx)
        pt.append(north - (r + 0.5) * ry)
    pl, pt = np.array(pl), np.array(pt)
  lat_s, lat_n = pt.min(), pt.max()
  lon_c, lat_c = (pl.min() + pl.max()) / 2, (lat_s + lat_n) / 2
  if lat_s > 5 or lat_n < -5:
    span = lat_n - lat_s
    crs = '+proj=lcc +lat_0=%.3f +lon_0=%.3f +lat_1=%.3f +lat_2=%.3f +ellps=WGS84 +units=m +no_defs' % (
        lat_c, lon_c, lat_s + span / 6, lat_n - span / 6)
  else:
    crs = '+proj=stere +lat_0=%.3f +lon_0=%.3f +ellps=WGS84 +units=m +no_defs' % (lat_c, lon_c)
  fwd = Transformer.from_crs('EPSG:4326', crs, always_xy=True)
  inv = Transformer.from_crs(crs, 'EPSG:4326', always_xy=True)

  # output extent: the projected swath plus a margin
  xs, ys = fwd.transform(pl, pt)
  margin = 0.06 if a.extent == 'swath' else 0.0
  mx = (xs.max() - xs.min()) * margin
  my = (ys.max() - ys.min()) * margin
  x0, x1, y0, y1 = xs.min() - mx, xs.max() + mx, ys.min() - my, ys.max() + my
  px = a.km_per_px * 1000
  px = max(px, (x1 - x0) / a.max_px, (y1 - y0) / a.max_px)
  W, H = int((x1 - x0) / px) // 2 * 2, int((y1 - y0) / px) // 2 * 2

  out = np.zeros((H, W, 3), dtype=np.uint8)
  gx = x0 + (np.arange(W) + 0.5) * px
  imgf = src.astype(np.float32)
  for r0 in range(0, H, 128):
    r1 = min(H, r0 + 128)
    gy = y1 - (np.arange(r0, r1) + 0.5) * px
    X, Y = np.meshgrid(gx, gy)
    lon, lat = inv.transform(X, Y)
    fx = (lon - west) / rx - 0.5
    fy = (north - lat) / ry - 0.5
    ok = (fx >= 0) & (fy >= 0) & (fx < w - 1) & (fy < h - 1) & np.isfinite(fx)
    ix = np.clip(np.floor(np.nan_to_num(fx)).astype(int), 0, w - 2)
    iy = np.clip(np.floor(np.nan_to_num(fy)).astype(int), 0, h - 2)
    dx = (np.nan_to_num(fx) - ix)[..., None]
    dy = (np.nan_to_num(fy) - iy)[..., None]
    v = (imgf[iy, ix] * (1 - dx) * (1 - dy) + imgf[iy, ix + 1] * dx * (1 - dy) +
         imgf[iy + 1, ix] * (1 - dx) * dy + imgf[iy + 1, ix + 1] * dx * dy)
    rgb = v[..., :3] * (v[..., 3:4] / 255.0)       # on black
    rgb[~ok] = 0
    out[r0:r1] = np.clip(rgb + 0.5, 0, 255).astype(np.uint8)

  # overlays at 2x, scaled down onto the picture
  S = 2
  ov = Image.new('RGBA', (W * S, H * S), (0, 0, 0, 0))
  d = ImageDraw.Draw(ov)
  ex_l, ex_t = inv.transform(np.r_[np.linspace(x0, x1, 60), np.full(60, x1), np.linspace(x1, x0, 60), np.full(60, x0)],
                             np.r_[np.full(60, y1), np.linspace(y1, y0, 60), np.full(60, y0), np.linspace(y0, y1, 60)])
  box = (np.nanmin(ex_l) - 2, max(np.nanmin(ex_t) - 2, -89.9), np.nanmax(ex_l) + 2, min(np.nanmax(ex_t) + 2, 89.9))

  def to_px(lons, lats):
    X, Y = fwd.transform(np.asarray(lons, dtype=float), np.asarray(lats, dtype=float))
    return (X - x0) / px * S, (y1 - Y) / px * S

  def poly(lons, lats, colour, width):
    X, Y = to_px(lons, lats)
    pts = [(x, y) for x, y in zip(X, Y) if np.isfinite(x) and np.isfinite(y)]
    if len(pts) > 1:
      d.line(pts, fill=colour, width=width, joint='curve')

  lw = max(2, round(W / 900)) * S // 2 * 2 or 2
  step = 10 if (box[3] - box[1]) > 25 else 5
  for lo in range(int(math.floor(box[0] / step) * step), int(box[2]) + step, step):
    t = np.linspace(box[1], box[3], 200)
    poly(np.full_like(t, lo), t, GRID, lw)
  for la in range(int(math.floor(box[1] / step) * step), int(box[3]) + step, step):
    if -85 <= la <= 85:
      t = np.linspace(box[0], box[2], 400)
      poly(t, np.full_like(t, la), GRID, lw)
  for lons, lats in shp_lines(MAPS + 'ne_10m_admin_0_countries.shp', box):
    poly(lons, lats, BORDER, lw)
  for lons, lats in shp_lines(MAPS + 'ne_10m_coastline.shp', box):
    poly(lons, lats, COAST, lw)

  # capitals, largest first, skipping labels that would overlap one already drawn
  fs = max(13, int(min(W, H) * 0.012)) * S
  font = ImageFont.truetype(FONT_B, fs)
  try:
    places = json.load(open(MAPS + 'ne_10m_populated_places_simple.json'))['features']
  except (OSError, ValueError):
    places = []
  caps = [f['properties'] for f in places if f['properties'].get('adm0cap') in (1, 1.0)]
  caps.sort(key=lambda p: -(p.get('pop_max') or 0))
  taken = []
  r = 3 * S
  for p in caps:
    X, Y = to_px([p['longitude']], [p['latitude']])
    x, y = float(X[0]), float(Y[0])
    if not (0 <= x < W * S and 0 <= y < H * S):
      continue
    name = (p.get('nameascii') or p.get('name') or '').upper()
    tb = d.textbbox((0, 0), name, font=font, stroke_width=S)
    tw, th = tb[2] - tb[0], tb[3] - tb[1]
    for lx, ly in ((x - tw / 2, y - th - 2.2 * r), (x + 1.6 * r, y - th / 2), (x - tw / 2, y + 1.6 * r), (x - tw - 1.6 * r, y - th / 2)):
      rect = (lx, ly, lx + tw, ly + th)
      if rect[0] >= 0 and rect[2] < W * S and rect[1] >= 0 and rect[3] < H * S and not any(
          rect[0] < q[2] and rect[2] > q[0] and rect[1] < q[3] and rect[3] > q[1] for q in taken):
        break
    else:
      d.ellipse((x - r, y - r, x + r, y + r), fill=CITY)
      continue
    d.ellipse((x - r, y - r, x + r, y + r), fill=CITY, outline=(0, 0, 0, 200), width=S)
    d.text((lx - tb[0], ly - tb[1]), name, font=font, fill=CITY, stroke_width=S, stroke_fill=(0, 0, 0, 190))
    taken.append((rect[0] - 4 * S, rect[1] - 2 * S, rect[2] + 4 * S, rect[3] + 2 * S))

  if a.qth:
    X, Y = to_px([a.qth[1]], [a.qth[0]])
    x, y = float(X[0]), float(Y[0])
    k = max(9, W // 110) * S
    d.line((x - k, y, x + k, y), fill=QTH, width=lw + S)
    d.line((x, y - k, x, y + k), fill=QTH, width=lw + S)

  if a.text:
    tf = ImageFont.truetype(FONT, max(16, int(min(W, H) * 0.024)) * S)
    lh = int(tf.size * 1.28)
    ty = H * S - int(tf.size * 0.9) - lh * len(a.text)
    for i, line in enumerate(a.text):
      d.text((int(tf.size * 0.9), ty + i * lh), line, font=tf, fill=TEXT, stroke_width=S, stroke_fill=(0, 0, 0, 170))

  ov = ov.resize((W, H), Image.LANCZOS)
  img = Image.fromarray(out, 'RGB').convert('RGBA')
  img.alpha_composite(ov)
  img = img.convert('RGB')
  if a.dst.lower().endswith(('.jpg', '.jpeg')):
    img.save(a.dst, quality=a.quality)
  else:
    img.save(a.dst)
  print('GIS map: %dx%d, %.0f-%.0f N, %.0f-%.0f E (%s)' % (
      W, H, lat_s, lat_n, pl.min(), pl.max(), crs.split()[0].split('=')[1]))
  return 0


if __name__ == '__main__':
  sys.exit(main())
