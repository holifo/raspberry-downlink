<?php

namespace App\Controllers;

use Lib\View;
use Config\Config;

class CapturesController extends \Lib\Controller {
  # two halves (v1.57.0; site-wide since v2.0.0, Lib\Cat): weather (the Meteors) and amateur
  # (the ISS and the other amateur satellites), each with its own pages, a 30-day overview and filters
  const HISTORY_DAYS = 30;

  public function indexAction($args) {
    $capture = $this->loadModel('Capture');
    # the half of the site shown (Lib\Cat, the bar under the menu; v2.0.0)
    $cat = \Lib\Cat::current();
    # the geostationary dish's pictures (v2.21.0): the weather half's second view, ?view=geo
    $geo_on = $cat === 'weather' && ((defined('Config\\Config::GEO_SAT') && Config::GEO_SAT !== '') || $capture->countOf('geo') > 0);
    $view = ($geo_on && ($args['view'] ?? '') === 'geo') ? 'geo' : '';
    $kind = $view === 'geo' ? 'geo' : $cat;
    $total_pages = $capture->totalPages(Config::CAPTURES_PER_PAGE, $kind);

    # pagination - and check for sanity
    $page_number = 1;
    if (array_key_exists('page_no', $args) and $args['page_no'] > 0) $page_number = (int) $args['page_no'];
    if ($page_number > $total_pages) $page_number = $total_pages;

    $capture->getList($page_number, Config::CAPTURES_PER_PAGE, $kind);
    $capture->getHistory($kind, $view === 'geo' ? 7 : self::HISTORY_DAYS);
    $args = array_merge($args, array('page' => 'captures', 'capture' => $capture,
                                     'cat' => $cat, 'view' => $view, 'geo_on' => $geo_on,
                                     'geo' => $geo_on ? self::geoStatus() : null,
                                     'history_days' => $view === 'geo' ? 7 : self::HISTORY_DAYS,
                                     'cur_page' => $page_number,
                                     'page_count' => $total_pages));

    View::renderTemplate('Captures/index.html', $args);
  }

  # the dish's state for the Captures page and the Home tab (receive_geo.sh writes geo.json)
  public static function geoStatus() {
    $g = @json_decode((string) @file_get_contents(Config::IMAGE_PATH . '/live/geo.json'), true);
    if (!is_array($g) || empty($g['sat'])) {
      return (defined('Config\\Config::GEO_SAT') && Config::GEO_SAT !== '') ? array('sat' => Config::GEO_SAT, 'state' => 'starting') : null;
    }
    $g['fresh'] = (time() - intval($g['made'] ?? 0)) < 120;
    if (!$g['fresh'] && ($g['state'] ?? '') === 'receiving') { $g['state'] = 'stopped'; }
    return $g;
  }

  public function listImagesAction($args) {
    $capture = $this->loadModel('Capture');
    if (array_key_exists('pass_id', $args) and $args['pass_id'] > 0) $pass_id = $args['pass_id'];

    $capture->getEnhancements($pass_id);
    $capture->getImagePath($pass_id);
    $capture->getGain($pass_id);
    $capture->getPassInfo($pass_id);
    $capture->getRecording();

    $args = array_merge($args, array('page' => 'capture', 'capture' => $capture));

    View::renderTemplate('Captures/show.html', $args);
  }
}

?>
