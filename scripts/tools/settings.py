#!/usr/bin/env python3
#
# Station settings for install_and_upgrade.sh.
#
# config/settings.yml (tracked in git) holds every setting with its default. The answers given
# during setup go to config/settings.local.yml (not tracked, mode 600), which overrides it, so a
# "git pull" never clashes with them. The install merges the two into config/.settings.merged.yml,
# which Ansible and the image annotation read.
#
#   settings.py summary        show the station's main settings (password hidden)
#   settings.py setup          ask the setup questions; Enter keeps the value shown
#   settings.py merged FILE    write settings.yml + settings.local.yml merged into FILE
#   settings.py ask-new        ask only the questions added since this station's setup (upgrades)
#   settings.py set KEY VALUE  set one setting in settings.local.yml

import getpass
import json
import os
import re
import sys

import yaml

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BASE = os.path.join(REPO, 'config', 'settings.yml')
LOCAL = os.path.join(REPO, 'config', 'settings.local.yml')
SCHEMA = os.path.join(REPO, 'config', 'settings_schema.json')

# (setting, question, kind); kind: text, number, integer, bool, choice, password, url, secret_url
# (a url that works like a password: shown as (set), '-' clears it).
# 'bias_tee' sets meteor_m2_3_enable_bias_tee and meteor_m2_4_enable_bias_tee together.
QUESTIONS = [
    ('station_title',           'Station name shown in the web panel',               'text'),
    ('latitude',                'Latitude in decimal degrees (north +)',             'number'),
    ('longitude',               'Longitude in decimal degrees (east +)',             'number'),
    ('altitude',                'Altitude in metres',                                'number'),
    ('ground_station_location', 'Location written on the images',                    'text'),
    ('antenna_information',     'Antenna written on the images',                     'text'),
    ('receiver_type',           'Receiver',                                          'receiver'),
    ('rtltcp_address',          'rtl_tcp server (host:port, e.g. 192.168.1.196:1234)', 'host'),
    ('sdrplay_licence_accepted', 'Accept SDRplay\'s API licence',                     'licence'),
    ('storage',                 'The Pi runs from (sd = SD card, ssd = SSD)',          'choice'),
    ('meteor_m2_3_gain',        'Gain for METEOR-M2 3 in dB',                        'number'),
    ('meteor_m2_4_gain',        'Gain for METEOR-M2 4 in dB',                        'number'),
    ('bias_tee',                'Power an LNA through the antenna cable (bias tee)', 'bool'),
    ('iss_sstv',                'Also record the ISS\'s SSTV pictures (extra)',      'bool'),
    ('web_port',                'Web panel port',                                    'integer'),
    ('admin_username',          'Admin user name (for /admin/passes)',               'text'),
    ('admin_password',          'Admin password',                                    'password'),
    ('discord_webhook',         'Discord webhook URL to post passes to (- = none)',  'secret_url'),
    ('discord_site_url',        'Web panel address for links in the Discord posts',  'url'),
    ('tls_auto',                'HTTPS with a free Let\'s Encrypt certificate through DuckDNS (accepts Let\'s Encrypt\'s subscriber agreement)', 'bool'),
    ('web_server_name',         'Your DuckDNS name (xxx.duckdns.org)',               'duckdns'),
    ('letsencrypt_email',       'E-mail address for Let\'s Encrypt',                 'email'),
    ('duckdns_token',           'DuckDNS token (from duckdns.org, when signed in)',   'secret'),
    ('cloudflare_tunnel',       'Cloudflare Tunnel to hide the station\'s IP (quick = a free address to try it, named = your own domain)', 'choice'),
    ('cloudflare_hostname',     'The tunnel\'s public hostname (e.g. station.example.com)', 'hostname'),
    ('cloudflare_token',        'The tunnel\'s token (Zero Trust > Networks > Tunnels > your tunnel)', 'secret'),
]

