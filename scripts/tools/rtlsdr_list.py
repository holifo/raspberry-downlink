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
  rtlsdr_list.py gain ENTRIES WHICH METEOR RX ISS_WANT [GEO_WANT]
                                       the sdr_gains gain (dB) for a dongle, or nothing: WHICH is
                                       its index, or meteor / iss / geo; ENTRIES "meteor=max
                                       iss=30 00000003=28" (a role, a serial or an index, dB or
                                       max = 49.6); an entry naming the dongle itself wins over
                                       one naming its role
  rtlsdr_list.py holders INDEX          the processes that have that RTL-SDR open, "<pid> <command>"
  rtlsdr_list.py claims PROJECT SDR_JSON  the dongles PROJECT (satwx, downlink) records with, as JSON
                                       for the other project on the same Pi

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


def usb_nodes(serial):
    """/dev/bus/usb paths of the USB devices with this serial number (sysfs; no opening)."""
    base = '/sys/bus/usb/devices'
    out = []
    try:
        names = os.listdir(base)
    except OSError:
        return out
    for n in names:
        d = os.path.join(base, n)
        try:
            with open(os.path.join(d, 'serial')) as f:
                if f.read().strip() != serial:
                    continue
            with open(os.path.join(d, 'busnum')) as f:
                bus = int(f.read())
            with open(os.path.join(d, 'devnum')) as f:
                dev = int(f.read())
        except (OSError, ValueError):
            continue
        out.append('/dev/bus/usb/%03d/%03d' % (bus, dev))
    return out


def holders(index, devs):
    """The processes that have RTL-SDR #index open, as (pid, command) (v2.23.3): a dongle another
    program holds can't be opened ("usb_claim_interface error -6"). Only processes this user may
    look into are seen; a root one shows as nothing."""
    if index >= len(devs) or not devs[index][2]:
        return []
    nodes = set(usb_nodes(devs[index][2]))
    found = []
    if not nodes:
        return found
    for pid in os.listdir('/proc'):
        if not pid.isdigit() or int(pid) == os.getpid():
            continue
        try:
            fds = os.listdir('/proc/%s/fd' % pid)
        except OSError:
            continue
        for fd in fds:
            try:
                if os.readlink('/proc/%s/fd/%s' % (pid, fd)) in nodes:
                    with open('/proc/%s/cmdline' % pid, 'rb') as f:
                        cmd = f.read().replace(b'\0', b' ').decode(errors='replace').strip()
                    found.append((int(pid), cmd[:160]))
                    break
            except OSError:
                continue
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


MAX_GAIN = 49.6           # the R820T / R828D's highest gain step


# sdr_gains names (v2.23.2): the dongles are called meteor, amateur and lrit; iss and geo (v2.23.0)
# still work
ROLE_ALIAS = {'amateur': 'iss', 'lrit': 'geo', 'ham': 'iss', 'dish': 'geo'}


def gain_entry(entries, which, meteor_want, rx, iss_want, geo_want, devs):
    """sdr_gains (v2.23.0): the gain set for one dongle, or None. which: an index, or a role."""
    which = ROLE_ALIAS.get(str(which).lower(), which)
    pairs = []
    for e in (entries or '').split():
        k, _, v = e.partition('=')
        k = ROLE_ALIAS.get(k.strip().lower(), k)
        v = v.strip().lower()
        try:
            g = MAX_GAIN if v == 'max' else float(v)
        except ValueError:
            continue
        pairs.append((k.strip().lower(), max(0.0, min(MAX_GAIN, g))))
    if not pairs:
        return None
    meteor = resolve(meteor_want or '0', devs)
    if meteor is None:
        meteor = 0
    roles, idx = set(), None
    if str(which).isdigit():
        idx = int(which)
    else:
        roles.add(str(which))
        if which == 'meteor' and rx == 'rtlsdr':
            idx = meteor
    if idx is not None and devs:
        if rx == 'rtlsdr' and idx == meteor:
            roles.add('meteor')
        iss, _ = pick(iss_want or '', meteor, rx, devs)
        if iss == idx:
            roles.add('iss')
        if geo_want is not None:
            g, _ = geo_pick(geo_want, meteor, rx, iss_want or '', True, devs)
            if g == idx:
                roles.add('geo')
    # the dongle itself (its serial, or its index) first, then its roles
    if idx is not None:
        for k, g in pairs:
            if k not in ('meteor', 'iss', 'geo') and devs and resolve(k, devs) == idx:
                return g
    for role in ('meteor', 'iss', 'geo'):
        if role in roles:
            for k, g in pairs:
                if k == role:
                    return g
    return None


def main():
    devs = devices()
    if len(sys.argv) == 1:
        for i, (m, p, s) in enumerate(devs):
            print('{}\t{}\t{}\t{}'.format(i, m or '?', p or '?', s or '-'))
        return 0
    if sys.argv[1] == 'holders' and len(sys.argv) == 3:
        for pid, cmd in holders(int(sys.argv[2]), devs):
            print(pid, cmd)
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
    if sys.argv[1] == 'gain' and len(sys.argv) in (7, 8):
        g = gain_entry(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6],
                       sys.argv[7] if len(sys.argv) == 8 and sys.argv[7] != '-' else None, devs)
        if g is not None:
            print(int(g) if g == int(g) else g)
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
    if sys.argv[1] == 'claims' and len(sys.argv) == 4:
        # the dongles a project records with, from its sdr.json (roles above), for the other
        # project on the same Pi (~/.ground-station, docs/two_projects.md)
        import json
        import time
        mine = {'satwx': {'meteor', 'geo'}, 'downlink': {'iss'}}.get(sys.argv[2], set())
        try:
            rows = json.load(open(sys.argv[3]))
        except (OSError, ValueError):
            rows = []
        out = []
        for r in rows:
            roles = str(r.get('role', '')).split('+')
            parts = [x for x in roles if x in mine]
            # a dongle with a weather role is Raspberry-SatWX's, even when 2 m passes borrow it
            if sys.argv[2] == 'downlink' and {'meteor', 'geo'} & set(roles):
                parts = []
            if parts and r.get('serial'):
                out.append({'role': '+'.join(parts), 'serial': r['serial'], 'index': r.get('index')})
        print(json.dumps({'project': sys.argv[2], 'made': int(time.time()), 'dongles': out}))
        return 0
    print(__doc__.strip().split('\n\n')[1], file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main())
