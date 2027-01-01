#!/usr/bin/env python3
"""What a scheduled pass will record, for the web panel (Passes page and Satellites tab).

    pass_plan.py NAME EPOCH [WIDE [GRSAT]]

NAME is the satellite as scheduled (a name in the setting satellites), EPOCH the pass's start
(Unix seconds), WIDE "true" when passes record the whole band (rtl_sdr + scipy), GRSAT "true" when
gr_satellites is installed. schedule.sh works out the last two once (PLAN_WIDE, PLAN_GRSAT) and
schedule_captures.sh calls this for every pass it schedules; the JSON line printed goes into
predict_passes.plan.

Settings come from ~/.raspberry-downlink.conf (the same file receive_sat.sh reads):

    {"down": [{"kind", "mhz", "mode", "dec", "band", "use": "main"|"extra"|"second", "off"?}],
     "sdr": {the main band's RTL-SDR: "type", "index"?, "maker"?, "model"?, "serial"?, "shared"?},
     "sdrs": {band: {"index"?, "serial"?, "model"?, "shared"?, "gain", "bias", "main"}},
     "gain", "bias" (the main band's), "rec": "wide"|"rtl_fm", "rate" (MS/s), "doppler" (kHz)}

A band whose RTL-SDR is the main band's ("both on one dongle") is left out ("off": "sdr").
It never fails a schedule: on any error it prints {} and the page shows the pass without it.
"""
import json
import os
import shlex
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

C_KMS = 299792.458
RANGE_RATE_KMS = 7.0       # a low orbit's range rate near the horizon: the largest Doppler shift


def conf():
    out = {}
    path = os.environ.get('RD1_CONF') or os.path.expanduser('~/.raspberry-downlink.conf')
    try:
        with open(path) as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith('#') or '=' not in line:
                    continue
                k, v = line.split('=', 1)
                try:
                    parts = shlex.split(v, comments=True)
                except ValueError:
                    parts = [v]
                out[k.strip()] = parts[0] if parts else ''
    except OSError:
        pass
    return out


def num(x, default=None):
    try:
        return float(x)
    except (TypeError, ValueError):
        return default


DECODER = {'sstv': 'SSTV', 'aprs': 'Dire Wolf', 'voice': 'voice filter'}
DIGITAL_DECODER = {'genesis': 'GENESIS + ssdv', 'usp': 'gr-satellites + SatsDecoder',
                   'geoscan': 'gr-satellites + SatsDecoder', 'ssdv-ccsds': 'gr-satellites + ssdv'}
NEEDS_GRSAT = ('usp', 'geoscan', 'ssdv-ccsds')


def entry(d, use, band, wide, grsat):
    """One downlink as the page shows it."""
    import ham_sats
    kind = d['kind']
    e = {'kind': kind, 'mhz': round(d['mhz'], 4), 'use': use, 'band': band}
    if kind == 'sstv':
        e['mode'] = ('SSTV ' + (d.get('mode') or '')).strip()
    elif kind == 'aprs':
        e['mode'] = 'APRS 1200 bd'
    elif kind == 'voice':
        note = d.get('note') or 'voice'
        e['mode'] = note if note.startswith('FM') else 'FM ' + note
    elif kind == 'digital':
        e['mode'] = d.get('what', 'pictures') + ' (' + ham_sats.PROTO_NAMES.get(d['proto'], d['proto']) + ')'
    e['dec'] = DIGITAL_DECODER.get(d.get('proto'), '') if kind == 'digital' else DECODER.get(kind, '')
    # receive_sat.sh leaves these out: extras need the whole-band recording, some decoders gr_satellites
    if use != 'main' and not wide:
        e['off'] = 'wide'
    elif kind == 'digital' and d.get('proto') in NEEDS_GRSAT and not grsat:
        e['off'] = 'grsat'
    return e


def meteor_index(devs):
    """Raspberry-SatWX's Meteor dongle's index (common.sh exports it from its claim), or None."""
    if os.environ.get('USE_DEVICE_STRING') != 'true' or os.environ.get('RECEIVER_TYPE', 'none') != 'rtlsdr':
        return None
    import rtlsdr_list
    return rtlsdr_list.resolve(os.environ.get('METEOR_M2_3_SDR_DEVICE_ID', '') or '', devs)


def want(c, name, band):
    """The setting for NAME's dongle on BAND: its own in SAT_SDRS (NAME/BAND=, else NAME=), else
    the band's (SDR_2M_DEVICE / SDR_70CM_DEVICE). Like common.sh's sat_sdr_want."""
    w = c.get('SDR_2M_DEVICE' if band == '2m' else 'SDR_70CM_DEVICE', '')
    own = None
    for e in (c.get('SAT_SDRS') or '').split():
        k, _, v = e.partition('=')
        if k.upper() == (name + '/' + band).upper():
            own = v
            break
        if k.upper() == name.upper():
            own = v
    return own if own is not None else w


