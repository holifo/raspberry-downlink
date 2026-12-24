<?php

namespace Lib;

use Config\Config;

# What SatNOGS DB says about the satellites the station records (v1.15.0): written once a week by
# scripts/sat_status.sh (scripts/tools/sat_status.py) into live/sat-status.json. Only the satellites
# still in the satellites setting, and nothing when the file is over two weeks old.
class SatStatus {
  const MAX_AGE = 15 * 86400;

  # [name => ['norad', 'status', 'problems' => [['what' => gone|dead|tx_off|tx_unknown, 'mhz', 'kind']]]]
  public static function all() {
    if (defined('Config\\Config::SAT_STATUS_CHECK') && !Config::SAT_STATUS_CHECK) return array();
    $j = @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/sat-status.json'), true);
    if (!is_array($j) || intval($j['made'] ?? 0) < time() - self::MAX_AGE) return array();
    $out = array();
    foreach (Sats::names() as $n) {
      if (isset($j['sats'][$n]) && is_array($j['sats'][$n])) {
        $r = $j['sats'][$n];
        $probs = array();
        foreach ((array) ($r['problems'] ?? array()) as $p) {
          if (!is_array($p) || !in_array($p['what'] ?? '', array('gone', 'dead', 'tx_off', 'tx_unknown'), true)) continue;
          $probs[] = array('what' => $p['what'], 'mhz' => isset($p['mhz']) ? floatval($p['mhz']) : null,
                           'kind' => preg_replace('/[^a-z]/', '', (string) ($p['kind'] ?? '')));
        }
        $out[$n] = array('norad' => intval($r['norad'] ?? 0), 'status' => preg_replace('/[^a-z-]/', '', (string) ($r['status'] ?? '')),
                         'problems' => $probs, 'made' => intval($j['made']));
      }
    }
    return $out;
  }

  # Home tab notes: a satellite gone or dead, a recorded downlink marked inactive
  public static function notes() {
    $out = array();
    foreach (self::all() as $n => $r) {
      foreach ($r['problems'] as $p) {
        if ($p['what'] == 'gone' || $p['what'] == 'dead') {
          $out[] = array('kind' => 'danger', 'key' => 'home_n_sat_' . $p['what'], 'sat' => $n, 'link' => '/satellite');
        } elseif ($p['what'] == 'tx_off') {
          $out[] = array('kind' => 'info', 'key' => 'home_n_sat_txoff', 'sat' => $n,
                         'channels' => sprintf('%.3f', $p['mhz']), 'link' => '/satellite');
        }
      }
    }
    return $out;
  }
}
