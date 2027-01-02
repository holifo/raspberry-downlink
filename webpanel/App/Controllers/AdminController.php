<?php

namespace App\Controllers;

use Lib\View;
use Config\Config;

class AdminController extends \Lib\Controller {
  # perform authentication prior to access any admin endpoint
  # NOTE: This is a CHEAP method of security and not recommended as
  #       "sufficient" to enable exposing things on the public internet.
  #       /admin/log only redirects to the public Live log at /log.
  const PUBLIC_ACTIONS = ['log', 'login'];
  protected function before() {
    if (in_array($this->action, self::PUBLIC_ACTIONS, true)) { return; }
    header('Cache-Control: no-store');
    if (Config::LOCK_ADMIN == "true" && !\Lib\Security::signedIn()) {
      # not signed in (v2.19.0: a sign-in page instead of the browser's password box)
      header('Location: /admin/login?next=' . rawurlencode(\Lib\Security::next($_SERVER['REQUEST_URI'] ?? '')));
      exit;
    }
  }

  # /admin/login (v2.19.0): GET shows the form, POST checks it (token, same site, at most
  # Security::LOGIN_MAX wrong tries per address in LOGIN_WINDOW) and sets the rd1_admin cookie
  public function loginAction($args) {
    header('Cache-Control: no-store');
    $next = \Lib\Security::next($_POST['next'] ?? ($args['next'] ?? ''));
    if (Config::LOCK_ADMIN != "true" || \Lib\Security::signedIn()) {
      header('Location: ' . $next);
      return;
    }
    $error = null;
    $wait = \Lib\Security::blockedFor();
    if ($wait > 0) {
      http_response_code(429);
      header('Retry-After: ' . $wait);
      $error = 'wait';
    } elseif ($_SERVER['REQUEST_METHOD'] === 'POST') {
      if (!$this->sameSite() || !\Lib\Security::tokenOk($_POST['rd1_csrf'] ?? '')) {
        $error = 'expired';
      } elseif (\Lib\Security::credentialsOk($_POST['user'] ?? null, $_POST['password'] ?? null)) {
        \Lib\Security::loginOk();
        \Lib\Security::signIn(!empty($_POST['remember']));
        header('Location: ' . $next);
        return;
      } else {
        \Lib\Security::loginFailed($_POST['user'] ?? '');
        $error = \Lib\Security::blockedFor() > 0 ? 'wait' : 'wrong';
        http_response_code(401);
      }
    }
    View::renderTemplate('Admin/login.html', array_merge($args, array(
      'next' => $next, 'error' => $error, 'out' => !empty($args['out']), 'wait_min' => (int)ceil(\Lib\Security::blockedFor() / 60),
      'user' => is_string($_POST['user'] ?? null) ? substr($_POST['user'], 0, 100) : '')));
  }

  # /admin/logout (v2.19.0): POST with the token from the admin tabs' button
  public function logoutAction($args) {
    if ($this->postOk()) {
      \Lib\Security::signOut();
      header('Location: /admin/login?out=1');
      return;
    }
    header('Location: /admin/passes');
  }

  # a form post from this site's own admin page: POST, same Origin/Referer host and the
  # rd1_csrf token (Lib\Security)
  private function postOk() {
    return $_SERVER['REQUEST_METHOD'] === 'POST' && $this->sameSite()
        && \Lib\Security::tokenOk($_POST['rd1_csrf'] ?? '');
  }

  # /admin alone (v1.30.0) was a 404
  public function indexAction($args) {
    header('Location: /admin/passes');
  }

  public function passesAction($args) {
    $pass = $this->loadModel('Pass');
    $pass->getActiveList();
    $args = array_merge($args, array('pass' => $pass,
                                     'sat_sdrs' => \App\Models\Pass::satSdrs(),
                                     'st' => \Lib\AdminStatus::build($pass, $this->loadModel('Stats')),
                                     'admin_action' => 'passes'));
    View::renderTemplate('Admin/passes.html', $args);
  }

  # Settings page (Admin > Settings). scripts/settings_web.sh show|apply runs as the station user
  # (sudo rule 030_www-data-switch; no sudo when PHP already runs as that user, e.g. in tests).
  # The admin login and the Discord webhook are never sent here. Not security-reviewed: see the
  # notice on the page.
  private function stationCmd($script, $what) {
    $me = function_exists('posix_geteuid') ? (posix_getpwuid(posix_geteuid())['name'] ?? '') : '';
    $sudo = $me === Config::STATION_USER ? '' : 'sudo -n -H -u ' . escapeshellarg(Config::STATION_USER) . ' ';
    return $sudo . escapeshellarg(Config::DOWNLINK_HOME . '/scripts/' . $script) . ' ' . $what;
  }

