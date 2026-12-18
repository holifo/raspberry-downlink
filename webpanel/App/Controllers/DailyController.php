<?php

# Daily map (/daily, v1.6.0): one day's passes on a live map (public/assets/js/daymap.js). Today
# shows every pass of the day, the ones still to come too, with the satellites moving while they
# are in range; the arrows and the date picker step back through earlier days.
#
# A pass's details come from the database (predict_passes, decoded_passes) and from the day's file
# that scripts/amateur_day.sh writes after each pass (IMAGE_PATH/daily/amateur/<date>.json: ground
# track, APRS stations, SSTV pictures, voice). A pass without a saved track (one still to come, or
# one that recorded nothing) is drawn from the satellites' orbits (App/Static/orbits.tle).

namespace App\Controllers;

use Lib\View;
use Config\Config;

class DailyController extends \Lib\Controller {
  const BACK_DAYS = 120;     # days with passes offered by the arrows and the strip

  public function indexAction($args) {
    $today = date('Y-m-d');
    $date = (isset($args['date']) && is_string($args['date']) && preg_match('/^\d{4}-\d{2}-\d{2}$/', $args['date'])
             && strtotime($args['date'] . ' 12:00')) ? $args['date'] : $today;
    $t0 = strtotime($date . ' 00:00');
    $t1 = strtotime($date . ' 00:00 +1 day');
    $now = time();

    $days = $this->days($now);
    $info = $this->dayFile($date);
    $saved = array();
    foreach ($info['passes'] ?? array() as $p) {
      if (is_array($p) && isset($p['start'])) { $saved[(int) $p['start']] = $p; }
    }

    $passes = array();
    $seen = array();
    $q = $this->db_conn->query("SELECT p.sat_name, p.pass_start, p.pass_end, p.max_elev, p.is_active,
                                       p.pass_start_azimuth, p.direction, p.fail_reason,
                                       d.id, d.decoded, d.img_count, d.sat_type, d.stations, d.quality
                                FROM predict_passes p
                                LEFT JOIN decoded_passes d ON d.pass_start = p.pass_start
                                WHERE p.pass_start >= $t0 AND p.pass_start < $t1
                                  AND p.sat_name NOT LIKE 'METEOR%'
                                ORDER BY p.pass_start ASC;");
    while ($q && ($r = $q->fetchArray(SQLITE3_ASSOC))) {
      $start = (int) $r['pass_start'];
      $seen[$start] = true;
      $passes[] = $this->pass($r, $saved[$start] ?? null, $now);
    }
    # captures whose scheduled pass is gone (deleted, or recorded before a reschedule)
    foreach ($saved as $start => $p) {
      if (isset($seen[$start])) continue;
      $passes[] = $this->pass(array('sat_name' => $p['sat'] ?? '?', 'pass_start' => $start,
                                    'pass_end' => $p['end'] ?? $start + 600, 'max_elev' => $p['max_elev'] ?? null,
                                    'is_active' => 1, 'id' => $p['id'] ?? null, 'decoded' => !empty($p['decoded']) ? 1 : 0),
                              $p, $now);
    }
    usort($passes, function ($a, $b) { return $a['start'] - $b['start']; });

    # the strip of recent days and the arrows: days that have passes, around the one shown
    $prev = null; $next = null;
    foreach ($days as $d) {
      if ($d < $date) $prev = $d;                         # $days is oldest first
      if ($d > $date && $next === null) $next = $d;
    }

    $map = Config::IMAGE_PATH . '/daily/amateur/' . $date . '.png';
    View::renderTemplate('Daily/index.html', array_merge($args, array(
      'page' => 'daily', 'date' => $date, 'date_ts' => strtotime($date . ' 12:00'), 'is_today' => $date === $today,
      'is_future' => $date > $today, 'passes' => $passes, 'prev' => $prev, 'next' => $next, 'today_date' => $today,
      'strip' => $this->strip($days, $date, $today),
      'png' => is_file($map) ? $map . '?v=' . filemtime($map) : null,
      'tle' => $this->tle(),
      'observer' => array('lat' => floatval(Config::BASE_STATION_LAT), 'lon' => floatval(Config::BASE_STATION_LON)),
    )));
  }

  # one pass for the page and the map
  private function pass($r, $saved, $now) {
    $start = (int) $r['pass_start'];
    $end = (int) ($r['pass_end'] ?: $start + 600);
    $pics = array();
    foreach (($saved['pictures'] ?? array()) as $pic) {
      $n = self::rel((string) ($pic['image'] ?? ''));     # amateur/<SAT>/<date>/<file>
      if ($n === '' || !is_file(Config::IMAGE_PATH . '/' . $n)) continue;
      $t = self::rel((string) ($pic['thumb'] ?? ''));
      $pics[] = array('image' => Config::IMAGE_PATH . '/' . $n,
                      'thumb' => $t !== '' ? Config::THUMB_PATH . '/' . $t : Config::IMAGE_PATH . '/' . $n);
    }
    $stations = array();
    foreach (($saved['stations'] ?? array()) as $s) {
      if (!is_array($s) || !isset($s['lat'], $s['lon']) || !is_numeric($s['lat']) || !is_numeric($s['lon'])) continue;
      $stations[] = array('call' => mb_substr((string) ($s['call'] ?? ''), 0, 12), 'lat' => (float) $s['lat'], 'lon' => (float) $s['lon']);
    }
    $track = array();
    foreach (($saved['track'] ?? array()) as $pt) {
      if (is_array($pt) && count($pt) >= 2 && is_numeric($pt[0]) && is_numeric($pt[1])) $track[] = array((float) $pt[0], (float) $pt[1]);
    }
    $id = isset($r['id']) && $r['id'] !== null ? (int) $r['id'] : null;
    # what became of it: still to come, being recorded, decoded, recorded with nothing, not recorded
    if ($start > $now) $state = empty($r['is_active']) ? 'skipped' : 'scheduled';
    elseif ($end >= $now && !empty($r['is_active']) && $id === null) $state = 'recording';
    elseif ($id !== null) $state = intval($r['decoded'] ?? 1) === 1 ? 'decoded' : 'nothing';
    elseif (!empty($r['fail_reason'])) $state = 'failed';
    else $state = empty($r['is_active']) ? 'skipped' : 'missed';
    return array(
      'sat' => (string) $r['sat_name'], 'start' => $start, 'end' => $end,
      'max_elev' => isset($r['max_elev']) ? (int) $r['max_elev'] : null,
      'dir' => (string) ($r['direction'] ?? ''), 'state' => $state, 'fail' => (string) ($r['fail_reason'] ?? ''),
      'id' => $id, 'quality' => isset($r['quality']) ? $r['quality'] : null,
      'pictures' => $pics, 'stations' => $stations, 'voice' => !empty($saved['voice']), 'track' => $track,
      'iss' => strtoupper((string) $r['sat_name']) === 'ISS',
    );
  }

  # local dates (oldest first) with passes, scheduled or captured, from BACK_DAYS ago on
  private function days($now) {
    $from = $now - self::BACK_DAYS * 86400;
    $set = array();
    foreach (array("SELECT pass_start FROM predict_passes WHERE pass_start >= $from AND sat_name NOT LIKE 'METEOR%'",
                   "SELECT pass_start FROM decoded_passes WHERE pass_start >= $from AND sat_type >= 3") as $sql) {
      $q = $this->db_conn->query($sql);
      while ($q && ($r = $q->fetchArray(SQLITE3_NUM))) { $set[date('Y-m-d', (int) $r[0])] = true; }
    }
    $set[date('Y-m-d', $now)] = true;
    $days = array_keys($set);
    sort($days);
    return $days;
  }

  # the 14 days with passes nearest the one shown, for the strip under the date
  private function strip($days, $date, $today) {
    $i = array_search($date, $days, true);
    if ($i === false) { $days[] = $date; sort($days); $i = array_search($date, $days, true); }
    $from = max(0, min($i - 10, count($days) - 14));
    $out = array();
    foreach (array_slice($days, $from, 14) as $d) {
      $out[] = array('date' => $d, 'ts' => strtotime($d . ' 12:00'), 'cur' => $d === $date, 'today' => $d === $today);
    }
    return $out;
  }

  private function dayFile($date) {
    $f = Config::IMAGE_PATH . '/daily/amateur/' . $date . '.json';
    $j = is_readable($f) ? json_decode((string) file_get_contents($f), true) : null;
    return is_array($j) ? $j : array();
  }

  private function tle() {
    $f = __DIR__ . '/../Static/orbits.tle';
    return is_readable($f) ? (string) file_get_contents($f) : '';
  }

  # a path below the images folder, as written by amateur_day.py: plain names and folders only
  private static function rel($p) {
    $p = ltrim($p, '/');
    return ($p !== '' && preg_match('#^[A-Za-z0-9._ -]+(/[A-Za-z0-9._ -]+)*$#', $p) && strpos($p, '..') === false) ? $p : '';
  }
}

?>
