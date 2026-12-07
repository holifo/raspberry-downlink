<?php

namespace Lib;

use Config\Config;

# Cloudflare Tunnel (v2.22.0, setting cloudflare_tunnel): the rd1-cloudflared service's state from
# cloudflared's metrics server on 127.0.0.1:20241 (/ready: readyConnections; /quicktunnel: the
# trycloudflare address of a quick tunnel). Shown on Admin > Security.
class Tunnel {
  const METRICS = 'http://127.0.0.1:20241';

  public static function mode() {
    return defined('Config\\Config::CLOUDFLARE_TUNNEL') ? Config::CLOUDFLARE_TUNNEL : 'off';
  }

  private static function get($path) {
    $base = getenv('RD1_TUNNEL_METRICS') ?: self::METRICS;
    $ctx = stream_context_create(['http' => ['timeout' => 1.0, 'ignore_errors' => true]]);
    $body = @file_get_contents($base . $path, false, $ctx);
    return $body === false ? null : json_decode($body, true);
  }

  # ['mode', 'running', 'connections', 'host'] (host: the public name, null when not known)
  public static function status() {
    $mode = self::mode();
    $s = ['mode' => $mode, 'running' => false, 'connections' => 0, 'host' => null];
    if ($mode === 'off') { return $s; }
    $ready = self::get('/ready');
    if (is_array($ready)) {
      $s['running'] = true;
      $s['connections'] = (int)($ready['readyConnections'] ?? 0);
    }
    if ($mode === 'named') {
      $h = defined('Config\\Config::CLOUDFLARE_HOSTNAME') ? Config::CLOUDFLARE_HOSTNAME : '';
      $s['host'] = $h !== '' ? $h : null;
    } elseif ($s['running']) {
      $q = self::get('/quicktunnel');
      $h = is_array($q) ? (string)($q['hostname'] ?? '') : '';
      $s['host'] = preg_match('/^[a-z0-9-]+\.trycloudflare\.com$/', $h) ? $h : null;
    }
    return $s;
  }
}
