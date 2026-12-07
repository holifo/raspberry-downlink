#!/usr/bin/env python3
"""The RTL-SDR dongles on this station, and which one the ISS recorder uses.

  rtlsdr_list.py                       list them: index, maker, model, serial (tab-separated)
  rtlsdr_list.py pick WANT METEOR RX   print "<index> <mode>" for the ISS recording, mode being
                                       dedicated (its own dongle: records alongside the Meteors),
                                       shared (the Meteors' dongle: Meteor passes come first) or
                                       none (no RTL-SDR: prints "- none")
  rtlsdr_list.py roles WANT METEOR RX ISS_ON
                                       JSON for the web panel's Live log: every dongle with its
                                       index, maker, model, serial and role (meteor, iss or
                                       spare); ISS_ON is true when ISS recording is switched on;
                                       an 8th argument GEO_WANT (with geo_sat on) adds role geo
  rtlsdr_list.py geo WANT METEOR RX ISS_WANT ISS_ON
                                       "<index> <serial> <ok|taken|none>": the dongle for the
                                       geostationary dish (geo_sdr_device WANT, empty = the first
                                       one the Meteors and the ISS don't use); taken = it is
                                       one of theirs ("- - none": no free RTL-SDR)

WANT is iss_sdr_device: empty = choose automatically, else an index, a serial number, or part of
the serial or of the maker/model text (e.g. "Blog V4"). METEOR is the index the Meteors record on
(meteor_m2_3_sdr_device_id with use_device_string, else 0); RX is receiver_type: with any other
receiver than rtlsdr the Meteors use no RTL-SDR, so every dongle is free for the ISS.

The names come from librtlsdr without opening the dongle, so a dongle that is recording is listed
too. RD1_FAKE_RTLSDR="maker|model|serial;..." replaces the hardware (tests).
"""
import ctypes
import ctypes.util
import os
import sys


def devices():
    fake = os.environ.get('RD1_FAKE_RTLSDR')
    if fake is not None:
        return [tuple(d.split('|')) for d in fake.split(';') if d]
    name = ctypes.util.find_library('rtlsdr') or 'librtlsdr.so.0'
    try:
        lib = ctypes.CDLL(name)
    except OSError:
        return []
    lib.rtlsdr_get_device_count.restype = ctypes.c_uint32
    found = []
    for i in range(lib.rtlsdr_get_device_count()):
        m, p, s = (ctypes.create_string_buffer(256) for _ in range(3))
        if lib.rtlsdr_get_device_usb_strings(ctypes.c_uint32(i), m, p, s) != 0:
            m.value = p.value = s.value = b''
        found.append(tuple(x.value.decode(errors='replace').strip() for x in (m, p, s)))
    return found


def resolve(want, devs):
    """The index iss_sdr_device names, or None."""
    want = want.strip()
    if not want:
        return None
    exact = [i for i, d in enumerate(devs) if d[2] == want]       # a serial first: "00000004"
    if exact:                                                     # is a serial, not index 4
        return exact[0]
    if want.isdigit():                                            # "1" = serial 00000001 too
        num = [i for i, d in enumerate(devs) if (d[2] or '').isdigit() and int(d[2]) == int(want)]
        if num:
            return num[0]
    if want.isdigit() and int(want) < len(devs):
        return int(want)
    low = want.lower()
    for test in (lambda d: d[2] == want,                          # the exact serial
                 lambda d: low in d[2].lower(),                   # part of the serial
                 lambda d: not want.isdigit()                     # part of maker + model
                 and low in (d[0] + ' ' + d[1]).lower()):         # (not "3" in "RTL2838")
        hits = [i for i, d in enumerate(devs) if test(d)]
        if hits:
            return hits[0]
    return None


