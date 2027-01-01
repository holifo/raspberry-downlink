<?php

namespace App\Controllers;

use Lib\View;
use Config\Config;

class CapturesController extends \Lib\Controller {
  const HISTORY_DAYS = 30;     # the overview's chart and figures

  public function indexAction($args) {
    $capture = $this->loadModel('Capture');
    $total_pages = $capture->totalPages(Config::CAPTURES_PER_PAGE);

    # pagination - and check for sanity
    $page_number = 1;
    if (array_key_exists('page_no', $args) and $args['page_no'] > 0) $page_number = (int) $args['page_no'];
    if ($page_number > $total_pages) $page_number = $total_pages;

    $capture->getList($page_number, Config::CAPTURES_PER_PAGE);
    $capture->getHistory(self::HISTORY_DAYS);
    $likes = $this->loadModel('Likes');
    $args = array_merge($args, array('page' => 'captures', 'capture' => $capture,
                                     'likes' => $likes->totals(array_column($capture->list ?: [], 'id')),
                                     'history_days' => self::HISTORY_DAYS,
                                     'cur_page' => $page_number,
                                     'page_count' => $total_pages));

    View::renderTemplate('Captures/index.html', $args);
  }

  public function listImagesAction($args) {
    $capture = $this->loadModel('Capture');
    $pass_id = is_scalar($args['pass_id'] ?? null) ? (int)$args['pass_id'] : 0;
    $capture->getPassInfo($pass_id);
    if (!$capture->info) { return View::notFound(); }      # deleted, or a wrong address (v1.21.0)

    $capture->getEnhancements($pass_id);
    $capture->getImagePath($pass_id);
    $capture->getGain($pass_id);
    $capture->getRecording();
    $likes = $this->loadModel('Likes');

    $args = array_merge($args, array('page' => 'capture', 'capture' => $capture,
                                     'pass_id' => $pass_id,
                                     'is_admin' => \Lib\Security::isAdmin(),     # the "Decode again" button
                                     'like_counts' => $likes->counts($pass_id),
                                     'liked' => $likes->mine($pass_id)));

    View::renderTemplate('Captures/show.html', $args);
  }

  # a viewer likes a picture, or takes the like back (v1.11.0): POST pass_id, image, on=1|0 from
  # this site only, not from bots; one like per picture per browser (Likes). Answers JSON.
  public function likeAction($args) {
    header('Content-Type: application/json');
    header('Cache-Control: no-store');
    $fail = function ($code, $why) { http_response_code($code); echo json_encode(['ok' => false, 'error' => $why]); };
    if ($_SERVER['REQUEST_METHOD'] !== 'POST') { return $fail(405, 'method'); }
    $origin = $_SERVER['HTTP_ORIGIN'] ?? ($_SERVER['HTTP_REFERER'] ?? '');
    $o = parse_url($origin, PHP_URL_HOST);
    $port = parse_url($origin, PHP_URL_PORT);
    if (!$o || $o . ($port ? ':' . $port : '') !== ($_SERVER['HTTP_HOST'] ?? '')) { return $fail(403, 'site'); }
    if (preg_match(\Lib\Analytics::BOTS, $_SERVER['HTTP_USER_AGENT'] ?? 'bot')) { return $fail(403, 'bot'); }
    $pass_id = (int)($_POST['pass_id'] ?? 0);
    $image = (string)($_POST['image'] ?? '');
    if ($pass_id <= 0 || !preg_match('/^-[A-Za-z0-9_.()+ -]{1,120}\.(jpg|png)$/', $image)) { return $fail(400, 'bad'); }
    $capture = $this->loadModel('Capture');
    $capture->getEnhancements($pass_id);
    if (!in_array($image, (array)$capture->enhancements, true)) { return $fail(404, 'image'); }
    $likes = $this->loadModel('Likes');
    $r = $likes->set($pass_id, $image, ($_POST['on'] ?? '1') !== '0');
    if (!is_array($r)) { return $fail($r === 'busy' ? 429 : 500, $r); }
    echo json_encode(['ok' => true, 'n' => $r[0], 'liked' => $r[1]]);
  }
}

?>
