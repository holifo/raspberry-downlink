#!/usr/bin/env python3
#
# Daytime images made from the MSU-MR channels a pass sent (v2.10.0):
#
#   channel_products.py DIR [--flip]
#
# DIR holds SatDump's geo-corrected single-channel images (msu_mr_MSU-MR_Channel_N_corrected.png,
# the "MSU-MR Channel N" composites the install adds; bright = more light). Written next to them,
# each only when its channels are there and carry daylight:
#
#   msu_mr_rgb_Natural_Colour_Enhanced_corrected.png   channels 3, 2, 1 (1.7, 0.9, 0.6 um) as red,
#       green, blue, each stretched to its own range, gamma and a little more saturation: snow, ice
#       and ice clouds cyan, water clouds white, vegetation green, desert tan, sea black
#   msu_mr_rgb_Snow_and_Ice_corrected.png    the natural colour picture with the bright, 1.7 um-dark
#       surfaces (snow, sea ice and ice clouds: ice absorbs at 1.7 um) marked cyan
#   msu_mr_rgb_Cloud_Phase_corrected.png     bright clouds coloured by phase: ice tops blue/violet,
#       water clouds yellow/orange, mixed in between; clear land and sea dark grey
#   msu_mr_rgb_Vegetation_NDVI_corrected.png  (channels 1, 2 and 3: the third tells cloud from
#       bright desert; 1 and 2 alone were too alike on M2-4, the Sahara scored greener than the Sahel)
#       greenness (ch2 - ch1) / (ch2 + ch1) on land, brown (bare) to deep green, scaled to this pass's own land
#       (2nd to 98th percentile), clouds white, water dark blue
#
# All RELATIVE: the METEORs send no calibration, so each channel is scaled to this pass (for NDVI
# the brightest clouds, which reflect the same in both channels, set the balance). Not a
# measurement. A legend box says so (with --flip it is drawn so that it ends up upright after
# the 180° turn of a northbound pass). Prints one line per image; never fails the pass.

import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

FONT = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
MIN_LIGHT = 0.08          # a channel whose 5-95 % spread is under this share of full scale is dark
BRIGHT = 0.42             # stretched ch1 above this = cloud, snow or ice (NDVI's cloud mask)
NAT_BRIGHT = 0.60         # natural colour blue (ch1) above this = cloud, snow or ice
ICE = 0.10                # on a bright pixel, (green + blue)/2 - red of the natural colour picture
ICE_STRONG = 0.20         # above this = ice (dark at 1.7 um: cyan); below WATER = water cloud (pink)
WATER = 0.0


def load(d, n):
    p = os.path.join(d, 'msu_mr_MSU-MR_Channel_%d_corrected.png' % n)
    if not os.path.isfile(p):
        return None
    a = np.asarray(Image.open(p).convert('L')).astype(np.float32)
    v = a[a > 0]
    if v.size < 1000:
        return None
    lo, hi = np.percentile(v, [5, 95])
    if (hi - lo) / 255.0 < MIN_LIGHT:      # night: no reflected light in this channel
        return None
    return a


def stretch(a, valid, lo_p=1.0, hi_p=99.5):
    lo, hi = np.percentile(a[valid], [lo_p, hi_p])
    return np.clip((a - lo) / max(hi - lo, 1.0), 0, 1)


def save(img, path, legend_rows, title, note, flip):
    img = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), 'RGB')
    legend(img, title, note, legend_rows, flip)
    tmp = path + '.tmp.png'
    img.save(tmp)
    os.replace(tmp, path)


def legend(img, title, note, rows, flip):
    """Legend box top left; with flip upside down at the bottom right (ends up top left, upright)."""
    s = max(1.0, img.width / 1568)
    try:
        font = ImageFont.truetype(FONT, int(15 * s))
        bold = ImageFont.truetype(FONT.replace('Sans.ttf', 'Sans-Bold.ttf'), int(16 * s))
    except OSError:
        font = bold = ImageFont.load_default()
    pad, sw = int(10 * s), int(22 * s)
    bw = int(450 * s)
    bh = pad * 2 + int(22 * s) + int(24 * s) + len(rows) * int(26 * s)
    box = Image.new('RGBA', (bw + 1, bh + 1), (0, 0, 0, 0))
    d = ImageDraw.Draw(box, 'RGBA')
    d.rounded_rectangle([0, 0, bw, bh], radius=int(8 * s), fill=(11, 18, 32, 205))
    y = pad
    d.text((pad, y), title, font=bold, fill=(255, 255, 255))
    y += int(22 * s)
    d.text((pad, y), note, font=font, fill=(190, 200, 215))
    y += int(26 * s)
    for colour, text in rows:
        d.rectangle([pad, y + 2, pad + sw, y + int(18 * s)], fill=tuple(int(x) for x in colour) + (255,))
        d.text((pad * 2 + sw, y), text, font=font, fill=(255, 255, 255))
        y += int(26 * s)
    if flip:
        box = box.rotate(180)
        img.paste(box, (img.width - pad - box.width, img.height - pad - box.height), box)
    else:
        img.paste(box, (pad, pad), box)


