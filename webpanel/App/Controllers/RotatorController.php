<?php

namespace App\Controllers;

use Config\Config;

# The antenna rotator's public addresses (docs/rotator.md); the same in Raspberry-SatWX and
# Raspberry-Downlink, apart from PROJECT and SKIP.
#   /rotator/plan  this project's passes of the next PLAN_HOURS, which the other project's
#                  scripts/tools/rotator.py reads (rotator_peer) to share one rotator: the higher
#                  pass gets it. Pass times are public on the Passes page anyway.
#   /rotator/live  what the rotator does now (STATUS_DIR/rotator.json, written by the tracker), for
#                  the box on the Passes page (assets/js/rotator.js).
class RotatorController extends \Lib\Controller {
  const PROJECT = 'downlink';
  const SKIP = 'METEOR%';          # sat_name LIKE pattern of rows that are not this project's (old weather rows)
  const PLAN_HOURS = 36;
  const SHOW_AFTER = 180;          # s a finished pass stays in the live box

  public function planAction($args) {
    $out = array('project' => self::PROJECT, 'rotator' => (bool) Config::ROTATOR_ON,
                 'lead' => (int) Config::ROTATOR_LEAD, 'time' => time(), 'passes' => array());
    if (Config::ROTATOR_ON) {
      $sql = 'SELECT sat_name, pass_start, pass_end, max_elev FROM predict_passes
              WHERE is_active = 1 AND pass_end >= :from AND pass_start <= :to'
           . (self::SKIP !== '' ? ' AND sat_name NOT LIKE :skip' : '') . ' ORDER BY pass_start LIMIT 300';
      $q = $this->db_conn->prepare($sql);
      $q->bindValue(':from', time() - 600, SQLITE3_INTEGER);
      $q->bindValue(':to', time() + self::PLAN_HOURS * 3600, SQLITE3_INTEGER);
      if (self::SKIP !== '') { $q->bindValue(':skip', self::SKIP, SQLITE3_TEXT); }
      $res = $q ? $q->execute() : false;
      # only the satellites that use the rotator (rotator_sats; empty = all), so that a pass that
      # doesn't never takes it from the other project
      $sats = preg_split('/[\s,]+/', Config::ROTATOR_SATS, -1, PREG_SPLIT_NO_EMPTY);
      while ($res && ($r = $res->fetchArray(SQLITE3_ASSOC))) {
        if ($sats && !in_array(preg_replace('/\s+/', '-', strtoupper($r['sat_name'])), $sats, true)) { continue; }
        $out['passes'][] = array('sat' => $r['sat_name'], 'start' => (int) $r['pass_start'],
                                 'end' => (int) $r['pass_end'], 'max_elev' => (float) $r['max_elev'],
                                 'lead' => (int) Config::ROTATOR_LEAD);
      }
    }
    $this->json($out, 60);
  }

  public function liveAction($args) {
    $out = array('time' => time());
    $st = Config::ROTATOR_ON ? @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/rotator.json'), true) : null;
    if (is_array($st) && isset($st['state'], $st['end'])) {
      $now = time();
      $active = in_array($st['state'], array('waiting', 'pointing', 'tracking'), true)
             && $now <= (int) $st['end'] + 60 && $now - (int) ($st['updated'] ?? 0) < 120;
      $recent = in_array($st['state'], array('parked', 'done', 'stopped', 'clash', 'error'), true)
             && $now >= (int) ($st['start'] ?? 0) - (int) ($st['lead'] ?? 60) - 30
             && $now <= (int) $st['end'] + self::SHOW_AFTER;
      if ($active || $recent) {
        foreach (array('state', 'sat', 'start', 'end', 'mode', 'why', 'max_elev', 'project') as $k) {
          if (isset($st[$k])) { $out[$k] = is_string($st[$k]) ? substr($st[$k], 0, 60) : $st[$k]; }
        }
        foreach (array('az', 'el', 'taz', 'tel') as $k) {
          if (isset($st[$k]) && is_numeric($st[$k])) { $out[$k] = round((float) $st[$k], 1); }
        }
        if (isset($st['track']) && is_array($st['track'])) {
          $out['track'] = array_values(array_filter(array_slice($st['track'], 0, 400), function ($p) {
            return is_array($p) && count($p) == 2 && is_numeric($p[0]) && is_numeric($p[1]);
          }));
        }
        if (isset($st['by']) && is_array($st['by'])) {
          $out['by'] = array('project' => substr((string) ($st['by']['project'] ?? ''), 0, 20),
                             'sat' => substr((string) ($st['by']['sat'] ?? ''), 0, 40),
                             'max_elev' => (float) ($st['by']['max_elev'] ?? 0));
        }
      }
    }
    $this->json($out, 0);
  }

  private function json($data, $maxAge) {
    header('Content-Type: application/json; charset=utf-8');
    header('Access-Control-Allow-Origin: *');
    header($maxAge > 0 ? 'Cache-Control: public, max-age=' . $maxAge : 'Cache-Control: no-store');
    echo json_encode($data);
    exit;
  }
}
