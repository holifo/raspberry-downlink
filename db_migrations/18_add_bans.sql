-- sign-in protection (v2.20.0, Lib\Security): wrong sign-ins and the addresses banned for them
CREATE TABLE IF NOT EXISTS login_fails (
  id integer PRIMARY KEY AUTOINCREMENT,
  ts integer NOT NULL,
  ip text NOT NULL,
  user text,
  counted integer DEFAULT 0
);
CREATE INDEX IF NOT EXISTS login_fails_ip ON login_fails (ip, ts);
CREATE TABLE IF NOT EXISTS bans (
  ip text PRIMARY KEY,
  until integer NOT NULL,
  strikes integer NOT NULL DEFAULT 1,
  last integer NOT NULL,
  reason text
);
