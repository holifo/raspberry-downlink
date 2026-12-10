#!/usr/bin/env python3
#
# Purpose: an ISS pass on the ISS's own RTL-SDR (two dongles): record the whole 2.38 MHz the
#          dongle sees, keep spectra of it and of the ISS channel for the pass's spectrogram, and FM
#          demodulate the ISS frequency on the way, like rtl_fm did.
#
#   rtl_sdr -s 2381400 -f <ISS MHz - 264.6 kHz> ... - | iq_fm.py OUT.npz CENTER_HZ TARGET_HZ [LIVE.json]
#                                                     [--extra HZ:AUDIO.raw]... [--iq HZ:IQ.cs16]...
#                                                     [--doppler DOPPLER.json] > audio
#
# stdin   unsigned 8-bit I/Q from rtl_sdr at RATE (2 381 400 S/s = 108 x 22 050: the decimation
#         steps are whole numbers, and the ISS frequency sits OFFSET (264.6 kHz = RATE / 9) above
#         the tuned centre, away from the dongle's DC spike, so the mixer is a 9-sample table)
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
# Chain: mix down by OFFSET -> /9 (264.6 kHz) -> /6 (44.1 kHz, +/-22 kHz: the FM signal and
# the ISS's +/-10 kHz Doppler on 70 cm) -> FM discriminator -> /2 -> DC removed -> 22 050 Hz.
# Every filter keeps its state between blocks, so the audio has no clicks at block edges.

import json
import os
import sys
import time

import numpy as np
from scipy import signal

