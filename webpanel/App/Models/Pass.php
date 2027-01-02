<?php

namespace App\Models;

class Pass extends \Lib\Model {
  public $travel_direction;
  public $at_job_id;

  # get a list of passes (Meteor rows left from before the split, on a station that kept its weather
  # captures here, are Raspberry-SatWX's business and stay out of every list)
  public function getList() {
    $today = strtotime(date('d.m.Y.', time()));
    $query = $this->db_conn->query("SELECT predict_passes.sat_name,
                                           predict_passes.is_active,
                                           predict_passes.pass_start,
                                           predict_passes.pass_end,
                                           predict_passes.max_elev,
                                           predict_passes.pass_start_azimuth,
                                           predict_passes.azimuth_at_max,
                                           predict_passes.direction,
                                           predict_passes.fail_reason,
                                           predict_passes.fail_detail,
                                           predict_passes.plan,
                                           decoded_passes.id,
                                           decoded_passes.quality
                                    FROM predict_passes
                                    LEFT JOIN decoded_passes
                                      ON predict_passes.pass_start = decoded_passes.pass_start
                                    WHERE predict_passes.pass_start > $today
                                      AND predict_passes.sat_name NOT LIKE 'METEOR%'
                                    ORDER BY predict_passes.pass_start ASC;");

    $passes = [];
    $i = 0;
    while ($row = $query->fetchArray()) {
      # what the pass records (scripts/tools/pass_plan.py, v2.13.0); null when scheduled before
      $plan = isset($row['plan']) ? json_decode((string) $row['plan'], true) : null;
      $row['plan'] = (is_array($plan) && $plan) ? $plan : null;
      $passes[$i] = $row;
      $i++;
    }

    $this->list = $passes;
  }

  # Home tab (v2.15.0): the next $n scheduled passes that haven't ended, with their plan
  public function upcoming($n) {
    $now = time();
    $q = $this->db_conn->query("SELECT sat_name, pass_start, pass_end, max_elev, direction, pass_start_azimuth, plan
                                FROM predict_passes WHERE is_active = 1 AND pass_end > $now AND sat_name NOT LIKE 'METEOR%'
                                ORDER BY pass_start ASC LIMIT " . intval($n) . ";");
    $out = [];
    while ($q && ($row = $q->fetchArray(SQLITE3_ASSOC))) {
      $plan = isset($row['plan']) ? json_decode((string) $row['plan'], true) : null;
      $row['plan'] = (is_array($plan) && $plan) ? $plan : null;
      $out[] = $row;
    }
    return $out;
  }

  # the highest scheduled pass starting within $seconds (null when none)
  public function bestWithin($seconds) {
    $now = time(); $until = $now + intval($seconds);
    $row = $this->db_conn->querySingle("SELECT sat_name, pass_start, pass_end, max_elev, direction, pass_start_azimuth
                                        FROM predict_passes WHERE is_active = 1 AND pass_end > $now AND pass_start < $until AND sat_name NOT LIKE 'METEOR%'
                                        ORDER BY max_elev DESC, pass_start ASC LIMIT 1", true);
    return $row ?: null;
  }

  # passes that ended since $since (and at least 20 minutes ago, so they are processed), each with
  # its capture id, whether it decoded and its failure
  public function finishedSince($since) {
    $cut = time() - 20 * 60;
    $q = $this->db_conn->query("SELECT predict_passes.sat_name, predict_passes.fail_reason, decoded_passes.id,
                                       IFNULL(decoded_passes.decoded, 1) AS decoded
                                FROM predict_passes LEFT JOIN decoded_passes ON predict_passes.pass_start = decoded_passes.pass_start
                                WHERE predict_passes.pass_start >= " . intval($since) . " AND predict_passes.pass_end < $cut
                                  AND predict_passes.sat_name NOT LIKE 'METEOR%'
                                  AND (predict_passes.is_active = 1 OR decoded_passes.id IS NOT NULL);");
    $out = [];
    while ($q && ($row = $q->fetchArray(SQLITE3_ASSOC))) { $out[] = $row; }
    return $out;
  }

  # the last $n passes that should have been recorded: each with its capture's id or why there is none
  # (receive_sat.sh's pass_skipped switches such a pass off, so finishedSince leaves it out)
  public function lastDue($n) {
    $now = time(); $since = $now - 2 * 86400;
    $q = $this->db_conn->query("SELECT d.id, p.fail_reason FROM predict_passes p LEFT JOIN decoded_passes d ON p.pass_start = d.pass_start
                                WHERE p.pass_start > $since AND p.pass_end < $now AND p.sat_name NOT LIKE 'METEOR%'
                                  AND (d.id IS NOT NULL OR p.fail_reason IS NOT NULL)
                                ORDER BY p.pass_start DESC LIMIT " . intval($n) . ";");
    $out = [];
    while ($q && ($row = $q->fetchArray(SQLITE3_ASSOC))) { $out[] = $row; }
    return $out;
  }

  # each satellite's main-band RTL-SDR (schedule.sh writes sat-sdr.json, v1.5.0) as "d<index>":
  # passes compete only with the others on the same dongle (Passes and Admin > Passes)
  public static function satSdrs() {
    $sdr = @json_decode((string) @file_get_contents(\Config\Config::IMAGE_PATH . '/live/sat-sdr.json'), true);
    $out = [];
    foreach ((is_array($sdr) && is_array($sdr['sats'] ?? null)) ? $sdr['sats'] : [] as $name => $s) {
      if (is_string($name) && is_array($s) && isset($s['index'])) { $out[$name] = 'd' . (int) $s['index']; }
    }
    return $out;
  }

  # get a list of active/remaining passes
  public function getActiveList() {
    $today = time();
    $query = $this->db_conn->query("SELECT sat_name,
                                           is_active,
                                           pass_start,
                                           pass_end,
                                           max_elev,
                                           pass_start_azimuth,
                                           azimuth_at_max,
                                           direction,
                                           at_job_id
                                    FROM predict_passes
                                    WHERE pass_start > $today AND sat_name NOT LIKE 'METEOR%'
                                    ORDER BY pass_start ASC;");

    $passes = [];
    $i = 0;
    while ($row = $query->fetchArray()) {
      $passes[$i] = $row;
      $i++;
    }

    $this->list = $passes;
  }

  # get the 'at' job id for the pass having specified pass_start
  public function getATJobId($pass_start) {
    $query = $this->db_conn->prepare('SELECT at_job_id FROM predict_passes WHERE pass_start = ?;');
    $query->bindValue(1, $pass_start);
    $result = $query->execute();
    $res = $result->fetchArray();

    $this->at_job_id = $res['at_job_id'];
  }

  # delete a pass by the epoch start time
  public function deleteByPassStart($pass_start) {
    $query = $this->db_conn->prepare('DELETE FROM predict_passes WHERE pass_start = ?;');
    $query->bindValue(1, $pass_start);
    $result = $query->execute();
  }
}

?>
