#!/usr/bin/env python3
"""Pictures sent as data by amateur satellites, from a pass's recorded channel (iq_fm.py --iq).

    digital_decode.py IQ.cs16 RATE PROTO GRSAT OUT_PREFIX [--kiss KEEP.kss]

IQ.cs16     the channel as complex int16 at RATE (44 100), Doppler taken out
PROTO       genesis     HADES-SA's GENESIS FSK SSDV (genesis.py)
            usp         Space-pi / SPUTNIX USP frames: file transfers (JPEG pictures)
            geoscan     Geoscan platform frames: file transfers (JPEG pictures)
            ssdv-ccsds  9k6 BPSK CCSDS frames carrying SSDV in the DSLWP layout (AO-123)
GRSAT       gr-satellites SatYAML file name for the last three (config/satyaml/ first, then the
            files gr-satellites came with), "-" for genesis
OUT_PREFIX  pictures go to OUT_PREFIX-DIGI_<n>.jpg; OUT_PREFIX-digital.json lists them
--kiss      keep the decoded frames (KISS) there, to decode the pass again later

stdout      one JSON line per picture {"file", "what", "bytes"|"packets"}, then a last line
            {"frames": frames decoded, "pictures": n, "proto": PROTO}

The radio side of usp, geoscan and ssdv-ccsds is gr-satellites (Daniel Estévez, GPL-3.0); the
picture side of usp and geoscan is SatsDecoder's (Alexander Baskikh, github.com/baskiton/SatsDecoder)
image receivers, whose files Ansible fetches; ssdv-ccsds uses gr-satellites' gr_satellites_ssdv
and the ssdv tool (daniestevez/ssdv, which reads the DSLWP layout).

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
    import glob
    hits = glob.glob(f'/usr/**/satellites/satyaml/{name}', recursive=True)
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


def run_grsat(iq, rate, yml, kss):
    cmd = [GRSAT_PY, GRSAT, yml, '--rawint16', iq, '--samp_rate', str(rate), '--iq',
                           '--kiss_out', kss, '--ignore_unknown_args']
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


def satsdecoder_pictures(frames, proto, outdir):
    """Feed the frames to SatsDecoder's USP or Geoscan protocol; the JPEG files it assembles."""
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
    for f in frames:
        try:
            for _ in p.recognize(f):
                pass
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
            if keep and found:
                with open(keep.replace('.kss', '.ssdv'), 'wb') as f:
                    for k in sorted(found):
                        f.write(found[k])
        else:
            yml = satyaml(grsat)
            kss = os.path.join(tmp, 'frames.kss')
            if run_grsat(iq, rate, yml, kss):
                fr = read_kiss(kss)
                frames = len(fr)
                if keep and fr:
                    shutil.copyfile(kss, keep)
                if fr and proto in ('usp', 'geoscan'):
                    for p in satsdecoder_pictures(fr, proto, os.path.join(tmp, 'img')):
                        pics.append((p, f'{"USP" if proto == "usp" else "Geoscan"} file transfer, '
                                        f'{os.path.getsize(p) // 1024} kB'))
                elif fr and proto == 'ssdv-ccsds':
                    os.makedirs(os.path.join(tmp, 'img'), exist_ok=True)
                    for p in ccsds_ssdv_pictures(kss, os.path.join(tmp, 'img')):
                        pics.append((p, 'SSDV (9k6 BPSK)'))
        for n, (p, what) in enumerate(pics, 1):
            dest = f'{prefix}-DIGI_{n}.jpg'
            shutil.copyfile(p, dest)
            lines.append({'file': dest, 'what': what})
        summary = {'frames': frames, 'pictures': len(lines), 'proto': proto, 'list': lines}
        summary.update(extra)                     # genesis: packets by kind, the baud rate heard
        if lines or frames:
            with open(prefix + '-digital.json', 'w') as f:
                json.dump(summary, f)
        for ln in lines:
            print(json.dumps(ln))
        print(json.dumps({'frames': frames, 'pictures': len(lines), 'proto': proto}))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
