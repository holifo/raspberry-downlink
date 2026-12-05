-- the MSU-MR channels a Meteor pass sent, e.g. "123" or "124" (v2.11.0); NULL for older passes,
-- whose page then reads them from the channel images still there
ALTER TABLE decoded_passes ADD COLUMN channels text;
