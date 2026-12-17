<?php
namespace Lib;

use Config\Config;

# The satellites the station records (setting satellites, v1.5.0: the ISS is one of them).
# Entries are NAME (every pass) or NAME@YYYY-MM-DD..YYYY-MM-DD (only those days).
class Sats {
  # the entries as written in the setting
  public static function entries() {
    $s = defined('Config\\Config::SATELLITES') ? (string) Config::SATELLITES : '';
    return preg_split('/\s+/', strtoupper(trim($s)), -1, PREG_SPLIT_NO_EMPTY);
  }

  # the names, each once, in the setting's order
  public static function names() {
    $out = [];
    foreach (self::entries() as $e) {
      $n = explode('@', $e, 2)[0];
      if ($n !== '' && !in_array($n, $out, true)) { $out[] = $n; }
    }
    return $out;
  }

  # whether the station records NAME (on some days at least)
  public static function on($name) {
    return in_array(strtoupper($name), self::names(), true);
  }

  # NAME's dated entries: [[from, to], …] (plain entries give none)
  public static function dates($name) {
    $out = [];
    foreach (self::entries() as $e) {
      if (preg_match('/^' . preg_quote(strtoupper($name), '/') . '@(\d{4}-\d{2}-\d{2})\.\.(\d{4}-\d{2}-\d{2})$/', $e, $m)) {
        $out[] = [$m[1], $m[2]];
      }
    }
    return $out;
  }
}
