#!/usr/bin/env python3
"""GENESIS FSK decoder for AMSAT-EA's HADES-SA (SpinnyONE, SO-127): its SSDV pictures.

    genesis.py IQ.cs16 RATE OUT_PREFIX [--ssdv SSDV_BIN] [--keep-packets]

IQ.cs16     the satellite's channel as complex int16 (I, Q interleaved) at RATE samples a second,
            Doppler taken out (iq_fm.py --iq ... --doppler)
OUT_PREFIX  pictures go to OUT_PREFIX-SSDV_<n>.jpg (one per image the pass carried, partial ones
            too), their packets to OUT_PREFIX-ssdv_<id>.bin
stdout      one JSON line per picture: {"file", "image_id", "packets", "of", "mode"}, then a last
            line {"frames": packets heard, "kinds": {"ssdv": n, "telemetry": n}, "ssdv": SSDV
            packets kept, "baud": rate heard}

The format, from AMSAT-EA's own decoder (github.com/AMSAT-EA/HADES-SA_SpinnyONE, CC BY 4.0) and
gr-satellites' HADES deframer (Daniel Estévez, GPL-3.0):
  - FSK, 800 baud (200 baud on alternate months), 1600 Hz between the tones, bytes MSB first
  - training bytes (0x55 for SSDV, 0xAA for telemetry), then the sync word 0xBF35, the size byte,
    then the packet: a first byte with the packet type (high nibble, 10 = SSDV) and the
    satellite's address (low nibble, 3 = HADES-SA), then the rest scrambled
  - the scrambler is AMSAT-EA's self-synchronising x^17 + x^12 + 1 with a quirk: it handles the
    7 high bits of each byte only, the lowest bit goes through unchanged and is not shifted in
  - an SSDV packet is 251 bytes after the size byte: the type byte, then a standard SSDV packet
    (image id, packet id, width, height, flags, MCU offset and index, 205 data bytes, CRC32,
    32 Reed-Solomon bytes); AMSAT-EA's ssdv-merge puts back 0x55 0x66 and the four bytes
    BF 35 FB <type> in front, which ssdv -d reads as the "callsign"

Every way the first bytes can be read (size byte there or not, descrambled from the first or the
second byte, both tone polarities) is tried, and only packets the ssdv tool accepts (its
Reed-Solomon and CRC checks) are kept, so a wrong guess costs nothing but time. Not yet tested on
a real HADES-SA pass: on simulated signals (the format above, scrambled and FSK-modulated with
noise and a frequency error).
"""
import json
import os
import re
import subprocess
import sys
import tempfile

import numpy as np
from scipy import signal

SYNC = 0xBF35
SSDV_LEN = 251                     # bytes after the size byte
SAT_ID = 3                         # HADES-SA's address
SPS = 8                            # samples per symbol after resampling
SHIFT = 800.0                      # Hz either side of the middle


def descramble(data, start):
    """AMSAT-EA's self-synchronising descrambler from byte `start` on (its 7-bit quirk included)."""
    out = bytearray(data)
    state = 1 << 16
    for j in range(start, len(out)):
        b8 = out[j]
        o = 0
        for k in range(7):
            b = (b8 >> (7 - k)) & 1
            o = (o << 1) | (b ^ ((state >> 16) ^ (state >> 11)) & 1)
            state = ((state << 1) | b) & 0x1FFFF
        out[j] = (o << 1) | (b8 & 1)
    return bytes(out)


def scramble(data, start):
    """The satellite's side (for tests): the same polynomial, fed with the output bits."""
    out = bytearray(data)
    state = 1 << 16
    for j in range(start, len(out)):
        b8 = out[j]
        o = 0
        for k in range(7):
            b = ((b8 >> (7 - k)) & 1) ^ ((state >> 16) ^ (state >> 11)) & 1
            o = (o << 1) | b
            state = ((state << 1) | b) & 0x1FFFF
        out[j] = (o << 1) | (b8 & 1)
    return bytes(out)


