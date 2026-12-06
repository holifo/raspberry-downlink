-- page analytics (v2.18.0, Lib\Analytics, Admin > Analytics): one row per public page view.
-- visitor is a hash that changes every day (no address is stored); lan = 1 from the home network
CREATE TABLE IF NOT EXISTS page_views (
  id integer PRIMARY KEY AUTOINCREMENT,
  ts integer NOT NULL,
  day text NOT NULL,
  hour integer,
  path text,
  cat text,
  visitor text,
  device text,
  browser text,
  lang text,
  referrer text,
  lan integer DEFAULT 0
);
CREATE INDEX IF NOT EXISTS page_views_ts ON page_views (ts);
CREATE INDEX IF NOT EXISTS page_views_day ON page_views (day);
