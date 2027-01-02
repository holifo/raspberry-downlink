<?php

namespace Lib;

# The passes being recorded now, by this project and by its sibling on the same computer, each with a
# link to it (docs/two_projects.md). The same file in Raspberry-SatWX and Raspberry-Downlink.
# The recording scripts write the notes (scripts/recording_note.sh) in ~/.ground-station.
class Recordings {
  # A home folder the web server can't read, or no sibling: an empty list, or only what is known.
  # $shared: the ~/.ground-station folder; $own: this project (satwx, downlink)
  public static function now($shared, $own) {
    $out = array();
    $now = time();
    foreach (glob($shared . '/recording/*.json') ?: array() as $f) {
      if (!preg_match('/^([a-z]+)-(\d+)\.json$/', basename($f), $m)) { continue; }
      $r = self::read($f);
      if (!$r || ($r['project'] ?? '') !== $m[1]) { continue; }
      $end = (int) ($r['end'] ?? 0);
      # left behind by a script that was killed
      if ($end < $now - 120 || !is_dir('/proc/' . $m[2])) { continue; }
      $path = (string) ($r['path'] ?? '');
      if (!preg_match('#^/(?![/\\\\])[\x21-\x7e]*$#', $path)) { $path = '/passes'; }
      $mine = $m[1] === $own;
      $site = $mine ? null : self::read($shared . '/site-' . $m[1] . '.json');
      $base = $mine ? '' : self::address($site, self::read($shared . '/site-' . $own . '.json'));
      $out[] = array('project' => $m[1], 'name' => (string) ($site['name'] ?? ''), 'sat' => mb_substr((string) ($r['sat'] ?? ''), 0, 40),
                     'start' => (int) ($r['start'] ?? 0), 'end' => $end, 'elev' => (int) ($r['elev'] ?? 0),
                     'serials' => array_values(array_map('strval', array_filter((array) ($r['serials'] ?? array()), 'is_scalar'))), 'mine' => $mine, 'url' => $base === null ? '' : $base . $path);
    }
    usort($out, function ($a, $b) { return [!$a['mine'], $a['start']] <=> [!$b['mine'], $b['start']]; });
    return $out;
  }

  private static function read($f) {
    $j = @json_decode((string) @file_get_contents($f), true);
    return is_array($j) ? $j : null;
  }

  # The sibling's web panel as this visitor can reach it, or null when that isn't known. At home (an
  # address or a local name): the same computer, the sibling's port. From outside: its public name.
  private static function address($site, $mine) {
    if (!$site) { return null; }
    $http = ($site['http'] ?? true) !== false;
    $port = (int) ($site[$http ? 'port' : 'tls_port'] ?? 0);
    $at = function ($scheme, $host, $port) {
      if ($port < 1 || $port > 65535) { return null; }
      return $scheme . '://' . $host . ($port === ($scheme === 'https' ? 443 : 80) ? '' : ':' . $port);
    };
    if (!preg_match('/^(\[[0-9a-fA-F:]+\]|[A-Za-z0-9.-]+)(:\d{1,5})?$/', (string) ($_SERVER['HTTP_HOST'] ?? ''), $m)) { return null; }
    if (!self::isPublic($m[1])) { return $at($http ? 'http' : 'https', $m[1], $port); }

    $host = (string) ($site['host'] ?? '');
    if (!self::isPublic($host) || strcasecmp($host, (string) ($mine['host'] ?? '')) === 0) { return null; }
    if (!empty($site['tunnel'])) { return 'https://' . $host; }
    if (!empty($site['tls'])) { return $at('https', $host, (int) ($site['tls_port'] ?? 443)); }
    # no certificate of its own: a proxy or tunnel in front of both (no port in the address), else its port
    $https = Security::https();
    return empty($m[2]) ? ($https ? 'https://' : 'http://') . $host : ($https ? null : $at('http', $host, $port));
  }

  # a name on the internet, not an address, "localhost", "station" or "station.local"
  private static function isPublic($host) {
    return (bool) preg_match('/^(?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,}$/', $host)
        && !preg_match('/\.(local|lan|home|internal|localdomain|test)$/i', $host);
  }
}
