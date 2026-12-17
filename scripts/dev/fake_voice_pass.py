#!/usr/bin/env python3
"""Make a fake rtl_fm recording of an ISS voice pass, for testing voice_clean.py.

  fake_voice_pass.py OUT.raw SECONDS EVENT…

EVENT is START:KIND[:ARG][:CNR_DB] with KIND voice (ARG a WAV file of speech), babble (ARG
seconds of speech-like sound: a voiced pitch with moving formants and syllables, for tests on a
machine without a speech synthesizer), tone (SSTV-like tones), carrier (an unmodulated carrier) or
none. Outside the events there is no signal: the
discriminator gives hiss. The signal is narrow FM (5 kHz deviation, pre-emphasis 6 dB/octave
from 300 Hz) with a slow Doppler drift of ±3.5 kHz, demodulated like rtl_fm -M fm -s 32000
-r 16000 (polar discriminator, then pairs averaged), so the output is what receive_sat.sh records (rtl_fm).
"""

import sys

import numpy as np
from scipy import signal
from scipy.io import wavfile

FS = 32000          # rtl_fm -s
OUT = 16000         # rtl_fm -r
DEV = 5000.0


def speech(path):
    r, a = wavfile.read(path)
    a = a.astype(np.float64)
    if a.ndim > 1:
        a = a.mean(axis=1)
    a /= np.max(np.abs(a)) + 1e-9
    a = signal.resample_poly(a, FS, r)
    # microphone band and the transmitter's pre-emphasis (a differentiator above 300 Hz)
    a = signal.sosfilt(signal.butter(4, [300, 3000], 'bandpass', fs=FS, output='sos'), a)
    b, aa = signal.bilinear([1 / (2 * np.pi * 300), 1], [1 / (2 * np.pi * 3000), 1], fs=FS)
    a = signal.lfilter(b, aa, a)
    return a / (np.max(np.abs(a)) + 1e-9)


def babble(n, rng):
    """Speech-like sound: a 100-180 Hz voice with two moving formants, 4-5 syllables a second and
    pauses between phrases."""
    t = np.arange(n) / FS
    f0 = 140 + 30 * np.sin(2 * np.pi * 0.4 * t) + 10 * rng.standard_normal(n).cumsum() / np.sqrt(FS) / 50
    ph = 2 * np.pi * np.cumsum(f0) / FS
    x = sum(np.sin(k * ph) / k ** 0.7 for k in range(1, 25))
    out = np.zeros(n)
    for f1, f2 in ((700, 1200), (300, 2300), (500, 1800)):   # three vowels mixed in turn
        w = 0.5 + 0.5 * np.sin(2 * np.pi * (0.7 + f1 / 1000) * t)
        for fc in (f1, f2):
            b = signal.butter(2, [fc * 0.85, fc * 1.15], 'bandpass', fs=FS, output='sos')
            out += w * signal.sosfilt(b, x)
    syl = np.clip(np.sin(2 * np.pi * 4.3 * t), 0, None) ** 0.6
    phrase = (np.sin(2 * np.pi * 0.25 * t) > -0.6).astype(float)
    out *= syl * phrase
    out = signal.sosfilt(signal.butter(4, [300, 3000], 'bandpass', fs=FS, output='sos'), out)
    b, aa = signal.bilinear([1 / (2 * np.pi * 300), 1], [1 / (2 * np.pi * 3000), 1], fs=FS)
    out = signal.lfilter(b, aa, out)
    return out / (np.max(np.abs(out)) + 1e-9)


def tones(n):
    t = np.arange(n) / FS
    f = 1500 + 400 * np.sin(2 * np.pi * 0.7 * t) + 300 * np.sign(np.sin(2 * np.pi * 3.3 * t))   # SSTV-ish
    return np.sin(2 * np.pi * np.cumsum(f) / FS) * 0.8


def main():
    out, total = sys.argv[1], float(sys.argv[2])
    n = int(total * FS)
    rng = np.random.default_rng(7)
    mod = np.zeros(n)
    present = np.zeros(n, bool)
    cnr = np.full(n, -40.0)
    for ev in sys.argv[3:]:
        parts = ev.split(':')
        s0, kind = float(parts[0]), parts[1]
        i0 = int(s0 * FS)
        if kind == 'voice':
            a = speech(parts[2])
            c = float(parts[3]) if len(parts) > 3 else 15
        elif kind == 'babble':
            a = babble(int(float(parts[2]) * FS), rng)
            c = float(parts[3]) if len(parts) > 3 else 15
        elif kind == 'tone':
            a = tones(int(float(parts[2]) * FS))
            c = float(parts[3]) if len(parts) > 3 else 15
        elif kind == 'carrier':
            a = np.zeros(int(float(parts[2]) * FS))
            c = float(parts[3]) if len(parts) > 3 else 15
        else:
            continue
        a = a[:max(0, n - i0)]
        mod[i0:i0 + len(a)] = a
        present[i0:i0 + len(a)] = True
        cnr[i0:i0 + len(a)] = c
    t = np.arange(n) / FS
    doppler = 3500 * np.cos(np.pi * t / total)                 # +3.5 kHz at AOS, -3.5 kHz at LOS
    phase = 2 * np.pi * np.cumsum(DEV * mod + doppler) / FS
    amp = np.where(present, 10 ** (cnr / 20), 0.0)
    # noise in the receiver's 32 kHz: CNR measured in a 15 kHz channel
    noise = (rng.standard_normal(n) + 1j * rng.standard_normal(n)) * np.sqrt(FS / 15000 / 2)
    iq = amp * np.exp(1j * phase) + noise
    d = np.angle(iq[1:] * np.conj(iq[:-1]))
    d = np.concatenate([[0], d])
    pcm = d * (1 << 14) / np.pi                                # rtl_fm's scaling
    pcm = pcm[:len(pcm) // 2 * 2].reshape(-1, 2).mean(axis=1)  # -r 16000: pairs averaged
    np.clip(pcm, -32768, 32767).astype('<i2').tofile(out)
    print('wrote {} s at {} Hz to {}'.format(total, OUT, out))


if __name__ == '__main__':
    main()
