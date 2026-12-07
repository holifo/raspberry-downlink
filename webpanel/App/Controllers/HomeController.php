<?php

namespace App\Controllers;

use Lib\View;
use Config\Config;

# Home tab (v2.15.0): the station at a glance, for both halves of the site. The status line and
# the countdown are filled in by public/assets/js/home.js from /log/stats; everything else is
# worked out here from the database, the daily map files, the update check and space.json
# (scripts/space_weather.sh). The site opens here: Lib\Router's default controller is "home".
class HomeController extends \Lib\Controller {
  const NEXT = 6;            # upcoming passes listed
  const FAILED_IN_A_ROW = 3; # this many failed Meteor passes in a row: a warning (like Passes)
  const EVENT_DAYS = 30;     # SSTV events this many days ahead are announced
  const SYNODIC = 29.530588853;
  const NEW_MOON = 947182440;   # 2000-01-06 18:14 UTC, a known new moon

  public function indexAction($args) {
    $db = $this->loadModel('Pass');
    $now = time();
    $day0 = strtotime('today');

    $upcoming = $db->upcoming(self::NEXT);
    $best = $db->bestWithin(24 * 3600);

    # today: passes over and how many gave something, per half
    $today = array('weather' => array('done' => 0, 'ok' => 0), 'amateur' => array('done' => 0, 'ok' => 0));
    foreach ($db->finishedSince($day0) as $r) {
      $k = \Lib\Cat::isWeather($r['sat_name']) ? 'weather' : 'amateur';
      if (($r['fail_reason'] ?? '') === 'daylight_only') continue;   # nothing to receive, not a failure
      $today[$k]['done']++;
      if (!empty($r['id']) && intval($r['decoded'] ?? 1) === 1) $today[$k]['ok']++;
    }

    $cap = $this->loadModel('Capture');
    # the weather half's newest pass and newest geostationary full disk, then the amateur half's
    $latest = array('weather' => $cap->latest('weather', false), 'geo' => $cap->latest('weather', true),
                    'amateur' => $cap->latest('amateur'));
    $quality = $cap->averageQuality(7);

    # station warnings: Meteor passes failing in a row, an update, upcoming SSTV events,
    # a Meteor sending only daylight channels
    $notes = array();
    $recent = $db->recentResults(self::FAILED_IN_A_ROW);
    $failed = array_filter($recent, function ($r) { return empty($r['id']) || !empty($r['fail_reason']); });
    if (count($recent) == self::FAILED_IN_A_ROW && count($failed) == count($recent)) {
      $notes[] = array('kind' => 'danger', 'key' => 'home_n_failing', 'n' => count($recent), 'link' => '/passes?cat=weather');
    }
    $upd = \Lib\Update::status();
    if ($upd && in_array($upd['status'], array('update', 'install'))) {
      $notes[] = array('kind' => 'info', 'key' => $upd['status'] == 'update' ? 'home_n_update' : 'home_n_install',
                       'version' => $upd['latest'] ?? ($upd['repo'] ?? ''), 'link' => '/about#station');
    }
    foreach ($this->alerts($now) as $a) { $notes[] = $a; }
    foreach ($this->events($now) as $e) { $notes[] = $e; }
    # the geostationary dish (receive_geo.sh): a problem, or a receiver that stopped writing its state
    $geo = CapturesController::geoStatus();
    if ($geo && (($geo['state'] ?? '') === 'error' || ($geo['state'] ?? '') === 'stopped')) {
      $notes[] = array('kind' => 'danger', 'key' => 'home_n_geo', 'sat' => $geo['sat'],
                       'detail' => (string) ($geo['why'] ?? ''), 'link' => '/captures?cat=weather');
    }
    foreach ($cap->meteorChannels() as $sat => $ch) {
      if ($ch !== '' && !preg_match('/[456]/', $ch)) {
        $notes[] = array('kind' => 'info', 'key' => 'home_n_daylight', 'sat' => $sat,
                         'channels' => implode(', ', str_split($ch)));
      }
    }

    View::renderTemplate('Home/index.html', array_merge($args, array(
      'page' => 'home',
      'upcoming' => $upcoming,
      'best' => $best,
      'done_today' => $today,
      'latest' => $latest,
      'quality' => $quality,
      'maps' => $this->dailyMaps(),
      'notes' => $notes,
      'sky' => $this->sky($now),
      'space' => $this->space($now),
      'amateur_on' => \Lib\Cat::amateurOn(),
    )));
  }

