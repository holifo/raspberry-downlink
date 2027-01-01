<?php

namespace Lib;

use Config\Config;

class View {
  # a page that isn't there, or a deleted capture (v1.21.0): a real 404 with the site's menu
  public static function notFound() {
    http_response_code(404);
    self::renderTemplate('not_found.html', ['page' => 'not_found']);
  }

  # render a template using twig
  public static function renderTemplate($template, $args = []) {
    static $twig = null;

    # i18n strings for the visitor's language (Lib\Lang)
    $lang = Lang::strings();

    if ($twig === null) {
      $loader = new \Twig\Loader\FilesystemLoader(dirname(__DIR__) . '/App/Views');
      $twig = new \Twig\Environment($loader);
      $twig->addGlobal('lang', $lang);
      $twig->addGlobal('lang_code', Lang::code());
      $twig->addGlobal('lang_locale', Lang::locale());
      $twig->addGlobal('lang_switch', Lang::SWITCHABLE);
      $twig->addGlobal('lang_dir', Lang::dir());
      # the station software's version (VERSION, copied next to the web panel by the install)
      $vf = dirname(__DIR__) . '/VERSION';
      $twig->addGlobal('downlink_version', is_readable($vf) ? trim(file_get_contents($vf)) : '');
      # the update check's result (Lib\Update), for the footer's "update available" note
      $twig->addGlobal('downlink_update', Update::status());
      # the project's public repository (code, issues, releases), linked from the footer and About
      $twig->addGlobal('downlink_repo', 'https://github.com/holifo/raspberry-downlink');
      $twig->addGlobal('csrf_token', Security::token());
      $twig->addGlobal('sats_on', Sats::names());   # the satellites recorded (setting satellites, v1.5.0)
      # this site's own address, for the link previews' absolute URLs (v1.9.0): the host the visitor
      # used, if it is a plain host name or address
      $host = (string) ($_SERVER['HTTP_HOST'] ?? '');
      $twig->addGlobal('site_url', preg_match('/^[A-Za-z0-9.-]+(:[0-9]{1,5})?$|^\[[0-9a-fA-F:]+\](:[0-9]{1,5})?$/', $host)
                                   ? (Security::https() ? 'https://' : 'http://') . $host : '');
      $twig->addGlobal('page_path', (string) (parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?: '/'));
      $twig->addGlobal('log_admin', Security::isAdmin());   # Home's status pill links to the Live log only for the admin (v2.20.1)
      # weekday(ts) / weekday(ts, 'EEEE'): the weekday name in the page's language
      $twig->addFilter(new \Twig\TwigFilter('weekday', function ($ts, $pattern = 'EEE') {
        if (class_exists('IntlDateFormatter')) {
          $f = new \IntlDateFormatter(Lang::locale(), \IntlDateFormatter::NONE, \IntlDateFormatter::NONE,
                                      Config::TIMEZONE, null, $pattern);
          $out = $f->format((int)$ts);
          if ($out !== false) { return $out; }
        }
        return date($pattern === 'EEEE' ? 'l' : 'D', (int)$ts);
      }));
      # asset('/assets/js/x.js') adds the file's modification time, so browsers fetch a
      # changed file after an update instead of using their cached copy
      $twig->addFunction(new \Twig\TwigFunction('sat_cls', function ($name) { return Sats::cls($name); }));
      $twig->addFunction(new \Twig\TwigFunction('sat_hex', function ($name, $dark = false) { return Sats::PALETTE[Sats::colour($name)][$dark ? 1 : 0]; }));
      $twig->addGlobal('sat_sc', Sats::forJs());
      $twig->addFunction(new \Twig\TwigFunction('asset', function ($path) {
        $mtime = @filemtime(dirname(__DIR__) . '/public' . $path);
        return $mtime ? $path . '?v=' . $mtime : $path;
      }));
    }

    # an address's own words (/home?lang=x) are among $args: they never replace the site's values (v1.22.0)
    echo $twig->render($template, array_diff_key($args, $twig->getGlobals()));
  }
}

?>
