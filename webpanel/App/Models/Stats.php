<?php

namespace App\Models;

# The station's record (v1.9.0): per satellite, the passes due, recorded and decoded over a period
# (the public Statistics page and Admin > Reception), each RTL-SDR's frequency checks
# (freq_checks, scripts/tools/ppm.py) and the recordings that ended early (rec_stops,
# scripts/receive_sat.sh).
class Stats extends \Lib\Model {

  # mirrors scripts/tools/ppm.py: what a dongle has learned
  const PPM_LAST = 20;
  const PPM_MIN = 3;
  const PPM_SPREAD = 3.0;
  const PPM_DAYS = 60;

  private function has($table) {
    $r = $this->db_conn->querySingle("SELECT name FROM sqlite_master WHERE type = 'table' AND name = '" . $table . "'");
    return $r !== null && $r !== false;
  }

  # satellites(DAYS): [{sat, due, recorded, decoded, rate, pictures, stations, skipped, cut, last_ok,
  # best_elev}] sorted by decoded share, plus totals
  public function satellites($days = 30) {
    $since = time() - $days * 86400;
    $now = time();
    $sats = array();
    $q = $this->db_conn->query("SELECT p.sat_name AS sat, p.pass_start, p.max_elev, p.fail_reason, d.id AS did, d.decoded,
                                       d.img_count, d.stations, d.sat_type
                                FROM predict_passes p LEFT JOIN decoded_passes d ON d.pass_start = p.pass_start
                                WHERE p.sat_name NOT LIKE 'METEOR%' AND p.pass_start > $since AND p.pass_end < $now;");
    while ($q && ($r = $q->fetchArray(SQLITE3_ASSOC))) {
      $s = $r['sat'];
      if (!isset($sats[$s])) {
        $sats[$s] = array('sat' => $s, 'due' => 0, 'recorded' => 0, 'decoded' => 0, 'pictures' => 0, 'stations' => 0,
                          'skipped' => 0, 'cut' => 0, 'last_ok' => null, 'best_elev' => null);
      }
      $x =& $sats[$s];
      $x['due']++;
      if ($r['did'] !== null) {
        $x['recorded']++;
        if ((int) ($r['decoded'] ?? 1) === 1) {
          $x['decoded']++;
          if ((int) $r['sat_type'] === 3) { $x['pictures'] += (int) $r['img_count']; }
          $x['stations'] += (int) ($r['stations'] ?? 0);
          if ($x['best_elev'] === null || (float) $r['max_elev'] > $x['best_elev']) { $x['best_elev'] = (float) $r['max_elev']; }
        }
      } elseif (in_array($r['fail_reason'], array('sdr_busy', 'no_sdr'), true)) {
        $x['skipped']++;
      }
      unset($x);
    }
    # the last pass that decoded anything, whenever it was
    $q = $this->db_conn->query("SELECT COALESCE(d.sat_name, p.sat_name) AS sat, MAX(d.pass_start) AS last
                                FROM decoded_passes d LEFT JOIN predict_passes p ON p.pass_start = d.pass_start
                                WHERE d.sat_type >= 3 AND d.decoded = 1 GROUP BY 1;");
    $last = array();
    while ($q && ($r = $q->fetchArray(SQLITE3_ASSOC))) {
      if ($r['sat'] !== null) { $last[$r['sat']] = (int) $r['last']; }
    }
    if ($this->has('rec_stops')) {
      $q = $this->db_conn->query("SELECT sat_name, COUNT(*) AS n FROM rec_stops WHERE pass_start > $since GROUP BY sat_name;");
      while ($q && ($r = $q->fetchArray(SQLITE3_ASSOC))) {
        if (isset($sats[$r['sat_name']])) { $sats[$r['sat_name']]['cut'] = (int) $r['n']; }
      }
    }
    $tot = array('due' => 0, 'recorded' => 0, 'decoded' => 0, 'pictures' => 0, 'stations' => 0, 'cut' => 0);
    foreach ($sats as $s => &$x) {
      $x['last_ok'] = $last[$s] ?? null;
      $x['rate'] = $x['recorded'] > 0 ? round(100 * $x['decoded'] / $x['recorded']) : 0;
      foreach ($tot as $k => $v) { $tot[$k] += $x[$k]; }
    }
    unset($x);
    $list = array_values($sats);
    usort($list, function ($a, $b) {
      return [$b['rate'], $b['decoded'], $a['sat']] <=> [$a['rate'], $a['decoded'], $b['sat']];
    });
    $tot['rate'] = $tot['recorded'] > 0 ? round(100 * $tot['decoded'] / $tot['recorded']) : 0;
    return array('sats' => $list, 'total' => $tot, 'days' => $days);
  }

  private static function median($v) {
    sort($v);
    $n = count($v);
    if ($n === 0) { return null; }
    return $n % 2 ? $v[intdiv($n, 2)] : ($v[$n / 2 - 1] + $v[$n / 2]) / 2;
  }

  # freq(): per RTL-SDR (serial) its frequency checks of the last PPM_DAYS days and what it learned
  public function freq() {
    if (!$this->has('freq_checks')) { return array(); }
    $since = time() - self::PPM_DAYS * 86400;
    $out = array();
    $q = $this->db_conn->query("SELECT DISTINCT serial FROM freq_checks WHERE serial != '' AND ts > $since;");
    $serials = array();
    while ($q && ($r = $q->fetchArray(SQLITE3_ASSOC))) { $serials[] = $r['serial']; }
    foreach ($serials as $serial) {
      $st = $this->db_conn->prepare("SELECT ts, sat_name, band, mhz, offset_hz, snr, applied_ppm, ideal_ppm FROM freq_checks
                                     WHERE serial = :s AND ts > :t ORDER BY ts DESC LIMIT " . self::PPM_LAST);
      $st->bindValue(':s', $serial, SQLITE3_TEXT);
      $st->bindValue(':t', $since, SQLITE3_INTEGER);
      $res = $st->execute();
      $rows = array();
      while ($res && ($r = $res->fetchArray(SQLITE3_ASSOC))) { $rows[] = $r; }
      $vals = array_map(function ($r) { return (float) $r['ideal_ppm']; }, $rows);
      $learned = null;
      $med = self::median($vals);
      if (count($vals) >= self::PPM_MIN) {
        $kept = array_values(array_filter($rows, function ($r) use ($med) { return abs((float) $r['ideal_ppm'] - $med) <= self::PPM_SPREAD; }));
        $sats = count(array_unique(array_map(function ($r) { return $r['sat_name']; }, $kept)));
        if (count($kept) >= self::PPM_MIN && $sats >= 2) {
          $learned = (int) round(self::median(array_map(function ($r) { return (float) $r['ideal_ppm']; }, $kept)));
        }
      }
      $out[] = array('serial' => $serial, 'checks' => $rows, 'learned' => $learned, 'median' => $med,
                     'sats' => count(array_unique(array_map(function ($r) { return $r['sat_name']; }, $rows))));
    }
    return $out;
  }

  # stops(DAYS): the recordings that ended early, newest first
  public function stops($days = 30, $limit = 20) {
    if (!$this->has('rec_stops')) { return array(); }
    $since = time() - $days * 86400;
    $q = $this->db_conn->query("SELECT ts, pass_start, sat_name, band, serial, planned, got, reason, detail, resumed
                                FROM rec_stops WHERE ts > $since ORDER BY ts DESC LIMIT " . (int) $limit . ";");
    $out = array();
    while ($q && ($r = $q->fetchArray(SQLITE3_ASSOC))) { $out[] = $r; }
    return $out;
  }
}

?>
