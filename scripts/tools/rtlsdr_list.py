#!/usr/bin/env python3
"""The RTL-SDR dongles on this station, and which one each band records with (v1.5.0).

  rtlsdr_list.py                       list them: index, maker, model, serial (tab-separated)
  rtlsdr_list.py band BAND WANT70 WANT2 METEOR RX
                                       "<index> <mode>" for a recording on BAND (2m, 70cm): mode
                                       dedicated (one of this project's dongles), shared
                                       (Raspberry-SatWX's Meteor dongle: its Meteor passes come
                                       first) or none ("- none": no RTL-SDR for the band)
  rtlsdr_list.py roles WANT70 WANT2 METEOR RX ON
                                       JSON for the web panel's Live log: every dongle with its
                                       index, maker, model, serial and role (70cm, 2m, 2m+70cm,
                                       meteor, meteor+2m, … or spare); ON is true when satellites
                                       are recorded
  rtlsdr_list.py gain ENTRIES WHICH WANT70 WANT2 METEOR RX [BAND]
                                       the sdr_gains gain (dB) for a dongle, or nothing: WHICH is
                                       its index, or a role (2m, 70cm, meteor); ENTRIES "2m=max
                                       70cm=30 00000003=28" (a role, amateur = any of this
                                       project's dongles, a serial or an index; dB or max = 49.6);
                                       an entry naming the dongle itself wins over its roles'
  rtlsdr_list.py serial WANT           the full serial number of the dongle WANT names
  rtlsdr_list.py holders INDEX         the processes that have that RTL-SDR open, "<pid> <command>"
  rtlsdr_list.py claims PROJECT SDR_JSON  the dongles PROJECT (satwx, downlink) records with, as JSON
                                       for the other project on the same Pi

WANT70 and WANT2 are sdr_70cm_device and sdr_2m_device (or a satellite's own, sat_sdrs): empty =
choose automatically, "meteor" = Raspberry-SatWX's Meteor dongle, else an index, a serial number,
or part of the serial or of the maker/model text (e.g. "Blog V4"). Automatically, 70 cm takes the
first RTL-SDR Raspberry-SatWX doesn't use and 2 m the second (the first again when there is only
one: then a pass records its main band only). METEOR is the RTL-SDR Raspberry-SatWX records the
Meteors with on this Pi (its serial, from ~/.ground-station: common.sh); RX is rtlsdr when there is
one, else none, and then every dongle is free for this project.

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


def band_pick(band, want70, want2, meteor, receiver, devs):
    """(index, dedicated|shared|none) for a recording on band (v1.5.0)."""
    if not devs:
        return None, 'none'
    meteor_idx = meteor if receiver == 'rtlsdr' else None
    free = [i for i in range(len(devs)) if i != meteor_idx]

    def one(want, auto):
        want = (want or '').strip()
        if want.lower() == 'meteor':
            return meteor_idx
        idx = resolve(want, devs) if want else None
        if want and idx is None:
            print('{} dongle "{}" matches no RTL-SDR - choosing one automatically'.format(band, want),
                  file=sys.stderr)
        if idx is None:
            idx = free[auto] if len(free) > auto else (free[0] if free else meteor_idx)
        return idx

    idx = one(want70, 0) if band == '70cm' else one(want2, 1)
    if idx is None:
        return None, 'none'
    return idx, ('shared' if idx == meteor_idx else 'dedicated')


MAX_GAIN = 49.6           # the R820T / R828D's highest gain step

# sdr_gains names: the bands' dongles are 2m and 70cm; amateur (and iss, ham: the names before
# v1.5.0) is any of this project's dongles, lrit / geo Raspberry-SatWX's dish (not used here)
ROLE_ALIAS = {'iss': 'amateur', 'ham': 'amateur', '2M': '2m', '70CM': '70cm'}


def roles_of(idx, want70, want2, meteor, rx, devs):
    out = set()
    if rx == 'rtlsdr' and idx == meteor:
        out.add('meteor')
    for b in ('70cm', '2m'):
        if band_pick(b, want70, want2, meteor, rx, devs)[0] == idx:
            out.add(b)
            out.add('amateur')
    return out


def gain_entry(entries, which, want70, want2, meteor_want, rx, devs, band=None):
    """sdr_gains: the gain set for one dongle, or None. which: an index, or a role. band (2m,
    70cm): the recording's band, whose entry wins on a dongle that has both bands' roles."""
    which = ROLE_ALIAS.get(str(which), str(which).lower())
    pairs = []
    for e in (entries or '').split():
        k, _, v = e.partition('=')
        k = k.strip()
        k = ROLE_ALIAS.get(k, ROLE_ALIAS.get(k.lower(), k.lower()))
        v = v.strip().lower()
        try:
            g = MAX_GAIN if v == 'max' else float(v)
        except ValueError:
            continue
        pairs.append((k, max(0.0, min(MAX_GAIN, g))))
    if not pairs:
        return None
    meteor = resolve(meteor_want or '0', devs)
    if meteor is None:
        meteor = 0
    if which.isdigit():
        idx = int(which)
    elif which in ('2m', '70cm'):
        idx = band_pick(which, want70, want2, meteor, rx, devs)[0]
    elif which == 'meteor' and rx == 'rtlsdr':
        idx = meteor
    else:
        idx = None
    roles = roles_of(idx, want70, want2, meteor, rx, devs) if idx is not None and devs else {which}
    # the dongle itself (its serial, or its index) first, then its roles
    if idx is not None:
        for k, g in pairs:
            if k not in ('meteor', '2m', '70cm', 'amateur', 'lrit', 'geo') and devs and resolve(k, devs) == idx:
                return g
    order = ('2m', '70cm', 'meteor', 'amateur')
    if band in ('2m', '70cm'):
        order = (band,) + tuple(r for r in order if r != band)
    for role in order:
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

    def meteor_of(want):
        m = resolve(want or '0', devs)
        return 0 if m is None else m

    if sys.argv[1] == 'band' and len(sys.argv) == 7 and sys.argv[2] in ('2m', '70cm'):
        idx, mode = band_pick(sys.argv[2], sys.argv[3], sys.argv[4], meteor_of(sys.argv[5]), sys.argv[6], devs)
        print('{} {}'.format('-' if idx is None else idx, mode))
        return 0
    if sys.argv[1] == 'serial' and len(sys.argv) == 3:
        # the full serial number for a setting ("1", "00000001", an index,
        # part of the model name); prints nothing when no connected RTL-SDR matches
        idx = resolve(sys.argv[2], devs)
        if idx is not None and devs[idx][2]:
            print(devs[idx][2])
        return 0
    if sys.argv[1] == 'at' and len(sys.argv) == 3:
        # the serial of the RTL-SDR at an index (v1.9.0), nothing when there is none
        i = int(sys.argv[2]) if sys.argv[2].isdigit() else -1
        if 0 <= i < len(devs) and devs[i][2]:
            print(devs[i][2])
        return 0
    if sys.argv[1] == 'index' and len(sys.argv) == 3:
        # the index of the RTL-SDR with exactly this serial (v1.9.0: it can change when the dongle
        # comes back on USB), nothing when it is not connected
        for i, d in enumerate(devs):
            if d[2] and d[2] == sys.argv[2]:
                print(i)
                break
        return 0
    if sys.argv[1] == 'gain' and len(sys.argv) in (8, 9):
        g = gain_entry(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6], sys.argv[7], devs,
                       sys.argv[8] if len(sys.argv) == 9 else None)
        if g is not None:
            print(int(g) if g == int(g) else g)
        return 0
    if sys.argv[1] == 'roles' and len(sys.argv) == 7:
        import json
        want70, want2, rx = sys.argv[2], sys.argv[3], sys.argv[5]
        meteor = meteor_of(sys.argv[4])
        on = sys.argv[6] == 'true'
        out = []
        for i, (m, p, s) in enumerate(devs):
            r = roles_of(i, want70, want2, meteor, rx, devs) if on else ({'meteor'} if rx == 'rtlsdr' and i == meteor else set())
            names = [x for x in ('meteor', '2m', '70cm') if x in r]
            out.append({'index': i, 'maker': m, 'model': p, 'serial': s, 'role': '+'.join(names) or 'spare'})
        print(json.dumps(out))
        return 0
    if sys.argv[1] == 'claims' and len(sys.argv) == 4:
        # the dongles a project records with, from its sdr.json (roles above), for the other
        # project on the same Pi (~/.ground-station, docs/two_projects.md). This project's are
        # given the role iss, the name Raspberry-SatWX knows them by.
        import json
        import time
        mine = {'satwx': {'meteor', 'geo'}, 'downlink': {'iss', '2m', '70cm'}}.get(sys.argv[2], set())
        try:
            rows = json.load(open(sys.argv[3]))
        except (OSError, ValueError):
            rows = []
        out = []
        for r in rows:
            roles = str(r.get('role', '')).split('+')
            parts = [x for x in roles if x in mine]
            # a dongle with a weather role is Raspberry-SatWX's, even when 2 m passes borrow it
            if sys.argv[2] == 'downlink':
                parts = [] if {'meteor', 'geo'} & set(roles) else (['iss'] if parts else [])
            if parts and r.get('serial'):
                out.append({'role': '+'.join(parts), 'serial': r['serial'], 'index': r.get('index')})
        print(json.dumps({'project': sys.argv[2], 'made': int(time.time()), 'dongles': out}))
        return 0
    print(__doc__.strip().split('\n\n')[1], file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main())
