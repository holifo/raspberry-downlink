-- geostationary pictures (v2.21.0, scripts/tools/geo_collect.py): they have no predicted pass, so
-- the capture row carries its satellite's name and the dish's elevation itself (sat_type 2)
ALTER TABLE decoded_passes ADD COLUMN sat_name text;
ALTER TABLE decoded_passes ADD COLUMN elev integer;