  private function settingsRun($what, $input = '') {
    return $this->stationRun('settings_web.sh', $what, $input);
  }

  # run one of the station's web commands (settings_web.sh, band_scan.sh) as the station user,
  # giving it $input on stdin; returns [the JSON it answered, exit code]
  private function stationRun($script, $what, $input = '') {
    $proc = proc_open($this->stationCmd($script, $what), [0 => ['pipe', 'r'], 1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes);
    if (!is_resource($proc)) { return [null, 1]; }
    @fwrite($pipes[0], $input);      # a script that stopped before reading it: its exit code tells
    fclose($pipes[0]);
    $out = stream_get_contents($pipes[1]);
    $err = stream_get_contents($pipes[2]);
    fclose($pipes[1]);
    fclose($pipes[2]);
    $code = proc_close($proc);
    if ($err !== '') { error_log($script . ' ' . $what . ': ' . trim($err)); }
    $json = null;
    foreach (array_reverse(explode("\n", trim($out))) as $line) {    # the JSON result line
      if (substr(ltrim($line), 0, 1) === '{') { $json = json_decode($line, true); break; }
    }
    return [$json, $code];
  }

  # the form's text for a value, as the page shows and posts it
  # The dongle settings as drop-downs of the RTL-SDRs by serial (Lib\Dongles): each band's
  # dongle (empty = automatic, or meteor = Raspberry-SatWX's, shared).
  # The option for the dongle the setting names now keeps the setting's own text, so leaving it
  # alone saves nothing. Without any RTL-SDR known the plain text box stays.
  private function dongleChoices(&$sections) {
    $list = \Lib\Dongles::all();
    if (!$list) { return; }
    $lang = \Lib\Lang::strings();
    $meteor = null;
    foreach ($list as $d) { if (in_array('meteor', explode('+', $d['role']), true)) { $meteor = $d; } }
    foreach ($sections as &$sec) {
      foreach ($sec['settings'] as &$row) {
        if (!empty($row['locked']) || !array_key_exists('text', $row)) { continue; }
        # each band's RTL-SDR (v1.5.0): automatic, a dongle by its serial, or Raspberry-SatWX's
        if (in_array($row['key'], ['sdr_70cm_device', 'sdr_2m_device'], true)) {
          $row['choices'] = $this->dongleOptions($row['text'] === 'meteor' ? '' : $row['text'], $list, $lang,
                              $row['key'] === 'sdr_70cm_device'
                                ? ($lang['set_dongle_auto'] ?? 'Automatic: the first one Raspberry-SatWX doesn\'t use')
                                : ($lang['set_dongle_auto_2m'] ?? 'Automatic: the second one Raspberry-SatWX doesn\'t use (the first when there is one)'));
          if ($meteor || $row['text'] === 'meteor') {
            $row['choices'][] = array('value' => 'meteor', 'label' => ($lang['set_dongle_meteor'] ?? 'Raspberry-SatWX\'s Meteor dongle, shared (its passes come first)')
                                       . ($meteor ? ' · ' . $meteor['serial'] : ''));
          }
        }
      }
    }
    unset($sec, $row);
  }

  private function dongleOptions($cur, $list, $lang, $auto) {
    $cur = (string) $cur;
    $now = \Lib\Dongles::find($cur);
    $opts = array();
    if ($auto !== null) { $opts[] = array('value' => '', 'label' => $auto); }
    foreach ($list as $d) {
      $mine = $now && $now['serial'] === $d['serial'];
      $opts[] = array('value' => $mine ? $cur : $d['serial'], 'label' => \Lib\Dongles::label($d, $lang));
    }
    if ($cur !== '' && !$now) {
      $opts[] = array('value' => $cur, 'label' => $cur . ' (' . ($lang['set_dongle_unknown'] ?? 'no SDR with this serial') . ')');
    }
    return $opts;
  }

  private static function settingText($v) {
    if (is_bool($v)) { return $v ? 'true' : 'false'; }
    if ($v === null) { return ''; }
    return (string)$v;
  }

  private function sameSite() {
    $origin = $_SERVER['HTTP_ORIGIN'] ?? ($_SERVER['HTTP_REFERER'] ?? '');
    $host = $_SERVER['HTTP_HOST'] ?? '';
    $o_host = parse_url($origin, PHP_URL_HOST);
    $o_port = parse_url($origin, PHP_URL_PORT);
    return $o_host && $host !== '' && $o_host . ($o_port ? ':' . $o_port : '') === $host;
  }

  const SETTINGS_RESULTS = ['saved', 'none'];
  public function settingsAction($args) {
    list($data, $code) = $this->settingsRun('show');
    $sections = is_array($data) ? ($data['sections'] ?? null) : null;
    $result = null;
    $errors = [];
    $posted = [];
    if ($_SERVER['REQUEST_METHOD'] === 'POST' && $sections !== null) {
      $in = is_array($_POST['s'] ?? null) ? $_POST['s'] : [];
      $changes = [];
      foreach ($sections as $sec) {
        foreach ($sec['settings'] as $row) {
          $key = $row['key'];
          if (!empty($row['secret']) || !empty($row['locked']) || !array_key_exists($key, $in) || !is_string($in[$key])) { continue; }
          $new = trim(str_replace(["\r\n", "\r", "\n"], ' ', $in[$key]));
          $posted[$key] = $new;
          $cur = $row['value'];
          $same = (is_int($cur) || is_float($cur)) ? (is_numeric($new) && (float)$new == (float)$cur)
                                                   : $new === self::settingText($cur);
          if (!$same) { $changes[$key] = $new; }
        }
      }
      if (!$this->postOk()) {
        $result = 'fail';
      } elseif (!$changes) {
        header('Location: /admin/settings?r=none');
        return;
      } else {
        list($res, $code) = $this->settingsRun('apply', json_encode($changes));
        if (function_exists('opcache_invalidate')) {
          opcache_invalidate(dirname(__DIR__, 2) . '/Config/Config.php', true);
        }
        if (is_array($res) && !empty($res['ok'])) {
          header('Location: /admin/settings?r=saved&n=' . count($res['saved'])
                 . '&i=' . count($res['install']) . '&sch=' . (empty($res['reschedule']) ? 0 : 1));
          return;
        }
        if (is_array($res) && !empty($res['busy'])) {
          $result = 'busy';
        } elseif (is_array($res) && !empty($res['errors'])) {
          $result = 'invalid';
          $errors = $res['errors'];
        } else {
          $result = 'fail';
          error_log('Settings apply failed (' . $code . ')');
        }
      }
    } elseif (isset($args['r']) && in_array($args['r'], self::SETTINGS_RESULTS, true)) {
      $result = $args['r'];
    }
    if ($sections !== null) {
      foreach ($sections as &$sec) {
        foreach ($sec['settings'] as &$row) {
          if (!array_key_exists('value', $row)) { continue; }
          $row['text'] = array_key_exists($row['key'], $posted) ? $posted[$row['key']] : self::settingText($row['value']);
          $row['error'] = $errors[$row['key']] ?? null;
        }
      }
      unset($sec, $row);
      $this->dongleChoices($sections);
    }
    $args = array_merge($args, array('sections' => $sections,
                                     'result' => $result,
                                     'saved_n' => (int)($args['n'] ?? 0),
                                     'install_n' => (int)($args['i'] ?? 0),
                                     'resched' => ($args['sch'] ?? '') === '1',
                                     'admin_action' => 'settings'));
    View::renderTemplate('Admin/settings.html', $args);
  }

  # Band scan (Admin > Band scan): scripts/band_scan.sh status|start|stop|delete as the station
  # user (sudo rule 030_www-data-switch). POST act=start (preset, minutes, device), stop or delete
  # (id) from this site's own page, then back to /admin/scan?r=<result>. The pictures live in
  # /srv/scans, which nginx does not serve; scanfileAction hands them out behind the admin login.
  const SCAN_RESULTS = ['started', 'stopped', 'deleted', 'running', 'recording', 'pass', 'range', 'bad_request', 'no_device', 'fail'];
  public function scanAction($args) {
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
      $act = $_POST['act'] ?? '';
      $r = 'fail';
      $extra = '';
      if ($this->postOk() && in_array($act, ['start', 'stop', 'delete'], true)) {
        $input = '';
        if ($act === 'start') {
          $req = ['preset' => (string)($_POST['preset'] ?? ''), 'minutes' => (int)($_POST['minutes'] ?? 0),
                  'device' => (int)($_POST['device'] ?? -1)];
          if ($req['preset'] === 'custom') {        # a manual range: band_scan.py checks the numbers
            $req['start'] = str_replace(',', '.', trim((string)($_POST['start'] ?? '')));
            $req['stop'] = str_replace(',', '.', trim((string)($_POST['stop'] ?? '')));
            $req['bin'] = (string)($_POST['bin'] ?? 'auto');
          }
          $input = json_encode($req);
        } elseif ($act === 'delete') {
          $input = json_encode(['id' => (string)($_POST['id'] ?? '')]);
        }
        list($res, $code) = $this->stationRun('band_scan.sh', $act, $input);
        if (is_array($res) && !empty($res['ok'])) {
          $r = ['start' => 'started', 'stop' => 'stopped', 'delete' => 'deleted'][$act];
        } elseif (is_array($res) && in_array($res['error'] ?? '', self::SCAN_RESULTS, true)) {
          $r = $res['error'];
          if ($r === 'pass' && isset($res['pass'])) { $extra = '&p=' . rawurlencode($res['pass']); }
        } else {
          error_log('band_scan.sh ' . $act . ' failed (' . $code . ')');
        }
      }
      header('Location: /admin/scan?r=' . $r . $extra);
      return;
    }
    list($data, $code) = $this->stationRun('band_scan.sh', 'status');
    $result = (isset($args['r']) && in_array($args['r'], self::SCAN_RESULTS, true)) ? $args['r'] : null;
    $args = array_merge($args, array('scan' => is_array($data) ? $data : null,
                                     'result' => $result,
                                     'clash' => isset($args['p']) ? substr((string)$args['p'], 0, 40) : '',
                                     'now' => time(),
                                     'admin_action' => 'scan'));
    View::renderTemplate('Admin/scan.html', $args);
  }

