<?php

namespace App\Controllers;

use Lib\View;
use Config\Config;

# Passes page, and the JSON endpoints its live panel and the Satellites map poll while a pass is
# recorded: /passes/isslive (iss_live.js) and /passes/aprs (sat-map.html).
class PassesController extends \Lib\Controller {

  public function indexAction($args) {
    $pass = $this->loadModel('Pass');
    $pass->getList();
    $args = array_merge($args, array('page' => 'passes', 'pass' => $pass,
                                     'iss_own_sdr' => \App\Models\Pass::issOwnSdr(),
                                     'on_meteor_sdr' => \App\Models\Pass::onMeteorSdr()));
    View::renderTemplate('Passes/index.html', $args);
  }

  # /passes/isslive: the ISS pass being recorded on its own RTL-SDR (receive_iss.sh's wide
  # recording): iss-live-info.json (mode APRS/SSTV, times, frequency, expected Doppler every 5 s)
  # and iq_fm.py's iss-live.json (whole band, ISS channel and audio spectra, level; once a
  # second), plus the APRS stations heard so far. Public; read by iss_live.js.
  public function issliveAction($args) {
    $out = array('active' => false, 'time' => time());
    $info = @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/iss-live-info.json'), true);
    if (is_array($info) && isset($info['end']) && time() <= $info['end'] + 120) {
      $out = array_merge($out, $info, array('active' => true, 'live' => false));
      # the spectra of the pass that has the panel (iss-live-<pid>.json since v1.55.0; iss-live.json before)
      $lf = (string) ($info['live_file'] ?? '');
      $f = Config::IMAGE_PATH . '/live/' . (preg_match('/^iss-live(-\d+)?\.json$/', $lf) ? $lf : 'iss-live.json');
      unset($out['pid'], $out['live_file']);
      $data = @json_decode((string) @file_get_contents($f), true);
      if (is_array($data) && time() - (int) ($data['t'] ?? 0) <= 10) {
        $out['live'] = true;
        foreach (array('t', 'wide', 'zoom', 'audio', 'level') as $k) { $out[$k] = $data[$k] ?? null; }
      }
      if (strpos((string) ($info['mode'] ?? ''), 'APRS') !== false) {     # APRS, or APRS · SSTV (v2.23.0)
        $out['stations'] = self::aprsStations(Config::IMAGE_PATH . '/live/aprs-live.csv');
      }
      # the ISS's 2 m voice band, recorded at the same time on the other dongle (iss_voice.sh,
      # v2.6.0): its own info (times, frequency, Doppler) and spectra, shown as a second band
      $vi = @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/iss-live-voice-info.json'), true);
      if (($info['sat'] ?? 'ISS') === 'ISS' && is_array($vi) && isset($vi['end']) && time() <= $vi['end'] + 120) {
        unset($vi['pid']);
        $vi['live'] = false;
        $vd = @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/iss-live-voice.json'), true);
        if (is_array($vd) && time() - (int) ($vd['t'] ?? 0) <= 10) {
          $vi['live'] = true;
          foreach (array('t', 'wide', 'zoom', 'level') as $k) { $vi[$k] = $vd[$k] ?? null; }
        }
        $out['voice'] = $vi;
      }
      # SSTV: live_sstv.sh's newest picture, this pass's only, versioned so the browser reloads it
      $pv = @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/iss-live-sstv.json'), true);
      if (is_array($pv) && ($pv['start'] ?? null) == ($info['start'] ?? 0) && is_file(Config::IMAGE_PATH . '/live/iss-live-sstv.jpg')) {
        $out['picture'] = '/images/live/iss-live-sstv.jpg?v=' . (int) ($pv['made'] ?? 0);
        $out['picture_mode'] = (string) ($pv['mode'] ?? '');
        $out['picture_rows'] = (int) ($pv['rows'] ?? 0);
        $out['picture_complete'] = !empty($pv['complete']);
      }
    }
    header('Content-Type: application/json; charset=utf-8');
    header('Cache-Control: no-store');
    echo json_encode($out);
    exit;
  }

  # /passes/aprs: the stations heard so far through the ISS on the APRS pass being recorded
  # (receive_iss.sh writes IMAGE_PATH/aprs-live.json and direwolf's log aprs-live.csv). Public; read by
  # the Satellites map. Stations are grouped by call sign, last position wins.
  public function aprsAction($args) {
    $out = array('active' => false, 'time' => time(), 'stations' => array());
    $info = @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/aprs-live.json'), true);
    if (is_array($info) && isset($info['end']) && time() <= $info['end'] + 120) {
      $out['active'] = true;
      $out['start'] = $info['start'] ?? null;
      $out['end'] = $info['end'] ?? null;
      $out['frequency'] = $info['frequency'] ?? null;
      $out['sat'] = $info['sat'] ?? 'ISS';        # the ISS, or another amateur satellite (ham_sats)
      $out['stations'] = self::aprsStations(Config::IMAGE_PATH . '/live/aprs-live.csv');
    }
    header('Content-Type: application/json; charset=utf-8');
    header('Cache-Control: no-store');
    echo json_encode($out);
    exit;
  }

  # direwolf -L log -> [{call, lat, lon, symbol, packets, last, comment, via_iss}]
  public static function aprsStations($file) {
    $st = array();
    $f = @fopen($file, 'r');
    if (!$f) return array();
    $head = fgetcsv($f, 0, ',', '"', '');
    if (!is_array($head)) { fclose($f); return array(); }
    while (($row = fgetcsv($f, 0, ',', '"', '')) !== false) {
      if (count($row) != count($head)) continue;
      $r = array_combine($head, $row);
      $call = trim($r['source'] ?? '');
      if ($call === '' || count($st) >= 500) continue;
      $s = $st[$call] ?? array('call' => $call, 'lat' => null, 'lon' => null, 'symbol' => '',
                              'packets' => 0, 'last' => 0, 'comment' => '', 'via_iss' => false);
      $s['packets']++;
      $s['last'] = max($s['last'], (int) ($r['utime'] ?? 0));
      if (is_numeric($r['latitude'] ?? '') && is_numeric($r['longitude'] ?? '')) {
        $s['lat'] = round((float) $r['latitude'], 4);
        $s['lon'] = round((float) $r['longitude'], 4);
      }
      if (($r['symbol'] ?? '') !== '') $s['symbol'] = $r['symbol'];
      $c = trim(($r['comment'] ?? '') !== '' ? $r['comment'] : ($r['status'] ?? ''));
      if ($c !== '') $s['comment'] = mb_substr($c, 0, 80);
      if (preg_match('/RS0ISS|NA1SS|ARISS/i', $r['heard'] ?? '')) $s['via_iss'] = true;
      $st[$call] = $s;
    }
    fclose($f);
    return array_values($st);
  }
}

?>
