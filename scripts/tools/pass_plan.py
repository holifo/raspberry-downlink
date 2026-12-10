#!/usr/bin/env python3
"""What a scheduled pass will record, for the web panel (Passes page and Satellites tab).

    pass_plan.py NAME EPOCH SDR_INDEX WIDE GRSAT

NAME is the satellite as scheduled ("METEOR-M2 3", "ISS", a ham_sats name), EPOCH the pass's
start (Unix seconds), SDR_INDEX the RTL-SDR it records on ("-" when unknown or not an RTL-SDR),
WIDE "true" when amateur passes record the whole band (rtl_sdr + scipy), GRSAT "true" when
gr_satellites is installed. schedule.sh works out the last three once and schedule_captures.sh
calls this for every pass it schedules; the JSON line printed goes into predict_passes.plan.

Settings come from ~/.raspberry-downlink.conf (the same file the receive scripts read):

    {"down": [{"kind", "mhz", "mode", "dec", "use": "main"|"extra"|"other", "off"?}],
     "sdr": {"type", "index"?, "maker"?, "model"?, "serial"?, "shared"?, "addr"?},
     "gain", "bias", "rec": "satdump"|"wide"|"rtl_fm", "rate" (MS/s), "doppler" (kHz)}

It never fails a schedule: on any error it prints {} and the page shows the pass without it.
"""
import datetime as dt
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


DECODER = {'lrpt': 'SatDump', 'sstv': 'SSTV', 'aprs': 'Dire Wolf', 'voice': 'voice filter'}
DIGITAL_DECODER = {'genesis': 'GENESIS + ssdv', 'usp': 'gr-satellites + SatsDecoder',
                   'geoscan': 'gr-satellites + SatsDecoder', 'ssdv-ccsds': 'gr-satellites + ssdv'}
NEEDS_GRSAT = ('usp', 'geoscan', 'ssdv-ccsds')


def entry(d, use, wide, grsat):
    """One downlink as the page shows it."""
    import ham_sats
    kind = d['kind']
    e = {'kind': kind, 'mhz': round(d['mhz'], 4), 'use': use}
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
    # receive_iss.sh leaves these out: extras need the whole-band recording, some decoders gr_satellites
    if use == 'extra' and not wide:
        e['off'] = 'wide'
    elif kind == 'digital' and d.get('proto') in NEEDS_GRSAT and not grsat:
        e['off'] = 'grsat'
    return e


def sdr_info(c, index, meteor):
    rx = c.get('RECEIVER_TYPE', 'rtlsdr') or 'rtlsdr'
    if meteor and rx == 'rtltcp':
        return {'type': 'rtltcp', 'addr': c.get('RTLTCP_ADDRESS', '')}
    if meteor and rx != 'rtlsdr':
        return {'type': rx}
    out = {'type': 'rtlsdr'}
    if index in (None, '', '-'):
        return out
    try:
        import rtlsdr_list
        devs = rtlsdr_list.devices()
        i = int(index)
        out['index'] = i
        if 0 <= i < len(devs):
            out['maker'], out['model'], out['serial'] = devs[i]
    except Exception:
        pass
    return out


def sdr_gain(c, which):
    """Like common.sh's sdr_gain: the sdr_gains entry for a receiver (an index, or meteor / iss /
    geo), or None (v2.23.0)."""
    if not c.get('SDR_GAINS'):
        return None
    try:
        import rtlsdr_list
        meteor = c.get('METEOR_M2_3_SDR_DEVICE_ID', '0') if c.get('USE_DEVICE_STRING') == 'true' else '0'
        geo = c.get('GEO_SDR_DEVICE', '') if c.get('GEO_SAT') and c.get('GEO_RECEIVER', 'rtlsdr') == 'rtlsdr' else None
        g = rtlsdr_list.gain_entry(c.get('SDR_GAINS'), str(which), meteor or '0', c.get('RECEIVER_TYPE', 'rtlsdr') or 'rtlsdr',
                                   c.get('ISS_SDR_DEVICE', ''), geo, rtlsdr_list.devices())
    except Exception:
        return None
    return None if g is None else (int(g) if g == int(g) else g)