RATE = 2381400
OFFSET = RATE // 9          # 264 600 Hz
AUDIO = RATE // 108         # 22 050 Hz
BLOCK = RATE // 10          # 0.1 s; a multiple of 108
NFFT = 8192                 # whole band: 290 Hz a point
FFTS_PER_BLOCK = 8          # spectra averaged per 0.1 s (40 per row)
BLOCKS_PER_ROW = 5          # a whole-band row every 0.5 s
ZN, ZHOP = 1024, 512        # ISS channel (44.1 kHz): 43 Hz a point, 50 % overlap
ZBLOCKS = 2                 # a channel row every 0.2 s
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

  def __init__(self, hz, path, center, target, iq=False, doppler=None):
    self.iq = iq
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
    step = self.step
    if self.doppler is not None and t is not None:        # follow the satellite: this block's Doppler
      d = float(np.interp(t, self.doppler[0], self.doppler[1])) * self.hz / self.target
      step = -2 * np.pi * (self.shift + d) / self.rate
    if step != self.step or self.table is None or len(self.table) < n:
      self.step = step                                    # the mixer: a table, turned once per block
      self.table = np.exp(1j * self.step * np.arange(max(n, BLOCK // 9 + 64))).astype(np.complex64)
    y = x * (self.table[:n] * np.complex64(np.exp(1j * self.phase)))
    self.phase = float((self.phase + self.step * n) % (2 * np.pi))
    if self.d1 is not None:
      y = self.d1(y)
    y = self.d2(y)
    if not len(y):
      return
    if self.iq:                       # complex 44.1 kHz, int16 I/Q (full scale = 1.0 at the input)
      v = np.empty(2 * len(y), np.float32)
      v[0::2], v[1::2] = y.real, y.imag
      self.out.write(np.clip(v * 16384, -32767, 32767).astype('<i2').tobytes())
      return
    prev = np.concatenate(([self.last], y[:-1]))
    self.last = y[-1]
    fm = np.angle(y * np.conj(prev)).astype(np.float32) * ((1 << 14) / np.pi)
    a, self.zi = signal.lfilter([1, -1], [1, -0.9995], self.d3(fm), zi=self.zi)
    self.out.write(np.clip(a, -32767, 32767).astype('<i2').tobytes())


def main():
  args = sys.argv[1:]
  extra, iqs, doppler = [], [], None
  while '--extra' in args:
    i = args.index('--extra')
    extra.append(args[i + 1])
    del args[i:i + 2]
  while '--iq' in args:
    i = args.index('--iq')
    iqs.append(args[i + 1])
    del args[i:i + 2]
  if '--doppler' in args:
    i = args.index('--doppler')
    try:
      d = json.load(open(args[i + 1]))
      if d:
        doppler = (np.array([p[0] for p in d], float), np.array([p[1] for p in d], float))
    except (OSError, ValueError, IndexError, TypeError):
      print('iq_fm.py: no Doppler table read, the IQ channels are not corrected', file=sys.stderr)
    del args[i:i + 2]
  if len(args) not in (3, 4):
    sys.exit('usage: iq_fm.py OUT.npz CENTER_HZ TARGET_HZ [LIVE.json] [--extra HZ:AUDIO.raw]... '
             '[--iq HZ:IQ.cs16]... [--doppler DOPPLER.json]  (u8 I/Q on stdin, audio on stdout)')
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
      channels.append(Channel(hz, path, center, target, iq, doppler if iq else None))
    else:
      print('iq_fm.py: {:.0f} Hz is outside the recorded band, not demodulated'.format(hz), file=sys.stderr)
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

  rows, times, zrows, ztimes = [], [], [], []
  acc, nacc = np.zeros(NFFT, np.float64), 0
  blocks, got, t0 = 0, 0, None        # rows are timed by the samples read (rtl_sdr runs in real
                                      # time; the pipe can deliver its first blocks in a burst)
  row_t = zrow_t = 0.0
  stdin, stdout = sys.stdin.buffer, sys.stdout.buffer
  while True:
    raw = stdin.read(BLOCK * 2)
    if len(raw) < 2 * 108:
      break
    n = (len(raw) // 2) // 108 * 108
    if t0 is None:
      t0 = time.time()
    now_t = t0 + got / RATE                 # time of this block's first sample
    if blocks % BLOCKS_PER_ROW == 0:
      row_t = now_t
    if blocks % ZBLOCKS == 0:
      zrow_t = now_t
    got += n
    u = np.frombuffer(raw[:2 * n], np.uint8).astype(np.float32)
    x = ((u[0::2] - 127.5) + 1j * (u[1::2] - 127.5)).astype(np.complex64) / 127.5

    blocks += 1
    # spectrum of the whole band
    seg = n // FFTS_PER_BLOCK
    for i in range(FFTS_PER_BLOCK):
      s = x[i * seg:i * seg + NFFT]
      if len(s) == NFFT:
        acc += np.abs(np.fft.fft(s * window)) ** 2
        nacc += 1
    wide = None
    if blocks % BLOCKS_PER_ROW == 0 and nacc:
      wide = np.fft.fftshift(acc / nacc)
      rows.append((10 * np.log10(wide + 1e-12)).astype(np.float16))
      times.append(row_t)
      acc[:], nacc = 0, 0

    # the ISS channel: FFTs with 50 % overlap, a row every 0.2 s (and the live panel's zoom)
    y1 = d1(x * mix[:n])
    y = d2(y1)
    xd = None
    for ch in channels:
      if not ch.near and xd is None:
        # the dongle's DC spike sits in the middle of the band: a channel taken from the full rate
        # can have it inside (437.550 is 10 kHz from the middle when the recording is tuned for
        # 437.825, v2.23.0): its slowly changing offset is taken out first
        dc = 0.8 * dc + 0.2 * complex(x.mean())
        xd = x - np.complex64(dc)
      ch.feed(y1 if ch.near else xd, now_t)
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

    # FM demodulation of the ISS frequency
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

  for ch in channels:
    ch.out.close()
  if rows:
    extra = {'zt': np.array(ztimes), 'zoom': np.stack(zrows), 'zoom_rate': RATE // 54} if zrows else {}
    np.savez_compressed(out_file, t=np.array(times), fft=np.stack(rows), rate=RATE,
                        center_hz=center, target_hz=target, **extra)


if __name__ == '__main__':
  try:
    main()
  except BrokenPipeError:
    pass
