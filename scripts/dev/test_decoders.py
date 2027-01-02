#!/usr/bin/env python3
"""Tests of the station's signal tools on real and made-up recordings (v1.9.0).

    scripts/dev/test_decoders.py [-v]

Runs on the dev machine or in CI, needs numpy (and ephem for the Doppler test; a test whose tool
is missing is skipped, not failed). What it checks:

  freq_offset.py iq   a real GEOSCAN-5 recording (fixtures/geoscan5-packets.cs16, 8 s at 44.1 kHz
                      around two 9600-baud packets, 19/12/2026, dongle about 5 ppm off):
                      the packets sit about +2.2 kHz from where the orbit put them
  freq_offset.py iq   a made-up burst 1.5 kHz low, and plain noise (no answer)
  freq_offset.py npz  a pass's channel spectra with the ISS's Doppler and a 2.3 kHz error
  ppm.py              learning a correction from three passes of two satellites
  select_best_...py   two overlapping passes: history keeps the satellite that decodes
  sstv_decode.py      a real, very weak ISS picture (fixtures/iss-robot36-weak.wav, 31/12/2026, Series 36):
                      only the search for weak pictures finds it, and it finds none in noise
  sstv_decode.py      a clear ISS picture (fixtures/iss-robot36-2027.wav, 02/01/2027) with more recording after it:
                      from its first line, no stripe along the edge (v1.27.0)
  signal_find.py      a picture's signal 2.5 kHz off and drifting: found, marked, decoded around; nothing in
                      noise, in a local line or in a burst of noise over the whole channel (v1.27.0)
  iq_fm.py --follow   a signal 9 kHz off by its Doppler: brought to the middle, with less noise
  iq_fm.py --notch    a steady line of interference beside packets: taken out, nothing else touched
  genesis             a made-up HADES-SA picture through digital_decode.py (needs ssdv)

Exit status 0 when nothing failed.
"""
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, '..', '..'))
IP = os.path.join(REPO, 'scripts', 'image_processors')
TOOLS = os.path.join(REPO, 'scripts', 'tools')
FIX = os.path.join(HERE, 'fixtures')
RATE = 44100
sys.path.insert(0, IP)
VERBOSE = '-v' in sys.argv
results = []


def run(*args, env=None, check=True):
    e = dict(os.environ)
    e.update(env or {})
    p = subprocess.run([sys.executable, '-I'] + list(args), capture_output=True, text=True, env=e, timeout=240)
    if VERBOSE:
        print('   $', ' '.join(os.path.basename(a) if a.startswith(REPO) else a for a in args))
        print('   ', (p.stdout + p.stderr).strip()[:400])
    if check and p.returncode:
        raise RuntimeError((p.stderr or p.stdout).strip()[-300:])
    return p.stdout.strip()


def test(name):
    def deco(fn):
        try:
            msg = fn()
            ok = 'skip' if isinstance(msg, str) and msg.startswith('skip') else 'pass'
        except AssertionError as e:
            ok, msg = 'FAIL', str(e)
        except Exception as e:  # a tool that crashed is a failure too
            ok, msg = 'FAIL', '%s: %s' % (type(e).__name__, e)
        results.append(ok)
        colour = {'pass': '32', 'skip': '33', 'FAIL': '31'}[ok]
        print('  \033[%sm%-4s\033[0m  %s%s' % (colour, ok.upper() if ok != 'pass' else 'PASS', name,
                                              ('  (%s)' % msg) if msg else ''))
        return fn
    return deco


def last_json(out):
    lines = [l for l in out.splitlines() if l.startswith('{')]
    return json.loads(lines[-1]) if lines else {}


def write_cs16(z, path):
    a = np.empty(2 * len(z), dtype=np.int16)
    a[0::2] = np.clip(z.real, -32767, 32767)
    a[1::2] = np.clip(z.imag, -32767, 32767)
    a.tofile(path)


def noise(n, rng, level=900.0):
    return (rng.normal(0, level, n) + 1j * rng.normal(0, level, n))


tmp = tempfile.mkdtemp(prefix='rd1-dec-')


@test('freq_offset iq: real GEOSCAN-5 packets, about +2.2 kHz')
def _():
    out = last_json(run(os.path.join(IP, 'freq_offset.py'), 'iq', os.path.join(FIX, 'geoscan5-packets.cs16')))
    assert out, 'no offset found'
    assert 1500 <= out['offset_hz'] <= 3000, 'offset %s Hz' % out['offset_hz']
    return '%+d Hz, snr %s' % (out['offset_hz'], out['snr'])