  # today's (else the newest) weather and amateur daily maps
  private function dailyMaps() {
    $out = array();
    $dir = Config::IMAGE_PATH . '/daily/meteor';
    $jsons = glob($dir . '/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].json') ?: array();
    rsort($jsons);
    foreach (array_slice($jsons, 0, 2) as $j) {
      $date = basename($j, '.json');
      foreach (array('day', 'night') as $kind) {
        $f = $dir . '/thumb/' . $date . '-' . $kind . '.jpg';
        if (is_file($f)) {
          $out['weather'] = array('date' => $date, 'kind' => $kind, 'thumb' => $f . '?v=' . filemtime($f));
          break 2;
        }
      }
    }
    $dir = Config::IMAGE_PATH . '/daily/amateur';
    $thumbs = glob($dir . '/thumb/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].jpg') ?: array();
    rsort($thumbs);
    if ($thumbs) {
      $out['amateur'] = array('date' => basename($thumbs[0], '.jpg'), 'thumb' => $thumbs[0] . '?v=' . filemtime($thumbs[0]));
    }
    return $out;
  }

  # ARISS SSTV events (About tab's list, with the ISS on) and amateur satellites' event windows
  # (ham_sats NAME@FROM..TO) that are on now or start within EVENT_DAYS
  private function events($now) {
    $out = array();
    $soon = $now + self::EVENT_DAYS * 86400;
    if (defined('Config\\Config::ISS_SSTV') && Config::ISS_SSTV) {
      foreach (AboutController::ISS_EVENTS as $e) {
        $from = strtotime($e['from'] . ' 00:00'); $to = strtotime($e['to'] . ' 23:59');
        if ($to >= $now && $from <= $soon) {
          $out[] = array('kind' => 'event', 'key' => $from <= $now ? 'home_n_event_now' : 'home_n_event',
                         'sat' => 'ISS', 'name' => $e['name'], 'from' => $from, 'to' => $to,
                         'freq' => $e['freq'], 'mode' => $e['mode'], 'link' => '/about?cat=amateur#iss');
        }
      }
    }
    $ham = defined('Config\\Config::HAM_SATS') ? Config::HAM_SATS : '';
    if (preg_match_all('/([A-Z0-9.-]+)@(\d{4}-\d{2}-\d{2})\.\.(\d{4}-\d{2}-\d{2})/i', $ham, $m, PREG_SET_ORDER)) {
      foreach ($m as $x) {
        $from = strtotime($x[2] . ' 00:00'); $to = strtotime($x[3] . ' 23:59');
        if ($to >= $now && $from <= $soon) {
          $out[] = array('kind' => 'event', 'key' => $from <= $now ? 'home_n_event_now' : 'home_n_event',
                         'sat' => strtoupper($x[1]), 'name' => 'SSTV', 'from' => $from, 'to' => $to,
                         'freq' => '', 'mode' => '', 'link' => '/passes?cat=amateur');
        }
      }
    }
    usort($out, function ($a, $b) { return $a['from'] - $b['from']; });
    return $out;
  }

  # sunrise, sunset, twilight and the moon at the station (PHP's own sun calculator; the moon's
  # age from a known new moon, good to a few hours)
  private function sky($now) {
    $lat = floatval(Config::BASE_STATION_LAT); $lon = floatval(Config::BASE_STATION_LON);
    $sun = @date_sun_info(strtotime('today 12:00'), $lat, $lon) ?: array();
    $pick = function ($k) use ($sun) { return (isset($sun[$k]) && is_int($sun[$k])) ? $sun[$k] : null; };
    $age = fmod(($now - self::NEW_MOON) / 86400, self::SYNODIC);
    if ($age < 0) $age += self::SYNODIC;
    $illum = (1 - cos(2 * M_PI * $age / self::SYNODIC)) / 2;
    $phases = array('new', 'waxing_crescent', 'first_quarter', 'waxing_gibbous', 'full',
                    'waning_gibbous', 'last_quarter', 'waning_crescent');
    $phase = $phases[((int) floor(($age / self::SYNODIC) * 8 + 0.5)) % 8];
    $next_full = $now + (int) ((fmod(self::SYNODIC / 2 - $age + self::SYNODIC, self::SYNODIC)) * 86400);
    $next_new = $now + (int) ((self::SYNODIC - $age) * 86400);
    return array(
      'sunrise' => $pick('sunrise'), 'sunset' => $pick('sunset'),
      'dawn' => $pick('civil_twilight_begin'), 'dusk' => $pick('civil_twilight_end'),
      'up' => ($pick('sunrise') && $pick('sunset')) ? ($now >= $pick('sunrise') && $now < $pick('sunset')) : null,
      'moon_age' => round($age, 1), 'moon_illum' => (int) round($illum * 100), 'moon_phase' => $phase,
      'moon_waxing' => $age < self::SYNODIC / 2, 'next_full' => $next_full, 'next_new' => $next_new,
    );
  }