def pick(want, meteor, receiver, devs):
    if not devs:
        return None, 'none'
    meteor_idx = meteor if receiver == 'rtlsdr' else None
    idx = resolve(want, devs)
    if want.strip() and idx is None:
        print('iss_sdr_device "{}" matches no RTL-SDR - choosing one automatically'.format(want),
              file=sys.stderr)
    if idx is None:
        free = [i for i in range(len(devs)) if i != meteor_idx]
        idx = free[0] if free else meteor_idx
    if idx is None:                  # only the Meteors' index, and it is not connected
        return None, 'none'
    return idx, ('shared' if idx == meteor_idx else 'dedicated')


def geo_pick(want, meteor, receiver, iss_want, iss_on, devs):
    """The dongle the geostationary dish uses: (index, ok|taken|none)."""
    used = set()
    if receiver == 'rtlsdr':
        used.add(meteor)
    if iss_on:
        iss, _ = pick(iss_want, meteor, receiver, devs)
        if iss is not None:
            used.add(iss)
    idx = resolve(want, devs)
    if want.strip():
        if idx is None:
            return None, 'none'
        return idx, ('taken' if idx in used else 'ok')
    free = [i for i in range(len(devs)) if i not in used]
    return (free[0], 'ok') if free else (None, 'none')


def main():
    devs = devices()
    if len(sys.argv) == 1:
        for i, (m, p, s) in enumerate(devs):
            print('{}\t{}\t{}\t{}'.format(i, m or '?', p or '?', s or '-'))
        return 0
    if sys.argv[1] == 'pick' and len(sys.argv) == 5:
        # the Meteors' SDR: an index, or with use_device_string its serial number
        meteor = resolve(sys.argv[3] or '0', devs)
        if meteor is None:
            meteor = 0
        idx, mode = pick(sys.argv[2], meteor, sys.argv[4], devs)
        print('{} {}'.format('-' if idx is None else idx, mode))
        return 0
    if sys.argv[1] == 'serial' and len(sys.argv) == 3:
        # the serial number SatDump's --source_id needs for a setting ("1", "00000001", an index,
        # part of the model name); prints nothing when no connected RTL-SDR matches
        idx = resolve(sys.argv[2], devs)
        if idx is not None and devs[idx][2]:
            print(devs[idx][2])
        return 0
    if sys.argv[1] == 'geo' and len(sys.argv) == 7:
        meteor = resolve(sys.argv[3] or '0', devs)
        if meteor is None:
            meteor = 0
        idx, state = geo_pick(sys.argv[2], meteor, sys.argv[4], sys.argv[5], sys.argv[6] == 'true', devs)
        if idx is None:
            print('- - none')
        else:
            print('{} {} {}'.format(idx, devs[idx][2] or '-', state))
        return 0
    if sys.argv[1] == 'roles' and len(sys.argv) in (6, 7, 8):
        # a 7th argument 'true': 2 m satellites record on the Meteors' dongle too (sdr_2m: meteor);
        # an 8th: the geostationary dish's geo_sdr_device ('*' = automatic, '-' = geo_sat off)
        import json
        meteor = resolve(sys.argv[3] or '0', devs)
        if meteor is None:
            meteor = 0
        rx = sys.argv[4]
        iss = None
        if sys.argv[5] == 'true':
            iss, _ = pick(sys.argv[2], meteor, rx, devs)
        out = []
        for i, (m, p, s) in enumerate(devs):
            role = 'spare'
            if rx == 'rtlsdr' and i == meteor:
                both = i == iss or (len(sys.argv) == 7 and sys.argv[6] == 'true')
                role = 'meteor+iss' if both else 'meteor'
            elif i == iss:
                role = 'iss'
            if len(sys.argv) == 8 and sys.argv[7] != '-':
                g, state = geo_pick(sys.argv[7] if sys.argv[7] != '*' else '', meteor, rx, sys.argv[2],
                                    sys.argv[5] == 'true', devs)
                if g == i:
                    role = 'geo' if role == 'spare' else role + '+geo'
            out.append({'index': i, 'maker': m, 'model': p, 'serial': s, 'role': role})
        print(json.dumps(out))
        return 0
    print(__doc__.strip().split('\n\n')[1], file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main())