def band_sdr(c, name, band, devs):
    """(index or None, dedicated|shared|none) for NAME's recording on BAND."""
    import rtlsdr_list
    w70 = want(c, name, '70cm') if band == '70cm' else c.get('SDR_70CM_DEVICE', '')
    w2 = want(c, name, '2m') if band == '2m' else c.get('SDR_2M_DEVICE', '')
    m = meteor_index(devs)
    return rtlsdr_list.band_pick(band, w70, w2, m, 'rtlsdr' if m is not None else 'none', devs)


def sdr_gain(c, index, devs, band=None):
    """Like common.sh's sdr_gain: the sdr_gains entry for a dongle (by its index), or None."""
    if not c.get('SDR_GAINS'):
        return None
    try:
        import rtlsdr_list
        m = meteor_index(devs)
        g = rtlsdr_list.gain_entry(c.get('SDR_GAINS'), str(index), c.get('SDR_70CM_DEVICE', ''),
                                   c.get('SDR_2M_DEVICE', ''), '' if m is None else str(m),
                                   'rtlsdr' if m is not None else 'none', devs, band)
    except Exception:
        return None
    return g


def sat_gain(c, name, mhz, index, devs):
    """Like common.sh's sat_gain: the satellite's SAT_GAINS entry, else the dongle's sdr_gains
    entry, else its band's SAT_GAINS entry (2m below 300 MHz, else 70cm), else DEFAULT_GAIN;
    0-50 dB."""
    band = '2M' if 0 < (mhz or 0) < 300 else '70CM'
    g, own = None, None
    for e in (c.get('SAT_GAINS') or '').split():
        k, _, v = e.partition('=')
        try:
            v = float(v)
        except ValueError:
            continue
        if k.upper() == name.upper():
            own = v
            break
        if k.upper() == band:
            g = v
    if own is not None:
        g = own
    elif index is not None:
        d = sdr_gain(c, index, devs, band.lower())
        if d is not None:
            g = d
    if g is None:
        g = num(c.get('DEFAULT_GAIN'), 40)
    g = min(50.0, max(0.0, float(g)))
    return int(g) if g == int(g) else g


def main(argv):
    if len(argv) < 3:
        print(__doc__.strip().split('\n\n')[1], file=sys.stderr)
        return 2
    name = argv[1].upper()
    int(argv[2])                         # the pass's start: every pass records the same downlinks
    wide = len(argv) > 3 and argv[3] == 'true'
    grsat = len(argv) > 4 and argv[4] == 'true'
    c = conf()
    import ham_sats
    try:
        import rtlsdr_list
        devs = rtlsdr_list.devices()
    except Exception:
        devs = []
    p = ham_sats.plan(name)
    down, sdrs, out = [], {}, {}
    main_idx = None
    for band, info in p['bands'].items():
        is_main = band == p['main']
        if not is_main and not wide:
            continue                     # rtl_fm: the main band's anchor only
        idx, mode = band_sdr(c, name, band, devs)
        s = {'main': is_main}
        if idx is not None:
            s['index'] = idx
            if 0 <= idx < len(devs):
                s['maker'], s['model'], s['serial'] = devs[idx]
                s['type'] = 'sdrplay' if rtlsdr_list.is_sdrplay(devs[idx]) else 'rtlsdr'
        if mode == 'shared':
            s['shared'] = True
        anchor_mhz = info['anchor']['mhz']
        s['gain'] = sat_gain(c, name, anchor_mhz, idx, devs)
        s['bias'] = mode != 'shared' and c.get('BIAS_TEE_2M' if band == '2m' else 'BIAS_TEE_70CM') == 'true'
        if is_main:
            main_idx = idx
        elif idx is None or idx == main_idx:
            s['off'] = 'sdr'             # no second dongle for this band
        sdrs[band] = s
        for d in info['downs']:
            use = 'main' if (is_main and d is info['anchor']) else ('extra' if is_main else 'second')
            e = entry(d, use, band, wide, grsat)
            if s.get('off') and 'off' not in e:
                e['off'] = 'sdr'
            down.append(e)
    m = sdrs.get(p['main'], {})
    out['sdr'] = {'type': m.get('type', 'rtlsdr'), **{k: m[k] for k in ('index', 'maker', 'model', 'serial', 'shared') if k in m}}
    out['sdrs'] = sdrs
    out.update({'gain': m.get('gain'), 'bias': m.get('bias', False),
                'rec': 'wide' if wide else 'rtl_fm', 'rate': 2.3814 if wide else 0.048})
    out['down'] = down
    main_mhz = next((d['mhz'] for d in down if d['use'] == 'main'), None)
    if main_mhz:
        out['doppler'] = round(main_mhz * RANGE_RATE_KMS / C_KMS * 1000, 1)
    print(json.dumps(out, separators=(',', ':')))
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv))
    except Exception as exc:          # never fail a schedule over the page's details
        print('pass_plan.py: %s' % exc, file=sys.stderr)
        print('{}')
        sys.exit(0)
