#!/usr/bin/env python3
#
# Purpose: an ISS pass on the ISS's own RTL-SDR (two dongles): record the whole 2.38 MHz the
#          dongle sees, keep spectra of it and of the ISS channel for the pass's spectrogram, and FM
#          demodulate the ISS frequency on the way, like rtl_fm did.
#
#   rtl_sdr -s 2381400 -f <ISS MHz - 264.6 kHz> ... - | iq_fm.py OUT.npz CENTER_HZ TARGET_HZ [LIVE.json]
#                                                     [--extra HZ:AUDIO.raw]... [--iq HZ:IQ.cs16]...
#                                                     [--doppler DOPPLER.json] [--follow HZ]... [--notch HZ]...
#                                                     [--tap HZ:IQ.cs16]... [--s16] > audio
#
# stdin   unsigned 8-bit I/Q from rtl_sdr at RATE (2 381 400 S/s = 108 x 22 050: the decimation
#         steps are whole numbers, and the ISS frequency sits OFFSET (264.6 kHz = RATE / 9) above
#         the tuned centre, away from the dongle's DC spike, so the mixer is a 9-sample table)
#         --s16 (v1.25.0): signed 16-bit I/Q instead, from an SDRplay, Airspy or MiriSDR (sdrplay_rx.c, sdr_rx.c)
# stdout  FM audio, signed 16-bit mono at 22 050 Hz, scaled like rtl_fm's (direwolf and
#         sstv_decode.py read it as before)
# OUT.npz t (epoch per row, every 0.5 s), fft (rows x 8192, dB, centred on the tuned frequency:
#         290 Hz a point), zt / zoom (every 0.2 s, rows x 1024 dB of the ISS channel, +/-22 kHz
#         around the ISS frequency: 43 Hz a point), rate, zoom_rate, center_hz, target_hz:
#         spectrogram.py render-iq draws the card and the full-resolution pictures from it
#
# LIVE.json (optional) is rewritten once a second for the Passes page's live ISS panel
#         (PassesController::issliveAction): {t, wide: 512 dB values of the whole band, zoom: 256
#         dB values of the ISS channel (+/-22 kHz around the ISS frequency), audio: dB of the FM
#         audio 0-3 kHz (SSTV's tones), level: dB of the channel's peak over its median}
#
# --extra HZ:AUDIO.raw (v1.53.1) demodulates another FM channel of the same recording into its
#         own file, like stdout (s16 mono, 22 050 Hz): the ISS's cross-band repeater (437.800 MHz,
#         people talking) beside its APRS (437.825). Within +/-40 kHz of TARGET it is taken from the
#         264.6 kHz stage (cheap: a mixer and the /6 filter); further away it gets its own chain
#         from the full rate.
#
# --iq HZ:IQ.cs16 (v2.12.0) writes another channel as complex samples instead of FM audio: 44 100
#         S/s, int16 I and Q interleaved (gr_satellites --rawint16 --iq), +/-19.8 kHz: the digital
#         picture downlinks (SSDV, file transfers: 9k6 BPSK/GFSK, GMSK, GENESIS FSK) that are decoded
#         after the pass (digital_decode.py). With --doppler (a JSON list [[epoch, Hz], ...] of the
#         Doppler shift at TARGET, every few seconds, from spectrogram.doppler) the channel follows
#         the satellite: its shift is scaled to its own frequency and taken out, so the decoders see
#         the signal within a few hundred Hz of the middle.
#
# --follow HZ (v1.19.0) makes the FM channel on HZ (the target or an --extra one) follow the
#         satellite with the same table and narrows it to +/-9 kHz before the discriminator, instead of
#         +/-19.8 kHz with room for the Doppler: 3.4 dB less noise, for SSTV. Needs --doppler.
#
# --tap HZ:IQ.cs16 (v1.27.0) keeps the samples of a followed FM channel too (44 100 S/s, int16 I and Q),
#         the expected Doppler taken out but not narrowed yet: signal_find.py finds the signal's true place in
#         them after the pass and demodulates it again there. Nearly free: the channel is made anyway.
#
# --notch HZ (v1.21.0) takes steady lines out of the FM channel on HZ before the discriminator. A
#         switching power supply near the antenna puts carriers on fixed frequencies, and one inside the
#         channel takes the discriminator over: every weaker packet is lost. For APRS only: packets come
#         and go, but a picture's or a voice's carrier near the horizon hardly moves and would go too.
#
# Chain: mix down by OFFSET -> /9 (264.6 kHz) -> /6 (44.1 kHz, +/-22 kHz: the FM signal and
# the ISS's +/-10 kHz Doppler on 70 cm) -> FM discriminator -> /2 -> DC removed -> 22 050 Hz.
# Every filter keeps its state between blocks, so the audio has no clicks at block edges.

