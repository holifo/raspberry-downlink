<?php

namespace Lib;

use Config\Config;

# The admin pages' protection (v2.17.0):
# - the login check compares in constant time and slows down guessing (and since v2.20.0
#   repeat offenders are banned, see BAN_STEPS);
# - every form that changes something carries a token (rd1_csrf) of the day,
#   signed with key(), so a page on another site can't make the browser post it, even with the
#   login cached (the Origin/Referer check stays as a second test);
# - pages get headers that stop other sites framing them and browsers guessing file types.
# Since v2.19.0 the admin pages sign in with a form (/admin/login) instead of the browser's
# password box, so they can sign out (/admin/logout): a signed cookie, rd1_admin, holds an expiry
# and a random part with an HMAC (key()); changing the password signs every
# browser out. HttpOnly, SameSite=Lax, Secure over HTTPS.
class Security {
  const COOKIE = 'rd1_admin';
  const SESSION_HOURS = 12;          # without "keep me signed in"
  const REMEMBER_DAYS = 30;
  const LOGIN_MAX = 10;
  const LOGIN_WINDOW = 900;

  # What the cookies and form tokens are signed with (v1.11.2): 32 random bytes made at the first
  # visit and kept in the database (secrets, migration 23), with the login mixed in, so a new
  # password signs every browser out. The tokens are on public pages: made from the login alone, as
  # before, they let anyone try passwords offline. Without the table every page makes its own
  # secret, so nobody gets in.
  private static function key() {
    static $secret = null;
    if ($secret === null) {
      $secret = bin2hex(random_bytes(32));
      if (($db = self::db()) && ($st = @$db->prepare("INSERT OR IGNORE INTO secrets (name, value) VALUES ('web', :v)"))) {
        $st->bindValue(':v', $secret);
        @$st->execute();
        $secret = @$db->querySingle("SELECT value FROM secrets WHERE name = 'web'") ?: bin2hex(random_bytes(32));
      }
    }
    return $secret . "\0" . Config::ADMIN_USER . "\0" . Config::ADMIN_PASS;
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
    return is_string($user) && is_string($pass) && Config::ADMIN_PASS !== ''      # no password set: nobody
        && hash_equals((string)Config::ADMIN_USER, $user)
        && hash_equals((string)Config::ADMIN_PASS, $pass);
  }

  # Repeat offenders (v2.20.0, fail2ban-style): wrong sign-ins are kept in the database
  # (login_fails: time, address, user name tried; 30 days). LOGIN_MAX of them from one address
  # within LOGIN_WINDOW is a strike, and the address is banned (bans: until, strikes) for
  # BAN_STEPS[strikes - 1]: 15 min, 6 h, 7 days, then 30 days each time; strikes older than
  # STRIKE_DAYS are forgotten. A ban from the internet blocks the whole site (index.php, 403);
  # one from the home network (a typo on the owner's phone) only blocks signing in and never
  # grows past the first step. Admin > Security lists both and can lift a ban.
  const BAN_STEPS = [900, 21600, 604800, 2592000];
  const STRIKE_DAYS = 30;

  private static $db = null;

  private static function db() {
    if (self::$db === null) {
      try {
        self::$db = new \SQLite3(Config::DB_FILE);
        self::$db->busyTimeout(1500);
        if (!@self::$db->querySingle("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'bans'")) {
          self::$db = false;                              # before migration 18
        }
      } catch (\Throwable $e) {
        self::$db = false;
      }
    }
    return self::$db;
  }

  public static function ip() {
    return (string)($_SERVER['REMOTE_ADDR'] ?? '');
  }