# receivers: setting -> (name in the menu, gain range or None (automatic gain), suggested gain,
# what the gain number means)
RECEIVERS = {
    'rtlsdr':                   ('RTL-SDR (RTL-SDR Blog V3/V4, Nooelec and other RTL2832U sticks)', (0, 49.6), 40, 'dB'),
    'airspy_mini':              ('Airspy Mini', (0, 21), 15, 'linearity gain step'),
    'airspy_r2':                ('Airspy R2', (0, 21), 15, 'linearity gain step'),
    'airspy_hf_plus_discovery': ('Airspy HF+ Discovery', None, None, ''),
    'hackrf':                   ('HackRF One', (0, 102), 56, 'dB, LNA first, then VGA'),
    'sdrplay':                  ('SDRplay RSP1/RSP1A/RSP1B/RSP2/RSPduo/RSPdx (installs SDRplay\'s API)', (20, 59), 40, 'IF gain'),
    'mirisdr':                  ('MSi2500/MSi001 receiver (MiriSDR, "SDRplay clones")', (0, 100), 60, 'dB, 10 dB steps'),
    'rtltcp':                   ('rtl_tcp server on the network (an RTL-SDR on another computer)', (0, 49), 40, 'dB'),
}
SDRPLAY_LICENCE = ('SDRplay\'s API is closed source. The install downloads it from sdrplay.com and\n'
                   '     installs it under SDRplay\'s licence (https://www.sdrplay.com/api/ - the text is\n'
                   '     also kept in /usr/local/share/doc/sdrplay_api/ after the install).')

# questions added after stations were first set up: an upgrade asks them once (ask-new)
NEW_QUESTIONS = ('storage', 'discord_webhook', 'discord_site_url', 'sdrplay_licence_accepted', 'iss_sstv',
                 'tls_auto', 'web_server_name', 'letsencrypt_email', 'duckdns_token',
                 'cloudflare_tunnel', 'cloudflare_hostname', 'cloudflare_token')
DUCKDNS = re.compile(r'^[a-z0-9-]+\.duckdns\.org$')
TLS_KEYS = ('web_server_name', 'letsencrypt_email', 'duckdns_token')   # only after a "yes" to tls_auto
CF_KEYS = ('cloudflare_hostname', 'cloudflare_token')                    # only with a named tunnel


def load(path):
    if not os.path.isfile(path):
        return {}
    with open(path) as f:
        return yaml.safe_load(f) or {}


def detect_storage():
    """'sd' or 'ssd' from the device the root file system is on, or None if unclear."""
    try:
        with open('/proc/mounts') as f:
            for line in f:
                dev, mnt = line.split()[:2]
                if mnt == '/':
                    name = os.path.basename(os.path.realpath(dev))
                    if name.startswith('mmcblk'):
                        return 'sd'
                    if name.startswith(('sd', 'nvme')):
                        return 'ssd'
    except OSError:
        pass
    return None


def merged():
    data = load(BASE)
    data.update(load(LOCAL))
    return data


def current(data, key):
    if key == 'bias_tee':
        return bool(data.get('meteor_m2_3_enable_bias_tee')) or bool(data.get('meteor_m2_4_enable_bias_tee'))
    return data.get(key)


def shown(key, kind, value):
    if kind in ('password', 'secret_url', 'secret'):
        return '(set)' if value else '(not set)'
    if kind in ('bool', 'licence'):
        return 'yes' if value else 'no'
    if kind == 'receiver' and value in RECEIVERS:
        return RECEIVERS[value][0].split(' (')[0]
    return '' if value is None else str(value)


def skip(key, data):
    """Questions that don't apply to this station's receiver."""
    receiver = data.get('receiver_type')
    if key == 'sdrplay_licence_accepted':
        return receiver != 'sdrplay'
    if key == 'rtltcp_address':
        return receiver != 'rtltcp'
    if key in TLS_KEYS:
        return not data.get('tls_auto')
    if key in CF_KEYS:
        return data.get('cloudflare_tunnel') != 'named'
    # iss_sstv is asked with every receiver: the ISS records with an RTL-SDR, which can be a second
    # dongle beside an Airspy, HackRF or SDRplay (iss_sdr_device)
    if key in ('meteor_m2_3_gain', 'meteor_m2_4_gain'):
        return receiver in RECEIVERS and RECEIVERS[receiver][1] is None
    return False