@test('freq_offset iq: made-up bursts 1.5 kHz low')
def _():
    rng = np.random.default_rng(5)
    n = 8 * RATE
    z = noise(n, rng)
    for start in (1.0, 3.5, 6.0):                        # 9600-baud 2-FSK bursts of 0.2 s, 7 dB up
        a, b = int(start * RATE), int((start + 0.2) * RATE)
        bits = rng.integers(0, 2, int(0.2 * 9600) + 2)
        dev = np.repeat(bits * 2 - 1, RATE // 9600 + 1)[:b - a] * 2400
        ph = 2 * np.pi * np.cumsum(-1500 + dev) / RATE
        z[a:b] += 2000 * np.exp(1j * ph)
    f = os.path.join(tmp, 'low.cs16')
    write_cs16(z, f)
    out = last_json(run(os.path.join(IP, 'freq_offset.py'), 'iq', f))
    assert out, 'no offset found'
    assert abs(out['offset_hz'] + 1500) <= 400, 'offset %s Hz' % out['offset_hz']
    return '%+d Hz' % out['offset_hz']


@test('freq_offset iq: plain noise gives no answer')
def _():
    f = os.path.join(tmp, 'noise.cs16')
    write_cs16(noise(6 * RATE, np.random.default_rng(9)), f)
    out = last_json(run(os.path.join(IP, 'freq_offset.py'), 'iq', f))
    assert out == {}, 'found %s' % out


@test('freq_offset npz: ISS pass with Doppler and a +2.3 kHz error')
def _():
    try:
        import ephem  # noqa: F401
    except ImportError:
        return 'skip: no ephem'
    import spectrogram
    import ephem
    import datetime
    tle = os.path.join(FIX, 'orbits.tle')
    lat, lon = 37.98, 23.73
    lines = [l.strip() for l in open(tle) if l.strip()]
    i = lines.index('ISS')
    sat = ephem.readtle(*lines[i:i + 3])
    o = ephem.Observer()
    o.lat, o.lon = str(lat), str(lon)
    o.date = ephem.Date(datetime.datetime.fromtimestamp(time.time(), datetime.timezone.utc).replace(tzinfo=None))
    r = o.next_pass(sat)
    utc = datetime.timezone.utc
    aos = ephem.Date(r[0]).datetime().replace(tzinfo=utc).timestamp()
    los = ephem.Date(r[4]).datetime().replace(tzinfo=utc).timestamp()
    target = 437.825e6
    zt = np.arange(aos, los, 0.2)
    dop = spectrogram.doppler(tle, 'ISS', lat, lon, zt, target)
    n = 1024
    f = (np.arange(n) - n / 2) * RATE / n
    rng = np.random.default_rng(3)
    zoom = 10 * np.log10(rng.exponential(1, (len(zt), n)) * 0.05 + 1e-12)
    for k in range(0, len(zt) - 3, 150):              # a 0.6 s FM burst every 30 s, 8 kHz wide
        for j in range(3):
            band = np.abs(f - (2300 + dop[k + j])) < 4000
            zoom[k + j, band] = 10 * np.log10(0.05 * (1 + rng.exponential(1, band.sum()) * 0.8))
    for k in range(len(zt)):                           # a fixed carrier the Doppler doesn't move
        zoom[k, np.argmin(np.abs(f + 6000))] += 15
    npz = os.path.join(tmp, 'iss.npz')
    np.savez_compressed(npz, zt=zt, zoom=zoom.astype(np.float16), zoom_rate=RATE, target_hz=target,
                        t=zt[::3], fft=np.zeros((1, 8)), rate=2381400, center_hz=target - 264600)
    out = last_json(run(os.path.join(IP, 'freq_offset.py'), 'npz', npz, tle, 'ISS', str(lat), str(lon)))
    assert out, 'no offset found'
    assert abs(out['offset_hz'] - 2300) <= 300, 'offset %s Hz' % out['offset_hz']
    return '%+d Hz from %d rows' % (out['offset_hz'], out['rows'])


@test('ppm.py: three passes of two satellites teach -5 ppm')
def _():
    db = os.path.join(tmp, 'ppm.db')
    open(db, 'a').close()                                  # ppm.py works only with the station's database
    env = {'DB_FILE': db, 'AUTO_PPM': 'true', 'SDR_PPM': ''}
    now = int(time.time())
    for k, (sat, mhz, off) in enumerate([('ISS', 437.825, 2200), ('UMKA-1', 437.625, 2190), ('ISS', 437.8, 2180)]):
        run(os.path.join(TOOLS, 'ppm.py'), 'record', str(now - k * 3600), sat, '70cm', '00000002', str(mhz),
            str(off), '2.0', '0', env=env)
    got = run(os.path.join(TOOLS, 'ppm.py'), 'for', '00000002', '70cm', env=env).split()
    assert got == ['-5', 'learned'], 'got %s' % got
    got = run(os.path.join(TOOLS, 'ppm.py'), 'for', '00000002', '70cm', env=dict(env, SDR_PPM='70cm=-3')).split()
    assert got == ['-3', 'manual'], 'manual: got %s' % got
    got = run(os.path.join(TOOLS, 'ppm.py'), 'for', '00000002', '70cm', env=dict(env, AUTO_PPM='false')).split()
    assert got == ['0', 'none'], 'off: got %s' % got


@test('select_best_overlapping_passes: history keeps the satellite that decodes')
def _():
    def fresh():
        db = os.path.join(tmp, 'sel-%d.db' % len(os.listdir(tmp)))
        c = sqlite3.connect(db)
        for f in sorted(os.listdir(os.path.join(REPO, 'db_migrations'))):
            if f.endswith('.sql'):
                c.executescript(open(os.path.join(REPO, 'db_migrations', f)).read())
        now = int(time.time())
        for k in range(6):                                 # GEOSCAN-5: six passes, none decoded
            s = now - (k + 1) * 86400
            c.execute('INSERT INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, decoded, sat_name) '
                      'VALUES (?,?,1,5,0,0,?)', (s, 'amateur/GEOSCAN-5/x/%d' % k, 'GEOSCAN-5'))
            c.execute('INSERT INTO decoded_passes (pass_start, file_path, daylight_pass, sat_type, img_count, decoded, sat_name) '
                      'VALUES (?,?,1,5,1,1,?)', (s + 7, 'amateur/HADES-SA/x/%d' % k, 'HADES-SA'))
        start = now + 3600
        c.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, at_job_id) '
                  'VALUES (?,?,?,?,1,101)', ('GEOSCAN-5', start, start + 600, 70))
        c.execute('INSERT INTO predict_passes (sat_name, pass_start, pass_end, max_elev, is_active, at_job_id) '
                  'VALUES (?,?,?,?,1,102)', ('HADES-SA', start + 120, start + 700, 40))
        c.commit()
        c.close()
        return db
    bin_dir = os.path.join(tmp, 'bin')                     # a dropped pass's `at` job: atrm does nothing here
    os.makedirs(bin_dir, exist_ok=True)
    with open(os.path.join(bin_dir, 'atrm'), 'w') as f:
        f.write('#!/bin/sh\nexit 0\n')
    os.chmod(os.path.join(bin_dir, 'atrm'), 0o755)
    left = {}
    for rule in ('history', 'elevation'):
        db = fresh()
        run(os.path.join(REPO, 'scripts', 'select_best_overlapping_passes.py'), db,
            'GEOSCAN-5=0,HADES-SA=0', env={'CLASH_RULE': rule, 'PATH': bin_dir + os.pathsep + os.environ.get('PATH', '')})
        left[rule] = [r[0] for r in sqlite3.connect(db).execute('SELECT sat_name FROM predict_passes')]
    assert left['history'] == ['HADES-SA'], 'history kept %s' % left['history']
    assert left['elevation'] == ['GEOSCAN-5'], 'elevation kept %s' % left['elevation']


