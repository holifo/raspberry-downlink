<?php

namespace App\Models;
use Config\Config;

class Capture extends \Lib\Model {
  public $enhancements;
  public $image_path;
  public $start_epoch;
  public $travel_direction;
  public $gain;
  public $info = [];

  # the amateur captures: sat_type 3 (pictures) and 4 (APRS stations only). Weather captures left
  # from before the split (sat_type 0-2, on a station that kept them here) are Raspberry-SatWX's
  # business: only Admin > Captures lists them, so they can be deleted.
  const AMATEUR = 'decoded_passes.sat_type >= 3';
  # rows from before the split may carry the satellite in decoded_passes only
  const SAT_NAME = 'COALESCE(decoded_passes.sat_name, predict_passes.sat_name)';
  const MAX_ELEV = 'COALESCE(predict_passes.max_elev, decoded_passes.elev)';

  # get a list of captures for the given page and number per page ($all: the old weather rows too)
  public function getList($page, $img_per_page, $all = false) {
    $where = $all ? '1' : self::AMATEUR;
    $query = $this->db_conn->prepare("SELECT decoded_passes.id,
                                             decoded_passes.pass_start,
                                             file_path,
                                             sat_type,
                                             img_count,
                                             IFNULL(decoded_passes.stations, CASE WHEN sat_type = 4 THEN img_count ELSE 0 END) AS stations,
                                             IFNULL(decoded, 1) AS decoded,
                                             gain,
                                             " . self::SAT_NAME . " AS sat_name,
                                             " . self::MAX_ELEV . " AS max_elev,
                                             predict_passes.pass_start_azimuth,
                                             predict_passes.direction,
                                             predict_passes.azimuth_at_max,
                                             predict_passes.fail_reason
                                             FROM decoded_passes
                                             LEFT JOIN predict_passes
                                               ON predict_passes.pass_start = decoded_passes.pass_start
                                             WHERE $where AND (predict_passes.pass_start IS NOT NULL OR decoded_passes.sat_name IS NOT NULL)
                                             ORDER BY decoded_passes.pass_start DESC LIMIT ? OFFSET ?;");
    $query->bindValue(1, $img_per_page);
    $query->bindValue(2, $img_per_page * ($page-1));
    $result = $query->execute();

    $captures = [];
    while ($row = $result->fetchArray(SQLITE3_ASSOC)) {
      # voice (receive_sat.sh) and the cross-band repeater: the card says so
      $row['voice'] = is_file(Config::IMAGE_PATH . '/' . $row['file_path'] . '-voice.json')
                      || is_file(Config::IMAGE_PATH . '/' . $row['file_path'] . '-repeater.json');
      $captures[] = $row;
    }

    $this->list = $captures;
  }

  # number of pages ($all as for getList)
  public function totalPages($images_per_page, $all = false) {
    $n = $this->db_conn->querySingle("SELECT count() FROM decoded_passes WHERE " . ($all ? '1' : self::AMATEUR) . ";");
    return max(1, ceil($n / $images_per_page));
  }

  # Home tab (v2.15.0): the newest decoded capture, with its satellite and elevation
  public function latest() {
    $row = $this->db_conn->querySingle("SELECT decoded_passes.id, decoded_passes.pass_start, decoded_passes.file_path,
                                               decoded_passes.sat_type, decoded_passes.img_count,
                                               " . self::SAT_NAME . " AS sat_name, " . self::MAX_ELEV . " AS max_elev
                                        FROM decoded_passes LEFT JOIN predict_passes ON predict_passes.pass_start = decoded_passes.pass_start
                                        WHERE " . self::AMATEUR . " AND IFNULL(decoded_passes.decoded, 1) = 1
                                        ORDER BY decoded_passes.pass_start DESC LIMIT 1", true);
    if (!$row) return null;
    if (empty($row['sat_name'])) $row['sat_name'] = preg_replace('/-\d{8}-\d{6}$/', '', basename($row['file_path']));
    return $row;
  }

  # every capture since $days days ago, oldest first, for the page's overview (KPIs and the pass
  # chart): pass_start, sat_name, sat_type, img_count, stations, decoded, max_elev, voice
  public $history = [];
  public function getHistory($days = 30) {
    $since = time() - $days * 86400;
    $result = $this->db_conn->query("SELECT decoded_passes.id, decoded_passes.pass_start, decoded_passes.sat_type,
                                            IFNULL(decoded_passes.img_count, 0) AS img_count,
                                            IFNULL(decoded_passes.stations, CASE WHEN decoded_passes.sat_type = 4 THEN decoded_passes.img_count ELSE 0 END) AS stations,
                                            IFNULL(decoded_passes.decoded, 1) AS decoded,
                                            decoded_passes.file_path,
                                            " . self::SAT_NAME . " AS sat_name, " . self::MAX_ELEV . " AS max_elev
                                     FROM decoded_passes
                                     LEFT JOIN predict_passes ON predict_passes.pass_start = decoded_passes.pass_start
                                     WHERE " . self::AMATEUR . " AND decoded_passes.pass_start > $since
                                     ORDER BY decoded_passes.pass_start ASC;");
    $out = [];
    while ($result && ($row = $result->fetchArray(SQLITE3_ASSOC))) {
      $row['voice'] = is_file(Config::IMAGE_PATH . '/' . $row['file_path'] . '-voice.json')
                      || is_file(Config::IMAGE_PATH . '/' . $row['file_path'] . '-repeater.json');
      $out[] = $row;
    }
    $this->history = $out;
    $this->since = $since;
  }
  public $since = 0;

  # get the enhancements for the particular capture
  public function getEnhancements($id) {
    $query = $this->db_conn->prepare('SELECT sat_type,
                                             file_path,
                                             img_count,
                                             has_spectrogram,
                                             has_polar_az_el,
                                             has_polar_direction
                                      FROM decoded_passes
                                      WHERE id = ?;');
    $query->bindValue(1, $id);
    $result = $query->execute();
    $pass = $result->fetchArray();

    $enhancements = [];
    $prefix = Config::IMAGE_PATH . '/' . $pass['file_path'] . '-';
    # APRS (sat_type 4, or a pass with pictures and stations): the map of the stations heard comes
    # first, and the pass's data file (aprs_pass.py) gives the station and packet lists
    $this->sat_type = (int) $pass['sat_type'];
    $this->img_count = (int) $pass['img_count'];
    if ($this->sat_type == 4) {
      if (file_exists($prefix . 'aprs-map.png')) { $enhancements[] = '-aprs-map.png'; }
      $data = @json_decode((string) @file_get_contents($prefix . 'aprs.json'), true);
      if (is_array($data)) {
        $this->aprs = array('stations' => array_slice($data['stations'] ?? array(), 0, 300),
                            'packets' => array_slice($data['packets'] ?? array(), 0, 500),
                            'frequency' => $data['frequency'] ?? null);
      }
    }
    # ISS voice (receive_sat.sh, voice_clean.py): the stretches with someone talking, noise-filtered;
    # 'voice' on 145.800 from its own dongle, 'repeater' (437.800, people talking through the ISS's
    # cross-band repeater) from the whole-band recording
    foreach (['voice', 'repeater'] as $kind) {
      $data = @json_decode((string) @file_get_contents($prefix . $kind . '.json'), true);
      if (!is_array($data) || empty($data['segments'])) { continue; }
      $segs = array();
      foreach (array_slice($data['segments'], 0, 200) as $sg) {
        $segs[] = array('t' => (int) round((float) ($sg['t'] ?? 0)), 'dur' => (float) ($sg['dur'] ?? 0),
                        'at' => (float) ($sg['at'] ?? 0),
                        'kind' => in_array($sg['kind'] ?? 'voice', ['voice', 'tones', 'carrier'], true) ? ($sg['kind'] ?? 'voice') : 'voice');
      }
      $this->voices[] = array('kind' => $kind, 'segments' => $segs,
                              'voice_s' => (float) ($data['voice_s'] ?? 0),
                              'frequency' => $data['frequency'] ?? null,
                              'raw' => file_exists($prefix . $kind . '-raw.m4a'));
      if (file_exists($prefix . $kind . '.png')) { $enhancements[] = '-' . $kind . '.png'; }
    }
    # pictures amateur satellites sent as data (digital_decode.py, v2.12.0): what each one is and
    # how many frames each channel gave
    $data = @json_decode((string) @file_get_contents($prefix . 'digital.json'), true);
    if (is_array($data) && !empty($data['channels'])) {
      $names = array();
      $chans = array();
      foreach (array_slice($data['channels'], 0, 8) as $c) {
        $chans[] = array('mhz' => (float) ($c['mhz'] ?? 0), 'proto' => (string) ($c['proto'] ?? ''),
                         'frames' => (int) ($c['frames'] ?? 0), 'pictures' => count($c['pictures'] ?? array()),
                         # genesis (v2.23.0): packets by kind and the baud rate heard
                         'telemetry' => (int) ($c['kinds']['telemetry'] ?? 0), 'ssdv' => (int) ($c['kinds']['ssdv'] ?? 0),
                         'baud' => (int) ($c['baud'] ?? 0),
                         # usp / geoscan (v1.1.0): the satellite's telemetry, read by SatsDecoder
                         'tlm' => self::telemetry($c['tlm'] ?? null),
                         # Morse heard in the channel (morse.py, v1.29.0)
                         'morse' => self::morse($c['morse'] ?? null));
        foreach (array_slice($c['pictures'] ?? array(), 0, 100) as $p) {
          $names['DIGI_' . (int) ($p['n'] ?? 0)] = (string) ($p['what'] ?? '');
        }
      }
      $this->digital = array('channels' => $chans, 'names' => $names);
    }
    $others = [];
    foreach (glob(addcslashes($prefix, '*?[') . '*.jpg') ?: [] as $file) {
      $e = '-' . substr($file, strlen($prefix));
      if (in_array($e, $enhancements) || in_array($e, ['-website-thumbnail.jpg', '-polar-azel.jpg',
                                                         '-spectrogram-full.jpg', '-spectrogram-channel.jpg',
                                                         '-spectrogram-2m-full.jpg', '-spectrogram-2m-channel.jpg',
                                                         '-spectrogram-70cm-full.jpg', '-spectrogram-70cm-channel.jpg'])
          || preg_match('/^-spectrogram(-2m|-70cm)?-ch-[0-9.]+\.jpg$/', $e)) { continue; }
      $others[] = $e;
    }
    sort($others, SORT_NATURAL);    # SSTV_2 before SSTV_10
    $enhancements = array_merge($enhancements, $others);

    # capture spectrogram if one exists
    if ($pass['has_spectrogram'] == '1') {
      array_push($enhancements, '-spectrogram.png');
      # the full-resolution pictures spectrogram.py writes next to it (v1.44.0)
      foreach (['-spectrogram-channel.jpg', '-spectrogram-full.jpg'] as $e) {
        if (file_exists($prefix . substr($e, 1))) { $enhancements[] = $e; }
      }
      $enhancements = array_merge($enhancements, self::channels($prefix, '-spectrogram'));
    }
    # the satellite's other band, recorded beside the pass (receive_sat.sh, v1.5.0; the ISS's 2 m
    # voice since v2.6.0)
    foreach (['2m', '70cm'] as $b) {
      if (!file_exists($prefix . 'spectrogram-' . $b . '.png')) { continue; }
      foreach (['.png', '-channel.jpg', '-full.jpg'] as $x) {
        $e = '-spectrogram-' . $b . $x;
        if (file_exists($prefix . substr($e, 1))) { $enhancements[] = $e; }
      }
      $enhancements = array_merge($enhancements, self::channels($prefix, '-spectrogram-' . $b));
    }
    # capture polar azimuth elevation graph if one exists
    if ($pass['has_polar_az_el'] == '1') {
      array_push($enhancements, '-polar-azel.jpg');
    }
    # capture polar direction graph if one exists
    if ($pass['has_polar_direction'] == '1') {
      array_push($enhancements, '-polar-direction.png');
    }

    $this->enhancements = $enhancements;
  }

  # the other channels of a band, Doppler removed (-spectrogram-ch-437.550.jpg, v1.27.0)
  private static function channels($prefix, $name) {
    $out = array();
    foreach (glob(addcslashes($prefix . substr($name, 1), '*?[') . '-ch-*.jpg') ?: array() as $f) {
      $e = '-' . substr($f, strlen($prefix));
      if (preg_match('/-ch-[0-9]+\.[0-9]+\.jpg$/', $e)) { $out[] = $e; }
    }
    return $out;
  }

  public $sat_type = 0;
  public $aprs = [];
  public $voices = [];
  public $digital = [];

  # a channel's Morse: its texts, when each began, its speed
  private static function morse($m) {
    $out = array();
    foreach (array_slice(is_array($m) ? $m : array(), 0, 8) as $x) {
      if (!is_array($x) || !is_string($x['text'] ?? null)) { continue; }
      $text = mb_substr(preg_replace('#[^A-Z0-9 _.,?/=+:@-]#', '', $x['text']), 0, 600);
      if ($text === '') { continue; }
      $out[] = array('text' => $text, 't' => (int) ($x['t'] ?? 0), 'wpm' => (int) ($x['wpm'] ?? 0),
                     'seconds' => (int) round((float) ($x['end'] ?? 0) - (float) ($x['start'] ?? 0)));
    }
    return $out;
  }

  # a channel's telemetry summary (digital_decode.py's Telemetry.summary) as plain strings, or null
  private static function telemetry($t) {
    if (!is_array($t) || empty($t['types']) || !is_array($t['types'])) { return null; }
    $text = function ($v) { return is_scalar($v) ? mb_substr((string) $v, 0, 120) : ''; };
    $types = array();
    foreach (array_slice($t['types'], 0, 12) as $ty) {
      if (!is_array($ty)) { continue; }
      $rows = array();
      foreach (array_slice(is_array($ty['rows'] ?? null) ? $ty['rows'] : array(), 0, 80) as $r) {
        if (!is_array($r) || count($r) < 2) { continue; }
        $rows[] = array('label' => $text($r[0]), 'value' => $text($r[1]),
                        'min' => isset($r[2]) ? $text($r[2]) : null, 'max' => isset($r[3]) ? $text($r[3]) : null,
                        'head' => $r[0] === '#');
      }
      $types[] = array('title' => $text($ty['title'] ?? ($ty['type'] ?? '')), 'desc' => $text($ty['desc'] ?? ''),
                       'count' => (int) ($ty['count'] ?? 0), 'first' => $text($ty['first'] ?? ''),
                       'last' => $text($ty['last'] ?? ''), 'rows' => $rows);
    }
    $calls = array();
    foreach (array_slice(is_array($t['calls'] ?? null) ? $t['calls'] : array(), 0, 8) as $c) { $calls[] = $text($c); }
    return array('messages' => (int) ($t['messages'] ?? 0), 'calls' => $calls, 'types' => $types);
  }
  public $img_count = 0;

  # get the image path for the specific capture
  public function getImagePath($id) {
    $query = $this->db_conn->prepare('SELECT file_path FROM decoded_passes WHERE id = ?;');
    $query->bindValue(1, $id);
    $result = $query->execute();
    $image = $result->fetchArray();

    $this->image_path = $image['file_path'];
  }

  # get the gain for the specific capture
  public function getGain($id) {
    $query = $this->db_conn->prepare('SELECT gain FROM decoded_passes WHERE id = ?;');
    $query->bindValue(1, $id);
    $result = $query->execute();
    $image = $result->fetchArray();

    $this->gain = $image['gain'];
  }

  # pass details for the page head of one capture (satellite, times, elevation, direction)
  public function getPassInfo($id) {
    $query = $this->db_conn->prepare('SELECT decoded_passes.pass_start,
                                             decoded_passes.file_path,
                                             decoded_passes.sat_type,
                                             IFNULL(decoded_passes.decoded, 1) AS decoded,
                                             predict_passes.fail_reason,
                                             ' . self::SAT_NAME . ' AS sat_name,
                                             predict_passes.pass_end,
                                             ' . self::MAX_ELEV . ' AS max_elev,
                                             predict_passes.direction
                                      FROM decoded_passes
                                      LEFT JOIN predict_passes
                                        ON predict_passes.pass_start = decoded_passes.pass_start
                                      WHERE decoded_passes.id = ?;');
    $query->bindValue(1, $id);
    $result = $query->execute();
    $this->info = $result->fetchArray() ?: [];
  }

  # the pass's FM audio (.wav) kept for this capture, if any (keep_recordings, one folder per
  # satellite): name, address, size in MB
  public $recording = [];
  public function getRecording() {
    $base = basename((string)$this->image_path);
    if ($base === '') return;
    $sat = preg_replace('/-\d{8}-\d{6}$/', '', $base);
    $file = Config::AMATEUR_RECORDING_PATH . '/' . $sat . '/' . $base . '.wav';
    $url = '/recordings/amateur/' . rawurlencode($sat) . '/' . rawurlencode($base . '.wav');
    if (is_file($file)) {
      $this->recording = ['name' => basename($file), 'url' => $url, 'size' => round(filesize($file) / 1048576, 1)];
    }
  }

  # get the epoch start time for the capture
  public function getStartEpoch($id) {
    $query = $this->db_conn->prepare('SELECT pass_start FROM decoded_passes WHERE id = ?;');
    $query->bindValue(1, $id);
    $result = $query->execute();
    $res = $result->fetchArray();

    $this->start_epoch = $res['pass_start'];
  }

  # delete a capture by id
  public function deleteById($id) {
    $query = $this->db_conn->prepare('DELETE FROM decoded_passes WHERE id = ?;');
    $query->bindValue(1, $id);
    $result = $query->execute();
  }
}

?>
