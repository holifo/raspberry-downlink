#!/usr/bin/env python3
"""Pictures sent as data by amateur satellites, from a pass's recorded channel (iq_fm.py --iq).

    digital_decode.py IQ.cs16 RATE PROTO GRSAT OUT_PREFIX [--kiss KEEP.kss] [--start EPOCH]
                      [--frames FRAMES.json]

IQ.cs16     the channel as complex int16 at RATE (44 100), Doppler taken out
PROTO       genesis     HADES-SA's GENESIS FSK SSDV (genesis.py)
            usp         Space-pi / SPUTNIX USP frames: file transfers (JPEG pictures)
            geoscan     Geoscan platform frames: file transfers (JPEG pictures)
            ssdv-ccsds  9k6 BPSK CCSDS frames carrying SSDV in the DSLWP layout (AO-123)
GRSAT       gr-satellites SatYAML file name for the last three (config/satyaml/ first, then the
            files gr-satellites came with), "-" for genesis
OUT_PREFIX  pictures go to OUT_PREFIX-DIGI_<n>.jpg; OUT_PREFIX-digital.json lists them
--kiss      keep the decoded frames (KISS) there, to decode the pass again later
--start     the recording's start (Unix time): gr-satellites stamps its KISS frames from it
--frames    write the decoded frames there as JSON [{"t": Unix time or null, "hex": ...}], for
            SatNOGS (satnogs_sids.py, v1.9.0)

stdout      one JSON line per picture {"file", "what", "bytes"|"packets"}, then a last line
            {"frames": frames decoded, "pictures": n, "proto": PROTO, "tlm": telemetry messages}

usp and geoscan frames also carry the satellite's telemetry (beacons: power, temperatures, radio
...): SatsDecoder reads those, and OUT_PREFIX-digital.json gets "tlm" (Telemetry.summary): per
message type its count, the newest values with SatsDecoder's labels, and each number's range over
the pass.

The radio side of usp, geoscan and ssdv-ccsds is gr-satellites (Daniel Estévez, GPL-3.0); the
picture side of usp and geoscan is SatsDecoder's (Alexander Baskikh, github.com/baskiton/SatsDecoder)
image receivers, whose files Ansible fetches; ssdv-ccsds uses gr-satellites' gr_satellites_ssdv
and the ssdv tool (daniestevez/ssdv, which reads the DSLWP layout).

usp, geoscan and ssdv-ccsds are decoded twice (v1.28.0): as recorded, and with the signal found in the
channel (signal_find.py), moved to its middle and the noise beside it filtered off. A centred FSK
signal needs no DC blocker in gr-satellites, which spoils short and slow packets. The frames of both count.
genesis.py follows its signal by itself.

Morse in the channel, whatever the protocol, is read too (v1.29.0, morse.py): "morse" in OUT_PREFIX-digital.json, with
each transmission's Unix times when --start is given, and its texts in the last line.

Environment: DIGITAL_GRSAT (gr_satellites command, default "gr_satellites"), DIGITAL_SATSDECODER
(SatsDecoder checkout, default /usr/local/share/raspberry-downlink/SatsDecoder), DIGITAL_SSDV (the
ssdv tool, default "ssdv"). A step that is missing logs why to stderr and the pass simply gets no
pictures from this channel.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import types

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
GRSAT_PY = os.environ.get('DIGITAL_GRSAT_PY', 'python3')     # the Python gr-satellites runs on
GRSAT = os.environ.get('DIGITAL_GRSAT', shutil.which('gr_satellites') or 'gr_satellites')
SATSDEC = os.environ.get('DIGITAL_SATSDECODER', '/usr/local/share/raspberry-downlink/SatsDecoder')
SSDV = os.environ.get('DIGITAL_SSDV', 'ssdv')
JPEG_MIN = 600                     # bytes: smaller "pictures" are fragments not worth showing


def log(msg):
    print('digital_decode: ' + msg, file=sys.stderr)


def satyaml(name):
    """Our own SatYAML file, else gr-satellites' own copy, else the name itself."""
    own = os.path.join(REPO, 'config', 'satyaml', name)
    if os.path.isfile(own):
        return own
    try:
        d = subprocess.run([GRSAT_PY, '-c', 'import os, satellites.satyaml as s; print(os.path.dirname(s.__file__))'],
                           capture_output=True, text=True, timeout=60).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        d = ''
    if d and os.path.isfile(os.path.join(d, name)):
        return os.path.join(d, name)
    # never '/usr/**': it follows links, and /usr/bin/X11 is a link to its own folder
    import glob
    hits = [h for d in ('/usr/lib', '/usr/local/lib', '/usr/lib/*-linux-gnu') for h in
            glob.glob(f'{d}/python3*/*-packages/satellites/satyaml/{name}')]
    return hits[0] if hits else name


