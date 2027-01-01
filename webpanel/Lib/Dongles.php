<?php

namespace Lib;

use Config\Config;

# The RTL-SDRs (and SDRplay receivers, v1.25.0) on this Pi, by serial number, for Admin > Settings' dongle drop-downs.
# Two sources: the list schedule.sh last wrote (live/sdr.json: maker, model, serial and role,
# also the dongles the other project uses) and the RTL-SDRs on USB now (/sys/bus/usb/devices).
# A dongle in one only is still listed; 'present' says whether it is on USB.
class Dongles {
  const FAKE_ENV = 'RD1_FAKE_RTLSDR';   # "maker|model|serial;…" stands in for USB (tests)
  const RTL_IDS = ['0bda:2832', '0bda:2838'];
  # SDRplay receivers, only with the recorder the install builds (rtlsdr_list.py's sdrplays())
  const SDRPLAY_RX = '/usr/local/bin/rd1-sdrplay-rx';
  const SDRPLAY_MODELS = ['2500' => 'RSP1', '3000' => 'RSP1A', '3010' => 'RSP2', '3020' => 'RSPduo', '3030' => 'RSPdx',
                          '3050' => 'RSP1B', '3060' => 'RSPdx-R2'];

  public static function all() {
    static $cached = null;
    if ($cached !== null) { return $cached; }
    $usb = self::usb();
    $out = array();
    $json = @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/sdr.json'), true);
    foreach (is_array($json) ? $json : array() as $d) {
      $serial = (string) ($d['serial'] ?? '');
      if ($serial === '') { continue; }
      $out[$serial] = array('serial' => $serial, 'maker' => (string) ($d['maker'] ?? ''),
                            'model' => (string) ($d['model'] ?? ''), 'role' => (string) ($d['role'] ?? ''),
                            'present' => isset($usb[$serial]));
    }
    foreach ($usb as $serial => $d) {
      if (!isset($out[$serial])) { $out[$serial] = $d + array('role' => '', 'present' => true); }
    }
    return $cached = array_values($out);
  }

  # the SDRplay receivers on USB, by serial: one without it in its USB descriptor is called by its
  # model ("RSP1A", the second one "RSP1A.2"), in the same order as rtlsdr_list.py
  public static function sdrplays() {
    $found = array(); $seen = array();
    if (!is_executable(self::SDRPLAY_RX)) { return $found; }
    foreach (glob('/sys/bus/usb/devices/*/idVendor') ?: array() as $vf) {
      if (strtolower(trim((string) @file_get_contents($vf))) !== '1df7') { continue; }
      $dir = dirname($vf);
      $model = self::SDRPLAY_MODELS[strtolower(trim((string) @file_get_contents("$dir/idProduct")))] ?? 'RSP';
      $seen[$model] = ($seen[$model] ?? 0) + 1;
      $serial = is_readable("$dir/serial") ? trim((string) @file_get_contents("$dir/serial")) : '';
      if ($serial === '') { $serial = $model . ($seen[$model] > 1 ? '.' . $seen[$model] : ''); }
      $found[$serial] = array('serial' => $serial, 'maker' => 'SDRplay', 'model' => $model);
    }
    return $found;
  }

  private static function usb() {
    $found = array();
    $fake = getenv(self::FAKE_ENV);
    if ($fake !== false && $fake !== '') {
      foreach (explode(';', $fake) as $part) {
        $p = explode('|', $part);
        if (count($p) >= 3 && $p[2] !== '') {
          $found[$p[2]] = array('serial' => $p[2], 'maker' => $p[0], 'model' => $p[1]);
        }
      }
      return $found;
    }
    foreach (glob('/sys/bus/usb/devices/*/idVendor') ?: array() as $vf) {
      $dir = dirname($vf);
      $id = trim((string) @file_get_contents($vf)) . ':' . trim((string) @file_get_contents("$dir/idProduct"));
      if (!in_array($id, self::RTL_IDS, true)) { continue; }
      $serial = trim((string) @file_get_contents("$dir/serial"));
      if ($serial === '') { continue; }
      $found[$serial] = array('serial' => $serial,
                              'maker' => trim((string) @file_get_contents("$dir/manufacturer")),
                              'model' => trim((string) @file_get_contents("$dir/product")));
    }
    return $found + self::sdrplays();
  }

  # The dongle a setting's value names, like rtlsdr_list.py's resolve(): the exact serial, the
  # same number (1 = 00000001), an index (only when $index), else part of the serial or model.
  public static function find($value, $index = false) {
    $v = trim((string) $value);
    if ($v === '') { return null; }
    $list = self::all();
    foreach ($list as $d) { if ($d['serial'] === $v) { return $d; } }
    if (ctype_digit($v)) {
      if ($index) { return $list[(int) $v] ?? null; }
      foreach ($list as $d) {
        if (ctype_digit($d['serial']) && (int) $d['serial'] === (int) $v) { return $d; }
      }
      return null;
    }
    foreach ($list as $d) {
      if (stripos($d['serial'], $v) !== false || stripos($d['maker'] . ' ' . $d['model'], $v) !== false) { return $d; }
    }
    return null;
  }

  # "00000002 · RTLSDRBlog Blog V4 · Amateur"
  public static function label($d, $lang) {
    $parts = array($d['serial']);
    $name = trim($d['maker'] . ' ' . $d['model']);
    if ($name !== '') { $parts[] = $name; }
    $roles = array();
    foreach (array_filter(explode('+', $d['role'])) as $r) {
      if ($r === 'spare') { continue; }
      $roles[] = $lang['sdr_role_' . $r] ?? $r;
    }
    if ($roles) { $parts[] = implode(' + ', $roles); }
    $s = implode(' · ', $parts);
    if (!$d['present']) { $s .= ' (' . ($lang['set_dongle_unplugged'] ?? 'not on USB now') . ')'; }
    return $s;
  }
}