import json
import os
import queue
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from scipy import fft, signal

RATE = 2381400
OFFSET = RATE // 9          # 264 600 Hz
AUDIO = RATE // 108         # 22 050 Hz
BLOCK = RATE // 10          # 0.1 s; a multiple of 108
NFFT = 8192                 # whole band: 290 Hz a point
FFTS_PER_BLOCK = 8          # spectra averaged per 0.1 s (40 per row)
BLOCKS_PER_ROW = 5          # a whole-band row every 0.5 s
ZN, ZHOP = 1024, 512        # ISS channel (44.1 kHz): 43 Hz a point, 50 % overlap
ZBLOCKS = 2                 # a channel row every 0.2 s
NARROW = 9000               # Hz, half the width of a followed FM channel (SSTV: 3-5 kHz of deviation)
AHEAD = 200                 # blocks read ahead at most: 20 s, 95 MB
LINE_N = 4096               # the lines of a 44.1 kHz channel are looked for in steps of 10.8 Hz
LINE_ROWS = 40              # ... over this many spectra, one every 0.5 s: 20 s
LINE_DB = 12                # ... where they stay this much over the noise beside them
LINE_MOST = 0.25            # never take out more than this part of a channel
LIVE_BLOCKS = 10            # the live panel's file once a second


class Decimator:
  """FIR low-pass + keep every d-th sample, stateful across blocks (overlap-save with upfirdn)."""

  def __init__(self, d, cutoff, k=8):
    self.d = d
    self.h = signal.firwin(k * d + 1, cutoff).astype(np.float32)   # len - 1 is a multiple of d
    self.buf = None

  def __call__(self, x):
    buf = x if self.buf is None else np.concatenate((self.buf, x))
    L, d = len(self.h), self.d
    if len(buf) < L:
      self.buf = buf
      return buf[:0]
    n = (len(buf) - L) // d + 1
    full = signal.upfirdn(self.h, buf[:(n - 1) * d + L], down=d)
    out = full[(L - 1) // d:(L - 1) // d + n]
    self.buf = buf[n * d:]
    return out.astype(buf.dtype, copy=False)


class Mixer:
  """Moves a signal at rate down by hz, its phase kept from block to block."""

  def __init__(self, rate):
    self.rate, self.phase = rate, 0.0

  def __call__(self, y, hz):
    step = -2 * np.pi * hz / self.rate
    y = y * np.exp(1j * (self.phase + step * np.arange(len(y)))).astype(np.complex64)
    self.phase = float((self.phase + step * len(y)) % (2 * np.pi))
    return y


class Reader(threading.Thread):
  """Reads rtl_sdr's samples ahead in their own thread, up to AHEAD blocks (v1.20.1): when the station is
  busy for a moment they wait here instead of being lost in the dongle."""

  def __init__(self, stream, size=2):
    super().__init__(daemon=True)
    self.stream, self.q, self.size = stream, queue.Queue(AHEAD), size      # size: bytes a sample
    self.first = self.end = None
    self.most = self.bytes = 0
    self.start()

  def run(self):
    try:
      while True:
        raw = self.stream.read(BLOCK * self.size)
        self.end = time.monotonic()
        self.first = self.first or self.end - len(raw) / self.size / RATE
        self.bytes += len(raw)
        self.q.put(raw)
        self.most = max(self.most, self.q.qsize())
        if len(raw) < BLOCK * self.size:
          break
    finally:
      self.q.put(b'')

  def report(self):
    """A line for the log when samples were lost (the recording is shorter than the time it took)
    or the station only just kept up."""
    took, got = (self.end or 0) - (self.first or 0), self.bytes / self.size / RATE
    if took > 20 and got < 0.98 * took:
      return ('iq_fm.py: {:.0f} % of the samples were lost ({:.0f} s recorded in {:.0f} s): this computer could '
              'not keep up, pictures and data will be damaged').format(100 * (1 - got / took), got, took)
    if self.most > AHEAD // 2:
      return 'iq_fm.py: up to {:.0f} s behind the receiver, nothing lost'.format(self.most / 10)
    return None


class Notch:
  """Takes the steady lines out of a 44.1 kHz channel (overlapping spectra, added up again). The
  output is LINE_N samples behind the input until end() gives the rest, and as long as the input."""

  def __init__(self):
    self.win = np.sqrt(signal.get_window('hann', LINE_N)).astype(np.float32)
    self.hop = LINE_N // 2
    self.buf = np.zeros(self.hop, np.complex64)     # half a window ahead, so the first samples count
    self.tail = np.zeros(self.hop, np.complex64)
    self.skip = self.hop
    self.rows, self.n = [], 0
    self.acc = np.zeros(LINE_N)
    self.mask = None                                # the bins to take out, or None
    self.most = 0                                   # Hz taken out at most, for the log

  def look(self):
    """Which lines are there: the lower quartile over time, so what comes and goes (packets) doesn't
    count."""
    low = 10 * np.log10(np.percentile(np.stack(self.rows), 25, axis=0) + 1e-20)
    floor = np.median(np.lib.stride_tricks.sliding_window_view(np.pad(low, 128, mode='wrap'), 257), axis=1)
    hot = low > floor + LINE_DB
    if hot.any():
      hot = np.convolve(np.pad(hot, 3, mode='wrap'), np.ones(7), 'valid') > 0     # and its skirts
    if not hot.any() or hot.mean() > LINE_MOST:
      self.mask = None
      return
    self.mask = (~hot).astype(np.float32)
    self.most = max(self.most, int(hot.sum() * 44100 / LINE_N))

  def __call__(self, y):
    self.buf = np.concatenate((self.buf, y))
    out = []
    while len(self.buf) >= LINE_N:
      f = fft.fft(self.buf[:LINE_N] * self.win)
      self.acc += f.real ** 2 + f.imag ** 2
      self.n += 1
      if self.n % 11 == 0:                          # a spectrum every 0.51 s
        self.rows = self.rows[1 - LINE_ROWS:] + [self.acc / 11]
        self.acc = np.zeros(LINE_N)
        if len(self.rows) >= LINE_ROWS // 4:        # after 5 s already, then sharper
          self.look()
      if self.mask is not None:
        f *= self.mask
      z = fft.ifft(f) * self.win
      out.append(self.tail + z[:self.hop])
      self.tail = z[self.hop:]
      self.buf = self.buf[self.hop:]
    if not out:
      return y[:0]
    out = np.concatenate(out).astype(np.complex64)
    cut = min(self.skip, len(out))
    self.skip -= cut
    return out[cut:]

  def end(self):
    """What is still inside, without the padding that pushes it out."""
    left = len(self.buf)                            # the samples not given back yet: buf and no more
    return self(np.zeros(LINE_N, np.complex64))[:left]


def int16_iq(y):
  """Complex samples as int16 I/Q (full scale = 1.0 at the input)."""
  v = np.empty(2 * len(y), np.float32)
  v[0::2], v[1::2] = y.real, y.imag
  return np.clip(v * 16384, -32767, 32767).astype('<i2').tobytes()


class Narrow:
  """A 44.1 kHz channel narrowed to +/-NARROW, for a signal kept in its middle; with doppler
  ((times, Hz)) and scale it is brought there first."""

  def __init__(self, doppler=None, scale=1.0, tap=None):
    self.tap = open(tap, 'wb') if tap else None
    self.lp = Decimator(1, NARROW / 22050, k=96)
    self.doppler, self.scale, self.phase = doppler, scale, 0.0

  def __call__(self, y, t):
    if self.doppler is not None and len(y):
      f = np.interp(t + np.arange(len(y)) / 44100, *self.doppler) * self.scale
      ph = self.phase - 2 * np.pi * np.cumsum(f) / 44100
      self.phase = float(ph[-1] % (2 * np.pi))
      y = (y * np.exp(1j * ph)).astype(np.complex64)
    if self.tap and len(y):
      self.tap.write(int16_iq(y))
    return self.lp(y)


def write_live(path, wide, zoom, audio):
  def db(a):
    return [round(float(v), 1) for v in 10 * np.log10(a + 1e-12)]
  z = 10 * np.log10(zoom + 1e-12)
  out = {'t': round(time.time(), 1), 'wide': db(wide.reshape(512, -1).max(axis=1)),
         'zoom': db(zoom.reshape(256, -1).max(axis=1)), 'audio': db(audio),
         'level': round(float(z.max() - np.median(z)), 1)}
  tmp = path + '.tmp'
  try:
    with open(tmp, 'w') as f:
      json.dump(out, f, separators=(',', ':'))
    os.replace(tmp, path)
  except OSError:
    pass


class Channel:
  """Another FM channel of the recording (--extra): mixer, decimators and discriminator of its
  own, written to a file. near: taken from the 264.6 kHz stage (within +/-40 kHz of the target)."""

  def __init__(self, hz, path, center, target, iq=False, doppler=None, narrow=False, notch=False,
               tap=None):
    self.iq = iq
    self.narrow = Narrow(tap=tap) if narrow else None       # feed() already follows the satellite
    self.notch = Notch() if notch and not iq else None
    self.hz = hz
    self.doppler = doppler            # (times, Hz at target) or None
    self.target = target
    self.t = None                     # time of the next sample (set by feed)
    self.near = abs(hz - target) <= 40000
    self.rate = RATE // 9 if self.near else RATE
    self.shift = (hz - target) if self.near else (hz - center)
    self.step = -2 * np.pi * self.shift / self.rate
    self.phase = 0.0
    self.table = None
    # the Doppler of a far channel is taken out after its /9, where a new mixer table for every block
    # costs a ninth: at the full rate the station couldn't keep up (v1.20.1)
    self.follow = None if self.near or doppler is None else Mixer(RATE // 9)
    self.d1 = None if self.near else Decimator(9, 0.5 / 9, k=4)
    self.d2 = Decimator(6, 1.0 / 6 * 0.9, k=16)
    self.d3 = Decimator(2, 0.5 * 0.85, k=20)
    self.zi = np.zeros(1)
    self.last = np.complex64(1)
    self.out = open(path, 'wb')

  def feed(self, x, t=None):
    n = len(x)
    if not n:
      return
    step, d = self.step, 0.0
    if self.doppler is not None and t is not None:        # follow the satellite: this block's Doppler
      d = float(np.interp(t, self.doppler[0], self.doppler[1])) * self.hz / self.target
      if self.follow is None:
        step = -2 * np.pi * (self.shift + d) / self.rate
    if step != self.step or self.table is None or len(self.table) < n:
      self.step = step                                    # the mixer: a table, turned once per block
      self.table = np.exp(1j * self.step * np.arange(max(n, BLOCK // 9 + 64))).astype(np.complex64)
    table = self.table[:n]
    if min(self.phase, 2 * np.pi - self.phase) > 1e-4:    # whole turns in a block for most channels
      table = table * np.complex64(np.exp(1j * self.phase))
    y = x * table
    self.phase = float((self.phase + self.step * n) % (2 * np.pi))
    if self.d1 is not None:
      y = self.d1(y)
      if self.follow is not None and len(y):
        y = self.follow(y, d)
    y = self.d2(y)
    if not len(y):
      return
    if self.iq:                       # complex 44.1 kHz, int16 I/Q (full scale = 1.0 at the input)
      self.out.write(int16_iq(y))
      return
    self.fm(self.notch(y) if self.notch else y, t)

  def fm(self, y, t):
    if self.narrow and len(y):
      y = self.narrow(y, t)
    if not len(y):
      return
    prev = np.concatenate(([self.last], y[:-1]))
    self.last = y[-1]
    fm = np.angle(y * np.conj(prev)).astype(np.float32) * ((1 << 14) / np.pi)
    a, self.zi = signal.lfilter([1, -1], [1, -0.9995], self.d3(fm), zi=self.zi)
    self.out.write(np.clip(a, -32767, 32767).astype('<i2').tobytes())

  def close(self, t=None):
    if self.notch:
      self.fm(self.notch.end(), t)
    self.out.close()
    if self.narrow and self.narrow.tap:
      self.narrow.tap.close()


def main():
  args = sys.argv[1:]
  extra, iqs, follow, notches, doppler, taps = [], [], [], [], None, {}
  while '--extra' in args:
    i = args.index('--extra')
    extra.append(args[i + 1])
    del args[i:i + 2]
  while '--iq' in args:
    i = args.index('--iq')
    iqs.append(args[i + 1])
    del args[i:i + 2]
  while '--tap' in args:
    i = args.index('--tap')
    hz, _, path = args[i + 1].partition(':')
    taps[float(hz)] = path
    del args[i:i + 2]
  while '--follow' in args:
    i = args.index('--follow')
    follow.append(float(args[i + 1]))
    del args[i:i + 2]
  while '--notch' in args:
    i = args.index('--notch')
    notches.append(float(args[i + 1]))
    del args[i:i + 2]
  s16 = '--s16' in args
  if s16:
    args.remove('--s16')
  if '--doppler' in args:
    i = args.index('--doppler')
    try:
      d = json.load(open(args[i + 1]))
      if d:
        doppler = (np.array([p[0] for p in d], float), np.array([p[1] for p in d], float))
    except (OSError, ValueError, IndexError, TypeError):
      print('iq_fm.py: no Doppler table read, the channels are not corrected', file=sys.stderr)
    del args[i:i + 2]
  if len(args) not in (3, 4):
    sys.exit('usage: iq_fm.py OUT.npz CENTER_HZ TARGET_HZ [LIVE.json] [--extra HZ:AUDIO.raw]... '
             '[--iq HZ:IQ.cs16]... [--doppler DOPPLER.json] [--follow HZ]... [--tap HZ:IQ.cs16]... [--notch HZ]...  (u8 I/Q on stdin, audio on stdout)')
  out_file, center, target = args[0], float(args[1]), float(args[2])
  live = args[3] if len(args) == 4 else None
  channels = []
  for e, iq in [(e, False) for e in extra] + [(e, True) for e in iqs]:
    hz, _, path = e.partition(':')
    try:
      hz = float(hz)
    except ValueError:
      continue
    if abs(hz - center) < RATE * 0.45 and path:     # inside the band the dongle sees
      narrow = not iq and doppler is not None and hz in follow
      channels.append(Channel(hz, path, center, target, iq, doppler if iq or narrow else None, narrow,
                              hz in notches, taps.get(hz)))
    else:
      print('iq_fm.py: {:.0f} Hz is outside the recorded band, not demodulated'.format(hz), file=sys.stderr)
  far = [ch for ch in channels if not ch.near]
  pool = ThreadPoolExecutor(max(1, len(far)))
  AN = 1024                                       # audio FFT (22.05 kHz) for the live panel
  zwin, awin = np.hanning(ZN).astype(np.float32), np.hanning(AN).astype(np.float32)
  zacc, aacc = np.zeros(ZN), np.zeros(AN // 2 + 1)    # live panel (once a second)
  zrow, nz, zbuf = np.zeros(ZN), 0, np.zeros(0, np.complex64)
  abins = int(3000 / (AUDIO / AN)) + 1            # audio bins up to 3 kHz

  mix = np.exp(-2j * np.pi * OFFSET / RATE * np.arange(9)).astype(np.complex64)
  mix = np.tile(mix, BLOCK // 9)
  dc = 0j                                         # the band's DC offset (far channels, v2.23.0)
  d1 = Decimator(9, 0.5 / 9, k=4)               # 264.6 kHz, pass +/-66 kHz (37 taps: d2 does the rest)
  d2 = Decimator(6, 1.0 / 6 * 0.9, k=16)        # 44.1 kHz, pass +/-19.8 kHz
  d3 = Decimator(2, 0.5 * 0.85, k=20)           # audio 22 050 Hz, pass 9.4 kHz
  window = np.hanning(NFFT).astype(np.float32)
  b_dc, a_dc = [1, -1], [1, -0.9995]             # DC blocker (like rtl_fm -E dc)
  zi_dc = np.zeros(1)
  last = np.complex64(1)
  scale = (1 << 14) / np.pi                      # rtl_fm's discriminator scale

  notch = Notch() if target in notches else None
  narrow = Narrow(doppler, tap=taps.get(target)) if doppler is not None and target in follow else None
  rows, times, zrows, ztimes = [], [], [], []
  acc, nacc = np.zeros(NFFT, np.float64), 0
  blocks, got, t0 = 0, 0, None        # rows are timed by the samples read (rtl_sdr runs in real
                                      # time; the pipe can deliver its first blocks in a burst)
  row_t = zrow_t = 0.0
  reader, stdout = Reader(sys.stdin.buffer, 4 if s16 else 2), sys.stdout.buffer

  # FM demodulation of the ISS frequency, to stdout
  def demodulate(y, t):
    nonlocal last, zi_dc, stdout, aacc
    if narrow and len(y):
      y = narrow(y, t)
    if len(y):
      prev = np.concatenate(([last], y[:-1]))
      last = y[-1]
      fm = np.angle(y * np.conj(prev)).astype(np.float32) * scale
      a = d3(fm)
      a, zi_dc = signal.lfilter(b_dc, a_dc, a, zi=zi_dc)
      if live:
        for i in range(0, len(a) - AN + 1, AN):
          aacc += np.abs(np.fft.rfft(a[i:i + AN] * awin)) ** 2
      if stdout is not None:
        try:
          stdout.write(np.clip(a, -32767, 32767).astype('<i2').tobytes())
          stdout.flush()
        except BrokenPipeError:            # the decoder ended early: keep the spectrogram going
          stdout = None

  while True:
    raw = reader.q.get()
    if len(raw) < reader.size * 108:
      break
    n = (len(raw) // reader.size) // 108 * 108
    if t0 is None:
      t0 = time.time()
    now_t = t0 + got / RATE                 # time of this block's first sample
    if blocks % BLOCKS_PER_ROW == 0:
      row_t = now_t
    if blocks % ZBLOCKS == 0:
      zrow_t = now_t
    got += n
    if s16:
      u = np.frombuffer(raw, '<i2', 2 * n).astype(np.float32)
      u *= 1 / 32768
    else:
      u = np.frombuffer(raw, np.uint8, 2 * n).astype(np.float32)
      u -= 127.5
      u *= 1 / 127.5
    x = u.view(np.complex64)                # I, Q side by side are a complex number already

    blocks += 1
    # spectrum of the whole band
    seg = n // FFTS_PER_BLOCK
    for i in range(FFTS_PER_BLOCK):
      s = x[i * seg:i * seg + NFFT]
      if len(s) == NFFT:
        f = fft.fft(s * window)               # scipy's: single precision, twice as fast
        acc += f.real ** 2 + f.imag ** 2
        nacc += 1
    wide = None
    if blocks % BLOCKS_PER_ROW == 0 and nacc:
      wide = np.fft.fftshift(acc / nacc)
      rows.append((10 * np.log10(wide + 1e-12)).astype(np.float16))
      times.append(row_t)
      acc[:], nacc = 0, 0

    # the ISS channel: FFTs with 50 % overlap, a row every 0.2 s (and the live panel's zoom)
    if far:
      # the dongle's DC spike sits in the middle of the band: a channel taken from the full rate
      # can have it inside (437.550 is 10 kHz from the middle when the recording is tuned for
      # 437.825, v2.23.0): its slowly changing offset is taken out first
      dc = 0.8 * dc + 0.2 * complex(x.mean())
      x -= np.complex64(dc)
    busy = [pool.submit(ch.feed, x, now_t) for ch in far]      # the far ones on other processor cores
    y1 = d1(x * mix[:n])
    y = d2(y1)
    for ch in channels:
      if ch.near:
        ch.feed(y1, now_t)
    for b in busy:
      b.result()
    zbuf = np.concatenate((zbuf, y))
    i = 0
    while i + ZN <= len(zbuf):
      p = np.abs(np.fft.fft(zbuf[i:i + ZN] * zwin)) ** 2
      zrow += p
      zacc += p
      nz += 1
      i += ZHOP
    zbuf = zbuf[i:]
    if blocks % ZBLOCKS == 0 and nz:
      zrows.append((10 * np.log10(np.fft.fftshift(zrow / nz) + 1e-12)).astype(np.float16))
      ztimes.append(zrow_t)
      zrow[:], nz = 0, 0
    if live and blocks % LIVE_BLOCKS == 0 and wide is not None:
      write_live(live, wide, np.fft.fftshift(zacc), aacc[:abins])
      zacc[:], aacc[:] = 0, 0

    demodulate(notch(y) if notch else y, now_t)

  if blocks and notch:
    demodulate(notch.end(), now_t)
  for ch in channels:
    ch.close(now_t if blocks else None)
  if narrow and narrow.tap:
    narrow.tap.close()
  for hz, n in [(target, notch)] + [(ch.hz, ch.notch) for ch in channels]:
    if n and n.most:
      print('iq_fm.py: steady lines (local interference) taken out of {:.3f} MHz, {} Hz wide together'.format(
        hz / 1e6, n.most), file=sys.stderr)
  if reader.report():
    print(reader.report(), file=sys.stderr)
  if rows:
    extra = {'zt': np.array(ztimes), 'zoom': np.stack(zrows), 'zoom_rate': RATE // 54} if zrows else {}
    np.savez_compressed(out_file, t=np.array(times), fft=np.stack(rows), rate=RATE,
                        center_hz=center, target_hz=target, **extra)


if __name__ == '__main__':
  try:
    main()
  except BrokenPipeError:
    pass