def geoscan(rng, baud, offset, ebn0, bursts, per):
    """Made-up Geoscan packets (GFSK, PN9, CC11xx CRC, 66 bytes): (samples, the 64-byte frames sent)."""
    from scipy.ndimage import gaussian_filter1d
    def crc(data):
        c = 0xffff
        for b in data:
            for i in range(7, -1, -1):
                c = (c << 1 ^ (0x8005 if (c >> 15 ^ b >> i) & 1 else 0)) & 0xffff
        return c
    pn, r = [], 0x1ff
    for _ in range(66):
        pn.append(r & 255)
        for _ in range(8):
            r = r >> 1 | ((r >> 5 ^ r) & 1) << 8
    parts, sent = [], []
    for _ in range(bursts):
        raw = []
        for _ in range(per):
            d = [int(b) for b in rng.integers(0, 256, 64)]
            sent.append(bytes(d))
            c = crc(d)
            raw += [0xAA] * 8 + [0x93, 0x0B, 0x51, 0xDE] + [a ^ b for a, b in zip(d + [c >> 8, c & 255], pn)]
        bits = np.unpackbits(np.array(raw, np.uint8)) * 2.0 - 1
        n = int(len(bits) * RATE / baud)
        m = gaussian_filter1d(bits[np.minimum((np.arange(n) * baud / RATE).astype(int), len(bits) - 1)], RATE / baud * 0.265)
        parts += [np.zeros(RATE), np.exp(2j * np.pi * np.cumsum(m * baud / 4 + offset) / RATE)]
    z = np.concatenate(parts + [np.zeros(RATE)])
    s = np.sqrt(RATE / baud / 10 ** (ebn0 / 10) / 2)
    return 1500 * (z + s * (rng.normal(size=len(z)) + 1j * rng.normal(size=len(z)))), sent


