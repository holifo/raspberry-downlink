<?php

namespace App\Controllers;

use Lib\View;
use Config\Config;

class CapturesController extends \Lib\Controller {
  # two tabs (v1.57.0): weather (the Meteors) and amateur (the ISS and the other amateur
  # satellites), each with its own pages, a 30-day overview and filters
  const HISTORY_DAYS = 30;

  public function indexAction($args) {
    $capture = $this->loadModel('Capture');
    $counts = $capture->counts();
    $cat = (isset($args['cat']) && isset(\App\Models\Capture::CATEGORIES[$args['cat']])) ? $args['cat'] : 'weather';
    # a station without a Meteor capture yet opens on its amateur ones
    if (!isset($args['cat']) && $counts['weather'] == 0 && $counts['amateur'] > 0) { $cat = 'amateur'; }
    $total_pages = $capture->totalPages(Config::CAPTURES_PER_PAGE, $cat);

    # pagination - and check for sanity
    $page_number = 1;
    if (array_key_exists('page_no', $args) and $args['page_no'] > 0) $page_number = (int) $args['page_no'];
    if ($page_number > $total_pages) $page_number = $total_pages;

    $capture->getList($page_number, Config::CAPTURES_PER_PAGE, $cat);
    $capture->getHistory($cat, self::HISTORY_DAYS);
    # the amateur tab is offered when the station records the ISS or other amateur satellites,
    # or has amateur captures from before
    $amateur_on = $counts['amateur'] > 0 || Config::ISS_SSTV || (defined('Config\\Config::HAM_SATS') && Config::HAM_SATS !== '');
    $args = array_merge($args, array('capture' => $capture,
                                     'cat' => $cat,
                                     'counts' => $counts,
                                     'amateur_on' => $amateur_on,
                                     'history_days' => self::HISTORY_DAYS,
                                     'cur_page' => $page_number,
                                     'page_count' => $total_pages));

    View::renderTemplate('Captures/index.html', $args);
  }

  public function listImagesAction($args) {
    $capture = $this->loadModel('Capture');
    if (array_key_exists('pass_id', $args) and $args['pass_id'] > 0) $pass_id = $args['pass_id'];

    $capture->getEnhancements($pass_id);
    $capture->getImagePath($pass_id);
    $capture->getGain($pass_id);
    $capture->getPassInfo($pass_id);
    $capture->getRecording();

    $args = array_merge($args, array('capture' => $capture));

    View::renderTemplate('Captures/show.html', $args);
  }
}

?>
