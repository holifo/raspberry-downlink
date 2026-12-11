<?php

# About tab (/about; menu "About"): at the top the station and its software (installed version, the
# update check's result from Lib\Update, credits), then the ISS when iss_sstv is on: its card, its
# amateur radio and the year's ARISS SSTV events (ISS / ISS_EVENTS / ISS_SOURCES), the antenna
# calculators, the changes and the sources. Update ISS_EVENTS (and CHECKED) when ARISS announces
# an event.

namespace App\Controllers;

use Lib\View;

class AboutController extends \Lib\Controller {
  # when the facts below were last checked against the sources
  const CHECKED = '2026-12-11';

  # the ISS (iss_sstv)
  const ISS = array('name' => 'International Space Station', 'short' => 'ISS', 'launch' => '1998-11-20',
                    'crewed' => '2000-11-02', 'site' => 'Baikonur', 'cospar' => '1998-067A', 'norad' => 25544);
  # ARISS SSTV events of the year: dates, frequency (MHz), mode; 'note' = a language key
  const ISS_EVENTS = array(
    array('name' => 'Series 31', 'from' => '2026-04-10', 'to' => '2026-04-14', 'freq' => '437.550', 'mode' => 'Robot 36'),
    array('name' => 'Series 32', 'from' => '2026-05-08', 'to' => '2026-05-12', 'freq' => '437.550', 'mode' => 'Robot 36'),
    array('name' => 'Series 33', 'from' => '2026-10-02', 'to' => '2026-10-06', 'freq' => '437.550', 'mode' => 'Robot 36'),
    array('name' => 'Series 34', 'from' => '2026-10-22', 'to' => '2026-10-26', 'freq' => '437.550', 'mode' => 'Robot 36'),
    array('name' => 'Series 35', 'from' => '2026-11-09', 'to' => '2026-11-16', 'freq' => '437.550', 'mode' => 'Robot 36'),
  );
  # credits for the Antennas tab's formulas (antennas.js), listed under the tab and in Sources
  const ANT_SOURCES = array(
    array('John Coppens ON6JC: QFH calculator (the formulas used here)', 'https://jcoppens.com/ant/qfh/calc.en.php'),
    array('John Coppens ON6JC: QFH construction and matching', 'https://jcoppens.com/ant/qfh/index.en.php'),
    array('KF8EEZ: QFH calculator port (used to check the results)', 'https://kf8eez.github.io/qfh-antenna/static/verify.html'),
  );

  const ISS_SOURCES = array(
    array('ARISS: current status of ISS stations', 'https://www.ariss.org/current-status-of-iss-stations.HTML'),
    array('AMSAT: amateur radio on the ISS', 'https://www.amsat.org/amateur-radio-on-the-iss/'),
    array('AMSAT News Service: ARISS SSTV Series 31 and 32', 'https://www.amsat.org/?p=64506'),
    array('AMSAT-UK: ISS Slow Scan TV Oct 22-26', 'https://amsat-uk.org/tag/iss'),
    array('IARU Region 1: ARSPEX news', 'https://www.iaru-r1.org/about-us/committees-and-working-groups/arspex/'),
    array('NASA: the station deorbit spacecraft', 'https://www.nasa.gov/blogs/spacestation/2023/09/20/nasa-seeks-proposals-from-us-industry-for-station-deorbit-spacecraft'),
  );

  public function indexAction($args) {
    $now = time();
    $iss = null;
    if (defined('Config\\Config::ISS_SSTV') && \Config\Config::ISS_SSTV) {
      $iss = array_merge(self::ISS, array(
        'ts' => strtotime(self::ISS['launch'] . ' 12:00'),
        'crewed_ts' => strtotime(self::ISS['crewed'] . ' 12:00'),
        'years' => round(($now - strtotime(self::ISS['launch'] . ' 12:00')) / 86400 / 365.25, 1),
        'events' => array_map(function ($e) use ($now) {
          return array_merge($e, array('from_ts' => strtotime($e['from'] . ' 12:00'), 'to_ts' => strtotime($e['to'] . ' 12:00'),
                                       'past' => strtotime($e['to'] . ' 23:59') < $now));
        }, self::ISS_EVENTS),
        'freq' => defined('Config\\Config::ISS_SSTV_FREQ') ? \Config\Config::ISS_SSTV_FREQ : '437.550',
        'sources' => self::ISS_SOURCES,
      ));
    }
    View::renderTemplate('About/index.html', array_merge($args, array(
      'page' => 'about', 'ant' => self::antennaPresets($args), 'update' => \Lib\Update::status(), 'photo' => self::photo(), 'ant_sources' => self::ANT_SOURCES, 'iss' => $iss,
      # release notes (Lib\Changelog reads CHANGELOG.md, copied next to the web panel by the install)
      'changes' => \Lib\Changelog::releases('https://github.com/holifo/raspberry-downlink'),
      'checked' => strtotime(self::CHECKED . ' 12:00'))));
  }

  # Frequency presets for the Antennas tab (antennas.js): the station's own downlinks, so a
  # changed setting (iss_sstv_frequency, iss_aprs_frequency, iss_voice_frequency) shows here too.
  # It opens on the ISS's SSTV frequency with a QFH.
  private static function antennaPresets($args) {
    $c = function ($n, $d) { return defined('Config\\Config::' . $n) ? (string) constant('Config\\Config::' . $n) : $d; };
    $p = array(array('name' => 'ISS SSTV', 'f' => $c('ISS_SSTV_FREQ', '437.550'), 'c' => 'iss', 'type' => null));
    $p[] = array('name' => 'ISS APRS', 'f' => $c('ISS_APRS_FREQ', '437.825'), 'c' => 'iss', 'type' => null);
    $voice = $c('ISS_VOICE_FREQ', '145.800');
    if ($voice != $p[0]['f']) { $p[] = array('name' => 'ISS voice / 2 m', 'f' => $voice, 'c' => 'ham', 'type' => null); }
    return array('presets' => $p, 'freq' => $p[0]['f'], 'type' => 'qfh');
  }

  # The station photo for the Station tab (scripts/station_photo.sh writes IMAGE_PATH/station/photo.jpg
  # and photo.json with the caption); null when there is none.
  private static function photo() {
    $dir = \Config\Config::IMAGE_PATH . '/station';
    $f = $dir . '/photo.jpg';
    if (!is_file($f)) { return null; }
    $meta = @json_decode((string) @file_get_contents($dir . '/photo.json'), true);
    $size = @getimagesize($f);
    return [
      'url' => '/images/station/photo.jpg?v=' . filemtime($f),
      'caption' => is_array($meta) && isset($meta['caption']) ? (string) $meta['caption'] : '',
      'w' => $size ? $size[0] : null,
      'h' => $size ? $size[1] : null,
    ];
  }
}

?>
