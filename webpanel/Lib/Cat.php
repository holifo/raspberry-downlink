<?php

namespace Lib;

use Config\Config;

# The site's two halves (v2.0.0): "weather" (the Meteors) and "amateur" (the ISS and the other
# amateur satellites). The bar under the top menu switches between them; the choice is kept in the
# rd1-cat cookie and every page that shows satellites follows it (Passes, Captures, Satellites,
# Daily map, About). ?cat=weather|amateur on any page picks one and saves it.
# A station that records no amateur satellite and has no amateur captures is weather only: no bar.
class Cat {
  const ALL = ['weather', 'amateur'];
  const COOKIE = 'rd1-cat';

  # does the station have an amateur side at all?
  public static function amateurOn() {
    static $on = null;
    if ($on !== null) { return $on; }
    $on = (defined('Config\\Config::ISS_SSTV') && Config::ISS_SSTV)
       || (defined('Config\\Config::HAM_SATS') && trim((string) Config::HAM_SATS) !== '');
    if (!$on) {
      try {
        $db = new \SQLite3(Config::DB_FILE, SQLITE3_OPEN_READONLY);
        $on = (int) @$db->querySingle('SELECT count() FROM decoded_passes WHERE sat_type >= 3;') > 0;
        $db->close();
      } catch (\Throwable $e) { $on = false; }
    }
    return $on;
  }

  # the half shown: ?cat= (saved in the cookie), else the cookie, else weather
  public static function current() {
    static $cur = null;
    if ($cur !== null) { return $cur; }
    $cur = 'weather';
    if (!self::amateurOn()) { return $cur; }
    # from the request address, like Lib\Router: nginx's `try_files … /index.php` passes no query
    # string to PHP, so $_GET is empty on the Pi (php -S in the tests does fill it)
    parse_str((string) parse_url($_SERVER['REQUEST_URI'] ?? '', PHP_URL_QUERY), $query);
    $q = $query['cat'] ?? ($_GET['cat'] ?? null);
    if (in_array($q, self::ALL, true)) {
      $cur = $q;
      if (!headers_sent() && ($_COOKIE[self::COOKIE] ?? '') !== $q) {
        setcookie(self::COOKIE, $q, ['expires' => time() + 31536000, 'path' => '/', 'samesite' => 'Lax']);
      }
    } elseif (in_array($_COOKIE[self::COOKIE] ?? '', self::ALL, true)) {
      $cur = $_COOKIE[self::COOKIE];
    }
    return $cur;
  }

  # is a satellite name in the half shown? (the Meteors are weather, everything else amateur)
  public static function isWeather($sat_name) {
    return strncmp((string) $sat_name, 'METEOR', 6) === 0;
  }

  # the current page's address with ?cat= set to $cat (other query parameters kept, page_no reset)
  public static function url($cat) {
    $uri = $_SERVER['REQUEST_URI'] ?? '/';
    $path = parse_url($uri, PHP_URL_PATH) ?: '/';
    parse_str((string) parse_url($uri, PHP_URL_QUERY), $q);
    unset($q['page_no']);
    $q['cat'] = $cat;
    return $path . '?' . http_build_query($q);
  }
}

?>