def summary():
    data = merged()
    source = 'config/settings.local.yml over config/settings.yml' if os.path.isfile(LOCAL) else 'config/settings.yml'
    print('   Settings from ' + source + ':')
    for key, question, kind in QUESTIONS:
        if skip(key, data):
            continue
        print('     %-50s %s' % (question, shown(key, kind, current(data, key))))


def setup(only=None):
    try:
        tty = open('/dev/tty')
    except OSError:
        sys.exit('No terminal to ask the setup questions on - edit config/settings.local.yml instead')
    with open(SCHEMA) as f:
        props = json.load(f)['properties']
    data = merged()
    answers = load(LOCAL)

    def ask(prompt):
        sys.stdout.write(prompt)
        sys.stdout.flush()
        line = tty.readline()
        if not line:
            sys.exit('\nStopped')
        return line.strip()

    print('   Press Enter to keep the value in [brackets].')
    receiver_changed = False
    for key, question, kind in QUESTIONS:
        if only is not None and key not in only:
            continue
        now = current(data, key)
        if key == 'storage' and 'storage' not in answers:
            now = detect_storage() or now    # first time: suggest what the Pi actually boots from
        if key == 'discord_site_url' and not answers.get('discord_webhook', data.get('discord_webhook')):
            continue                         # only asked when there is a webhook
        view = dict(data, **answers)
        if skip(key, view):
            continue
        if key == 'receiver_type':
            names = list(RECEIVERS)
            print('   Receivers:')
            for i, r in enumerate(names, 1):
                print('     %d  %s' % (i, RECEIVERS[r][0]))
        if key in ('meteor_m2_3_gain', 'meteor_m2_4_gain'):
            receiver = view.get('receiver_type')
            lo, hi = RECEIVERS[receiver][1]
            question = '%s (%g-%g, %s)' % (question.replace(' in dB', ''), lo, hi, RECEIVERS[receiver][3])
            if receiver_changed or now is None or not lo <= float(now) <= hi:
                now = RECEIVERS[receiver][2]      # a new receiver: suggest its usual gain
        if key == 'sdrplay_licence_accepted':
            print('     ' + SDRPLAY_LICENCE)
        if kind == 'duckdns' and not DUCKDNS.match(str(now or '')):
            now = None                       # e.g. the example "localhost": no default to keep
        while True:
            if kind == 'password':
                sys.stdout.flush()
                hint = 'Enter keeps the current one' if now else 'needed'
                value = getpass.getpass('   %s (%s): ' % (question, hint), stream=sys.stdout)
                if not value and now:
                    value = now
                elif not value:
                    print('     A password is needed.')
                    continue
                elif len(value) < 8:
                    print('     Use at least 8 characters.')
                    continue
                elif getpass.getpass('   Again: ', stream=sys.stdout) != value:
                    print('     The two don\'t match.')
                    continue
                break
            if kind == 'choice':
                options = props[key]['enum']
                print('   %s: %s' % (question, ', '.join(options)))
            if kind == 'secret':                # a token: not shown on the screen (nor in a pasted log)
                sys.stdout.flush()
                raw = getpass.getpass('   %s [%s]: ' % (question, shown(key, kind, now)), stream=sys.stdout)
            else:
                raw = ask('   %s [%s]: ' % (question, shown(key, kind, now)))
            raw = ''.join(c for c in raw if c.isprintable()).strip()
            if raw == '':
                if kind == 'duckdns' and not now:
                    print('     Please give your DuckDNS name, for example mystation.duckdns.org.')
                    continue
                value = now
                break
            if raw == '-' and kind in ('url', 'secret_url', 'secret', 'email'):
                value = ''
                break
            try:
                if kind == 'number':
                    value = float(raw)
                    if key in ('meteor_m2_3_gain', 'meteor_m2_4_gain'):
                        lo, hi = RECEIVERS[view.get('receiver_type')][1]
                        if not lo <= value <= hi:
                            raise ValueError('between %g and %g' % (lo, hi))
                    if key == 'latitude' and not -90 <= value <= 90:
                        raise ValueError('between -90 and 90')
                    if key == 'longitude' and not -180 <= value <= 180:
                        raise ValueError('between -180 and 180')
                elif kind == 'integer':
                    value = int(raw)
                    if not 1 <= value <= 65534:
                        raise ValueError('between 1 and 65534')
                    # v2.19.1: the plain web port can't be the HTTPS one (nginx then won't start)
                    if key == 'web_port' and (view.get('tls_auto') or view.get('enable_tls')) \
                            and value == int(view.get('web_tls_port') or 443):
                        raise ValueError('not %d: that is the HTTPS port (web_tls_port); 80 is usual' % value)
                elif kind in ('bool', 'licence'):
                    if raw.lower() not in ('y', 'yes', 'n', 'no'):
                        raise ValueError('yes or no')
                    value = raw.lower().startswith('y')
                elif kind == 'receiver':
                    names = list(RECEIVERS)
                    if raw.isdigit() and 1 <= int(raw) <= len(names):
                        value = names[int(raw) - 1]
                    elif raw in names:
                        value = raw
                    else:
                        raise ValueError('a number from 1 to %d' % len(names))
                elif kind in ('url', 'secret_url'):
                    if not re.match(props[key]['pattern'], raw):
                        raise ValueError('a webhook URL from Discord (https://discord.com/api/webhooks/...)'
                                         if kind == 'secret_url' else 'an address like http://example.org:8080')
                    value = raw
                elif kind in ('email', 'secret'):
                    if key == 'cloudflare_token':      # Cloudflare shows it inside a command: keep the token
                        raw = raw.split()[-1]
                    if not re.match(props[key]['pattern'], raw):
                        raise ValueError('an e-mail address' if kind == 'email' else
                                         'the token as Cloudflare shows it (a long string starting eyJ)'
                                         if key == 'cloudflare_token' else
                                         'the token as DuckDNS shows it (36 characters)')
                    value = raw
                elif kind == 'hostname':
                    name = re.sub(r'^https?://', '', raw.lower()).split('/')[0].rstrip('.')
                    if not re.match(props[key]['pattern'], name) or '.' not in name:
                        raise ValueError('a host name like station.example.com')
                    value = name
                elif kind == 'duckdns':
                    name = raw.lower().rstrip('.')
                    name = re.sub(r'^https?://', '', name).split('/')[0]
                    if '.' not in name:
                        name += '.duckdns.org'       # "mystation" is enough
                    if not DUCKDNS.match(name):
                        raise ValueError('your DuckDNS name, like mystation.duckdns.org')
                    value = name
                elif kind == 'host':
                    if not re.match(props[key]['pattern'], raw):
                        raise ValueError('a host name or IP address, with :port if not 1234')
                    value = raw
                elif kind == 'choice':
                    if raw not in props[key]['enum']:
                        raise ValueError('one of: ' + ', '.join(props[key]['enum']))
                    value = raw
                else:
                    value = raw
                break
            except ValueError as e:
                print('     Please give %s.' % (e if str(e) and 'could not convert' not in str(e)
                                                  and 'invalid literal' not in str(e) else 'a number'))
        if key == 'receiver_type':
            receiver_changed = value != data.get('receiver_type')
        if key == 'sdrplay_licence_accepted' and not value:
            print('     Without it the install stops at the SDRplay step: run it again and accept,\n'
                  '     or pick another receiver.')
        if key == 'bias_tee':
            answers['meteor_m2_3_enable_bias_tee'] = bool(value)
            answers['meteor_m2_4_enable_bias_tee'] = bool(value)
        else:
            answers[key] = value

    save_local(answers)
    print('   Saved to config/settings.local.yml')