@test('signal_find follow: short packets found and centred, real and made up, nothing in noise')
def _():
    import signal_find
    got = signal_find.follow(*signal_find.short_rows(os.path.join(FIX, 'geoscan5-packets.cs16')))
    assert got and 1500 <= got['offset_hz'] <= 3000, 'the real packets: %s' % got
    f = os.path.join(tmp, 'data.cs16')
    for baud, offset in ((9600, -3500), (2400, 2200)):
        write_cs16(geoscan(np.random.default_rng(3), baud, offset, 14, 6, 1)[0], f)
        r = signal_find.centre_iq(f, f + '.mid')
        assert r and abs(r['offset_hz'] - offset) < 300, '%d baud: %s' % (baud, r)
        left = signal_find.follow(*signal_find.short_rows(f + '.mid'))
        assert os.path.getsize(f) == os.path.getsize(f + '.mid'), 'samples lost'
        assert r['keep_hz'] >= 0.6 * baud, 'cut to %s Hz' % r['keep_hz']
        assert left is None or abs(left['offset_hz']) < 300, 'still off: %s' % left['offset_hz']
    write_cs16(noise(40 * RATE, np.random.default_rng(8)), f)
    assert signal_find.centre_iq(f, f + '.mid') is None, 'a signal found in noise'
    return 'GEOSCAN-5 %+d Hz' % got['offset_hz']


@test('digital_decode: a satellite file nobody has is given up on at once')
def _():
    import glob
    import digital_decode as dd
    asked, real = [], glob.glob
    glob.glob = lambda p, **k: asked.append((p, k)) or []
    try:
        assert dd.satyaml('no-such.yml') == 'no-such.yml'
    finally:
        glob.glob = real
    # '**' follows links: /usr/bin/X11 -> . made it search for ever on a large /usr
    assert asked and not [p for p, k in asked if '**' in p or k.get('recursive')], asked


@test('digital_decode: both decodings count, each packet once (stand-in gr_satellites)')
def _():
    import digital_decode as dd
    fake = os.path.join(tmp, 'fake_grsat.py')
    with open(fake, 'w') as o:                      # as recorded: A B B; around the signal: B C, C before A
        o.write("import sys\nsys.path.insert(0, %r)\nimport digital_decode as dd\nmid = '--disable_dc_block' in sys.argv\n"
                "a, b, c = b'A\\xc0' * 9, b'B\\xdb' * 9, b'C' * 9\n"
                "dd.write_kiss(sys.argv[sys.argv.index('--kiss_out') + 1], [(99.5, c), (102.0, b)] if mid else "
                "[(100.0, a), (102.0, b), (104.0, b)])\n" % IP)
    f, out = os.path.join(tmp, 'two.cs16'), os.path.join(tmp, 'two-frames.json')
    write_cs16(geoscan(np.random.default_rng(3), 9600, 2000, 16, 4, 2)[0], f)
    last = last_json(run(os.path.join(IP, 'digital_decode.py'), f, str(RATE), 'geoscan', 'x.yml', os.path.join(tmp, 'two'),
                         '--start', '100', '--frames', out, env={'DIGITAL_GRSAT': fake, 'DIGITAL_GRSAT_PY': sys.executable}))
    assert last['frames'] == 4 and last['signal']['plain'] == 3 and last['signal']['centred'] == 2, last
    assert [bytes.fromhex(x['hex'])[:1] for x in json.load(open(out))] == [b'C', b'A', b'B', b'B'], open(out).read()


