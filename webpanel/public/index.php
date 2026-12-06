<?php
# composer auto-loading
require dirname(__DIR__) . '/vendor/autoload.php';

use Config\Config;

# show times in the station's time zone (Config::TIMEZONE is the Pi's, set by Ansible)
date_default_timezone_set(Config::TIMEZONE);

# error handling: errors go to the PHP log; only the test server (php -S) shows them on the page
error_reporting(E_ALL);
$show = PHP_SAPI === 'cli-server' ? '1' : '0';
ini_set('display_errors', $show);
ini_set('display_startup_errors', $show);
ini_set('log_errors', '1');

Lib\Security::headers();
Lib\Security::blockSite();     # addresses banned for wrong sign-ins (v2.20.0)

include(__DIR__ . '/../Lib/Router.php');

# handle route dispatching
$router = new Lib\Router();
?>
