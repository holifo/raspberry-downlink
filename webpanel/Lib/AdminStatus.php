<?php

namespace Lib;

use Config\Config;

# The status strip at the top of Admin (v1.30.0, Views/Admin/status.html), in Raspberry-SatWX's style: one
# line in green, orange or red, four tiles (receivers, passes with a result, disk space, next pass) and
# what needs attention, each with a link. The problems are the ones scripts/alerts.sh finds every 10
# minutes (live/alerts.json), the backup's result and the Home tab's notes; the tiles are read now.
class AdminStatus {
  # where each problem is looked into, and how bad it is: bad = nothing is received until it is fixed
  const PROBLEMS = array('sdr' => array('warn', '/log'), 'orbits' => array('bad', '/log'), 'disk' => array('bad', '/admin/captures'),
                         'hot' => array('warn', '/log'), 'power' => array('warn', '/log'), 'cert' => array('warn', '/log'));
  const UNRECORDED = 4;            # this many passes in a row without a recording: something is broken

  private static function live($name) {
    $j = @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/' . $name), true);
    return is_array($j) ? $j : null;
  }

  public static function build($pass, $stats) {
    $now = time();
    $todo = array();
    $add = function ($level, $key, $link, $detail = '', $note = array()) use (&$todo) {
      $todo[] = array('level' => $level, 'key' => $key, 'link' => $link, 'detail' => $detail, 'note' => $note);
    };
    $on = (bool) Sats::names();
    $rx = self::receivers();
    $next = $pass->upcoming(1)[0] ?? null;

    $a = self::live('alerts.json');
    if ($a && ($a['made'] ?? 0) > $now - 3600) {
      foreach ($a['alerts'] ?? array() as $al) {
        $k = $al['key'] ?? '';
        if (!isset(self::PROBLEMS[$k])) { continue; }
        list($level, $link) = self::PROBLEMS[$k];
        if ($k === 'sdr') {
          if ($rx['state'] === 'bad') { $level = 'bad'; }
          $rx['told'] = true;
        }
        $add($level, 'home_a_' . $k, $link, (string) ($al['text'] ?? ''));
      }
    } else {
      $add('warn', 'ov_nochecks', '/log');
    }
    if ($on && $rx['state'] !== 'ok' && empty($rx['told'])) {
      $add($rx['state'], 'home_a_sdr', '/log', $rx['gone']);
    }
    if ($on && !$next) { $add('warn', 'no_passes', '/log'); }
    # a pass the other project's receiver took (sdr_busy) is not a fault
    $lost = array_filter($pass->lastDue(self::UNRECORDED), function ($r) { return empty($r['id']) && !empty($r['fail_reason']) && $r['fail_reason'] !== 'sdr_busy'; });
    if (count($lost) >= self::UNRECORDED) { $add('bad', 'ov_unrec', '/passes'); }

    $b = self::live('backup.json');
    if ($b && empty($b['ok'])) {
      $add('warn', 'home_a_backup', '/log', (string) ($b['text'] ?? ''));
    } elseif ($b && ($b['made'] ?? 0) < $now - 2 * 86400) {
      $add('warn', 'home_a_backup_old', '/log');
    }
    foreach (Interference::notes() as $n) { $add('warn', $n['key'], '/admin/meter', '', $n); }
    foreach (SatStatus::notes() as $n) { $add('info', $n['key'], $n['link'], '', $n); }
    $upd = Update::status();
    if ($upd && in_array($upd['status'], array('update', 'install'), true)) {
      $add('info', $upd['status'] === 'update' ? 'home_n_update' : 'home_n_install', '/about#station', '',
           array('version' => $upd['latest'] ?? ($upd['repo'] ?? '')));
    }
    $rank = array('bad' => 0, 'warn' => 1, 'info' => 2);
    usort($todo, function ($x, $y) use ($rank) { return $rank[$x['level']] - $rank[$y['level']]; });

    $level = 'ok';
    if ($todo && $todo[0]['level'] !== 'info') { $level = $todo[0]['level']; }
    if (!$on && $level === 'ok') { $level = 'off'; }

    $day = $stats->satellites(1)['total'];
    $month = $stats->satellites(30)['total'];
    return array('level' => $level, 'todo' => $todo, 'receiver' => $rx, 'disk' => self::disk(), 'next' => $next,
                 'under_way' => $next && $next['pass_start'] <= $now,
                 'gave' => $month['recorded'] ? array('ok' => $day['decoded'], 'of' => $day['recorded'], 'avg' => $month['rate']) : null);
  }

  # this station's receivers: the ones with a band of their own, else whichever are plugged in
  private static function receivers() {
    $all = Dongles::all();
    $mine = array_values(array_filter($all, function ($d) { return preg_match('/70cm|2m/', $d['role']); })) ?: $all;
    $here = array(); $gone = array();
    foreach ($mine as $d) {
      $name = trim(($d['model'] ?: $d['maker']) . ' · ' . $d['serial'], ' ·');
      if ($d['present']) { $here[] = $name; } else { $gone[] = $name; }
    }
    return array('state' => !$here ? 'bad' : ($gone ? 'warn' : 'ok'), 'here' => count($here), 'all' => count($mine),
                 'names' => array_merge($here, $gone), 'gone' => implode(', ', $gone));
  }

  private static function disk() {
    $total = @disk_total_space(Config::IMAGE_PATH);
    $free = @disk_free_space(Config::IMAGE_PATH);
    if (!$total || $free === false) { return null; }
    $pct = (int) round(100 * (1 - $free / $total));
    return array('free' => $free / 1e9, 'pct' => $pct, 'state' => $pct >= 95 ? 'bad' : ($pct >= 90 ? 'warn' : 'ok'));
  }
}
