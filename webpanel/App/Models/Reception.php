<?php

namespace App\Models;

# Admin > Reception (v2.17.0): what the station's own passes say about its receiver.
# - gains(): per satellite and gain used, the passes recorded and how many decoded anything
class Reception extends \Lib\Model {

  public function gains($days = 60) {
    $since = time() - $days * 86400;
    $q = $this->db_conn->query("SELECT d.gain, d.decoded, d.img_count, d.stations, IFNULL(p.sat_name, '') AS sat_name
                                FROM decoded_passes d LEFT JOIN predict_passes p ON p.pass_start = d.pass_start
                                WHERE d.pass_start > $since AND d.gain IS NOT NULL AND d.sat_type >= 3;");
    $am = array();
    while ($q && ($r = $q->fetchArray(SQLITE3_ASSOC))) {
      $g = (string) round((float) $r['gain'], 1);
      $sat = $r['sat_name'] !== '' ? $r['sat_name'] : 'ISS';
      $got = (int) ($r['decoded'] ?? 1) && ((int) $r['img_count'] > 0 || (int) ($r['stations'] ?? 0) > 0);
      $am[$sat][$g]['n'] = ($am[$sat][$g]['n'] ?? 0) + 1;
      $am[$sat][$g]['ok'] = ($am[$sat][$g]['ok'] ?? 0) + ($got ? 1 : 0);
    }
    $amateur = array();
    foreach ($am as $sat => $by) {
      $list = array();
      foreach ($by as $g => $v) { $list[] = array('gain' => (float) $g, 'n' => $v['n'], 'ok' => $v['ok']); }
      usort($list, function ($a, $b) { return $a['gain'] <=> $b['gain']; });
      $amateur[] = array('sat' => $sat, 'gains' => $list);
    }
    usort($amateur, function ($a, $b) { return strcmp($a['sat'], $b['sat']); });
    return array('amateur' => $amateur, 'days' => $days);
  }
}

?>