  # space weather (scripts/space_weather.sh, hourly, setting space_weather): NOAA SWPC's planetary
  # K index now, its highest in the last 24 h and in the next 24 h's forecast
  # station problems found by scripts/alerts.sh (every 10 minutes; live/alerts.json, v2.17.0) and
  # the nightly backup's result (live/backup.json); 'passes' is already home_n_failing
  const ALERT_KEYS = ['sdr', 'disk', 'hot', 'power', 'orbits', 'cert'];
  private function alerts($now) {
    $out = array();
    $live = Config::IMAGE_PATH . '/live/';
    $a = @json_decode((string) @file_get_contents($live . 'alerts.json'), true);
    if (is_array($a) && ($a['made'] ?? 0) > $now - 3600) {
      foreach ($a['alerts'] ?? array() as $al) {
        if (in_array($al['key'] ?? '', self::ALERT_KEYS, true)) {
          $out[] = array('kind' => 'danger', 'key' => 'home_a_' . $al['key'], 'detail' => (string) ($al['text'] ?? ''),
                         'link' => '/log');
        }
      }
    }
    $b = @json_decode((string) @file_get_contents($live . 'backup.json'), true);
    if (is_array($b)) {
      if (empty($b['ok'])) {
        $out[] = array('kind' => 'danger', 'key' => 'home_a_backup', 'detail' => (string) ($b['text'] ?? ''), 'link' => '/log');
      } elseif (($b['made'] ?? 0) < $now - 2 * 86400) {
        $out[] = array('kind' => 'info', 'key' => 'home_a_backup_old', 'detail' => (string) ($b['file'] ?? ''));
      }
    }
    return $out;
  }

  private function space($now) {
    if (defined('Config\\Config::SPACE_WEATHER') && !Config::SPACE_WEATHER) return null;
    $j = @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/space.json'), true);
    if (!is_array($j) || !isset($j['kp'])) return array('none' => true);
    $kp = floatval($j['kp']);
    $level = function ($k) {
      if ($k === null) return null;
      if ($k >= 5) return array('storm', 'G' . min(5, (int) floor($k) - 4));
      if ($k >= 4) return array('active', '');
      return array('quiet', '');
    };
    return array(
      'kp' => round($kp, 1), 'time' => isset($j['kp_time']) ? (int) $j['kp_time'] : null,
      'level' => $level($kp),
      'max24' => isset($j['max24']) ? round(floatval($j['max24']), 1) : null,
      'forecast' => isset($j['forecast']) ? round(floatval($j['forecast']), 1) : null,
      'forecast_level' => isset($j['forecast']) ? $level(floatval($j['forecast'])) : null,
      'made' => (int) ($j['made'] ?? 0),
      'stale' => ($now - (int) ($j['made'] ?? 0)) > 6 * 3600,
    );
  }

  # the phone app's manifest (v2.17.0): /home/manifest, linked from every page
  public function manifestAction($args) {
    header('Content-Type: application/manifest+json');
    header('Cache-Control: max-age=86400');
    echo json_encode(array(
      'name' => 'Raspberry-Downlink · ' . Config::STATION_TITLE,
      'short_name' => 'Downlink',
      'description' => 'Weather and amateur satellite ground station',
      'start_url' => '/home?app=1',
      'scope' => '/',
      'display' => 'standalone',
      'background_color' => '#0b1220',
      'theme_color' => '#0b1220',
      'icons' => array(
        array('src' => '/assets/web_img/icon-192.png', 'sizes' => '192x192', 'type' => 'image/png'),
        array('src' => '/assets/web_img/icon-512.png', 'sizes' => '512x512', 'type' => 'image/png'),
        array('src' => '/assets/web_img/icon-maskable-512.png', 'sizes' => '512x512', 'type' => 'image/png', 'purpose' => 'maskable'),
      ),
    ), JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
  }

  # what the notifications need (assets/js/notify.js polls it every 5 minutes): the passes of the
  # next 3 hours and the newest capture of each half
  public function upcomingAction($args) {
    header('Content-Type: application/json');
    header('Cache-Control: no-store');
    $now = time();
    $q = $this->db_conn->query("SELECT sat_name, pass_start, pass_end, max_elev FROM predict_passes
                                WHERE is_active = 1 AND pass_start > $now AND pass_start < " . ($now + 3 * 3600) . "
                                ORDER BY pass_start LIMIT 20;");
    $passes = array();
    while ($q && ($r = $q->fetchArray(SQLITE3_ASSOC))) {
      $passes[] = array('sat' => $r['sat_name'], 'start' => (int) $r['pass_start'], 'end' => (int) $r['pass_end'],
                        'el' => (int) round($r['max_elev']), 'cat' => \Lib\Cat::isWeather($r['sat_name']) ? 'weather' : 'amateur');
    }
    $cap = $this->loadModel('Capture');
    $latest = array();
    foreach (array('weather', 'amateur') as $c) {
      $l = $cap->latest($c);
      if ($l) {
        $latest[$c] = array('id' => (int) $l['id'], 'sat' => $l['sat_name'], 'start' => (int) $l['pass_start'],
                            'count' => (int) $l['img_count'],
                            'thumb' => '/images/thumb/' . $l['file_path'] . '-website-thumbnail.jpg');
      }
    }
    echo json_encode(array('now' => $now, 'passes' => $passes, 'latest' => $latest), JSON_UNESCAPED_SLASHES);
  }
}

?>