def read_kiss(path):
    """Data frames of a KISS file (gr-satellites' timestamp frames, control byte 9, left out)."""
    frames, cur, esc = [], bytearray(), False
    try:
        data = open(path, 'rb').read()
    except OSError:
        return frames
    for c in data:
        if c == 0xC0:
            if len(cur) > 1 and (cur[0] & 0x0F) == 0:
                frames.append(bytes(cur[1:]))
            cur = bytearray()
        elif esc:
            cur.append(0xC0 if c == 0xDC else 0xDB if c == 0xDD else c)
            esc = False
        elif c == 0xDB:
            esc = True
        else:
            cur.append(c)
    return frames


def read_kiss_timed(path):
    """[(Unix time or None, frame)]: gr-satellites puts a timestamp frame (control byte 9, ms since
    the epoch, big-endian) before each data frame when it knows the recording's start."""
    out, cur, esc, t = [], bytearray(), False, None
    try:
        data = open(path, 'rb').read()
    except OSError:
        return out
    for c in data:
        if c == 0xC0:
            if len(cur) == 9 and cur[0] == 0x09:
                t = int.from_bytes(bytes(cur[1:9]), 'big') / 1000.0
            elif len(cur) > 1 and (cur[0] & 0x0F) == 0:
                out.append((t, bytes(cur[1:])))
                t = None
            cur = bytearray()
        elif esc:
            cur.append(0xC0 if c == 0xDC else 0xDB if c == 0xDD else c)
            esc = False
        elif c == 0xDB:
            esc = True
        else:
            cur.append(c)
    return out


