<?php

# Pages:
#
#   /satellite         - the Satellites tab: the live map framed to fill the window, with
#                        the coming passes beside it (tap one to draw its track)
#   /satellite/map     - Meteor live map (App/Static/meteor-map.html), framed by /satellite
#   /satellite/map?cat=weather|amateur
#                      - only the Meteors, or only the ISS and the other amateur satellites
#                        (the Satellites tab passes the half of the site shown, Lib\Cat)
#   /satellite/map?live=<satellite>
#                      - the same map for one satellite, framed by the Passes page's live decode
#                        panels during a pass
#
# The HTML lives outside public/: it is only served through here, with the station and orbits
# injected. (Until v1.50.1 the tab was behind the 'experimental_features' setting.)
#
# The station position and the scheduler's own TLE file (copied to
# App/Static/meteor.tle by scripts/schedule.sh) are injected into the page,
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
    # only the half of the site shown (Lib\Cat): the Meteors, or the ISS and the other amateur sats
    $weather = \Lib\Cat::current() === 'weather';
    $coming = array_values(array_filter($pass->list, function ($p) use ($now, $weather) {
      return $p['pass_end'] >= $now && \Lib\Cat::isWeather($p['sat_name']) === $weather;
    }));
    # every pass of the half shown (today on) for the pass box beside the map: what it records
    # (pass_plan.py), its times and result; the Passes page links here with #pass=…
    $info = array();
    foreach ($pass->list as $p) {
      if (\Lib\Cat::isWeather($p['sat_name']) !== $weather) { continue; }
      $info[(string) $p['pass_start']] = array(
        'sat' => $p['sat_name'], 'start' => (int) $p['pass_start'], 'end' => (int) $p['pass_end'],
        'max_elev' => (int) $p['max_elev'], 'dir' => $p['direction'], 'az' => $p['pass_start_azimuth'],
        'active' => (bool) $p['is_active'], 'id' => $p['id'] ? (int) $p['id'] : null,
        'fail' => $p['fail_reason'], 'quality' => $p['quality'], 'plan' => $p['plan']);
    }
    View::renderTemplate('Satellite/index.html', array_merge($args, array(
      'page' => 'satellite', 'passes' => array_slice($coming, 0, 12), 'ham' => self::hamSats(),
      'pass_info' => $info,
      # the geostationary dish's satellite (weather half): a state line above the map
      'geo' => \Lib\Cat::current() === 'weather' ? CapturesController::geoStatus() : null)));
  }

  # The other amateur satellites the station records (ham_sats): name => {norad, sstv, sstv_mode,
  # aprs, long, call, band}, from IMAGE_PATH/ham-sats.json (written by schedule.sh with
  # ham_sats.py json), only those the setting still names; a name without the file's details
  # still gets an entry, so it is on the map.
  public static function hamSats() {
    $setting = defined('Config\\Config::HAM_SATS') ? Config::HAM_SATS : '';
    $names = array();
    foreach (preg_split('/\s+/', strtoupper(trim((string) $setting))) as $w) {
      $n = preg_replace('/@.*$/', '', $w);
      if ($n !== '' && preg_match('/^[A-Z0-9-]+$/', $n)) { $names[$n] = true; }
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
    $this->servePage('meteor-map.html', true);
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
    $inject .= "\nwindow.RD1_ISS = " . (Config::ISS_SSTV ? 'true' : 'false') . ";";
    $inject .= "\nwindow.RD1_APRS = " . (Config::ISS_SSTV && defined('Config\\Config::ISS_APRS') && Config::ISS_APRS ? 'true' : 'false') . ";";
    # the other amateur satellites (ham_sats): on the map in pink, with their passes
    $inject .= "\nwindow.RD1_HAM = " . json_encode((object) self::hamSats(), JSON_HEX_TAG | JSON_HEX_AMP | JSON_HEX_APOS | JSON_HEX_QUOT) . ";";
    # the geostationary dish's satellite (geo_sat): a fixed point over the equator, in the weather half
    $geo = CapturesController::geoStatus();
    if ($geo && isset($geo['lon'])) {
      $g = array_intersect_key($geo, array_flip(array('sat', 'lon', 'mode', 'mhz', 'az', 'el', 'state', 'lock', 'snr')));
      $inject .= "\nwindow.RD1_GEO = " . json_encode($g, JSON_HEX_TAG | JSON_HEX_AMP | JSON_HEX_APOS | JSON_HEX_QUOT) . ";";
    }
    # the visitor's language for the map's own text
    $inject .= "\nwindow.RD1_LANG = " . json_encode(\Lib\Lang::strings(), JSON_HEX_TAG | JSON_HEX_AMP | JSON_HEX_APOS | JSON_HEX_QUOT) . ";";

    if ($with_tle) {
      $tle_file = $static_dir . '/meteor.tle';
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
