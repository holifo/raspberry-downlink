-- what a scheduled pass will record (v2.13.0): frequencies and modes, the RTL-SDR, gain,
-- recording and decoders, as JSON from scripts/tools/pass_plan.py; NULL for passes scheduled
-- before it (schedule.sh reschedules once after the update, so they get one too)
ALTER TABLE predict_passes ADD COLUMN plan text;
