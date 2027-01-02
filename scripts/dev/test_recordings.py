#!/usr/bin/env python3
"""The notes of running recordings and the links made of them (the same checks as Raspberry-SatWX's)."""
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def check(ok, what):
    if not ok:
        sys.exit('recordings: FAILED: ' + what)


def test_recordings():
    """Notes of running recordings (recording_note.sh) and the links made of them (Lib\\Recordings)."""
    import tempfile
    import time
    with tempfile.TemporaryDirectory() as d:
        note = os.path.join(ROOT, 'scripts/recording_note.sh')
        php = ("require '%s/webpanel/Lib/Recordings.php'; eval('namespace Lib; class Security { static function https() "
               "{ return getenv(\"S\") === \"1\"; } }'); $_SERVER['HTTP_HOST'] = getenv('H');"
               "echo json_encode(Lib\\Recordings::now('%s', 'satwx'));" % (ROOT, d))

        def see(host, https='0'):
            p = subprocess.run(['php', '-d', 'display_errors=1', '-r', php], env=dict(os.environ, H=host, S=https), capture_output=True, text=True)
            try:
                return json.loads(p.stdout)
            except ValueError:
                return p.stdout + p.stderr

        def site(project, name, host, port, **env):
            subprocess.run(['bash', '-c', '. "$1"; note_site "$2"', '-', note, name],
                           env=dict(os.environ, SHARED_DIR=d, PROJECT=project, WEB_SERVER_NAME=host, WEBPANEL_PORT=port, **env))
        check(see('station.example.com') == [], 'no folder of notes: an empty list, no PHP warning')
        now = int(time.time())
        run = '. "$1"; recording_note "$2" %d %d 51.6 "$3" "$4"; echo; read -r _; recording_done' % (now, now + 600)
        procs = []
        for project, sat, serials, path in (('downlink', 'SAT-1', '7 2', '/passes#live'), ('satwx', 'METEOR-M2 4', '', '/passes#live'),
                                            ('downlink', 'SAT-2', '', '//evil.example/x')):
            p = subprocess.Popen(['bash', '-c', run, '-', note, sat, serials, path], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                 env=dict(os.environ, SHARED_DIR=d, PROJECT=project))
            p.stdout.readline()
            procs.append(p)
        got = see('sat.example.com', '1')
        check([r['mine'] for r in got] == [True, False, False] and got[0]['url'] == '/passes#live', f'this project\'s recording first: {got}')
        check([r['url'] for r in got[1:]] == ['', ''], f'no link while the sibling\'s address is unknown: {got}')
        site('satwx', 'Raspberry-SatWX', 'sat.example.com', '8080')
        site('downlink', 'Raspberry-Downlink', 'ham.example.com', '80')
        one = {r['sat']: r for r in see('sat.example.com', '1')}
        check(one['SAT-1']['serials'] == ['7', '2'] and one['SAT-1']['elev'] == 52 and one['SAT-1']['name'] == 'Raspberry-Downlink', f'the note\'s fields: {one}')
        check(one['SAT-2']['url'] == 'https://ham.example.com/passes', f'a path to another site is not used: {one["SAT-2"]}')
        for host, https, want in (('sat.example.com', '1', 'https://ham.example.com'), ('sat.example.com:8080', '0', 'http://ham.example.com'),
                                  ('192.168.1.20:8080', '0', 'http://192.168.1.20'), ('station.local:8080', '0', 'http://station.local'),
                                  ('bad host"', '0', None)):
            url = {r['sat']: r for r in see(host, https)}['SAT-1']['url']
            check(url == (want + '/passes#live' if want else ''), f'the link for a visitor at {host}: {url!r}')
        site('downlink', 'Raspberry-Downlink', 'localhost', '80')
        check(see('sat.example.com', '1')[1]['url'] == '', 'no public name: no link from outside')
        site('downlink', 'Raspberry-Downlink', 'x', '80', CLOUDFLARE_TUNNEL='named', CLOUDFLARE_HOSTNAME='t.example.com')
        check(see('sat.example.com', '1')[1]['url'] == 'https://t.example.com/passes#live', 'a named tunnel\'s hostname')
        procs[1].communicate(b'\n')
        check([r['mine'] for r in see('sat.example.com')] == [False, False], 'a finished recording is gone')
        procs[0].kill(); procs[0].wait()
        check([r['sat'] for r in see('sat.example.com')] == ['SAT-2'], 'the note of a killed script is skipped')
        procs[2].communicate(b'\n')


test_recordings()
print('recordings tests: passed')
