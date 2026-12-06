-- page analytics (v2.19.0): the visitor's country, ISO 3166 two-letter code from db/geoip.sqlite
-- (scripts/geoip_update.sh); NULL when unknown or from the home network
ALTER TABLE page_views ADD COLUMN country text;