def save_local(answers):
    old = os.umask(0o077)
    try:
        with open(LOCAL, 'w') as f:
            f.write('# This station\'s answers to the setup questions (install_and_upgrade.sh).\n'
                    '# They override config/settings.yml. Not tracked by git; keep it private.\n')
            yaml.safe_dump(answers, f, default_flow_style=False, sort_keys=False, allow_unicode=True)
    finally:
        os.umask(old)
    os.chmod(LOCAL, 0o600)


def check_value(key, raw):
    """The value of a setting typed as raw text, checked against the schema (ValueError if not
    valid). A yes/no setting takes on/off, yes/no, true/false."""
    with open(SCHEMA) as f:
        prop = json.load(f)['properties'].get(key)
    if prop is None:
        raise ValueError('Unknown setting: ' + key)
    kind = prop.get('type')
    if isinstance(kind, list) and 'string' in kind:
        # an index or a serial number (the Meteors' SDR): kept as typed, so "00000004" stays a serial
        raw = str(raw).strip()
        value = int(raw) if raw.isdigit() and not (len(raw) > 1 and raw.startswith('0')) else raw
    elif kind == 'string':
        value = str(raw)                  # as typed: '#3a2600' would read as a YAML comment
    elif kind == 'boolean':
        if str(raw).lower() not in ('on', 'off', 'yes', 'no', 'true', 'false'):
            raise ValueError('%s takes on or off' % key)
        value = str(raw).lower() in ('on', 'yes', 'true')
    else:
        try:
            value = yaml.safe_load(raw)
        except yaml.YAMLError:
            value = None
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            raise ValueError('%s takes a number' % key)
        if kind == 'integer' and value != int(value):
            raise ValueError('%s takes a whole number' % key)
        if kind == 'integer':
            value = int(value)
        if value < prop.get('minimum', value) or value > prop.get('maximum', value):
            raise ValueError('%s takes %s to %s' % (key, prop.get('minimum', ''), prop.get('maximum', '')))
    if key == 'cloudflare_hostname':
        value = value.strip().lower().rstrip('.')
    if 'enum' in prop and value not in prop['enum']:
        raise ValueError('%s takes one of: %s' % (key, ', '.join(str(v) for v in prop['enum'])))
    if prop.get('pattern') and not re.search(prop['pattern'], str(value)):
        raise ValueError('%s: %r is not valid' % (key, value))
    if key == 'geo_sat':                  # a satellite from the catalogue (geo_sats.py)
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import geo_sats
        value = geo_sats.norm(value)
        if value and value not in geo_sats.SATS:
            raise ValueError('geo_sat: "%s" is not known (%s)' % (value, ', '.join(geo_sats.SATS)))
    if key == 'ham_sats':                 # names from the catalogue, dates that exist
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import ham_sats
        problems = ham_sats.check(value)
        if problems:
            raise ValueError('ham_sats: ' + '; '.join(problems))
        value = ' '.join(value.upper().split())
    return value


