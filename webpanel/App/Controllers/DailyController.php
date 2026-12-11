<?php

# Daily map (/daily): the day's amateur-satellite passes on one map (scripts/amateur_day.sh, made by
# image_processors/amateur_day.py): their ground tracks and the APRS stations heard, with the day's
# SSTV pictures beside it.

namespace App\Controllers;

use Lib\View;
use Config\Config;

class DailyController extends \Lib\Controller {
  const DAYS_PER_PAGE = 7;

  # IMAGE_PATH/daily/amateur: the day's ground tracks and APRS stations (<date>.png), and in
  # <date>.json its passes with their SSTV pictures, APRS stations and voice
  public function indexAction($args) {
    $dir = Config::IMAGE_PATH . '/daily/amateur';
    $files = glob($dir . '/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].json') ?: array();
    rsort($files);
    $pages = max(1, (int) ceil(count($files) / self::DAYS_PER_PAGE));
    $page = isset($args['page_no']) ? max(1, min($pages, (int) $args['page_no'])) : 1;
    $days = array();
    foreach (array_slice($files, ($page - 1) * self::DAYS_PER_PAGE, self::DAYS_PER_PAGE) as $file) {
      $info = json_decode(file_get_contents($file), true);
      if (!is_array($info) || empty($info['date']) || !preg_match('/^\d{4}-\d{2}-\d{2}$/', $info['date'])) continue;
      $date = $info['date'];
      $png = $dir . '/' . $date . '.png';
      $v = is_file($png) ? filemtime($png) : 0;
      $passes = array();
      foreach ($info['passes'] ?? array() as $p) {
        if (!is_array($p) || !isset($p['id'], $p['sat'], $p['start'])) continue;
        $pics = array();
        foreach ($p['pictures'] ?? array() as $pic) {
          $n = self::rel((string) ($pic['image'] ?? ''));     # amateur/<SAT>/<date>/<file> since v2.8.0
          if ($n === '' || !is_file(Config::IMAGE_PATH . '/' . $n)) continue;
          $t = self::rel((string) ($pic['thumb'] ?? ''));
          $pics[] = array('image' => Config::IMAGE_PATH . '/' . $n,
                          'thumb' => $t !== '' ? Config::THUMB_PATH . '/' . $t : Config::IMAGE_PATH . '/' . $n);
        }
        $passes[] = array('id' => (int) $p['id'], 'sat' => (string) $p['sat'], 'start' => (int) $p['start'],
                          'kind' => $p['kind'] ?? 'sstv', 'decoded' => !empty($p['decoded']), 'voice' => !empty($p['voice']),
                          'stations' => count($p['stations'] ?? array()), 'pictures' => $pics,
                          'max_elev' => $p['max_elev'] ?? null);
      }
      $days[] = array('date' => $date, 'ts' => strtotime($date . ' 12:00'), 'passes' => $passes,
                      'map' => $v ? $png . '?v=' . $v : null,
                      'thumb' => $v && is_file($dir . '/thumb/' . $date . '.jpg') ? $dir . '/thumb/' . $date . '.jpg?v=' . $v : null,
                      'pictures' => (int) ($info['pictures'] ?? 0), 'stations' => (int) ($info['stations'] ?? 0),
                      'voice' => (int) ($info['voice'] ?? 0), 'made' => $info['made'] ?? $v);
    }
    View::renderTemplate('Daily/index.html', array_merge($args, array(
      'page' => 'daily', 'days' => $days, 'cur_page' => $page, 'page_count' => $pages)));
  }

  # a path below the images folder, as written by amateur_day.py: plain names and folders only
  private static function rel($p) {
    $p = ltrim($p, '/');
    return ($p !== '' && preg_match('#^[A-Za-z0-9._ -]+(/[A-Za-z0-9._ -]+)*$#', $p) && strpos($p, '..') === false) ? $p : '';
  }
}

?>
