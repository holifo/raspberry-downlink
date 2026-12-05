#!/usr/bin/env python3
"""A simulated HADES-SA SSDV transmission, for testing genesis.py and the station's chain.

    fake_genesis.py JPEG OUT.cs16 [--rate 44100] [--baud 800] [--snr 12] [--offset 300]
                    [--drop 0.1] [--image 7] [--ssdv ssdv] [--no-size] [--invert]

The JPEG is cut into SSDV packets with the ssdv tool, each sent the way HADES-SA sends them
(genesis.py's notes): 0x55 training, sync 0xBF35, a size byte, the type byte 0xA3, the SSDV
packet without its first six bytes, scrambled from the second byte; FSK with 1600 Hz between the
tones, as complex int16 at RATE (iq_fm.py --iq's format). --snr is the signal to noise ratio in
the 4 kHz around the signal, --offset a frequency error, --drop the share of packets lost.
"""
import argparse
import os
import subprocess
import sys
import tempfile

import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'image_processors'))
import genesis  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('jpeg')
    ap.add_argument('out')
    ap.add_argument('--rate', type=int, default=44100)
    ap.add_argument('--baud', type=int, default=800)
    ap.add_argument('--snr', type=float, default=12)
    ap.add_argument('--offset', type=float, default=300)
    ap.add_argument('--drop', type=float, default=0.0)
    ap.add_argument('--image', type=int, default=7)
    ap.add_argument('--ssdv', default='ssdv')
    ap.add_argument('--no-size', action='store_true')
    ap.add_argument('--invert', action='store_true')
    a = ap.parse_args()

    tmp = tempfile.mkdtemp()
    pk = os.path.join(tmp, 'p.bin')
    subprocess.run([a.ssdv, '-e', '-c', 'HADES', '-i', str(a.image), a.jpeg, pk], check=True,
                   capture_output=True)
    data = open(pk, 'rb').read()
    packets = [data[i:i + 256] for i in range(0, len(data), 256)]
    rng = np.random.default_rng(1)
    bits = []

    def put(bs):
        for b in bs:
            bits.extend((b >> (7 - k)) & 1 for k in range(8))

    put(b'\x55' * 40)                                   # idle before the first one
    sent = 0
    for p in packets:
        if rng.random() < a.drop:
            continue
        pkt = bytes([0xA3]) + p[6:]                     # type byte, then the SSDV packet
        assert len(pkt) == genesis.SSDV_LEN
        air = genesis.scramble(pkt, 1)
        put(b'\x55' * 16 + b'\xbf\x35' + (b'' if a.no_size else b'\xfa') + air + b'\x55\x55')
        sent += 1
    put(b'\x55' * 40)
    sym = np.array(bits, np.float32) * 2 - 1
    if a.invert:
        sym = -sym
    sps = a.rate / a.baud
    n = int(len(sym) * sps)
    idx = np.minimum((np.arange(n) / sps).astype(int), len(sym) - 1)
    freq = sym[idx] * genesis.SHIFT + a.offset
    phase = 2 * np.pi * np.cumsum(freq) / a.rate
    x = np.exp(1j * phase)
    # noise for the SNR in 4 kHz: total noise power over the whole rate
    npow = 10 ** (-a.snr / 10) * a.rate / 4000
    x = x + np.sqrt(npow / 2) * (rng.standard_normal(n) + 1j * rng.standard_normal(n))
    x *= 0.25
    v = np.empty(2 * n, np.float32)
    v[0::2], v[1::2] = x.real, x.imag
    np.clip(v * 16384, -32767, 32767).astype('<i2').tofile(a.out)
    print(f'{sent} of {len(packets)} packets sent, {n / a.rate:.1f} s')


if __name__ == '__main__':
    main()
