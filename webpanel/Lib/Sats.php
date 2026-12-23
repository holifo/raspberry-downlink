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

  # Satellite colours (v1.12.0, the owner: "treat it as a satellite as the others"): every
  # satellite, the ISS too, takes a colour from one palette by its place in the setting; a name not
  # in it (an old capture) by a hash of the name. The same rule is in base.html (rd1Sc), the map
  # (sat-map.html) and scripts/image_processors/sat_colours.py. [light, dark] per colour.
  const PALETTE = [
    ['#7c5cd6', '#a78bfa'], ['#d6477a', '#f472b6'], ['#0f9488', '#2dd4bf'], ['#b7790f', '#fbbf24'],
    ['#2f6fd6', '#60a5fa'], ['#3f8f2a', '#4ade80'], ['#d9622b', '#fb923c'], ['#0e8fb3', '#22d3ee'],
    ['#c53030', '#f87171'], ['#6b8f12', '#a3e635'], ['#4f46e5', '#818cf8'], ['#a21caf', '#e879f9'],
  ];

  # the palette index of NAME
  public static function colour($name) {
    $name = strtoupper(trim((string) $name));
    $i = array_search($name, self::names(), true);
    if ($i === false) {
      $h = 0;
      for ($k = 0; $k < strlen($name); $k++) { $h = ($h * 31 + ord($name[$k])) & 0xFFFFFFFF; }
      $i = $h;
    }
    return $i % count(self::PALETTE);
  }

  # the classes that colour an element for NAME (CSS: .sat-c and .sc-N in site.css / dark.css)
  public static function cls($name) {
    return 'sat-c sc-' . self::colour($name);
  }

  # for the scripts (window.RD1_SC): the names in order and both palettes
  public static function forJs() {
    return ['names' => self::names(),
            'light' => array_map(function ($c) { return $c[0]; }, self::PALETTE),
            'dark' => array_map(function ($c) { return $c[1]; }, self::PALETTE)];
  }
}