def set_value(key, raw):
    """Set one setting in settings.local.yml."""
    try:
        value = check_value(key, raw)
    except ValueError as e:
        sys.exit(str(e))
    answers = load(LOCAL)
    answers[key] = value
    save_local(answers)


def write_merged(path):
    old = os.umask(0o077)
    try:
        with open(path, 'w') as f:
            f.write('# Made by install_and_upgrade.sh from config/settings.yml and config/settings.local.yml.\n'
                    '# Do not edit: change those two files and run the install again.\n')
            yaml.safe_dump(merged(), f, default_flow_style=False, sort_keys=False, allow_unicode=True,
                           explicit_start=True, explicit_end=True)
    finally:
        os.umask(old)


if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else ''
    if cmd == 'summary':
        summary()
    elif cmd == 'setup':
        setup()
    elif cmd == 'ask-new':
        local = load(LOCAL)
        missing = [k for k in NEW_QUESTIONS if k not in local]
        if 'discord_webhook' not in missing and not merged().get('discord_webhook'):
            missing = [k for k in missing if k != 'discord_site_url']    # asked only with a webhook
        # not for this receiver; the Let's Encrypt questions only follow a "yes" to tls_auto
        missing = [k for k in missing if not skip(k, merged())
                   or (k in TLS_KEYS and 'tls_auto' in missing)
                   or (k in CF_KEYS and 'cloudflare_tunnel' in missing)]
        if missing:
            print('   A new question since this station was set up:' if len(missing) == 1
                  else '   New questions since this station was set up:')
            setup(missing)
    elif cmd == 'set' and len(sys.argv) == 4:
        set_value(sys.argv[2], sys.argv[3])
    elif cmd == 'merged' and len(sys.argv) == 3:
        write_merged(sys.argv[2])
    else:
        sys.exit(__doc__ if __doc__ else 'Usage: settings.py summary | setup | merged FILE')