@test('digital_decode: packets off their frequency through the real gr_satellites')
def _():
    import digital_decode as dd
    py = os.environ.get('DIGITAL_GRSAT_PY', 'python3')
    if not shutil.which('gr_satellites') or subprocess.run([py, '-c', 'import satellites'], capture_output=True).returncode:
        return 'skip: no gr-satellites'
    yml = os.path.join(tmp, 'packets.yml')
    with open(yml, 'w') as o:
        o.write('name: X\nnorad: 1\ndata:\n  &t Telemetry:\n    unknown\ntransmitters:\n' + ''.join(
            '  b%d:\n    frequency: 436.0e+6\n    modulation: FSK\n    baudrate: %d\n    framing: GEOSCAN\n    data:\n'
            '    - *t\n' % (b, b) for b in (4800, 9600)))
    said = []
    for baud in (9600, 4800):
        z, sent = geoscan(np.random.default_rng(4), baud, 2200, 15, 20, 1)
        f, d = os.path.join(tmp, 'sat.cs16'), os.path.join(tmp, 'sat%d' % baud)
        write_cs16(z, f)
        os.makedirs(d)
        got, sig = dd.grsat_frames(f, RATE, 'geoscan', yml, d, '1000')
        good = len({b for _, b in got} & set(sent))
        assert good >= 12 and good >= sig['plain'] + 5, '%d baud: %d of %d (%s)' % (baud, good, len(sent), sig)
        said.append('%d baud %d -> %d of %d' % (baud, sig['plain'], good, len(sent)))
    return ', '.join(said)


def keyed(text, wpm, offset, drift, snr, rng):
    """Made-up Morse, fading, snr dB in 100 Hz."""
    import morse
    code = {v: k for k, v in morse.CODE.items()}
    u, runs = 1.2 / wpm, []
    for word in text.split():
        for ch in word:
            for s in code[ch]:
                runs += [(1, 1 if s == '.' else 3), (0, 1)]
            runs[-1] = (0, 3)
        runs[-1] = (0, 7)
    key = np.concatenate([np.zeros(3 * RATE)] + [np.full(int(n * u * RATE), float(on)) for on, n in runs] + [np.zeros(3 * RATE)])
    t = np.arange(len(key)) / RATE
    z = key * (0.75 + 0.25 * np.sin(2 * np.pi * t / 9)) * np.exp(2j * np.pi * (offset * t + drift * t * t / 2))
    s = np.sqrt(RATE / 100 / 10 ** (snr / 10) / 2)
    return 300 * (z + s * (rng.normal(size=len(t)) + 1j * rng.normal(size=len(t))))


@test('morse: a real Geoscan-2 beacon, made-up ones, nothing in noise, carriers or packets')
def _():
    import morse
    from scipy import signal
    f = os.path.join(tmp, 'cw.cs16')
    v = np.fromfile(os.path.join(FIX, 'geoscan2-morse.cs8'), np.int8).astype(np.float32)        # 2450 S/s, 2 kHz down
    z = signal.resample_poly(v[0::2] + 1j * v[1::2], 18, 1)
    z = 20 * z * np.exp(2j * np.pi * 2000 * np.arange(len(z)) / RATE)
    write_cs16(z + noise(len(z), np.random.default_rng(1), 40), f)
    got = morse.find(f)
    # (its very first dot is weaker than the rest: the transmitter is just starting)
    assert len(got) == 1 and got[0]['text'].endswith('S92S2 RS92S2 VB83 IB0 IS0 TBP19 ID3 TMP22 TSP20 QS0'), got
    assert abs(got[0]['offset_hz'] - 2000) < 100 and got[0]['wpm'] == 13, got
    text = 'DE RS92S2 RS92S2 VB83 IB0'
    for wpm, offset, drift in ((8, -3000, 20), (25, 1500, -40)):
        write_cs16(keyed(text, wpm, offset, drift, 16, np.random.default_rng(wpm)), f)
        m = morse.find(f)
        assert [x['text'] for x in m] == [text], '%d wpm: %s' % (wpm, m)
    n = 60 * RATE
    t = np.arange(n) / RATE
    z = noise(n, np.random.default_rng(6), 900) + 400 * np.exp(2j * np.pi * (-4000 * t + 60 * t * t))   # a local line
    z += 400 * np.exp(2j * np.pi * 2500 * t) * (np.sin(2 * np.pi * t / 1.3) > 0)                         # a steady beat
    write_cs16(z, f)
    assert morse.find(f) == [], morse.find(f)
    write_cs16(geoscan(np.random.default_rng(3), 1200, 1000, 20, 20, 1)[0], f)
    assert morse.find(f) == [], morse.find(f)
    return got[0]['text']


