#!/usr/bin/env python3
"""Find and clean up the voice in an FM recording of a satellite pass (receive_sat.sh).

  voice_clean.py RAW RATE START OUT_BASE [--freq MHZ] [--sat NAME] [--label TITLE]

RAW is rtl_fm's audio (signed 16-bit mono at RATE Hz, 16000 recommended) and START the epoch
of its first sample. Most of a pass is noise: the ISS's voice downlink is on only during a
school contact or when a crew member calls. So it:

1. Finds where a carrier is present. An FM receiver without a signal gives loud hiss that rises
   with frequency; a carrier "quiets" it. The hiss above the voice band (about 4.5-7.5 kHz) is
   measured every 20 ms and compared with its no-signal level (the loud majority of the pass):
   10 dB of quieting starts a carrier, under 6 dB ends it. Short drop-outs (fades, a few 100 ms)
   are bridged; bursts under 1.2 s are dropped.
2. Tells voice from other signals on the same frequency: SSTV and data tones put most of their
   energy in one narrow peak, a carrier with nothing on it has no level changes; speech has
   several harmonics and syllables.
3. Cleans each voice stretch: clicks ("popcorn" near the noise threshold) replaced, NBFM
   de-emphasis (6 dB/octave from 300 Hz), a steep 300-3000 Hz band-pass (cuts hum, CTCSS and
   the hiss above speech), then spectral noise reduction: the noise spectrum is measured in the
   pauses between words and removed with a Wiener gain using the decision-directed SNR (which
   avoids the "musical noise" of plain spectral subtraction), never below -18 dB; then each
   stretch is levelled to about -20 dBFS with a soft peak limiter.
4. Writes OUT_BASE.m4a (the voice stretches one after another, 0.6 s apart), OUT_BASE-raw.m4a
   (the same stretches, only levelled, to compare), OUT_BASE.json (each stretch's time, length
   and place in the file, and what else was heard) and OUT_BASE.png (a dark card: the pass's
   timeline and the cleaned voice's spectrogram).

Prints "<stretches> <seconds>" on the last line (0 0 when there was no voice; nothing written).
"""

import json
import os
import subprocess
import sys
import tempfile
import time

import numpy as np
from scipy import signal
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sat_colours  # noqa: E402

FRAME_S = 0.04          # analysis frames (40 ms, 20 ms apart)
HOP_S = 0.02
ON_DB = 6.0             # quieting that starts a carrier (no-signal hiss varies by about ±1 dB)
OFF_DB = 4.0            # ... and below which it ends
BRIDGE_S = 0.8          # gaps shorter than this inside a transmission are bridged
MIN_SEG_S = 1.2         # shorter carriers are ignored
PAD_S = 0.1             # kept before and after each stretch (gated, see gate())
VOICE_LO, VOICE_HI = 300.0, 3000.0
GAP_OUT_S = 0.6         # silence between stretches in the output file
GAIN_FLOOR = 10 ** (-18 / 20)
TARGET_RMS_DB = -20.0
TONAL_MAX = 0.55        # a stretch whose voice band is mostly one narrow peak is tones (SSTV, data)
ACTIVITY_MIN_DB = 6.0   # level range (10th-90th percentile) a voice stretch has at least (a bare carrier: ~2 dB)
KEEP_OTHER_S = 3.0      # v2.7.1: a carrier this long that isn't judged speech (tones, data, a quiet
                        # talker) is still kept, unfiltered, and marked; before, it was dropped


def read_raw(path):
    return np.fromfile(path, dtype='<i2').astype(np.float32) / 32768.0


