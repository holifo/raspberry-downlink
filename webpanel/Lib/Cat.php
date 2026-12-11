<?php

namespace Lib;

# The site's halves: until the split (v1.0.0) "weather" (the Meteors, the dish) and "amateur" (the
# ISS and the other amateur satellites), switched by a bar under the top menu. The weather
# satellites are Raspberry-SatWX's now (docs/two_projects.md), so this site is the amateur half
# only: no bar, and every page shows the amateur satellites. The pages still ask Cat which half
# they show, so this one class decides it.
class Cat {
  const ALL = ['amateur'];
  const COOKIE = 'rd1-cat';

  # this site has an amateur side (it is all it has)
  public static function amateurOn() {
    return true;
  }

  # more than one half to switch between (the bar under the menu)?
  public static function both() {
    return false;
  }

  # the half shown
  public static function current() {
    return 'amateur';
  }

  # is a satellite name a weather satellite? (the Meteors; Raspberry-SatWX's now)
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
