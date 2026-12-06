<?php

namespace Lib;

use Config\Config;

# The admin pages' protection (v2.17.0):
# - the login check compares in constant time and slows down guessing: after LOGIN_MAX wrong
#   logins from one address within LOGIN_WINDOW seconds, that address gets 429 until the
#   window has passed (counted in a small file per address in the system's temp folder);
# - every form that changes something carries a token (rd1_csrf) made from the admin login
#   and the day, so a page on another site can't make the browser post it, even with the
#   login cached (the Origin/Referer check stays as a second test);
# - pages get headers that stop other sites framing them and browsers guessing file types.
# Since v2.19.0 the admin pages sign in with a form (/admin/login) instead of the browser's
# password box, so they can sign out (/admin/logout): a signed cookie, rd1_admin, holds an expiry
# and a random part with an HMAC made from the admin login, so changing the password signs every
# browser out. HttpOnly, SameSite=Lax, Secure over HTTPS.
class Security {
  const COOKIE = 'rd1_admin';
  const SESSION_HOURS = 12;          # without "keep me signed in"
  const REMEMBER_DAYS = 30;
  const LOGIN_MAX = 10;
  const LOGIN_WINDOW = 900;

  private static function key() {
    return Config::ADMIN_USER . "\0" . Config::ADMIN_PASS . "\0" . Config::DOWNLINK_HOME;
  }

  # today's token; yesterday's is accepted too, so a page left open over midnight still works
  public static function token($day = null) {
    $day = $day ?? gmdate('Ymd');
    return hash_hmac('sha256', 'rd1-csrf-' . $day, self::key());
  }

  public static function tokenOk($t) {
    if (!is_string($t) || $t === '') { return false; }
    foreach ([gmdate('Ymd'), gmdate('Ymd', time() - 86400)] as $d) {
      if (hash_equals(self::token($d), $t)) { return true; }
    }
    return false;
  }

  public static function credentialsOk($user, $pass) {
    return is_string($user) && is_string($pass)
        && hash_equals((string)Config::ADMIN_USER, $user)
        && hash_equals((string)Config::ADMIN_PASS, $pass);
  }

  private static function failFile() {
    $ip = $_SERVER['REMOTE_ADDR'] ?? 'unknown';
    return rtrim(sys_get_temp_dir(), '/') . '/rd1-login-' . md5($ip) . '.json';
  }

  private static function fails() {
    $f = self::failFile();
    $list = is_readable($f) ? json_decode((string)@file_get_contents($f), true) : null;
    $now = time();
    return array_values(array_filter(is_array($list) ? $list : [], function ($t) use ($now) {
      return is_int($t) && $t > $now - self::LOGIN_WINDOW;
    }));
  }

  # seconds until this address may try again (0 = now)
  public static function blockedFor() {
    $list = self::fails();
    if (count($list) < self::LOGIN_MAX) { return 0; }
    return max(1, min($list) + self::LOGIN_WINDOW - time());
  }

  public static function loginFailed() {
    $list = self::fails();
    $list[] = time();
    @file_put_contents(self::failFile(), json_encode(array_slice($list, -50)), LOCK_EX);
    error_log('Admin login failed from ' . ($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    usleep(700000);
  }

  public static function loginOk() {
    $f = self::failFile();
    if (is_file($f)) { @unlink($f); }
  }

  private static function https() {
    return (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off')
        || strtolower($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '') === 'https';
  }

  private static function sign($exp, $nonce) {
    return hash_hmac('sha256', 'rd1-admin|' . $exp . '|' . $nonce, self::key());
  }

  public static function signedIn() {
    $c = $_COOKIE[self::COOKIE] ?? '';
    if (!is_string($c) || !preg_match('/^(\d{9,12})\.([0-9a-f]{32})\.([0-9a-f]{64})$/', $c, $m)) { return false; }
    return (int)$m[1] > time() && hash_equals(self::sign($m[1], $m[2]), $m[3]);
  }

  public static function signIn($remember) {
    $exp = time() + ($remember ? self::REMEMBER_DAYS * 86400 : self::SESSION_HOURS * 3600);
    $nonce = bin2hex(random_bytes(16));
    setcookie(self::COOKIE, $exp . '.' . $nonce . '.' . self::sign($exp, $nonce), [
      'expires' => $remember ? $exp : 0, 'path' => '/', 'secure' => self::https(),
      'httponly' => true, 'samesite' => 'Lax']);
  }

  public static function signOut() {
    setcookie(self::COOKIE, '', ['expires' => time() - 3600, 'path' => '/', 'secure' => self::https(),
                                 'httponly' => true, 'samesite' => 'Lax']);
  }

  # where to go after signing in: an admin page of this site only
  public static function next($n) {
    return (is_string($n) && preg_match('#^/admin/[A-Za-z0-9_/?=&%.-]*$#', $n) && strpos($n, '/admin/log') !== 0
            && strpos($n, '/admin/login') !== 0) ? $n : '/admin/passes';
  }

  # sent with every page
  public static function headers() {
    if (headers_sent()) { return; }
    header('X-Content-Type-Options: nosniff');
    header('X-Frame-Options: SAMEORIGIN');
    header('Referrer-Policy: same-origin');
  }
}

?>