  public static function isLan($ip) {
    return $ip === '' || filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE) === false;
  }

  # seconds until this address may try again (0 = now)
  public static function blockedFor($ip = null) {
    $db = self::db();
    if (!$db) { return 0; }
    $st = $db->prepare('SELECT until FROM bans WHERE ip = :ip');
    $st->bindValue(':ip', $ip ?? self::ip());
    $r = $st->execute()->fetchArray(SQLITE3_NUM);
    return $r ? max(0, (int)$r[0] - time()) : 0;
  }

  # index.php: an address banned from the internet gets nothing from the site
  public static function blockSite() {
    $ip = self::ip();
    if (self::isLan($ip)) { return; }
    $wait = self::blockedFor($ip);
    if ($wait > 0) {
      http_response_code(403);
      header('Retry-After: ' . $wait);
      header('Content-Type: text/plain; charset=utf-8');
      header('Cache-Control: no-store');
      echo "Blocked after too many wrong sign-ins. Try again later.\n";
      exit;
    }
  }

  public static function loginFailed($user = '') {
    $ip = self::ip();
    error_log('Admin login failed from ' . $ip);
    usleep(700000);
    $db = self::db();
    if (!$db) { return; }
    $now = time();
    $st = $db->prepare('INSERT INTO login_fails (ts, ip, user) VALUES (:ts, :ip, :u)');
    $st->bindValue(':ts', $now, SQLITE3_INTEGER);
    $st->bindValue(':ip', $ip);
    $st->bindValue(':u', mb_substr(is_string($user) ? $user : '', 0, 40));
    $st->execute();
    $st = $db->prepare('SELECT COUNT(*) FROM login_fails WHERE ip = :ip AND ts > :t AND counted = 0');
    $st->bindValue(':ip', $ip);
    $st->bindValue(':t', $now - self::LOGIN_WINDOW, SQLITE3_INTEGER);
    if ((int)$st->execute()->fetchArray(SQLITE3_NUM)[0] < self::LOGIN_MAX) { return; }
    # a strike: these tries are used up, the address is banned
    $st = $db->prepare('UPDATE login_fails SET counted = 1 WHERE ip = :ip');
    $st->bindValue(':ip', $ip);
    $st->execute();
    $st = $db->prepare('SELECT strikes, last FROM bans WHERE ip = :ip');
    $st->bindValue(':ip', $ip);
    $r = $st->execute()->fetchArray(SQLITE3_ASSOC);
    $strikes = ($r && (int)$r['last'] > $now - self::STRIKE_DAYS * 86400) ? (int)$r['strikes'] + 1 : 1;
    if (self::isLan($ip)) { $strikes = 1; }
    $len = self::BAN_STEPS[min($strikes, count(self::BAN_STEPS)) - 1];
    $st = $db->prepare('INSERT OR REPLACE INTO bans (ip, until, strikes, last, reason) VALUES (:ip, :u, :s, :l, :r)');
    $st->bindValue(':ip', $ip);
    $st->bindValue(':u', $now + $len, SQLITE3_INTEGER);
    $st->bindValue(':s', $strikes, SQLITE3_INTEGER);
    $st->bindValue(':l', $now, SQLITE3_INTEGER);
    $st->bindValue(':r', self::LOGIN_MAX . ' wrong sign-ins');
    $st->execute();
    error_log('Admin login: ' . $ip . ' banned for ' . round($len / 60) . ' min (strike ' . $strikes . ')');
    if (mt_rand(1, 20) === 1) {
      $db->exec('DELETE FROM login_fails WHERE ts < ' . ($now - self::STRIKE_DAYS * 86400));
      $db->exec('DELETE FROM bans WHERE until < ' . $now . ' AND last < ' . ($now - self::STRIKE_DAYS * 86400));
    }
  }

  public static function loginOk() {
    $db = self::db();
    if (!$db) { return; }
    $st = $db->prepare('UPDATE login_fails SET counted = 1 WHERE ip = :ip');
    $st->bindValue(':ip', self::ip());
    $st->execute();
  }

  # Admin > Security: lift a ban (strikes are kept, so a new one still grows)
  public static function unban($ip) {
    $db = self::db();
    if (!$db) { return false; }
    $st = $db->prepare('UPDATE bans SET until = 0 WHERE ip = :ip');
    $st->bindValue(':ip', $ip);
    return (bool)$st->execute();
  }

  public static function https() {
    return (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off')
        || strtolower($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '') === 'https';
  }

  private static function sign($exp, $nonce) {
    return hash_hmac('sha256', 'rd1-admin|' . $exp . '|' . $nonce, self::key());
  }

  public static function signedIn() {
    if (Config::ADMIN_PASS === '') { return false; }
    $c = $_COOKIE[self::COOKIE] ?? '';
    if (!is_string($c) || !preg_match('/^(\d{9,12})\.([0-9a-f]{32})\.([0-9a-f]{64})$/', $c, $m)) { return false; }
    return (int)$m[1] > time() && hash_equals(self::sign($m[1], $m[2]), $m[3]);
  }

  # may use the Admin pages: the lock is off, or signed in
  public static function isAdmin() {
    return Config::LOCK_ADMIN != 'true' || self::signedIn();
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

  # where to go after signing in: an admin page of this site (or the Live log) only
  public static function next($n) {
    if ($n === '/log') { return $n; }
    return (is_string($n) && preg_match('#^/admin/[A-Za-z0-9_/?=&%.-]*$#', $n) && strpos($n, '/admin/log') !== 0
            && strpos($n, '/admin/login') !== 0) ? $n : '/admin/passes';
  }

  # the Live log without signing in (setting live_log_public, v2.20.0)
  public static function logOpen() {
    return Config::LOCK_ADMIN != 'true' || (defined('Config\\Config::LIVE_LOG_PUBLIC') && Config::LIVE_LOG_PUBLIC)
        || self::signedIn();
  }

  # Content-Security-Policy (v2.20.0): the site's own files plus the CDNs base.html and the map
  # use; inline scripts and styles are still allowed (the views have many), everything else
  # (other sites' scripts, plugins, being framed elsewhere, forms posting away) is not
  const CSP = "default-src 'self'; "
            . "script-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net https://code.jquery.com; "
            . "style-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net https://use.fontawesome.com; "
            . "font-src 'self' data: https://use.fontawesome.com https://cdn.jsdelivr.net; "
            . "img-src 'self' data: blob:; media-src 'self' blob:; "
            . "connect-src 'self' https://celestrak.org https://cdn.jsdelivr.net; "
            . "worker-src 'self'; manifest-src 'self'; frame-src 'self'; frame-ancestors 'self'; "
            . "object-src 'none'; base-uri 'self'; form-action 'self'";

  # sent with every page
  public static function headers() {
    if (headers_sent()) { return; }
    header_remove('X-Powered-By');
    header('X-Content-Type-Options: nosniff');
    header('X-Frame-Options: SAMEORIGIN');
    header('Referrer-Policy: same-origin');
    header('Content-Security-Policy: ' . self::CSP);
    header('Permissions-Policy: camera=(), microphone=(), geolocation=(), payment=(), usb=()');
    # HSTS (v2.20.0): once seen over HTTPS, browsers use HTTPS for this name for a year
    if (self::https()) { header('Strict-Transport-Security: max-age=31536000'); }
  }
}

?>