def frames_db(x, rate, lo, hi):
    """Energy (dB) of x in lo-hi Hz for every 40 ms frame, 20 ms apart, and the frames' times.
    A minute at a time, so a long pass needs little memory on a Pi."""
    n = int(rate * FRAME_S)
    hop = int(rate * HOP_S)
    win = signal.get_window('hann', n).astype(np.float32)
    f = np.fft.rfftfreq(n, 1 / rate)
    band = (f >= lo) & (f <= hi)
    count = max(0, (len(x) - n) // hop + 1)
    p = np.empty(count, np.float64)
    step = max(1, int(60 / HOP_S))
    for i in range(0, count, step):
        k = min(step, count - i)
        idx = (i + np.arange(k))[:, None] * hop + np.arange(n)[None, :]
        spec = np.fft.rfft(x[idx] * win, axis=1)
        p[i:i + k] = np.mean(np.abs(spec[:, band]) ** 2, axis=1)
    t = (np.arange(count) * hop + n / 2) / rate
    return 10 * np.log10(p + 1e-14), t


def carrier_segments(x, rate):
    """[(start_s, end_s)] where a carrier quiets the receiver's hiss, and the per-frame quieting."""
    nyq = rate / 2
    lo = min(4500.0, 0.6 * nyq)
    hi = 0.95 * nyq
    hf, t = frames_db(x, rate, lo, hi)
    if len(hf) < 10:
        return [], t, np.zeros_like(hf)
    hf = signal.medfilt(hf, 5)
    noise_ref = np.percentile(hf, 90)
    if np.percentile(hf, 90) - np.percentile(hf, 10) < ON_DB:
        # no contrast: either all hiss (nothing heard) or a carrier the whole time. rtl_fm gives
        # hiss at roughly -25 dBFS per band (see the module notes); much lower is a carrier.
        if np.median(hf) < -45:
            noise_ref = -25.0
    quiet = noise_ref - hf
    on = np.zeros(len(quiet), bool)
    state = False
    for i, q in enumerate(quiet):          # hysteresis
        state = q >= ON_DB if not state else q >= OFF_DB
        on[i] = state
    segs = []
    i = 0
    while i < len(on):
        if on[i]:
            j = i
            while j < len(on) and on[j]:
                j += 1
            segs.append([t[i] - FRAME_S / 2, t[j - 1] + FRAME_S / 2])
            i = j
        else:
            i += 1
    merged = []
    for s in segs:
        if merged and s[0] - merged[-1][1] < BRIDGE_S:
            merged[-1][1] = s[1]
        else:
            merged.append(s)
    total = len(x) / rate
    out = [(max(0.0, a - PAD_S), min(total, b + PAD_S)) for a, b in merged if b - a >= MIN_SEG_S]
    return out, t, quiet


def gate(y, rate, a, t, quiet):
    """Mute the parts of a stretch (a = its start, s) without a carrier: its padding and drop-outs,
    which would otherwise be bursts of hiss. 30 ms ramps."""
    ts = a + np.arange(len(y)) / rate
    on = np.interp(ts, t, (quiet >= OFF_DB).astype(float))
    k = max(1, int(rate * 0.03))
    on = np.convolve(on, np.ones(k) / k, mode='same')
    return (y * on).astype(np.float32)


def declick(x):
    """Replace impulses ("popcorn" clicks of FM near its threshold) with the local median."""
    if len(x) < 16:
        return x
    med = signal.medfilt(x, 5)
    r = x - med
    blk = 4096
    out = x.copy()
    for s in range(0, len(x), blk):
        rr = r[s:s + blk]
        mad = np.median(np.abs(rr)) + 1e-6
        bad = np.abs(rr) > 10 * mad
        seg = out[s:s + blk]
        seg[bad] = med[s:s + blk][bad]
    return out


def band_filters(rate):
    hi = min(VOICE_HI, 0.45 * rate)
    bp = signal.butter(8, [VOICE_LO, hi], btype='bandpass', fs=rate, output='sos')
    # NBFM de-emphasis: an integrator above 300 Hz (6 dB/octave), the inverse of the transmitter's
    # pre-emphasis; it also takes the edge off the hiss
    b, a = signal.bilinear([1.0], [1.0 / (2 * np.pi * 300.0), 1.0], fs=rate)
    return bp, (b, a)


def classify(y, rate):
    """'voice', 'tones' (SSTV, data) or 'carrier' (nothing on it) for a band-passed stretch."""
    n = int(rate * FRAME_S)
    hop = int(rate * HOP_S)
    if len(y) < n * 4:
        return 'carrier', 0.0, 0.0
    f, t, z = signal.stft(y, rate, nperseg=n, noverlap=n - hop, boundary=None, padded=False)
    band = (f >= VOICE_LO) & (f <= VOICE_HI)
    p = np.abs(z[band]) ** 2
    e = p.sum(axis=0) + 1e-14
    edb = 10 * np.log10(e)
    activity = float(np.percentile(edb, 90) - np.percentile(edb, 10))
    loud = e >= np.median(e)
    peak = np.argmax(p, axis=0)
    share = []
    for i in np.nonzero(loud)[0]:
        c = peak[i]
        share.append(p[max(0, c - 2):c + 3, i].sum() / e[i])
    tonal = float(np.median(share)) if share else 1.0
    if tonal >= TONAL_MAX:
        return 'tones', tonal, activity
    if activity < ACTIVITY_MIN_DB:
        return 'carrier', tonal, activity
    return 'voice', tonal, activity


def denoise(y, rate, noise_psd=None):
    """Wiener noise reduction with the decision-directed a-priori SNR (Ephraim & Malah)."""
    n = 512 if rate >= 16000 else 256
    hop = n // 4
    f, t, z = signal.stft(y, rate, nperseg=n, noverlap=n - hop)
    mag2 = np.abs(z) ** 2
    if noise_psd is None:
        e = mag2.sum(axis=0)
        quiet = e <= np.percentile(e, 20)           # the pauses between words
        noise_psd = np.mean(mag2[:, quiet], axis=1) if quiet.any() else np.percentile(mag2, 15, axis=1)
    noise = np.maximum(noise_psd, 1e-12)[:, None]
    post = mag2 / noise
    g = np.empty_like(post)
    prev = np.ones(post.shape[0])
    prev_mag2 = mag2[:, 0]
    alpha = 0.98
    for i in range(post.shape[1]):
        xi = alpha * (prev ** 2) * prev_mag2 / noise[:, 0] + (1 - alpha) * np.maximum(post[:, i] - 1, 0)
        gi = xi / (1 + xi)
        gi = np.maximum(gi, GAIN_FLOOR)
        g[:, i] = gi
        prev, prev_mag2 = gi, mag2[:, i]
    g = signal.medfilt2d(g.astype(np.float64), (3, 1))   # across frequency: fewer lone "musical" tones
    _, out = signal.istft(z * g, rate, nperseg=n, noverlap=n - hop)
    return out[:len(y)].astype(np.float32)


def level(y, rate):
    """About -20 dBFS while speaking, with a soft limiter for the peaks."""
    n = int(rate * 0.02)
    if len(y) < n:
        return y
    fr = y[:len(y) // n * n].reshape(-1, n)
    rms = np.sqrt(np.mean(fr ** 2, axis=1)) + 1e-9
    active = rms >= np.percentile(rms, 60)
    ref = np.sqrt(np.mean(rms[active] ** 2)) if active.any() else np.sqrt(np.mean(y ** 2)) + 1e-9
    y = y * (10 ** (TARGET_RMS_DB / 20) / ref)
    return (np.tanh(y * 1.4) / 1.4 * 0.89).astype(np.float32)   # peaks stay under -1 dBFS


def fade(y, rate):
    m = min(len(y) // 2, int(rate * 0.02))
    if m > 1:
        r = np.linspace(0, 1, m, dtype=np.float32)
        y[:m] *= r
        y[-m:] *= r[::-1]
    return y


def encode(wav_rate, y, out_m4a):
    with tempfile.NamedTemporaryFile(suffix='.wav', delete=False) as tmp:
        wav = tmp.name
    try:
        from scipy.io import wavfile
        wavfile.write(wav, wav_rate, (np.clip(y, -1, 1) * 32767).astype('<i2'))
        subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-i', wav, '-c:a', 'aac',
                        '-b:a', '40k', '-ac', '1', '-movflags', '+faststart', out_m4a + '.tmp.m4a'], check=True)
        os.replace(out_m4a + '.tmp.m4a', out_m4a)
    finally:
        os.unlink(wav)


def card(out_png, rate, total_s, start, segs, kinds, cleaned, freq, sat, label=None):
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    from matplotlib.patches import FancyBboxPatch
    bg, panel, grid, text, dim = '#0a1220', '#07101c', '#1c2d44', '#dbe4ee', '#8fa3b8'
    colour = sat_colours.colour(sat)
    fig = plt.figure(figsize=(8, 4.4), dpi=150)
    fig.patch.set_alpha(0)
    fig.patches.append(FancyBboxPatch((0.005, 0.005), 0.99, 0.99, boxstyle='round,pad=0,rounding_size=0.03',
                                      transform=fig.transFigure, facecolor=bg, edgecolor='#22344d',
                                      linewidth=1.2, zorder=-10))
    when = time.strftime('%d/%m/%Y %H:%M', time.localtime(start))
    title = label or '{} voice'.format(sat)
    fig.text(0.04, 0.93, '{} · {:.3f} MHz FM'.format(title, freq) if freq else title,
             color=text, fontsize=12, fontweight='bold')
    fig.text(0.96, 0.93, when, color=dim, fontsize=9, ha='right')
    # the pass: where a carrier was heard, voice in the satellite's colour
    ax = fig.add_axes([0.06, 0.74, 0.90, 0.09])
    ax.set_facecolor(panel)
    for (a, b), k in zip(segs, kinds):
        c = colour if k == 'voice' else ('#e0892b' if k == 'tones' else '#5d7390')
        ax.axvspan(a / 60, b / 60, color=c, alpha=0.95 if k == 'voice' else 0.6, lw=0)
    ax.set_xlim(0, total_s / 60)
    ax.set_yticks([])
    ax.tick_params(colors=dim, labelsize=7)
    for s in ax.spines.values():
        s.set_color(grid)
    ax.set_xlabel('minutes into the pass  ·  voice  /  tones  /  carrier only', color=dim, fontsize=7, labelpad=2)
    # the cleaned voice
    bx = fig.add_axes([0.06, 0.13, 0.90, 0.45])
    bx.set_facecolor(panel)
    if len(cleaned) > rate:
        f, t, s = signal.spectrogram(cleaned, rate, nperseg=512, noverlap=384)
        keep = f <= 3500
        db = 10 * np.log10(s[keep] + 1e-12)
        vmax = np.percentile(db, 99.5)
        bx.pcolormesh(t, f[keep] / 1000, db, shading='auto', cmap='magma', vmin=vmax - 60, vmax=vmax)
    bx.set_ylabel('kHz', color=dim, fontsize=8)
    bx.set_xlabel('seconds of voice (cleaned)', color=dim, fontsize=8)
    bx.tick_params(colors=dim, labelsize=7)
    for s in bx.spines.values():
        s.set_color(grid)
    fig.savefig(out_png, facecolor='none')
    plt.close(fig)


def main():
    args = sys.argv[1:]
    opts = {}
    for k in ('--freq', '--sat', '--label'):
        if k in args:
            i = args.index(k)
            opts[k] = args[i + 1]
            del args[i:i + 2]
    if len(args) != 4:
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    raw, rate, start, base = args[0], int(args[1]), float(args[2]), args[3]
    freq = float(opts.get('--freq', 0) or 0)
    sat = opts.get('--sat', 'ISS')
    x = read_raw(raw)
    total = len(x) / rate
    segs, ft, quiet = carrier_segments(x, rate)
    bp, (db, da) = band_filters(rate)

    kept, info, ignored, kinds = [], [], [], []
    for a, b in segs:
        piece = x[int(a * rate):int(b * rate)]
        piece = declick(piece)
        de = signal.lfilter(db, da, piece)
        y = signal.sosfiltfilt(bp, de).astype(np.float32)
        kind, tonal, act = classify(y, rate)
        kinds.append(kind)
        keep = kind == 'voice' or b - a >= KEEP_OTHER_S
        print('{}: signal at {} for {:.1f} s: {} (tonal {:.2f}, level range {:.1f} dB){}'.format(
            opts.get('--label') or sat, time.strftime('%H:%M:%S', time.localtime(start + a)), b - a, kind,
            tonal, act, '' if keep else ', too short, not kept'), file=sys.stderr)
        if not keep:
            ignored.append({'t': round(start + a, 2), 'dur': round(b - a, 2), 'kind': kind})
            continue
        plain = level(gate(signal.sosfiltfilt(bp, piece).astype(np.float32), rate, a, ft, quiet), rate)
        # speech gets the noise filter; tones and data would be spoilt by it, so they stay as heard
        clean = level(gate(denoise(y, rate), rate, a, ft, quiet), rate) if kind == 'voice' else plain
        kept.append((a, b, fade(clean, rate), fade(plain, rate), kind))

    if not kept:
        print('0 0 0')
        return
    gap = np.zeros(int(GAP_OUT_S * rate), np.float32)
    out_clean, out_plain, at = [], [], 0.0
    for a, b, c, p, k in kept:
        info.append({'t': round(start + a, 2), 'dur': round(len(c) / rate, 2), 'at': round(at, 2), 'kind': k})
        out_clean += [c, gap]
        out_plain += [p, gap]
        at += len(c) / rate + GAP_OUT_S
    clean = np.concatenate(out_clean[:-1])
    plain = np.concatenate(out_plain[:-1])
    encode(rate, clean, base + '.m4a')
    encode(rate, plain, base + '-raw.m4a')
    voice_s = round(sum(s['dur'] for s in info), 1)
    data = {'sat': sat, 'frequency': freq, 'start': int(start), 'end': int(start + total), 'segments': info,
            'ignored': ignored, 'voice_s': voice_s, 'file_s': round(len(clean) / rate, 2), 'made': int(time.time())}
    with open(base + '.json.tmp', 'w') as fh:
        json.dump(data, fh)
    os.replace(base + '.json.tmp', base + '.json')
    try:
        card(base + '.png', rate, total, start, segs, kinds, clean, freq, sat, opts.get('--label'))
    except Exception as e:                       # the picture is a nice-to-have
        print('voice card not drawn: {}'.format(e), file=sys.stderr)
    print('{} {} {}'.format(len(info), voice_s, sum(1 for s in info if s['kind'] == 'voice')))


if __name__ == '__main__':
    main()