@test('digital_decode: Morse alone makes the channel worth showing')
def _():
    f, out = os.path.join(tmp, 'cw2.cs16'), os.path.join(tmp, 'cw2')
    write_cs16(keyed('RS92S2 VB83', 15, 800, 0, 18, np.random.default_rng(2)), f)
    last = last_json(run(os.path.join(IP, 'digital_decode.py'), f, str(RATE), 'geoscan', 'x.yml', out, '--start', '1000',
                         env={'DIGITAL_GRSAT': '/nonexistent', 'DIGITAL_GRSAT_PY': '/nonexistent'}))
    assert last['morse'] == ['RS92S2 VB83'] and last['frames'] == 0, last
    m = json.load(open(out + '-digital.json'))['morse'][0]
    assert 1002 <= m['t'] <= 1004, m


@test('genesis: a made-up HADES-SA picture decodes')
def _():
    if not shutil.which('ssdv'):
        return 'skip: no ssdv tool'
    try:
        from PIL import Image
    except ImportError:
        return 'skip: no Pillow'
    jpg = os.path.join(tmp, 'pic.jpg')
    y, x = np.mgrid[0:96, 0:128]
    Image.fromarray(np.stack([x * 2, y * 2, (x + y)], -1).astype(np.uint8)).save(jpg, quality=80)
    iq = os.path.join(tmp, 'genesis.cs16')
    run(os.path.join(HERE, 'fake_genesis.py'), jpg, iq, '--snr', '14')
    out = run(os.path.join(IP, 'digital_decode.py'), iq, str(RATE), 'genesis', '-', os.path.join(tmp, 'g'))
    last = last_json(out)
    assert last.get('pictures', 0) >= 1, 'got %s' % last
    return '%s frames' % last.get('frames')


@test('sstv_decode: a real ISS picture lost in noise')
def _():
    try:
        import scipy  # noqa: F401
        import PIL  # noqa: F401
    except ImportError:
        return 'skip: no scipy or Pillow'
    dec, wav = os.path.join(IP, 'sstv_decode.py'), os.path.join(FIX, 'iss-robot36-weak.wav')
    assert not run(dec, wav, os.path.join(tmp, 'n'), '--no-fallback', '--no-weak'), 'found without the weak search'
    out = last_json(run(dec, wav, os.path.join(tmp, 'w'), '--no-fallback'))
    assert out.get('weak') and out['mode'] == 'Robot36' and out['rows'] >= 90, 'got %s' % out
    quiet = os.path.join(tmp, 'noise.raw')
    np.random.default_rng(4).normal(0, 6000, 60 * 11025).astype('<i2').tofile(quiet)
    out = run(dec, quiet, os.path.join(tmp, 'q'), '--no-fallback')
    assert not out, 'a picture in noise: %s' % out
    return 'picture found, %s lines' % last_json(run(dec, wav, os.path.join(tmp, 'w'), '--no-fallback'))['rows']


@test('sstv_decode: a whole picture, from its first line, without a stripe')
def _():
    try:
        from scipy.io import wavfile
        from PIL import Image
    except ImportError:
        return 'skip: no scipy or Pillow'
    rate, x = wavfile.read(os.path.join(FIX, 'iss-robot36-2027.wav'))
    # v1.26.0 cut 26 lines off it when the recording went on after it
    x = np.concatenate((x, np.random.default_rng(5).normal(0, 4100, 40 * rate).astype('<i2')))
    wav = os.path.join(tmp, 'whole.wav')
    wavfile.write(wav, rate, x)
    out = last_json(run(os.path.join(IP, 'sstv_decode.py'), wav, os.path.join(tmp, 'full'), '--no-fallback'))
    assert out.get('rows', 0) >= 238, 'got %s' % out
    a = np.asarray(Image.open(out['file']).convert('RGB')).astype(float)
    last = np.abs(np.diff(a[225:].mean(-1), axis=1)).mean()
    assert last < 15, 'noise in the last lines (%.0f): it started late' % last
    edge = (a[:, -6:, 1] - a[:, -6:, [0, 2]].mean(-1)).mean()
    assert edge < 25, 'a green stripe along the right edge (%.0f)' % edge
    return '%d lines, edge %.0f' % (out['rows'], edge)


