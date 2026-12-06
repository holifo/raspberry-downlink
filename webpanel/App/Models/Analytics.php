<?php

namespace App\Models;

# Admin > Analytics (v2.18.0): the public page views Lib\Analytics records in page_views.
# Visitors are counted per day (the visitor hash changes daily), so "visitors" over several days
# is the sum of each day's.
class Analytics extends \Lib\Model {
  const RANGES = [7, 30, 90, 180];

  private function rows($sql, $bind = []) {
    $st = @$this->db_conn->prepare($sql);
    if (!$st) { return []; }
    foreach ($bind as $k => $v) { $st->bindValue($k, $v); }
    $q = @$st->execute();
    $out = [];
    while ($q && ($r = $q->fetchArray(SQLITE3_ASSOC))) { $out[] = $r; }
    return $out;
  }

  public function ready() {
    return (bool) @$this->db_conn->querySingle("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'page_views'");
  }

  public function summary($days) {
    $days = in_array($days, self::RANGES, true) ? $days : 30;
    $from = date('Y-m-d', strtotime('-' . ($days - 1) . ' days'));
    $b = [':from' => $from];

    # per day: views and that day's visitors
    $per = [];
    foreach ($this->rows('SELECT day, COUNT(*) AS v, COUNT(DISTINCT visitor) AS u FROM page_views
                          WHERE day >= :from GROUP BY day', $b) as $r) { $per[$r['day']] = $r; }
    $series = [];
    $max = 1;
    for ($i = $days - 1; $i >= 0; $i--) {
      $d = date('Y-m-d', strtotime('-' . $i . ' days'));
      $v = isset($per[$d]) ? (int)$per[$d]['v'] : 0;
      $u = isset($per[$d]) ? (int)$per[$d]['u'] : 0;
      $series[] = ['day' => $d, 'views' => $v, 'visitors' => $u, 'ts' => strtotime($d)];
      $max = max($max, $v);
    }
    $views = array_sum(array_column($series, 'views'));
    $visitors = array_sum(array_column($series, 'visitors'));
    $today = end($series);
    $week = array_slice($series, -7);

    $count = function ($col, $limit = 8) use ($b) {
      return $this->rows("SELECT IFNULL($col, '') AS k, COUNT(*) AS v, COUNT(DISTINCT day || visitor) AS u
                          FROM page_views WHERE day >= :from GROUP BY k ORDER BY v DESC LIMIT $limit", $b);
    };
    $pages = $count('path', 15);
    # a capture page: name its pass
    foreach ($pages as &$p) {
      if (preg_match('/pass_id=(\d+)$/', $p['k'], $m)) {
        $c = $this->rows('SELECT d.pass_start, d.file_path, p.sat_name FROM decoded_passes d
                          LEFT JOIN predict_passes p ON p.pass_start = d.pass_start WHERE d.id = :id', [':id' => (int)$m[1]]);
        if ($c) {
          $p['sat'] = $c[0]['sat_name'] ?: preg_replace('/-\d{8}-\d{6}$/', '', basename((string)$c[0]['file_path']));
          $p['start'] = (int)$c[0]['pass_start'];
        }
        $p['capture'] = (int)$m[1];
      }
    }
    unset($p);

    $hours = array_fill(0, 24, 0);
    foreach ($this->rows('SELECT hour, COUNT(*) AS v FROM page_views WHERE day >= :from GROUP BY hour', $b) as $r) {
      if ($r['hour'] !== null && $r['hour'] >= 0 && $r['hour'] < 24) { $hours[(int)$r['hour']] = (int)$r['v']; }
    }
    # countries (v2.19.0): the home network on its own line, then by views
    $countries = [];
    $locale = \Lib\Lang::locale();
    foreach ($this->rows("SELECT country AS k, COUNT(*) AS v, COUNT(DISTINCT day || visitor) AS u FROM page_views
                          WHERE day >= :from AND lan = 0 GROUP BY country ORDER BY v DESC", $b) as $r) {
      $cc = (string)$r['k'];
      $name = '';
      if (preg_match('/^[A-Z]{2}$/', $cc)) {
        $name = class_exists('Locale') ? (string)\Locale::getDisplayRegion('-' . $cc, $locale) : $cc;
        if ($name === '' || $name === $cc) { $name = $cc; }
      }
      $countries[] = ['cc' => preg_match('/^[A-Z]{2}$/', $cc) ? $cc : '', 'name' => $name, 'v' => (int)$r['v'], 'u' => (int)$r['u'],
                      'flag' => preg_match('/^[A-Z]{2}$/', $cc) ? self::flag($cc) : ''];
    }

    $lan = $this->rows('SELECT lan, COUNT(*) AS v FROM page_views WHERE day >= :from GROUP BY lan', $b);
    $lanv = 0;
    foreach ($lan as $r) { if ((int)$r['lan'] === 1) { $lanv = (int)$r['v']; } }

    return [
      'days' => $days,
      'ranges' => self::RANGES,
      'series' => $series,
      'max' => $max,
      'views' => $views,
      'visitors' => $visitors,
      'per_day' => $days ? round($views / $days, 1) : 0,
      'today_views' => $today['views'],
      'today_visitors' => $today['visitors'],
      'week_views' => array_sum(array_column($week, 'views')),
      'week_visitors' => array_sum(array_column($week, 'visitors')),
      'pages' => $pages,
      'referrers' => array_values(array_filter($count('referrer', 10), function ($r) { return $r['k'] !== ''; })),
      'direct' => (int)($this->db_conn->querySingle("SELECT COUNT(*) FROM page_views WHERE day >= '" . $from . "' AND referrer IS NULL") ?: 0),
      'devices' => $count('device', 4),
      'browsers' => $count('browser', 8),
      'langs' => $count('lang', 10),
      'halves' => $count('cat', 3),
      'hours' => $hours,
      'hours_max' => max(1, max($hours)),
      'lan' => $lanv,
      'countries' => $countries,
      'map' => (object)array_column(array_map(function ($c) { return [$c['cc'], ['v' => $c['v'], 'u' => $c['u'], 'n' => $c['name']]]; },
                                              array_filter($countries, function ($c) { return $c['cc'] !== ''; })), 1, 0),
      'geo' => is_readable(\Lib\Analytics::geoFile()),
      'internet' => $views - $lanv,
      'total' => (int)($this->db_conn->querySingle('SELECT COUNT(*) FROM page_views') ?: 0),
      'first' => $this->db_conn->querySingle('SELECT MIN(ts) FROM page_views'),
    ];
  }

  # the flag emoji of a country code (two regional indicator letters)
  public static function flag($cc) {
    $out = '';
    foreach (str_split($cc) as $ch) { $out .= mb_chr(0x1F1E6 + ord($ch) - 65, 'UTF-8'); }
    return $out;
  }

  public function reset() {
    return @$this->db_conn->exec('DELETE FROM page_views');
  }
}

?>