def sat_gain(c, name, mhz, index=None):
    """Like common.sh's sat_gain: the satellite's SAT_GAINS entry, else the dongle's sdr_gains
    entry, else its band's SAT_GAINS entry (2m below 300 MHz, else 70cm), else ISS_SSTV_GAIN;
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
    elif index not in (None, '', '-'):
        d = sdr_gain(c, index)
        if d is not None:
            g = d
    if g is None:
        g = num(c.get('ISS_SSTV_GAIN'), 40)
    g = min(50.0, max(0.0, float(g)))
    return int(g) if g == int(g) else g

def main(argv):
    if len(argv) < 3:
        print(__doc__.strip().split('\n\n')[1], file=sys.stderr)
        return 2
    name, epoch = argv[1], int(argv[2])
    index = argv[3] if len(argv) > 3 else '-'
    wide = len(argv) > 4 and argv[4] == 'true'
    grsat = len(argv) > 5 and argv[5] == 'true'
    c = conf()
    down, out = [], {}

    if name.startswith('METEOR'):
        n = 'M2_4' if name.endswith('4') else 'M2_3'
        k80 = c.get('METEOR_%s_80K_INTERLEAVING' % n) == 'true'
        mhz = num(os.environ.get('METEOR_%s_FREQ' % n) or c.get('METEOR_%s_FREQ' % n), 137.9)   # common.sh
        down.append({'kind': 'lrpt', 'mhz': mhz, 'use': 'main', 'dec': 'SatDump',
                     'mode': 'LRPT ' + ('80k' if k80 else '72k') + ' OQPSK'})
        rx = c.get('RECEIVER_TYPE', 'rtlsdr') or 'rtlsdr'
        sg = sdr_gain(c, 'meteor')
        out.update({'gain': sg if sg is not None else c.get('METEOR_%s_GAIN' % n, ''), 'bias': bool(c.get('METEOR_%s_ENABLE_BIAS_TEE' % n)),
                    'rec': 'satdump', 'rate': 2.0 if rx in ('hackrf', 'sdrplay', 'mirisdr') else 1.024})
        out['sdr'] = sdr_info(c, index, True)
    else:
        import ham_sats
        if name == 'ISS' and wide:
            # v2.23.0: both bands, every downlink (receive_iss.sh mode all, iss_voice.sh)
            a70 = num(c.get('ISS_APRS_FREQ'), 437.825)
            a70 = a70 if a70 >= 300 else 437.825
            s70 = num(c.get('ISS_SSTV_FREQ'), 437.55)
            s70 = s70 if s70 >= 300 else 437.55
            if c.get('ISS_APRS', 'true') == 'true':
                down.append(entry({'kind': 'aprs', 'mhz': a70}, 'main', wide, grsat))
                down.append(entry({'kind': 'sstv', 'mhz': s70, 'mode': ''}, 'extra', wide, grsat))
            else:
                down.append(entry({'kind': 'sstv', 'mhz': s70, 'mode': ''}, 'main', wide, grsat))
            rep = num(c.get('ISS_REPEATER_FREQ'), 0) or 0
            if c.get('ISS_VOICE') == 'true' and rep > 0:
                down.append(entry({'kind': 'voice', 'mhz': rep, 'note': 'cross-band repeater'}, 'extra', wide, grsat))
            v2 = num(c.get('ISS_VOICE_FREQ'), 145.8)
            down.append(entry({'kind': 'voice', 'mhz': v2, 'note': 'voice'}, 'other', wide, grsat))
            down.append(entry({'kind': 'sstv', 'mhz': v2, 'mode': ''}, 'other', wide, grsat))
            if c.get('ISS_APRS', 'true') == 'true':
                down.append(entry({'kind': 'aprs', 'mhz': num(c.get('ISS_APRS_2M_FREQ'), 145.825)}, 'other', wide, grsat))
        elif name == 'ISS':
            mode = 'sstv'
            if c.get('ISS_APRS') == 'true':
                dates = (c.get('ISS_SSTV_DATES') or '').split()
                day = dt.datetime.fromtimestamp(epoch).date().isoformat()
                if len(dates) < 2 or not (dates[0] <= day <= dates[1]):
                    mode = 'aprs'
            if mode == 'aprs':
                main_d = {'kind': 'aprs', 'mhz': num(c.get('ISS_APRS_FREQ'), 437.825)}
            else:
                main_d = {'kind': 'sstv', 'mhz': num(c.get('ISS_SSTV_FREQ'), 437.55), 'mode': ''}
            down.append(entry(main_d, 'main', wide, grsat))
            rep = num(c.get('ISS_REPEATER_FREQ'), 0) or 0
            if c.get('ISS_VOICE') == 'true':
                centre = main_d['mhz'] - ham_sats.CENTRE_BELOW
                if rep > 0 and abs(rep - centre) < ham_sats.SPAN:
                    down.append(entry({'kind': 'voice', 'mhz': rep, 'note': 'cross-band repeater'}, 'extra', wide, grsat))
                down.append(entry({'kind': 'voice', 'mhz': num(c.get('ISS_VOICE_FREQ'), 145.8), 'note': 'voice'},
                                  'other', wide, grsat))
        else:
            p = ham_sats.plan(name, epoch, c.get('HAM_SATS', ''))
            if p['main']:
                down.append(entry(p['main'], 'main', wide, grsat))
            for d in p['extras']:
                down.append(entry(d, 'extra', wide, grsat))
        main_mhz0 = next((d['mhz'] for d in down if d['use'] == 'main'), 0) or 0
        out.update({'gain': sat_gain(c, name, main_mhz0, index), 'bias': c.get('ISS_BIAS_TEE') == 'true',
                    'rec': 'wide' if wide else 'rtl_fm', 'rate': 2.3814 if wide else 0.048})
        out['sdr'] = sdr_info(c, index, False)
        if os.environ.get('PLAN_SHARED') == 'true':
            out['sdr']['shared'] = True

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
