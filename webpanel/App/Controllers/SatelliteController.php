<?php

# Pages:
#
#   /satellite         - the Satellites tab: the live map framed to fill the window, with
#                        the coming passes beside it (tap one to draw its track)
#   /satellite/map     - the live map (App/Static/sat-map.html), framed by /satellite
#   /satellite/map?live=<satellite>
#                      - the same map for one satellite, framed by the Passes page's live decode
#                        panels during a pass
#
# The HTML lives outside public/: it is only served through here, with the station and orbits
# injected. (Until v1.50.1 the tab was behind the 'experimental_features' setting.)
#
# The station position and the scheduler's own TLE file (copied to
# App/Static/orbits.tle by scripts/schedule.sh) are injected into the page,
# so the map shows the same orbits that were used to schedule captures.

namespace App\Controllers;

use Config\Config;
use Lib\View;

class SatelliteController extends \Lib\Controller {
  public function indexAction($args) {
    $pass = $this->loadModel('Pass');
    $pass->getList();
    # the pass in progress and the next ones
    $now = time();
    $coming = array_values(array_filter($pass->list, function ($p) use ($now) {
      return $p['pass_end'] >= $now;
    }));
    # every pass (today on) for the pass box beside the map: what it records (pass_plan.py), its
    # times and result; the Passes page links here with #pass=…
    $info = array();
    foreach ($pass->list as $p) {
      $info[(string) $p['pass_start']] = array(
        'sat' => $p['sat_name'], 'start' => (int) $p['pass_start'], 'end' => (int) $p['pass_end'],
        'max_elev' => (int) $p['max_elev'], 'dir' => $p['direction'], 'az' => $p['pass_start_azimuth'],
        'active' => (bool) $p['is_active'], 'id' => $p['id'] ? (int) $p['id'] : null,
        'fail' => $p['fail_reason'], 'plan' => $p['plan']);
    }
    View::renderTemplate('Satellite/index.html', array_merge($args, array(
      'page' => 'satellite', 'passes' => array_slice($coming, 0, 12), 'ham' => self::hamSats(),
      'pass_info' => $info, 'sat_status' => \Lib\SatStatus::all())));
  }

  # The satellites the station records besides the ISS (setting satellites; the map and the page
  # have the ISS's own entry): name => {norad, sstv, sstv_mode, aprs, long, call, band, downs}, from
  # IMAGE_PATH/live/ham-sats.json (written by schedule.sh with ham_sats.py json); a name without
  # the file's details still gets an entry, so it is on the map.
  public static function hamSats() {
    $names = array();
    foreach (\Lib\Sats::names() as $n) {
      if (preg_match('/^[A-Z0-9-]+$/', $n)) { $names[$n] = true; }
    }
    if (!$names) { return array(); }
    $file = @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/ham-sats.json'), true);
    $out = array();
    foreach (array_keys($names) as $n) {
      $out[$n] = (is_array($file) && isset($file[$n]) && is_array($file[$n])) ? $file[$n] : array();
    }
    return $out;
  }

  public function mapAction($args) {
    $this->servePage('sat-map.html', true);
  }

  private function servePage($file, $with_tle) {

    $static_dir = __DIR__ . '/../Static';
    $html_file = $static_dir . '/' . $file;
    if (!file_exists($html_file)) {
      header('HTTP/1.0 404 Not Found');
      echo '404 - ' . $file . ' asset is missing';
      exit;
    }

    $observer = json_encode(array(
      'lat'   => floatval(Config::BASE_STATION_LAT),
      'lon'   => floatval(Config::BASE_STATION_LON),
      'label' => 'GROUND STATION',
    ));
    $inject = "<script>window.RD1_OBSERVER = " . $observer . ";";
    # the satellites, the ISS like the others (v1.12.0), each in its own colour; live APRS stations
    $inject .= "\nwindow.RD1_APRS = " . (\Lib\Sats::names() ? 'true' : 'false') . ";";
    $inject .= "\nwindow.RD1_SC = " . json_encode(\Lib\Sats::forJs(), JSON_HEX_TAG | JSON_HEX_AMP | JSON_HEX_APOS | JSON_HEX_QUOT) . ";";
    $inject .= "\nwindow.RD1_HAM = " . json_encode((object) self::hamSats(), JSON_HEX_TAG | JSON_HEX_AMP | JSON_HEX_APOS | JSON_HEX_QUOT) . ";";
    # the visitor's language for the map's own text
    $inject .= "\nwindow.RD1_LANG = " . json_encode(\Lib\Lang::strings(), JSON_HEX_TAG | JSON_HEX_AMP | JSON_HEX_APOS | JSON_HEX_QUOT) . ";";

    if ($with_tle) {
      $tle_file = $static_dir . '/orbits.tle';
      $tle = is_readable($tle_file) ? file_get_contents($tle_file) : '';
      # JSON_HEX_* keeps the injected text from closing the <script> tag
      $flags = JSON_HEX_TAG | JSON_HEX_AMP | JSON_HEX_APOS | JSON_HEX_QUOT;
      $inject .= "\nwindow.RD1_TLE = " . json_encode($tle, $flags) . ";";
    }
    $inject .= "</script>\n</head>";

    header('Content-Type: text/html; charset=utf-8');
    echo str_replace('</head>', $inject, file_get_contents($html_file));
  }
}

?>
