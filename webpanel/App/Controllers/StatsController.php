<?php

# Statistics (/stats, v1.9.0): the station's record per satellite, public. ?days=7|30|90 (the
# router's $args). The same numbers, with each RTL-SDR's frequency checks and the recordings that
# ended early, are on Admin > Reception.

namespace App\Controllers;

use Lib\View;

class StatsController extends \Lib\Controller {
  const DAYS = [7, 30, 90];

  public function indexAction($args) {
    $days = (isset($args['days']) && in_array((int) $args['days'], self::DAYS, true)) ? (int) $args['days'] : 30;
    $stats = $this->loadModel('Stats');
    $likes = $this->loadModel('Likes');
    View::renderTemplate('Stats/index.html', array_merge($args, array(
      'page' => 'stats',
      'stats' => $stats->satellites($days),
      'day_options' => self::DAYS,
      'top_liked' => $likes->top(8, $days),
    )));
  }
}

?>