  # Admin > Reception (v2.17.0): the gains each satellite decoded at (App\Models\Reception), the
  # receiver self-test (scripts/selftest.sh status|start as the station user, sudo rule
  # 030_www-data-switch). POST act=selftest starts one, then back to /admin/reception?r=<result>.
  const RECEPTION_RESULTS = ['started', 'running', 'scan', 'no_device', 'fail', 'gains_saved', 'gains_busy', 'gains_fail', 'sweep_started'];
  # Admin > Interference (v1.22.0, docs/interference.md): the page, POST act=start (band=2m|70cm) |
  # stop → scripts/noise_meter.sh as the station user (sudo rule 030_www-data-switch), and
  # ?json=live, asked once a second while it runs: the file noise_meter.py rewrites.
  public function meterAction($args) {
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
      $act = $_POST['act'] ?? '';
      $band = $_POST['band'] ?? '';
      if (!$this->postOk() || !in_array($act, ['start', 'stop'], true) || ($act === 'start' && !in_array($band, ['2m', '70cm'], true))) {
        $this->rotJson(['ok' => false, 'error' => 'fail']);
      }
      list($res, $code) = $this->stationRun('noise_meter.sh', $act, json_encode(['band' => $band]));
      $this->rotJson(is_array($res) ? $res : ['ok' => false, 'error' => 'fail']);
    }
    if (($args['json'] ?? '') === 'live') {
      $d = @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/noise-meter.json'), true);
      if (!is_array($d)) { $d = ['state' => 'ended', 'why' => '']; }
      if (($d['state'] ?? '') !== 'ended' && ($d['t'] ?? 0) < time() - 20) { $d = ['state' => 'ended', 'why' => 'error']; }
      $this->rotJson($d + ['now' => time()]);
    }
    list($st, $code) = $this->stationRun('noise_meter.sh', 'status');
    View::renderTemplate('Admin/meter.html', array_merge($args, array(
      'bands' => is_array($st) ? ($st['bands'] ?? array()) : array(),
      'seen' => \Lib\Interference::all(),
      'admin_action' => 'meter')));
  }

  # Admin > Rotator (v1.16.0, docs/rotator.md): scripts/rotator.sh --web status|stop|park|plan|goto as
  # the station user (sudo rule 030_www-data-switch). The page's script (assets/js/rotator.js) polls
  # ?json=status and POSTs act=goto (az, el), stop or park with the page's token; both answer JSON.
  const ROT_ACTS = ['goto', 'stop', 'park'];
  public function rotatorAction($args) {
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
      $act = $_POST['act'] ?? '';
      $out = ['ok' => false, 'error' => 'bad_request'];
      if ($this->postOk() && in_array($act, self::ROT_ACTS, true)) {
        $input = '';
        if ($act === 'goto') {
          $az = str_replace(',', '.', trim((string) ($_POST['az'] ?? '')));
          $el = str_replace(',', '.', trim((string) ($_POST['el'] ?? '')));
          if (!is_numeric($az) || !is_numeric($el)) { $this->rotJson(['ok' => false, 'error' => 'range']); }
          $input = json_encode(['az' => (float) $az, 'el' => (float) $el]);
        }
        list($res, $code) = $this->stationRun('rotator.sh', '--web ' . $act, $input);
        $out = is_array($res) ? $res : ['ok' => false, 'error' => 'fail'];
      }
      $this->rotJson($out);
    }
    if (($args['json'] ?? '') === 'status') {
      list($res, $code) = $this->stationRun('rotator.sh', '--web status');
      $this->rotJson(is_array($res) ? $res : ['connected' => false, 'error' => 'fail']);
    }
    list($plan, $code) = $this->stationRun('rotator.sh', '--web plan');
    list($status, $c2) = $this->stationRun('rotator.sh', '--web status');
    $park = (is_array($status) && isset($status['park'])) ? $status['park'] : [0, 0];
    $args = array_merge($args, array(
      'plan' => is_array($plan) ? $plan : null,
      'park' => $park,
      'addr' => is_array($status) ? (($status['host'] ?? '') . ':' . ($status['port'] ?? '')) : '',
      'rotator_on' => (bool) Config::ROTATOR_ON,
      'peer' => Config::ROTATOR_PEER,
      'project' => 'downlink',
      'names' => ['satwx' => 'Raspberry-SatWX', 'downlink' => 'Raspberry-Downlink'],
      'csrf_name' => 'rd1_csrf',
      'now' => time(),
      'admin_action' => 'rotator'));
    View::renderTemplate('Admin/rotator.html', $args);
  }

  # The "Decode again" button on a capture's page (v1.20.0, assets/js/redecode.js): GET ?pass_id=N
  # answers what can be decoded and how the last run went, POST pass_id with the page's token starts
  # one. scripts/redecode.sh --web status|start as the station user (sudo rule 030_www-data-switch).
  public function redecodeAction($args) {
    $post = $_SERVER['REQUEST_METHOD'] === 'POST';
    $id = $post ? ($_POST['pass_id'] ?? '') : ($args['pass_id'] ?? '');
    if (!is_string($id) || !preg_match('/^[0-9]{1,10}$/', $id) || ($post && !$this->postOk())) {
      http_response_code(400);
      $this->rotJson(['ok' => false, 'error' => 'bad_request']);
    }
    list($res, $code) = $this->stationRun('redecode.sh', $post ? '--web start' : '--web status', $id . "\n");
    $this->rotJson(is_array($res) ? $res : ['ok' => false, 'error' => 'fail']);
  }

  private function rotJson($data) {
    header('Content-Type: application/json; charset=utf-8');
    header('Cache-Control: no-store');
    echo json_encode($data);
    exit;
  }

  public function receptionAction($args) {
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
      $r = 'fail';
      $act = (string) ($_POST['act'] ?? '');
      if ($this->postOk() && $act === 'apply_gains') {
        # the gain sweep's suggestion, saved like Admin > Settings does (sdr_gains)
        $line = trim((string) ($_POST['sdr_gains'] ?? ''));
        $r = 'gains_fail';
        if (preg_match('/^([A-Za-z0-9_.-]+=(max|[0-9]{1,2}(\.[0-9])?)\s*)+$/', $line)) {
          list($res, $code) = $this->settingsRun('apply', json_encode(['sdr_gains' => $line]));
          if (function_exists('opcache_invalidate')) {
            opcache_invalidate(dirname(__DIR__, 2) . '/Config/Config.php', true);
          }
          $r = (is_array($res) && !empty($res['ok'])) ? 'gains_saved' : ((is_array($res) && !empty($res['busy'])) ? 'gains_busy' : 'gains_fail');
        }
        header('Location: /admin/reception?r=' . $r . '#sweep');
        return;
      }
      if ($this->postOk() && in_array($act, ['selftest', 'sweep'], true)) {
        list($res, $code) = $this->stationRun('selftest.sh', $act === 'sweep' ? 'sweep' : 'start');
        if (is_array($res) && !empty($res['ok'])) {
          $r = $act === 'sweep' ? 'sweep_started' : 'started';
        } elseif (is_array($res) && in_array($res['error'] ?? '', self::RECEPTION_RESULTS, true)) {
          $r = $res['error'];
        } else {
          error_log('selftest.sh start failed (' . $code . ')');
        }
      }
      header('Location: /admin/reception?r=' . $r . ($act === 'sweep' ? '#sweep' : '#selftest'));
      return;
    }
    $rec = $this->loadModel('Reception');
    $stats = $this->loadModel('Stats');
    list($test, $code) = $this->stationRun('selftest.sh', 'status');
    $args = array_merge($args, array('gains' => $rec->gains(),
                                     'freq' => $stats->freq(),
                                     'stops' => $stats->stops(30),
                                     'record' => $stats->satellites(30),
                                     'selftest' => is_array($test) ? $test : null,
                                     'result' => (isset($args['r']) && in_array($args['r'], self::RECEPTION_RESULTS, true)) ? $args['r'] : null,
                                     'admin_action' => 'reception'));
    View::renderTemplate('Admin/reception.html', $args);
  }

  # Admin > Security (v2.20.0): wrong sign-ins and banned addresses (Lib\Security); POST
  # act=unban ip=… lifts a ban, then back to /admin/security?r=unban|fail
  public function securityAction($args) {
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
      $ip = (string)($_POST['ip'] ?? '');
      $ok = $this->postOk() && ($_POST['act'] ?? '') === 'unban' && filter_var($ip, FILTER_VALIDATE_IP)
            && \Lib\Security::unban($ip);
      header('Location: /admin/security?r=' . ($ok ? 'unban' : 'fail'));
      return;
    }
    $rows = function ($sql) {
      $out = [];
      $q = @$this->db_conn->query($sql);
      while ($q && ($r = $q->fetchArray(SQLITE3_ASSOC))) {
        $r['country'] = \Lib\Security::isLan($r['ip']) ? 'LAN' : \Lib\Analytics::country($r['ip']);
        $r['flag'] = ($r['country'] && $r['country'] !== 'LAN') ? \App\Models\Analytics::flag($r['country']) : '';
        $out[] = $r;
      }
      return $q === false ? null : $out;
    };
    require_once '../App/Models/Analytics.php';
    $now = time();
    $bans = $rows('SELECT ip, until, strikes, last, reason FROM bans ORDER BY (until > ' . $now . ') DESC, last DESC LIMIT 100');
    $fails = $rows('SELECT ts, ip, user FROM login_fails ORDER BY ts DESC LIMIT 60');
    $day = (int)@$this->db_conn->querySingle('SELECT COUNT(*) FROM login_fails WHERE ts > ' . ($now - 86400));
    $me = \Lib\Security::ip();
    $args = array_merge($args, array(
      'ready' => $bans !== null, 'bans' => $bans ?: [], 'fails' => $fails ?: [], 'fails_day' => $day,
      'now' => $now, 'me' => $me, 'me_lan' => \Lib\Security::isLan($me),
      'steps' => array_map(function ($s) { return $s >= 86400 ? round($s / 86400) . ' d' : ($s >= 3600 ? round($s / 3600) . ' h' : round($s / 60) . ' min'); }, \Lib\Security::BAN_STEPS),
      'max' => \Lib\Security::LOGIN_MAX, 'window' => (int)(\Lib\Security::LOGIN_WINDOW / 60),
      'hsts' => \Lib\Security::https(), 'log_public' => defined('Config\\Config::LIVE_LOG_PUBLIC') && Config::LIVE_LOG_PUBLIC,
      'result' => in_array($args['r'] ?? '', ['unban', 'fail'], true) ? $args['r'] : null,
      'tunnel' => \Lib\Tunnel::status(),
      'admin_action' => 'security'));
    View::renderTemplate('Admin/security.html', $args);
  }

  # Admin > Analytics (v2.18.0): the public page views Lib\Analytics records (App\Models\Analytics).
  # ?days=7|30|90|180; POST act=reset deletes them all, then back to /admin/analytics?r=reset.
  public function analyticsAction($args) {
    $an = $this->loadModel('Analytics');
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
      $r = ($this->postOk() && ($_POST['act'] ?? '') === 'reset' && $an->reset() !== false) ? 'reset' : 'fail';
      header('Location: /admin/analytics?r=' . $r);
      return;
    }
    $days = (int)($args['days'] ?? 30);
    $args = array_merge($args, array('an' => $an->ready() ? $an->summary($days) : null,
                                     'an_on' => \Lib\Analytics::enabled(),
                                     'result' => in_array($args['r'] ?? '', ['reset', 'fail'], true) ? $args['r'] : null,
                                     'admin_action' => 'analytics'));
    View::renderTemplate('Admin/analytics.html', $args);
  }

  # a band scan's picture: f = <id>.jpg, <id>-thumb.jpg, <id>-spectrum.png or the running scan's
  # <id>-live.jpg (admin login only)
  public function scanfileAction($args) {
    $f = (string)($args['f'] ?? '');
    $path = dirname(rtrim(Config::IMAGE_PATH, '/')) . '/scans/' . $f;
    if (!preg_match('/^[0-9]{8}-[0-9]{6}-[a-z0-9]+(\.jpg|-thumb\.jpg|-live\.jpg|-spectrum\.png)$/', $f) || !is_file($path)) {
      header('HTTP/1.0 404 Not Found');
      echo 'Not found';
      return;
    }
    header('Content-Type: ' . (substr($f, -4) === '.png' ? 'image/png' : 'image/jpeg'));
    header('Cache-Control: ' . (substr($f, -9) === '-live.jpg' ? 'no-store' : 'private, max-age=86400'));
    header('Content-Length: ' . filesize($path));
    readfile($path);
  }

  # TODO: This is not very DRY between this and the above function - do
  #       something about this in the future
  public function deletePassAction($args) {
    $lang = \Lib\Lang::strings();
    $pass = $this->loadModel('Pass');

    # attempt to delete the user-specified pass
    $status_msg = 'Fail';
    $psid = $_POST['pass_start_id'] ?? '';
    if ($this->postOk() && is_numeric($psid) && $psid > 0) {
      $pass_start_id = intval($psid);
      $pass->getATJobId($pass_start_id);

      # attempt to remove the job ID
      try {
        echo shell_exec("sudo -u " . escapeshellarg(Config::STATION_USER) . " /usr/bin/atrm " . escapeshellarg($pass->at_job_id) . " 2>&1");
      } catch (exception $e) {
        error_log("Could not delete pass job ID using atrm for job ID: " . $pass->at_job_id . " - " . $e);
      }

      # attempt to delete the database record
      try {
        $pass->deleteByPassStart($pass_start_id);
      } catch (exception $e) {
        error_log("Could not delete pass from database for pass ID: " . $pass_start_id . " - " . $e);
      }

      $status_msg = 'Success';
    } else {
      $status_msg = $lang['fail_delete_missing_id'];
    }

    $pass->getActiveList();
    $args = array_merge($args, array('pass' => $pass,
                                     'status_msg' => $status_msg,
                                     'admin_action' => 'passes'));
    View::renderTemplate('Admin/passes.html', $args);
  }

  # Admin > Captures: every capture, with delete buttons (weather captures left from before the
  # split too, which no other page shows)
  public function capturesAction($args) {
    $this->capturesPage($args);
  }

  # the list page, after a delete too ($status_msg)
  private function capturesPage($args, $status_msg = null) {
    $capture = $this->loadModel('Capture');
    $total_pages = $capture->totalPages(Config::ADMIN_CAPTURES_PER_PAGE, true);

    # pagination - and check for sanity
    $page_number = 1;
    if (array_key_exists('page_no', $args) and $args['page_no'] > 0) $page_number = intval($args['page_no']);
    if ($page_number > $total_pages) $page_number = $total_pages;

    $capture->getList($page_number, Config::ADMIN_CAPTURES_PER_PAGE, true);
    $args = array_merge($args, array('capture' => $capture,
                                     'cur_page' => $page_number,
                                     'page_count' => $total_pages,
                                     'admin_action' => 'captures'));
    if ($status_msg !== null) $args['status_msg'] = $status_msg;

    View::renderTemplate('Admin/captures.html', $args);
  }

  # deletes captures with scripts/delete_captures.sh as the station user (v2.14.0): the
  # per-satellite folders (v2.8.0) and the recordings belong to that user, and the ISS's and
  # amateur satellites' files (SSTV, APRS, voice, data pictures, .wav, .kss) go with the rest.
  # Returns the number deleted, or -1 when the script couldn't run.
  private function deleteCaptures($ids) {
    $ids = array_values(array_unique(array_filter(array_map('intval', $ids), function ($i) { return $i > 0; })));
    if (!$ids) return 0;
    list($json, $code) = $this->stationRun('delete_captures.sh', '--web', implode("\n", $ids) . "\n");
    if ($code !== 0 || !is_array($json) || empty($json['ok'])) return -1;
    return intval($json['deleted'] ?? 0);
  }

  private function deleteStatus($n, $one) {
    $lang = \Lib\Lang::strings();
    if ($n < 0) return $lang['fail_delete_capture'] ?? 'Could not delete the capture: see the Live log';
    if ($n === 0) return $lang['fail_delete_missing_id'] ?? 'Not found';
    return $one ? 'Success' : 'SuccessBulk';
  }

  public function deleteCaptureAction($args) {
    $lang = \Lib\Lang::strings();
    $status_msg = $lang['fail_delete_missing_id'];
    if ($this->postOk() && intval($_POST['id'] ?? 0) > 0) {
      $status_msg = $this->deleteStatus($this->deleteCaptures([$_POST['id']]), true);
    }
    if (isset($_POST['page_no']) && is_numeric($_POST['page_no'])) $args['page_no'] = intval($_POST['page_no']);
    $this->capturesPage($args, $status_msg);
  }

  # bulk deletion support ("Delete selected" button)
  #
  # The two private helpers below intentionally perform the exact same steps as
  # the existing deletePassAction/deleteCaptureAction endpoints (which are left
  # untouched to avoid regressions); the new deleteSelected*Action endpoints
  # simply loop those steps over a POSTed list of ids.

  # shared single-pass deletion (atrm unschedule + database record removal)
  private function deleteOnePass($pass, $pass_start_id) {
    $pass->getATJobId($pass_start_id);

    # attempt to remove the job ID
    try {
      echo shell_exec("sudo -u " . escapeshellarg(Config::STATION_USER) . " /usr/bin/atrm " . escapeshellarg($pass->at_job_id) . " 2>&1");
    } catch (exception $e) {
      error_log("Could not delete pass job ID using atrm for job ID: " . $pass->at_job_id . " - " . $e);
    }

    # attempt to delete the database record
    try {
      $pass->deleteByPassStart($pass_start_id);
    } catch (exception $e) {
      error_log("Could not delete pass from database for pass ID: " . $pass_start_id . " - " . $e);
    }
  }

  # deletes every pass whose pass_start id was POSTed via pass_start_ids[]
  # (checkbox selection in the admin passes view)
  public function deleteSelectedPassesAction($args) {
    $lang = \Lib\Lang::strings();
    $pass = $this->loadModel('Pass');

    $status_msg = array_key_exists('fail_delete_none_selected', $lang)
                  ? $lang['fail_delete_none_selected'] : 'No items selected';
    if ($this->postOk() &&
        isset($_POST['pass_start_ids']) && is_array($_POST['pass_start_ids'])) {
      $deleted = 0;
      foreach ($_POST['pass_start_ids'] as $pass_start_id) {
        # only accept sane numeric identifiers
        if (is_numeric($pass_start_id) && $pass_start_id > 0) {
          $this->deleteOnePass($pass, intval($pass_start_id));
          $deleted += 1;
        }
      }
      if ($deleted > 0) $status_msg = 'SuccessBulk';
    }

    $pass->getActiveList();
    $args = array_merge($args, array('pass' => $pass,
                                     'status_msg' => $status_msg,
                                     'admin_action' => 'passes'));
    View::renderTemplate('Admin/passes.html', $args);
  }

  # deletes every capture whose id was POSTed via capture_ids[]
  # (checkbox selection in the admin captures view)
  public function deleteSelectedCapturesAction($args) {
    $lang = \Lib\Lang::strings();
    $status_msg = $lang['fail_delete_none_selected'] ?? 'No items selected';
    if ($this->postOk() &&
        isset($_POST['capture_ids']) && is_array($_POST['capture_ids'])) {
      $status_msg = $this->deleteStatus($this->deleteCaptures($_POST['capture_ids']), false);
    }

    # keep the page and the filter the admin was on (hidden form fields)
    if (isset($_POST['page_no']) && is_numeric($_POST['page_no'])) $args['page_no'] = intval($_POST['page_no']);
    $this->capturesPage($args, $status_msg);
  }

  # the Live log moved to /log (LogController); old bookmarks land there
  public function logAction($args) {
    header('Location: /log', true, 301);
    exit;
  }
}

?>
