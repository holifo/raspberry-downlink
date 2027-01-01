<?php

namespace Lib;

use Config\Config;

# Local interference on the satellites' frequencies (v1.22.0): after every pass
# scripts/tools/interference.py writes into live/interference.json how far the strongest steady line
# inside each recorded channel stood over the noise. Only the satellites still in the setting.
class Interference {
  const WARN_DB = 15;              # from here a line is as strong as all the noise in an FM channel
  const MAX_AGE = 7 * 86400;       # a downlink not recorded for a week says nothing about today

  # [['sat', 'mhz', 'band', 'kind', 'db', 'line', 'passes', 'time', 'warn']], the strongest first: the
  # middle value of the last three passes; warn needs two passes, so one odd pass doesn't alarm
  public static function all() {
    $j = @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/interference.json'), true);
    $names = Sats::names();
    $out = array();
    foreach ((array) (is_array($j) ? ($j['channels'] ?? array()) : array()) as $c) {
      if (!is_array($c) || !in_array($c['sat'] ?? '', $names, true) || !is_array($c['seen'] ?? null)) continue;
      $seen = array_values(array_filter($c['seen'], function ($s) {
        return is_array($s) && count($s) >= 3 && $s[0] > time() - self::MAX_AGE;
      }));
      if (!$seen) continue;
      $last = array_slice($seen, -3);
      usort($last, function ($a, $b) { return $a[1] <=> $b[1]; });
      $mid = $last[intdiv(count($last) - 1, 2)];
      $out[] = array('sat' => $c['sat'], 'mhz' => floatval($c['mhz'] ?? 0), 'band' => ($c['band'] ?? '') === '2m' ? '2m' : '70cm',
                     'kind' => preg_replace('/[^a-z]/', '', (string) ($c['kind'] ?? '')), 'db' => floatval($mid[1]), 'line' => floatval($mid[2]),
                     'passes' => count($last), 'time' => intval(end($seen)[0]),
                     'warn' => count($last) > 1 && $mid[1] >= self::WARN_DB);
    }
    usort($out, function ($a, $b) { return $b['db'] <=> $a['db']; });
    return $out;
  }

  # Home tab notes: one per band with every frequency covered; the link is the admin's
  public static function notes() {
    $by = array();
    foreach (self::all() as $c) {
      if (!$c['warn']) continue;
      $by[$c['band']]['ch'][sprintf('%.3f', $c['mhz'])] = true;
      $by[$c['band']]['sat'][$c['sat']] = true;
      $by[$c['band']]['n'] = max($by[$c['band']]['n'] ?? 0, round($c['db']));
    }
    $out = array();
    foreach ($by as $b) {
      $n = array('kind' => 'danger', 'key' => 'home_n_interf', 'n' => $b['n'],
                 'channels' => implode(', ', array_keys($b['ch'])), 'sat' => implode(', ', array_keys($b['sat'])));
      if (Security::isAdmin()) $n['link'] = '/admin/meter';
      $out[] = $n;
    }
    return $out;
  }
}