def natural(c1, c2, c3, valid):
    r, g, b = (stretch(c, valid) for c in (c3, c2, c1))
    rgb = np.dstack([r, g, b]) ** (1 / 1.3)                       # lift the mid-tones
    grey = rgb.mean(axis=2, keepdims=True)
    rgb = np.clip(grey + (rgb - grey) * 1.25, 0, 1)                # a little more colour
    rgb[~valid] = 0
    return rgb * 255


def daylight_123(d, c1, c2, c3, flip, made):
    """Channels 1, 2 and 3 in daylight: natural colour, snow and ice, cloud phase, vegetation."""
    valid = (c1 > 0) & (c2 > 0) & (c3 > 0)
    if True:
        # natural colour (EUMETSAT's 1.6/0.8/0.6 recipe)
        nat = natural(c1, c2, c3, valid)
        save(nat, os.path.join(d, 'msu_mr_rgb_Natural_Colour_Enhanced_corrected.png'),
             [((90, 220, 235), 'snow, ice and ice clouds'), ((240, 235, 235), 'water clouds'),
              ((80, 150, 60), 'vegetation'), ((205, 150, 100), 'bare ground, desert')],
             'Natural colour (channels 3, 2, 1)', 'stretched to this pass, not calibrated', flip)
        made.append('natural colour')

        # ice score on the natural colour picture: how cyan a bright pixel is (ice is dark at
        # 1.7 um, the red here); water clouds are white to pink (they reflect at 1.7 um)
        nr, ng, nb = nat[..., 0] / 255, nat[..., 1] / 255, nat[..., 2] / 255
        n1 = nb
        idx = (ng + nb) / 2 - nr
        bright = valid & (nb > NAT_BRIGHT)
        ice = bright & (idx > ICE)
        strong = bright & (idx > ICE_STRONG)
        water = bright & (idx <= WATER)

        # snow and ice over the natural colour picture
        si = nat * 0.75
        si[ice] = si[ice] * 0.35 + np.array([60, 200, 255], np.float32) * 0.65
        si[strong] = si[strong] * 0.25 + np.array([150, 240, 255], np.float32) * 0.75
        save(si, os.path.join(d, 'msu_mr_rgb_Snow_and_Ice_corrected.png'),
             [((150, 240, 255), 'clearly ice: snow, sea ice, glaciated cloud tops'),
              ((60, 200, 255), 'likely ice'), ((185, 180, 178), 'everything else')],
             'Snow and ice (1.7 um absorption)', 'relative to this pass; ice clouds look the same', flip)
        made.append('snow and ice %.1f %%' % (100.0 * ice.sum() / max(valid.sum(), 1)))

        # cloud phase over a dark grey background
        base = (stretch(c2, valid) * 70 + 20)[..., None].repeat(3, axis=2)
        cp = base.copy()
        mixed = bright & ~ice & ~water
        cp[water] = np.array([250, 190, 60], np.float32) * (0.55 + 0.45 * n1[water])[:, None]
        cp[mixed] = np.array([200, 200, 210], np.float32) * (0.55 + 0.45 * n1[mixed])[:, None]
        cp[ice] = np.array([110, 120, 255], np.float32) * (0.55 + 0.45 * n1[ice])[:, None]
        cp[strong] = np.array([185, 110, 255], np.float32) * (0.55 + 0.45 * n1[strong])[:, None]
        cp[~valid] = 0
        save(cp, os.path.join(d, 'msu_mr_rgb_Cloud_Phase_corrected.png'),
             [((185, 110, 255), 'ice tops: cirrus, anvils of storms'), ((110, 120, 255), 'ice, thinner'),
              ((200, 200, 210), 'mixed'), ((250, 190, 60), 'water clouds: low cloud, fog, cumulus'),
              ((60, 60, 60), 'clear land and sea')],
             'Cloud phase (1.7 um vs 0.6 um)', 'relative to this pass; snow shows as ice', flip)
        made.append('cloud phase')

    # NDVI: only with channel 3 there too. On M2-4's 1-2-4 pass of 22/11/2026 the uncalibrated
    # channels 1 and 2 came out so alike that the Sahara scored greener than the Sahel; the 1-2-3
    # passes (M2-3 since 04/12/2026) separate land, cloud and water well.
    # balance the channels on the brightest clouds (white in both), then the ratio on land
    top1 = np.percentile(c1[valid], 99)
    sel = valid & (c1 >= top1)
    k = float(np.median(c1[sel])) / max(float(np.median(c2[sel])), 1.0) if sel.sum() > 100 else 1.0
    a1, a2 = c1, c2 * k
    nd = (a2 - a1) / (a2 + a1 + 1e-3)
    n1 = stretch(c1, valid)
    n2 = stretch(c2, valid)
    # cloud: bright in the visible and white in the natural colour (bright desert is tan there)
    cloud = valid & (n1 > BRIGHT)
    cloud &= (nat[..., 0] - nat[..., 2]) / 255 < 0.12
    sea = valid & ~cloud & ((nd < 0.0) | (n2 < 0.12))          # water reflects less in the near IR
    land = valid & ~cloud & ~sea
    out = np.zeros(c1.shape + (3,), np.float32)
    # uncalibrated channels: the colour scale follows this pass's own land (2nd..98th percentile)
    stops = np.array([-0.05, 0.10, 0.22, 0.35, 0.55])
    if land.sum() > 5000:
        q = np.percentile(nd[land], [2, 25, 50, 75, 98])
        if q[-1] - q[0] > 0.04:
            stops = np.maximum.accumulate(q + np.arange(5) * 1e-4)
    cols = np.array([(150, 105, 70), (205, 175, 100), (170, 190, 70), (80, 155, 50), (20, 95, 35)], np.float32)
    v = np.clip(nd[land], stops[0], stops[-1])
    for ch in range(3):
        out[..., ch][land] = np.interp(v, stops, cols[:, ch])
    out[land] *= (0.55 + 0.45 * n2[land])[:, None]
    out[cloud] = (np.array([235, 235, 240], np.float32) * (0.6 + 0.4 * n1[cloud])[:, None])
    out[sea] = np.array([18, 40, 75], np.float32)
    save(out, os.path.join(d, 'msu_mr_rgb_Vegetation_NDVI_corrected.png'),
         [(cols[4], 'dense vegetation'), (cols[3], 'green'), (cols[1], 'sparse, dry'),
          (cols[0], 'bare ground, desert'), ((235, 235, 240), 'cloud'), ((18, 40, 75), 'water')],
         'Vegetation (NDVI, channels 2 and 1)', 'relative to this pass\'s land, not calibrated', flip)
    made.append('vegetation (land %.0f %%)' % (100.0 * land.sum() / max(valid.sum(), 1)))



