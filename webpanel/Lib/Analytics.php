<?php

namespace Lib;

use Config\Config;

# Page analytics (v2.18.0, Admin > Analytics). Every public page view (not the admin pages, the
# map frame or the JSON endpoints the pages poll) is one row in the station's own database,
# table page_views; nothing leaves the Pi. No address is kept: a visitor is a hash of the
# address and browser with a salt that changes every day, so a person can be counted once per
# day but not followed from one day to the next. Bots and link previews are left out.
# Setting page_analytics (Config::PAGE_ANALYTICS); rows older than KEEP_DAYS are deleted.
# v2.19.0: the visitor's country, looked up on the Pi in db/geoip.sqlite (DB-IP's free IP to
# Country Lite list, scripts/geoip_update.sh); only the two-letter code is kept.
class Analytics {
  const KEEP_DAYS = 180;
  # controller => actions that are pages people look at
  const PAGES = [
    'home'      => ['index'],
    'passes'    => ['index'],
    'captures'  => ['index', 'listImages'],
    'daily'     => ['index'],
    'satellite' => ['index'],
    'log'       => ['index'],
    'about'     => ['index'],
  ];
  const BOTS = '/bot|crawl|spider|slurp|facebookexternalhit|embedly|preview|whatsapp|telegram|discord|skype|curl|wget|python|httpclient|okhttp|go-http|java\/|libwww|headless|lighthouse|monitor|uptime|scan/i';

  public static function enabled() {
    return defined('Config\\Config::PAGE_ANALYTICS') && Config::PAGE_ANALYTICS;
  }

  public static function record($controller, $action, $params) {
    try {
      if (!self::enabled() || ($_SERVER['REQUEST_METHOD'] ?? 'GET') !== 'GET') { return; }
      if (!in_array($action, self::PAGES[$controller] ?? [], true)) { return; }
      $ua = (string)($_SERVER['HTTP_USER_AGENT'] ?? '');
      if ($ua === '' || preg_match(self::BOTS, $ua)) { return; }
      if (Security::signedIn()) { return; }                 # the owner's own views (v2.20.0)
      $purpose = strtolower(($_SERVER['HTTP_SEC_PURPOSE'] ?? '') . ($_SERVER['HTTP_PURPOSE'] ?? '') . ($_SERVER['HTTP_X_MOZ'] ?? ''));
      if (strpos($purpose, 'prefetch') !== false) { return; }

      $path = '/' . $controller . ($action === 'index' ? '' : '/' . $action);
      if ($path === '/home') { $path = '/'; }
      if ($action === 'listImages' && isset($params['pass_id']) && ctype_digit((string)$params['pass_id'])) {
        $path .= '?pass_id=' . $params['pass_id'];
      }
      $cat = (isset($params['cat']) && in_array($params['cat'], ['weather', 'amateur'], true)) ? $params['cat'] : null;

      $ip = (string)($_SERVER['REMOTE_ADDR'] ?? '');
      $lan = ($ip === '' || filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE) === false) ? 1 : 0;
      $day = date('Y-m-d');
      $salt = hash_hmac('sha256', 'rd1-visitor|' . $day, Config::ADMIN_PASS . '|' . Config::DB_FILE);
      $visitor = substr(hash_hmac('sha256', $ip . '|' . $ua, $salt), 0, 16);

      $ref = null;
      $r = (string)($_SERVER['HTTP_REFERER'] ?? '');
      if ($r !== '') {
        $host = strtolower((string)parse_url($r, PHP_URL_HOST));
        $self = strtolower(preg_replace('/:\d+$/', '', (string)($_SERVER['HTTP_HOST'] ?? '')));
        if ($host !== '' && $host !== $self) { $ref = substr(preg_replace('/^www\./', '', $host), 0, 80); }
      }

      $db = new \SQLite3(Config::DB_FILE);
      $db->busyTimeout(1500);
      $country = $lan ? null : self::country($ip);
      $st = @$db->prepare('INSERT INTO page_views (ts, day, hour, path, cat, visitor, device, browser, lang, referrer, lan, country)
                          VALUES (:ts, :day, :hour, :path, :cat, :v, :dev, :br, :lang, :ref, :lan, :cc)');
      if (!$st) { $db->close(); return; }   # the table isn't there yet (migration 16)
      $st->bindValue(':ts', time(), SQLITE3_INTEGER);
      $st->bindValue(':day', $day);
      $st->bindValue(':hour', (int)date('G'), SQLITE3_INTEGER);
      $st->bindValue(':path', $path);
      $st->bindValue(':cat', $cat);
      $st->bindValue(':v', $visitor);
      $st->bindValue(':dev', self::device($ua));
      $st->bindValue(':br', self::browser($ua));
      $st->bindValue(':lang', Lang::code());
      $st->bindValue(':ref', $ref);
      $st->bindValue(':lan', $lan, SQLITE3_INTEGER);
      $st->bindValue(':cc', $country);
      @$st->execute();
      if (mt_rand(1, 200) === 1) {
        @$db->exec('DELETE FROM page_views WHERE ts < ' . (time() - self::KEEP_DAYS * 86400));
      }
      $db->close();
    } catch (\Throwable $e) {
      error_log('page analytics: ' . $e->getMessage());
    }
  }

  public static function geoFile() {
    return dirname(Config::DB_FILE) . '/geoip.sqlite';
  }

  # ISO country code of an address from db/geoip.sqlite (scripts/tools/geoip.py), or null
  public static function country($ip) {
    $f = self::geoFile();
    $bin = @inet_pton($ip);
    if ($bin === false || !is_readable($f)) { return null; }
    if (strlen($bin) === 16 && substr($bin, 0, 12) === str_repeat("\0", 10) . "\xff\xff") { $bin = substr($bin, 12); }
    try {
      $g = new \SQLite3($f, SQLITE3_OPEN_READONLY);
      if (strlen($bin) === 4) {
        $n = unpack('N', $bin)[1];
        $st = $g->prepare('SELECT e, cc FROM v4 WHERE s <= :k ORDER BY s DESC LIMIT 1');
        $st->bindValue(':k', $n, SQLITE3_INTEGER);
        $r = $st->execute()->fetchArray(SQLITE3_ASSOC);
        $cc = ($r && $n <= $r['e']) ? $r['cc'] : null;
      } else {
        $st = $g->prepare('SELECT e, cc FROM v6 WHERE s <= :k ORDER BY s DESC LIMIT 1');
        $st->bindValue(':k', $bin, SQLITE3_BLOB);
        $r = $st->execute()->fetchArray(SQLITE3_ASSOC);
        $cc = ($r && strcmp($bin, $r['e']) <= 0) ? $r['cc'] : null;
      }
      $g->close();
      return ($cc && preg_match('/^[A-Z]{2}$/', $cc)) ? $cc : null;
    } catch (\Throwable $e) {
      return null;
    }
  }

  public static function device($ua) {
    if (preg_match('/iPad|Tablet|Android(?!.*Mobile)/i', $ua)) { return 'tablet'; }
    if (preg_match('/Mobi|iPhone|Android/i', $ua)) { return 'phone'; }
    return 'desktop';
  }

  public static function browser($ua) {
    foreach (['Edg/' => 'Edge', 'OPR/' => 'Opera', 'SamsungBrowser' => 'Samsung', 'Firefox/' => 'Firefox',
              'FxiOS' => 'Firefox', 'CriOS' => 'Chrome', 'Chrome/' => 'Chrome', 'Safari/' => 'Safari'] as $k => $v) {
      if (strpos($ua, $k) !== false) { return $v; }
    }
    return 'other';
  }
}

?>