def read_iq(path):
    raw = np.fromfile(path, dtype='<i2').astype(np.float32)
    if len(raw) < 4:
        return np.zeros(0, np.complex64)
    raw = raw[:len(raw) // 2 * 2]
    return (raw[0::2] + 1j * raw[1::2]).astype(np.complex64) / 16384


def track_offset(iq, rate, baud, span=3000.0):
    """The frequency error every half second: where the two tones (+/-SHIFT) are strongest.
    The Doppler is already taken out from the TLE; this follows what is left (orbit and
    oscillator errors, a kHz or two)."""
    blk = int(rate * 0.5)
    nfft = 8192
    freqs = np.fft.fftfreq(nfft, 1 / rate)
    order = np.argsort(freqs)
    fs = freqs[order]
    cand = np.arange(-span, span + 1, 10.0)
    centres, offs = [], []
    kern = np.ones(max(1, int(baud / (rate / nfft)))) / max(1, int(baud / (rate / nfft)))
    for a in range(0, len(iq) - nfft, blk):
        seg = iq[a:a + blk]
        _, p = signal.welch(seg, rate, nperseg=min(nfft, len(seg)), nfft=nfft, return_onesided=False,
                            detrend=False)
        p = np.convolve(p[order], kern, mode='same')
        score = np.interp(cand - SHIFT, fs, p) + np.interp(cand + SHIFT, fs, p)
        centres.append(a + blk / 2)
        offs.append(cand[int(np.argmax(score))])
    if not offs:
        return np.zeros(len(iq))
    offs = signal.medfilt(np.array(offs), 5) if len(offs) >= 5 else np.array(offs)
    return np.interp(np.arange(len(iq)), centres, offs)


def soft_symbols(iq, rate, baud):
    """Non-coherent FSK: the energy at the upper tone minus the lower one over each symbol
    (matched filters), after following the leftover frequency error; resampled to SPS a symbol."""
    off = track_offset(iq, rate, baud)
    t = np.arange(len(iq)) / rate
    ph = 2 * np.pi * np.cumsum(off) / rate
    y = iq * np.exp(-1j * ph).astype(np.complex64)
    sym = max(1, int(round(rate / baud)))
    box = np.ones(sym, np.float32) / sym
    hi = np.convolve(y * np.exp(-2j * np.pi * SHIFT * t).astype(np.complex64), box, mode='same')
    lo = np.convolve(y * np.exp(2j * np.pi * SHIFT * t).astype(np.complex64), box, mode='same')
    e = np.abs(hi) ** 2 - np.abs(lo) ** 2
    e /= (np.abs(hi) ** 2 + np.abs(lo) ** 2 + 1e-9)
    up, down = SPS * baud, rate
    g = np.gcd(int(up), int(down))
    return signal.resample_poly(e, int(up // g), int(down // g)).astype(np.float32)


def find_syncs(bits, maxerr=1):
    """Bit positions right after each sync word (0xBF35, up to maxerr bits wrong)."""
    want = np.array([(SYNC >> (15 - i)) & 1 for i in range(16)], np.int8)
    n = len(bits) - 16
    if n <= 0:
        return []
    from numpy.lib.stride_tricks import sliding_window_view
    win = sliding_window_view(bits, 16)
    err = np.count_nonzero(win != want, axis=1)
    hits = np.nonzero(err <= maxerr)[0]
    out, last = [], -100
    for h in hits:                      # one hit per word (a 1-error neighbour is the same word)
        if h - last > 8:
            out.append(int(h) + 16)
            last = h
    return out


TRAIN = {'ssdv': 0x5555, 'telemetry': 0xAAAA}     # the training bytes before the sync word


def training(bits, pos, maxerr=1):
    """What the 16 bits before the sync word say: 'ssdv' (0x55 0x55), 'telemetry' (0xAA 0xAA) or
    None. On noise a 16-bit sync word with one error turns up thousands of times a pass, the
    training bytes before it as well about once (v2.23.0: a HADES-SA pass showed "2583 frames")."""
    a = pos - 32
    if a < 0:
        return None
    seg = bits[a:a + 16]
    for kind, word in TRAIN.items():
        want = np.array([(word >> (15 - i)) & 1 for i in range(16)], np.int8)
        if np.count_nonzero(seg != want) <= maxerr:
            return kind
    return None


def to_bytes(bits, pos, n):
    seg = bits[pos:pos + 8 * n]
    if len(seg) < 8 * n:
        return None
    return np.packbits(seg.astype(np.uint8)).tobytes()


def plausible(pkt):
    """A quick look before asking ssdv: type 10 (SSDV) from HADES-SA (that byte isn't scrambled;
    the rest may still hold errors the Reed-Solomon code fixes)."""
    return pkt[0] == (10 << 4 | SAT_ID)


class SsdvCheck:
    """Asks the ssdv tool whether a packet is good (Reed-Solomon fixes, then CRC)."""

    def __init__(self, ssdv_bin):
        self.bin = ssdv_bin
        self.tmp = tempfile.mkdtemp(prefix='genesis-')

    def ok(self, pkt256):
        """(image id, packet id) as the corrected packet says, or None when it isn't good."""
        p = os.path.join(self.tmp, 'one.bin')
        with open(p, 'wb') as f:
            f.write(pkt256)
        r = subprocess.run([self.bin, '-d', '-v', p, os.path.join(self.tmp, 'one.jpg')],
                           capture_output=True, text=True)
        out = r.stdout + r.stderr
        m = re.search(r'Image ID: (\d+).*?Packet ID: (\d+)', out)
        if 'Read 1 packets' not in out or not m:
            return None
        return int(m.group(1)), int(m.group(2))


def file_packet(pkt):
    """The 256-byte SSDV packet ssdv -d reads (AMSAT-EA's ssdv-merge layout)."""
    return b'\x55\x66\xbf\x35\xfb' + pkt


def decode(iq, rate, check):
    """SSDV packets {(image, packet id): 256 bytes}, packets heard {kind: n} (a sync word with
    its training bytes before it, once each), baud heard."""
    found, sync_at, heard = {}, {}, None
    for baud in (800, 200):
        if len(iq) < rate // 10 or heard:          # the rate it used this month is enough
            break
        x = soft_symbols(iq, rate, baud)
        got = 0
        for pol in (1, -1):
            for ph in range(SPS):
                bits = ((pol * x[ph::SPS]) > 0).astype(np.int8)
                for pos in find_syncs(bits):
                    kind = training(bits, pos)
                    if kind:                                    # one count per packet, whatever the phase
                        sync_at.setdefault((baud, pos // 64), kind)
                    for skip in (8, 0):                 # the size byte, or straight to the packet
                        raw = to_bytes(bits, pos + skip, SSDV_LEN)
                        if raw is None:
                            continue
                        for start in (1, 0, None):     # descrambled after the type byte, all, none
                            pkt = raw if start is None else descramble(raw, start)
                            if not plausible(pkt):
                                continue
                            if (pkt[1], pkt[2] << 8 | pkt[3]) in found:   # heard already (clean)
                                break
                            full = file_packet(pkt)
                            key = check.ok(full)        # ids from the corrected packet
                            if key:
                                if key not in found:
                                    found[key] = full
                                    got += 1
                                break
        if got or any(k[0] == baud for k in sync_at):
            heard = baud
    kinds = {}
    for (b, _), kind in sync_at.items():
        if b == heard:
            kinds[kind] = kinds.get(kind, 0) + 1
    return found, kinds, heard


def write_pictures(found, prefix, ssdv_bin):
    """One .bin and JPEG per image id, packets in order; JSON line per picture."""
    lines = []
    for n, img in enumerate(sorted({k[0] for k in found}), 1):
        keys = sorted(k for k in found if k[0] == img)
        binf = f'{prefix}-ssdv_{img:03d}.bin'
        with open(binf, 'wb') as f:
            for k in keys:
                f.write(found[k])
        jpg = f'{prefix}-SSDV_{n}.jpg'
        r = subprocess.run([ssdv_bin, '-d', binf, jpg], capture_output=True, text=True)
        if not os.path.isfile(jpg) or os.path.getsize(jpg) < 100:
            continue
        last = keys[-1][1]
        lines.append({'file': jpg, 'image_id': img, 'packets': len(keys), 'of': last + 1,
                      'mode': 'SSDV (GENESIS FSK)'})
    return lines


def main(argv):
    if len(argv) < 3:
        print(__doc__)
        return 1
    path, rate, prefix = argv[0], int(argv[1]), argv[2]
    ssdv_bin = 'ssdv'
    if '--ssdv' in argv:
        ssdv_bin = argv[argv.index('--ssdv') + 1]
    keep = '--keep-packets' in argv
    iq = read_iq(path)
    check = SsdvCheck(ssdv_bin)
    found, kinds, heard = decode(iq, rate, check)
    pics = write_pictures(found, prefix, ssdv_bin)
    for p in pics:
        print(json.dumps(p))
    if not keep:
        for img in {k[0] for k in found}:
            try:
                os.remove(f'{prefix}-ssdv_{img:03d}.bin')
            except OSError:
                pass
    print(json.dumps({'frames': sum(kinds.values()), 'kinds': kinds, 'ssdv': len(found), 'baud': heard}))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
