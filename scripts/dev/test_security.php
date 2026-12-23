<?php
# The admin sign-in (webpanel/Lib/Security.php), run by scripts/dev/check_syntax.sh:
#   php scripts/dev/test_security.php
# - a cookie or form token can't be worked out from the login alone (they are signed with the random
#   secret in the table `secrets`): the token is on public pages, so with a key made from the password
#   anyone could try passwords against it offline, without the bans noticing
# - without a password nobody signs in, not even with a well-signed cookie
# - a new password signs every browser out; without the table nobody gets in
namespace {
  if (($argv[1] ?? '') === 'case') { define('TEST_PASS', $argv[2]); define('TEST_DB', $argv[3]); }
  else { define('TEST_PASS', ''); define('TEST_DB', ''); }
}

namespace Config {
  class Config {
    const ADMIN_USER = 'admin';
    const LOCK_ADMIN = 'true';
    const DOWNLINK_HOME = '/home/pi/raspberry-downlink';
    const ADMIN_PASS = \TEST_PASS;
    const DB_FILE = \TEST_DB;
  }
}

namespace {
  $root = dirname(__DIR__, 2);
  $cookie = 'rd1_admin';
  if (($argv[1] ?? '') !== 'case') {
    $db = tempnam(sys_get_temp_dir(), 'sec');
    $bare = tempnam(sys_get_temp_dir(), 'sec');
    $s = new \SQLite3($db);
    foreach (['18_add_bans.sql', '23_add_secrets.sql'] as $m) { @$s->exec((string) @file_get_contents("$root/db_migrations/$m")); }
    $s->close();
    $run = function ($pass, $db, $code) {
      $cmd = [PHP_BINARY, __FILE__, 'case', $pass, $db, $code];
      return trim((string) shell_exec(implode(' ', array_map('escapeshellarg', $cmd)) . ' 2>&1'));
    };
    $fails = 0;
    $check = function ($ok, $what) use (&$fails) { if (!$ok) { $fails++; echo "FAIL $what\n"; } };
    foreach (['geheim-123' => 'with a password', '' => 'without a password'] as $pass => $name) {
      $check($run($pass, $db, 'forged') === 'false', "a cookie made from the login alone is refused $name");
      $check($run($pass, $db, 'token') === 'false', "the form token gives the password away $name");
    }
    $good = $run('geheim-123', $db, 'cookie');
    $check($run('geheim-123', $db, "use:$good") === 'true', 'a real cookie works on the next page');
    $check($run('another-1', $db, "use:$good") === 'false', 'a new password signs browsers out');
    $check($run('', $db, 'own') === 'false', 'nobody is signed in while no password is set');
    $check($run('', $db, 'login') === 'false', 'an empty password is refused');
    $check($run('geheim-123', $db, 'login') === 'true', 'the right password is accepted');
    $t = $run('geheim-123', $db, 'mytoken');
    $check($run('geheim-123', $db, "tokenok:$t") === 'true', "a form's token is accepted when it is sent");
    $check($run('geheim-123', $bare, 'mytoken') !== $run('geheim-123', $bare, 'mytoken'), 'without the table every page has its own key');
    unlink($db);
    unlink($bare);
    echo $fails ? "sign-in tests: $fails failures\n" : "sign-in tests: passed\n";
    exit($fails ? 1 : 0);
  }

  require $root . '/webpanel/Lib/Security.php';
  $code = $argv[4];
  $old = \Config\Config::ADMIN_USER . "\0" . \Config\Config::ADMIN_PASS . "\0" . \Config\Config::DOWNLINK_HOME;
  $exp = time() + 1000;
  $nonce = str_repeat('a', 32);
  $sign = new \ReflectionMethod('Lib\Security', 'sign');
  $sign->setAccessible(true);
  $own = "$exp.$nonce." . $sign->invoke(null, $exp, $nonce);
  if ($code === 'cookie') { echo $own; exit; }
  if ($code === 'mytoken') { echo \Lib\Security::token(); exit; }
  if ($code === 'login') { echo json_encode(\Lib\Security::credentialsOk('admin', \Config\Config::ADMIN_PASS)); exit; }
  if ($code === 'token') { echo json_encode(\Lib\Security::token() === hash_hmac('sha256', 'rd1-csrf-' . gmdate('Ymd'), $old)); exit; }
  if (strpos($code, 'tokenok:') === 0) { echo json_encode(\Lib\Security::tokenOk(substr($code, 8))); exit; }
  $_COOKIE[$cookie] = $code === 'forged' ? "$exp.$nonce." . hash_hmac('sha256', "rd1-admin|$exp|$nonce", $old)
                    : ($code === 'own' ? $own : substr($code, 4));
  echo json_encode(\Lib\Security::signedIn());
}
