<?php

namespace App\Models;

# Viewers' likes of a capture's pictures (v1.11.0): one per picture per browser. The browser is
# known by a random cookie (rd1_liker); only its sha256 is stored. Migration 22.
class Likes extends \Lib\Model {
  const COOKIE = 'rd1_liker';
  const FLOOD_N = 120;               # likes from one address ...
  const FLOOD_S = 600;               # ... in this many seconds

  private function ok() {
    $r = @$this->db_conn->querySingle("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'image_likes'");
    return (bool)$r;
  }

  # this browser's id: from its cookie, or a new one (the cookie is then set)
  public static function liker($create = false) {
    $c = $_COOKIE[self::COOKIE] ?? '';
    if (preg_match('/^[0-9a-f]{32}$/', $c)) { return hash('sha256', $c); }
    if (!$create) { return ''; }
    $c = bin2hex(random_bytes(16));
    setcookie(self::COOKIE, $c, ['expires' => time() + 3 * 365 * 86400, 'path' => '/',
                                 'httponly' => true, 'samesite' => 'Lax', 'secure' => \Lib\Security::https()]);
    $_COOKIE[self::COOKIE] = $c;
    return hash('sha256', $c);
  }

  # image => count, for one pass
  public function counts($pass_id) {
    $out = [];
    if (!$this->ok()) { return $out; }
    $st = $this->db_conn->prepare('SELECT image, COUNT(*) AS n FROM image_likes WHERE pass_id = ? GROUP BY image');
    $st->bindValue(1, (int)$pass_id);
    $r = $st->execute();
    while ($row = $r->fetchArray(SQLITE3_ASSOC)) { $out[$row['image']] = (int)$row['n']; }
    return $out;
  }

  # the pictures of one pass this browser liked
  public function mine($pass_id) {
    $out = [];
    $me = self::liker();
    if ($me === '' || !$this->ok()) { return $out; }
    $st = $this->db_conn->prepare('SELECT image FROM image_likes WHERE pass_id = ? AND liker = ?');
    $st->bindValue(1, (int)$pass_id);
    $st->bindValue(2, $me);
    $r = $st->execute();
    while ($row = $r->fetchArray(SQLITE3_ASSOC)) { $out[$row['image']] = true; }
    return $out;
  }

  # pass id => total likes, for the Captures list
  public function totals($ids) {
    $out = [];
    $ids = array_values(array_filter(array_map('intval', $ids)));
    if (!$ids || !$this->ok()) { return $out; }
    $r = $this->db_conn->query('SELECT pass_id, COUNT(*) AS n FROM image_likes WHERE pass_id IN (' .
                               implode(',', $ids) . ') GROUP BY pass_id');
    while ($row = $r->fetchArray(SQLITE3_ASSOC)) { $out[(int)$row['pass_id']] = (int)$row['n']; }
    return $out;
  }

  # the most liked pictures: [{pass_id, image, n, file_path, sat_name, pass_start}]
  public function top($limit = 8, $days = 0) {
    $out = [];
    if (!$this->ok()) { return $out; }
    $since = $days > 0 ? time() - $days * 86400 : 0;
    $st = $this->db_conn->prepare('SELECT l.pass_id, l.image, COUNT(*) AS n, MAX(l.ts) AS last,
                                          d.file_path, d.pass_start,
                                          COALESCE(d.sat_name, p.sat_name) AS sat_name
                                   FROM image_likes l
                                   JOIN decoded_passes d ON d.id = l.pass_id
                                   LEFT JOIN predict_passes p ON p.pass_start = d.pass_start
                                   WHERE l.ts >= ?
                                   GROUP BY l.pass_id, l.image
                                   ORDER BY n DESC, last DESC LIMIT ?');
    $st->bindValue(1, $since);
    $st->bindValue(2, (int)$limit);
    $r = $st->execute();
    while ($row = $r->fetchArray(SQLITE3_ASSOC)) { $out[] = $row; }
    return $out;
  }

  # like (true) or take the like back (false); returns [count, liked] or a string error
  public function set($pass_id, $image, $on) {
    if (!$this->ok()) { return 'off'; }
    $me = self::liker(true);
    $ip = hash('sha256', 'rd1-like|' . \Lib\Security::ip());
    if ($on) {
      $st = $this->db_conn->prepare('SELECT COUNT(*) FROM image_likes WHERE ip = ? AND ts > ?');
      $st->bindValue(1, $ip);
      $st->bindValue(2, time() - self::FLOOD_S);
      if ((int)$st->execute()->fetchArray()[0] >= self::FLOOD_N) { return 'busy'; }
      $st = $this->db_conn->prepare('INSERT OR IGNORE INTO image_likes (pass_id, image, liker, ip, ts) VALUES (?, ?, ?, ?, ?)');
      $st->bindValue(1, (int)$pass_id);
      $st->bindValue(2, $image);
      $st->bindValue(3, $me);
      $st->bindValue(4, $ip);
      $st->bindValue(5, time());
    } else {
      $st = $this->db_conn->prepare('DELETE FROM image_likes WHERE pass_id = ? AND image = ? AND liker = ?');
      $st->bindValue(1, (int)$pass_id);
      $st->bindValue(2, $image);
      $st->bindValue(3, $me);
    }
    if (!$st->execute()) { return 'error'; }
    $n = $this->counts($pass_id)[$image] ?? 0;
    return [$n, (bool)$on];
  }
}