def day_phase_37(d, c1, c4, flip, made):
    """Channels 1 and 4 in daylight (METEOR-M2 4 sends 1, 2, 4): red = visible, green = 3.7 um
    (heat plus reflected sunlight: warm ground and water clouds bright), blue = its inverse (cold
    ice cloud tops bright). Ice tops come out pink to magenta, water clouds, desert and warm land
    yellow to green, sea and cool land blue. A colour picture, not a classification."""
    valid = (c1 > 0) & (c4 > 0)
    n1, t = stretch(c1, valid), stretch(c4, valid)
    rgb = np.dstack([n1, t, 1 - t]) ** (1 / 1.2)
    rgb[~valid] = 0
    save(rgb * 255, os.path.join(d, 'msu_mr_rgb_Day_Cloud_Phase_37_corrected.png'),
         [((235, 70, 235), 'ice cloud tops: cirrus, storm anvils'),
          ((230, 235, 70), 'water clouds, desert, warm land'),
          ((60, 90, 230), 'sea, cool land'), ((240, 240, 240), 'thick cloud with both')],
         'Day cloud phase (3.7 um, channels 1 and 4)', 'stretched to this pass, not calibrated', flip)
    made.append('day cloud phase (3.7 um)')


# what each image needs: (name for the log, channels with signal, function)
PRODUCTS = [
    ('natural colour, snow and ice, cloud phase, vegetation', (1, 2, 3), 'd123'),
    ('day cloud phase (3.7 um)', (1, 4), 'd14'),
]


def main(d, flip=False):
    """Find which channels the pass sent and which carry a picture, then make every image those
    channels allow. Channels 1-3 carry a picture only in daylight; 4-6 day and night."""
    sent = [n for n in range(1, 7)
            if os.path.isfile(os.path.join(d, 'msu_mr_MSU-MR_Channel_%d_corrected.png' % n))]
    ch = {n: load(d, n) for n in sent}
    lit = [n for n in sent if ch[n] is not None]
    made, missing = [], []
    for name, need, fn in PRODUCTS:
        if not set(need) <= set(lit):
            missing.append('%s (needs %s)' % (name, ', '.join(str(n) for n in need if n not in lit)))
            continue
        if fn == 'd123':
            daylight_123(d, ch[1], ch[2], ch[3], flip, made)
        elif fn == 'd14':
            day_phase_37(d, ch[1], ch[4], flip, made)
    print('Channel products: channels sent %s, with a picture %s; made: %s' %
          (','.join(map(str, sent)) or 'none', ','.join(map(str, lit)) or 'none', ', '.join(made) or 'nothing'))
    if missing:
        print('Channel products: not possible this pass: ' + '; '.join(missing))
    return 0


if __name__ == '__main__':
    args = [a for a in sys.argv[1:] if a != '--flip']
    if len(args) != 1:
        sys.exit('Usage: channel_products.py DIR [--flip]')
    try:
        sys.exit(main(args[0], '--flip' in sys.argv))
    except Exception as e:                     # never stop the pass for this
        print('Channel products: not made (%s)' % e)
        sys.exit(0)