@test('signal_find: a signal off its frequency is found and decoded around')
def _():
    try:
        from scipy import signal  # noqa: F401
    except ImportError:
        return 'skip: no scipy'
    import freq_offset
    import signal_find
    rng, secs = np.random.default_rng(8), 70
    n = secs * RATE
    t = np.arange(n) / RATE
    hiss = (rng.normal(size=n) + 1j * rng.normal(size=n)) / np.sqrt(2)
    path, raw = os.path.join(tmp, 'tap.cs16'), os.path.join(tmp, 'tap.raw')

    def look(z):
        write_cs16(z * 300, path)
        rows, f = freq_offset.rows_from_iq(path)
        return signal_find.bursts(rows, f, np.arange(len(rows)) * 0.2)
    # not signals: noise; a local carrier sliding through as the Doppler is taken out; noise over the whole channel
    line = 3 * np.exp(2j * np.pi * np.cumsum(9000 - 18000 * t / secs) / RATE)
    for name, z in (('noise', hiss), ('a local line', hiss + line), ('a burst of noise', hiss * np.where((t > 20) & (t < 45), 1.5, 1))):
        got = look(z)
        assert not got, '%s taken for a signal: %s' % (name, got)
    # a picture's tones (1500-2300 Hz, 3.5 kHz deviation), 3 dB over the noise of 12 kHz
    on = (t >= 20) & (t < 56)
    tone = np.repeat(rng.uniform(1500, 2300, n // 200 + 1), 200)[:n]
    tone[(t % 0.15) < 0.009] = 1200
    off = 2500 - 45 * (t - 38)
    s = np.exp(2j * np.pi * np.cumsum(off + 3500 * np.sin(2 * np.pi * np.cumsum(tone) / RATE)) / RATE) * on
    got = look(hiss + s * 10 ** (3 / 20) * np.sqrt(12000 / RATE))
    assert len(got) == 1, 'found %s' % got
    g = got[0]
    assert abs(g['start'] - 20) < 3 and abs(g['end'] - 56) < 3, 'at the wrong time: %s' % g
    assert abs(g['offset_hz'] - 2500) < 300 and abs(g['drift'] + 45) < 15, 'at the wrong place: %s' % g
    out = last_json(run(os.path.join(IP, 'signal_find.py'), 'tune', path, raw))
    assert len(out['signals']) == 1, out
    a = np.fromfile(raw, '<i2').astype(float)
    assert abs(len(a) / 22050 - secs) < 0.01, 'the audio is %.2f s long' % (len(a) / 22050)
    return '%+d Hz, %+.0f Hz/s' % (g['offset_hz'], g['drift'])


@test('iq_fm --follow: a weak channel follows the Doppler, with less noise')
def _():
    try:
        import scipy  # noqa: F401
    except ImportError:
        return 'skip: no scipy'
    fs, secs, centre, hz, shift = 2381400, 4, 437560400, 437550000, 9000.0
    rng = np.random.default_rng(6)
    n = fs * secs
    t = np.arange(n) / fs
    # a 1900 Hz tone, 3 kHz deviation, 2 dB over the noise of 44.1 kHz
    sig = 0.04 * np.sqrt(2) * 10 ** (2 / 20) * np.sqrt(44100 / fs) * np.exp(
        1j * (2 * np.pi * (hz + shift - centre) * t - 3000 / 1900 * np.cos(2 * np.pi * 1900 * t)))
    iq = np.empty(2 * n, np.float32)
    iq[0::2] = sig.real + rng.normal(0, 0.04, n)
    iq[1::2] = sig.imag + rng.normal(0, 0.04, n)
    data = np.clip(np.round(iq * 127.5 + 127.5), 0, 255).astype(np.uint8).tobytes()
    dop = os.path.join(tmp, 'dop.json')
    json.dump([[time.time() - 100, shift], [time.time() + 900, shift]], open(dop, 'w'))
    snr = {}
    for name, more in (('wide', []), ('follow', ['--doppler', dop, '--follow', str(hz), '--tap', '%d:%s' % (hz, os.path.join(tmp, 't.cs16'))])):
        raw = os.path.join(tmp, name + '.raw')
        p = subprocess.run([sys.executable, '-I', os.path.join(IP, 'iq_fm.py'), os.path.join(tmp, name + '.npz'), str(centre),
                            '437825000', '--extra', '%d:%s' % (hz, raw)] + more, input=data, capture_output=True)
        assert p.returncode == 0, p.stderr.decode()[-300:]
        a = np.fromfile(raw, '<i2')[22050:3 * 22050].astype(float)
        f = np.abs(np.fft.rfft(a * np.hanning(len(a)))) ** 2
        k = 1900 * len(a) // 22050
        snr[name] = 10 * np.log10(f[k - 3:k + 4].sum() / f[1000 * len(a) // 22050:2500 * len(a) // 22050].sum())
    assert snr['follow'] > snr['wide'] + 2, '%s' % snr
    v = os.path.getsize(os.path.join(tmp, 't.cs16')) / 4 / 44100
    assert abs(v - secs) < 0.05, 'the samples kept are %.2f s long' % v
    return 'tone %.1f dB, was %.1f dB' % (snr['follow'], snr['wide'])



@test('iq_fm: a changing Doppler costs no new mixer table at the full rate')
def _():
    try:
        import scipy  # noqa: F401
    except ImportError:
        return 'skip: no scipy'
    import iq_fm
    # v1.19.0 rebuilt it for every block: the owner's station lost 15 % of two ISS passes
    dop = (np.array([0.0, 100.0]), np.array([9000.0, -9000.0]))
    c = iq_fm.Channel(437550000.0, os.path.join(tmp, 'c.cs16'), 437560400.0, 437825000.0, iq=True, doppler=dop)
    n, k, tables = iq_fm.BLOCK, np.arange(iq_fm.BLOCK), set()
    f, ph = 0.0, 0.0
    for i in range(20):                       # a carrier that moves with the Doppler: it stays in the middle
        f = -10400 + np.interp(i / 10, *dop) * 437.55 / 437.825
        c.feed(np.exp(1j * (ph + 2 * np.pi * f / iq_fm.RATE * k)).astype(np.complex64), i / 10)
        ph += 2 * np.pi * f / iq_fm.RATE * n
        tables.add(id(c.table))
    c.out.close()
    v = np.fromfile(os.path.join(tmp, 'c.cs16'), '<i2').astype(float)
    z = (v[0::2] + 1j * v[1::2])[4410:]
    hz = np.angle((z[1:] * np.conj(z[:-1])).mean()) * 44100 / 2 / np.pi
    assert len(tables) == 1, '%d tables for 20 blocks' % len(tables)
    assert abs(hz) < 5, 'the carrier sits %.0f Hz off' % hz
    r = iq_fm.Reader.__new__(iq_fm.Reader)
    r.size = 2
    r.first, r.end, r.most, r.bytes = 0.0, 645.0, 200, int(546 * 2 * iq_fm.RATE)
    assert '15 % of the samples were lost' in (r.report() or ''), r.report()
    r.bytes, r.most = int(644.9 * 2 * iq_fm.RATE), 3
    assert r.report() is None, r.report()
    return 'carrier %.1f Hz off, one table' % hz


@test('iq_fm --notch: a steady line in the channel is taken out, packets stay')
def _():
    try:
        import scipy  # noqa: F401
    except ImportError:
        return 'skip: no scipy'
    import iq_fm
    # the owner's 2 m channel: a power supply's line 6 kHz below 145.825, 15 dB over the noise of the channel
    rng, n = np.random.default_rng(3), RATE * 30
    t = np.arange(n) / RATE
    noise = (rng.normal(size=n) + 1j * rng.normal(size=n)) * np.sqrt(RATE / 15000 / 2)
    on = (t % 5) < 1                            # a packet a second long every 5 s, 12 dB over the noise
    sig = 10 ** (12 / 20) * np.exp(1j * (2 * np.pi * 1500 * t - 3000 / 1700 * np.cos(2 * np.pi * 1700 * t))) * on
    line = 10 ** (15 / 20) * np.exp(-2j * np.pi * 6000 * t)

    def through(x):
        k = iq_fm.Notch()
        out = [k(x[i:i + 4410].astype(np.complex64)) for i in range(0, n, 4410)] + [k.end()]
        return np.concatenate(out), k.most

    def tone(y):                                # the packets' 1700 Hz tone after the discriminator, dB
        fm = np.angle(y[1:] * np.conj(y[:-1]))[(on & (t > 10))[1:]][:4 * RATE]
        f = np.abs(np.fft.rfft(fm * np.hanning(len(fm)))) ** 2
        k, a, b = (int(h * len(fm) / RATE) for h in (1700, 1000, 2500))
        return 10 * np.log10(f[k - 8:k + 9].sum() / f[a:b].sum())
    y, most = through(noise + sig)
    assert len(y) == n and most == 0 and np.abs(y - noise - sig).max() < 1e-3, 'changed a channel without lines (%s Hz)' % most
    y, most = through(noise + sig + line)
    before, after = tone(noise + sig + line), tone(y)
    assert len(y) == n and 50 < most < 500 and after > before + 5, 'tone %.1f dB, was %.1f dB, %d Hz out' % (after, before, most)
    return 'tone %.1f dB, was %.1f dB' % (after, before)


shutil.rmtree(tmp, ignore_errors=True)
failed = results.count('FAIL')
print('%d passed, %d skipped, %d failed' % (results.count('pass'), results.count('skip'), failed))
sys.exit(1 if failed else 0)