def run_grsat(iq, rate, yml, kss, start=None, options=()):
    cmd = [GRSAT_PY, GRSAT, yml, '--rawint16', iq, '--samp_rate', str(rate), '--iq',
                           '--kiss_out', kss, *options, '--ignore_unknown_args']
    if start:
        import datetime
        cmd[-1:-1] = ['--start_time', datetime.datetime.fromtimestamp(
            float(start), datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%S')]
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=3600)
    except FileNotFoundError:
        log('gr_satellites is not installed: no pictures from this channel')
        return False
    except subprocess.TimeoutExpired:
        log('gr_satellites took over an hour, stopped')
        return False
    if r.returncode != 0:
        if '--ignore_unknown_args' in r.stderr:             # an older gr-satellites
            r = subprocess.run(cmd[:-1], capture_output=True, text=True, timeout=3600)
        if r.returncode != 0:
            log('gr_satellites failed: ' + (r.stderr.strip().splitlines() or ['?'])[-1][:300])
            return False
    return True


def write_kiss(path, timed):
    """[(Unix time or None, frame)] as gr-satellites writes them (read_kiss_timed)."""
    def put(o, control, data):
        o.write(b'\xc0' + bytes([control]) + data.replace(b'\xdb', b'\xdb\xdd').replace(b'\xc0', b'\xdb\xdc') + b'\xc0')
    with open(path, 'wb') as o:
        for t, b in timed:
            if t:
                put(o, 9, int(round(t * 1000)).to_bytes(8, 'big'))
            put(o, 0, b)


def merge(one, two):
    """The frames of two decodings of the same recording, each packet once, in the order they came."""
    from collections import Counter
    left, out = Counter(b for _, b in one), list(one)
    for t, b in two:
        if left[b] > 0:
            left[b] -= 1
        else:
            out.append((t, b))
    return sorted(out, key=lambda x: x[0]) if all(t for t, _ in out) else out


def grsat_frames(iq, rate, proto, yml, tmp, start=None):
    """[(time, frame)] of a channel: as recorded, and again around the signal found in it."""
    kss = os.path.join(tmp, 'plain.kss')
    ok = run_grsat(iq, rate, yml, kss, start)
    timed = read_kiss_timed(kss) if ok else []
    try:
        sys.path.insert(0, HERE)
        import signal_find
        mid, fsk = os.path.join(tmp, 'centred.cs16'), proto != 'ssdv-ccsds'
        found = signal_find.centre_iq(iq, mid, rate, narrow=fsk)
    except Exception as e:                                 # noqa: BLE001 (no scipy, a broken file)
        log(f'the signal was not looked for: {e}')
        found = None
    if not ok or not found:
        return timed, None
    kss = os.path.join(tmp, 'centred.kss')
    again = read_kiss_timed(kss) if run_grsat(mid, rate, yml, kss, start, ('--disable_dc_block', '--use_agc') if fsk else ()) else []
    os.remove(mid)
    both = merge(timed, again)
    log(f"signal {found['offset_hz']:+d} Hz from where it was expected: {len(timed)} frame(s) as recorded, "
        f"{len(again)} around the signal, {len(both)} in all")
    return both, {'offset_hz': found['offset_hz'], 'plain': len(timed), 'centred': len(again)}


def stub_tkinter():
    """SatsDecoder's utils import tkinter for its window; its decoders don't need one."""
    if 'tkinter' in sys.modules:
        return

    class Any:
        def __init__(self, *a, **k):
            pass

        def __getattr__(self, name):
            return Any

        def __call__(self, *a, **k):
            return Any()

    class Mod(types.ModuleType):
        def __getattr__(self, name):
            return Any

    for m in ('tkinter', 'tkinter.ttk', 'tkinter.font', 'tkinter.messagebox', 'tkinter.filedialog'):
        sys.modules[m] = Mod(m)
    tk = sys.modules['tkinter']
    for m in ('ttk', 'font', 'messagebox', 'filedialog'):
        setattr(tk, m, sys.modules['tkinter.' + m])


TLM_TYPES = 12                      # message types kept per channel (the most frequent)
TLM_ROWS = 80                       # values kept per message type


def plain(v):
    """A telemetry value as JSON: numbers kept (floats rounded), the rest as short text."""
    import datetime
    if isinstance(v, bool):
        return int(v)
    if isinstance(v, int) and type(v) is int:
        return v
    if isinstance(v, float):
        return round(v, 3)
    if isinstance(v, datetime.datetime):
        return v.strftime('%Y-%m-%d %H:%M:%S')
    if isinstance(v, (bytes, bytearray)):
        return v[:32].hex() + ('…' if len(v) > 32 else '')
    if isinstance(v, (list, tuple)):
        return ', '.join(str(plain(i)) for i in v[:16]) + (' …' if len(v) > 16 else '')
    return str(v)[:120]


class Telemetry:
    """SatsDecoder's telemetry messages of a pass, summed up per type (its labels, as in its window)."""

    def __init__(self, table):
        self.table = table or {}
        self.types = {}
        self.calls = set()
        self.other = 0

    def labels(self, name):
        rows, t = [], self.table.get(name) or {}
        for sec, items in t.items():
            for key, text in items:
                if key in ('name', 'desc'):
                    continue
                rows.append((key, text if sec == 'table' else f'{sec} · {text}'))
        return rows

    def flatten(self, tlm, out):
        """Like SatsDecoder's TlmCommonTable.fill: flags lifted, containers as parent/child."""
        import construct
        for k, v in tlm.items():
            if not isinstance(k, str):
                continue
            if k.startswith('flags') and isinstance(v, dict):
                self.flatten(v, out)
            elif isinstance(v, construct.ListContainer):
                out[k] = list(v)
            elif isinstance(v, construct.Container):
                self.flatten({k + '/' + kk: vv for kk, vv in v.items() if isinstance(kk, str)}, out)
            elif not k.startswith('_'):
                out[k] = v
        return out

    def add(self, call, tlm):
        name = getattr(tlm, '_name', None) or 'telemetry'
        if call:
            c = str(call).replace('\0', '').strip()
            self.calls.add(c[:-2] if c.endswith('-0') else c)
        vals = self.flatten(tlm, {})
        t = self.types.setdefault(name, {'count': 0, 'title': '', 'desc': '', 'last': {}, 'range': {},
                                         'first_t': None, 'last_t': None})
        t['count'] += 1
        t['title'] = str(vals.get('name') or name)
        t['desc'] = str(vals.get('desc') or '')
        when = vals.get('Time')
        if when is not None:
            w = plain(when)                      # the satellite's own clock: oldest and newest
            t['first_t'] = min(t['first_t'] or w, w)
            t['last_t'] = max(t['last_t'] or w, w)
        for k, v in vals.items():
            if k in ('name', 'desc'):
                continue
            t['last'][k] = v
            if isinstance(v, (int, float)) and not isinstance(v, bool) and type(v) in (int, float):
                lo, hi = t['range'].get(k, (v, v))
                t['range'][k] = (min(lo, v), max(hi, v))

    def summary(self):
        if not self.types:
            return None
        out = []
        for name, t in sorted(self.types.items(), key=lambda x: -x[1]['count'])[:TLM_TYPES]:
            known = self.labels(name)
            keys = [k for k, _ in known if k in t['last']] or [k for k in t['last'] if k != 'Time']
            label = dict(known)
            rows = []
            for k in keys[:TLM_ROWS]:
                r = [label.get(k, k), plain(t['last'][k])]
                lo, hi = t['range'].get(k, (None, None))
                if lo is not None and lo != hi:
                    r += [plain(lo), plain(hi)]
                rows.append(r)
            out.append({'type': name, 'title': t['title'], 'desc': t['desc'], 'count': t['count'],
                        'first': t['first_t'], 'last': t['last_t'], 'rows': rows})
        return {'messages': sum(t['count'] for t in self.types.values()), 'other': self.other,
                'calls': sorted(c for c in self.calls if c)[:8], 'types': out}


def satsdecoder_pictures(frames, proto, outdir, tl=None):
    """Feed the frames to SatsDecoder's USP or Geoscan protocol; the JPEG files it assembles.
    Its telemetry messages go to tl (a list that gets one Telemetry) when given."""
    if not os.path.isdir(os.path.join(SATSDEC, 'SatsDecoder')):
        log(f'SatsDecoder is not at {SATSDEC}: no pictures from this channel')
        return []
    sys.path.insert(0, SATSDEC)
    stub_tkinter()
    try:
        if proto == 'usp':
            from SatsDecoder.systems.usp import UspProtocol as P
        else:
            from SatsDecoder.systems.geoscan import GeoscanProtocol as P
    except Exception as e:                                 # noqa: BLE001 (a newer SatsDecoder)
        log(f'SatsDecoder could not be loaded ({e}): no pictures from this channel')
        return []
    p = P(outdir)
    tm = Telemetry(getattr(P, 'tlm_table', {}))
    if tl is not None:
        tl.append(tm)
    for f in frames:
        try:
            for got in p.recognize(f):
                if got[0] == 'tlm':
                    try:
                        tm.add(got[1], got[-1][-1])
                    except Exception:                      # noqa: BLE001 (a message it can't list)
                        tm.other += 1
        except Exception:                                  # noqa: BLE001 (a frame it can't read)
            continue
    try:
        for img in list(p.ir.images.values()):
            img.close()
    except Exception:                                      # noqa: BLE001
        pass
    out = []
    for root, _, files in os.walk(outdir):
        for fn in sorted(files):
            path = os.path.join(root, fn)
            try:
                head = open(path, 'rb').read(3)
            except OSError:
                continue
            if head[:2] == b'\xff\xd8' and os.path.getsize(path) >= JPEG_MIN:
                out.append(path)
    return out


def ccsds_ssdv_pictures(kss, outdir):
    """AO-123: gr_satellites_ssdv with the DSLWP layout (virtual channel 1, ssdv -D)."""
    tool = shutil.which('gr_satellites_ssdv')
    if not tool:
        log('gr_satellites_ssdv is not installed: no SSDV pictures from this channel')
        return []
    env = dict(os.environ)
    d = os.path.dirname(shutil.which(SSDV) or '')
    if d:
        env['PATH'] = d + os.pathsep + env.get('PATH', '')
    cmd = [GRSAT_PY, tool, '--satellite', 'DSLWP', kss, os.path.join(outdir, 'img')]
    try:
        subprocess.run(cmd, capture_output=True, text=True, timeout=600, env=env)
    except (OSError, subprocess.TimeoutExpired) as e:
        log(f'gr_satellites_ssdv failed ({e})')
        return []
    return sorted(os.path.join(outdir, f) for f in os.listdir(outdir)
                  if f.endswith('.jpg') and os.path.getsize(os.path.join(outdir, f)) >= JPEG_MIN)


def main(argv):
    if len(argv) < 5:
        print(__doc__)
        return 1
    iq, rate, proto, grsat, prefix = argv[0], int(argv[1]), argv[2], argv[3], argv[4]
    keep = argv[argv.index('--kiss') + 1] if '--kiss' in argv else None
    start = argv[argv.index('--start') + 1] if '--start' in argv else None
    frames_out = argv[argv.index('--frames') + 1] if '--frames' in argv else None
    timed = []                              # [(time, frame)] for --frames
    tmp = tempfile.mkdtemp(prefix='digital-')
    pics, frames, lines, extra = [], 0, [], {}
    try:
        if proto == 'genesis':
            sys.path.insert(0, HERE)
            import genesis
            g = genesis.SsdvCheck(SSDV)
            found, kinds, heard = genesis.decode(genesis.read_iq(iq), rate, g)
            frames = sum(kinds.values())
            extra = {'kinds': kinds, 'baud': heard}
            for d in genesis.write_pictures(found, os.path.join(tmp, 'g'), SSDV):
                pics.append((d['file'], f"SSDV image {d['image_id']}: {d['packets']} of {d['of']} packets"
                             + (f", {heard} baud" if heard else '')))
            timed = [(None, found[k]) for k in sorted(found)]
            if keep and found:
                with open(keep.replace('.kss', '.ssdv'), 'wb') as f:
                    for k in sorted(found):
                        f.write(found[k])
        else:
            yml = satyaml(grsat)
            kss = os.path.join(tmp, 'frames.kss')
            timed, sig = grsat_frames(iq, rate, proto, yml, tmp, start)
            if sig:
                extra['signal'] = sig
            if timed:
                write_kiss(kss, timed)
                fr = [b for _, b in timed]
                frames = len(fr)
                if keep and fr:
                    shutil.copyfile(kss, keep)
                if fr and proto in ('usp', 'geoscan'):
                    tl = []
                    for p in satsdecoder_pictures(fr, proto, os.path.join(tmp, 'img'), tl):
                        pics.append((p, f'{"USP" if proto == "usp" else "Geoscan"} file transfer, '
                                        f'{os.path.getsize(p) // 1024} kB'))
                    tm = tl[0].summary() if tl else None
                    if tm:
                        extra['tlm'] = tm
                        log(f"{tm['messages']} telemetry message(s): "
                            + ', '.join(f"{t['title']} ×{t['count']}" for t in tm['types'][:6]))
                elif fr and proto == 'ssdv-ccsds':
                    os.makedirs(os.path.join(tmp, 'img'), exist_ok=True)
                    for p in ccsds_ssdv_pictures(kss, os.path.join(tmp, 'img')):
                        pics.append((p, 'SSDV (9k6 BPSK)'))
        for n, (p, what) in enumerate(pics, 1):
            dest = f'{prefix}-DIGI_{n}.jpg'
            shutil.copyfile(p, dest)
            lines.append({'file': dest, 'what': what})
        if frames_out and timed:
            with open(frames_out, 'w') as f:
                json.dump([{'t': t if t else (float(start) if start else None), 'hex': b.hex().upper()}
                           for t, b in timed], f)
        try:
            sys.path.insert(0, HERE)
            import morse
            heard = [dict(m, t=round(float(start) + m['start'])) if start else m for m in morse.find(iq, rate)][:8]
        except Exception as e:                             # noqa: BLE001 (no scipy, a broken file)
            log(f'Morse was not looked for: {e}')
            heard = []
        if heard:
            extra['morse'] = heard
        summary = {'frames': frames, 'pictures': len(lines), 'proto': proto, 'list': lines}
        summary.update(extra)                     # genesis: packets by kind, the baud rate heard
        if lines or frames or heard:
            with open(prefix + '-digital.json', 'w') as f:
                json.dump(summary, f)
        for ln in lines:
            print(json.dumps(ln))
        print(json.dumps({'frames': frames, 'pictures': len(lines), 'proto': proto,
                          'tlm': (extra.get('tlm') or {}).get('messages', 0),
                          **({'morse': [m['text'] for m in heard]} if heard else {}),
                          **({'signal': extra['signal']} if extra.get('signal') else {})}))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
