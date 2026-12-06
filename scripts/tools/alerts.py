#!/usr/bin/env python3
"""Station health checks for the Discord alerts and the Home tab (v2.17.0).

    alerts.py check     run the checks; print the Discord message to send (nothing when nothing
                        changed) and write $STATUS_DIR/alerts.json (the problems now)

Problems: the last three Meteor passes failed, an RTL-SDR from sdr.json missing on USB, a disk 95 %
full, the Pi at 80 °C or more, under-voltage now, orbits (tmp/orbit.tle) older than two days, the
HTTPS certificate (tls_auto) running out within ten days. Each new problem is posted once and
again every 24 hours while it lasts; a message says when it is fixed. State in tmp/alerts-state.json.
Settings come from the environment (alerts.sh sources ~/.raspberry-downlink.conf with set -a).
"""
import glob
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import time

E = os.environ
HOME = E.get('DOWNLINK_HOME', os.path.expanduser('~/raspberry-downlink'))
IMAGES = E.get('IMAGE_OUTPUT', '/srv/images')
STATUS = os.path.join(IMAGES, 'live')
STATE = os.path.join(HOME, 'tmp', 'alerts-state.json')
REPEAT = 24 * 3600
NOW = int(time.time())


def failed_passes():
    try:
        db = sqlite3.connect('file:%s?mode=ro' % E.get('DB_FILE', os.path.join(HOME, 'db/panel.db')), uri=True, timeout=10)
        rows = db.execute("""SELECT p.sat_name, p.pass_start, p.fail_reason, d.id, IFNULL(d.decoded, 1)
            FROM predict_passes p LEFT JOIN decoded_passes d ON p.pass_start = d.pass_start
            WHERE p.sat_name LIKE 'METEOR%' AND p.pass_end < ? AND IFNULL(p.fail_reason, '') != 'daylight_only'
              AND (p.is_active = 1 OR d.id IS NOT NULL)
            ORDER BY p.pass_start DESC LIMIT 3""", (NOW - 1200,)).fetchall()
    except sqlite3.Error:
        return None
    if len(rows) < 3:
        return None
    bad = [r for r in rows if r[3] is None or r[2] or not r[4]]
    if len(bad) == 3:
        why = sorted({r[2] or 'no images' for r in bad})
        return 'The last 3 Meteor passes made no images (%s).' % ', '.join(why).replace('_', ' ')
    return None


def sdr_missing():
    try:
        with open(os.path.join(STATUS, 'sdr.json')) as f:
            listed = json.load(f)
    except (OSError, ValueError):
        return None
    serials = set()
    for p in glob.glob('/sys/bus/usb/devices/*/serial'):
        try:
            serials.add(open(p).read().strip())
        except OSError:
            pass
    gone = ['%s (serial %s, %s)' % ((d.get('model') or d.get('maker') or 'RTL-SDR').strip(), d['serial'], d.get('role', 'spare'))
            for d in listed if d.get('serial') and d['serial'] not in serials]
    return ('Receiver missing on USB: ' + '; '.join(gone) + '.') if gone else None


def disk_full():
    out = []
    for name, path in (('image disk', IMAGES), ('system disk', '/')):
        try:
            u = shutil.disk_usage(path)
        except OSError:
            continue
        pct = 100 * u.used / u.total
        if pct >= 95:
            out.append('%s %d%% full (%d MB free)' % (name, pct, u.free // 1048576))
    return ('Disk nearly full: ' + '; '.join(sorted(set(out))) + '.') if out else None


def hot():
    try:
        t = int(open('/sys/class/thermal/thermal_zone0/temp').read()) / 1000
    except (OSError, ValueError):
        return None
    return 'The Pi is hot: %.0f °C (it slows down from 80 °C).' % t if t >= 80 else None


def power():
    try:
        out = subprocess.run(['vcgencmd', 'get_throttled'], capture_output=True, text=True, timeout=5).stdout
        bits = int(out.strip().split('=')[1], 16)
    except (OSError, ValueError, IndexError, subprocess.SubprocessError):
        return None
    return 'Under-voltage now: the Pi\'s power supply is too weak (a weak supply also adds noise to the SDR).' if bits & 1 else None


def orbits():
    if E.get('METEOR_M2_3_SCHEDULE', 'true') != 'true' and E.get('METEOR_M2_4_SCHEDULE', 'true') != 'true':
        return None
    f = os.path.join(HOME, 'tmp', 'orbit.tle')
    try:
        age = NOW - os.path.getmtime(f)
    except OSError:
        return 'No orbits (tmp/orbit.tle): nothing can be scheduled. Run ./scripts/schedule.sh -t and look at the Live log.'
    return 'Orbits are %d days old: the TLE download keeps failing (see the Live log).' % (round(age / 86400)) if age > 2 * 86400 else None


def certificate():
    if E.get('TLS_AUTO') != 'true':
        return None
    crt = '/etc/rd1-tls/certificates/%s.crt' % E.get('WEB_SERVER_NAME', '')
    if not os.path.isfile(crt):
        return None
    try:
        out = subprocess.run(['openssl', 'x509', '-in', crt, '-noout', '-checkend', str(10 * 86400)],
                             capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.SubprocessError):
        return None
    return None if out.returncode == 0 else 'The HTTPS certificate runs out within 10 days: renewal is failing (see the Live log).'


CHECKS = [('passes', failed_passes), ('sdr', sdr_missing), ('disk', disk_full), ('hot', hot),
          ('power', power), ('orbits', orbits), ('cert', certificate)]


def main():
    try:
        state = json.load(open(STATE))
    except (OSError, ValueError):
        state = {}
    now = {}
    for key, fn in CHECKS:
        try:
            text = fn()
        except Exception as e:      # a broken check must not stop the others
            print('check %s failed: %s' % (key, e), file=sys.stderr)
            text = (state.get(key) or {}).get('text')
        if text:
            now[key] = text
    lines = []
    for key, text in now.items():
        old = state.get(key)
        if not old:
            state[key] = {'since': NOW, 'sent': NOW, 'text': text}
            lines.append('⚠️ ' + text)
        else:
            old['text'] = text
            if NOW - old.get('sent', 0) >= REPEAT:
                old['sent'] = NOW
                lines.append('⚠️ Still: ' + text)
    for key in list(state):
        if key not in now:
            lines.append('✅ Fixed: ' + state[key]['text'])
            del state[key]
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE + '.tmp', 'w') as f:
        json.dump(state, f)
    os.replace(STATE + '.tmp', STATE)
    os.makedirs(STATUS, exist_ok=True)
    with open(os.path.join(STATUS, 'alerts.json.tmp'), 'w') as f:
        json.dump({'made': NOW, 'alerts': [{'key': k, 'since': v['since'], 'text': v['text']} for k, v in state.items()]}, f)
    os.replace(os.path.join(STATUS, 'alerts.json.tmp'), os.path.join(STATUS, 'alerts.json'))
    if lines:
        print('\n'.join(lines))


if __name__ == '__main__':
    if sys.argv[1:] == ['check']:
        main()
    else:
        print(__doc__.strip())
        sys.exit(2)
