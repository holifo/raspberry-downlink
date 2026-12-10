-- APRS stations heard in an amateur pass (v2.23.0): an ISS pass now decodes SSTV, APRS and voice
-- on both bands at once, so one capture can have pictures (img_count, sat_type 3) and stations too.
-- APRS-only passes (sat_type 4) keep their stations in img_count as before.
ALTER TABLE decoded_passes ADD COLUMN stations integer;
UPDATE decoded_passes SET stations = img_count WHERE sat_type = 4;
