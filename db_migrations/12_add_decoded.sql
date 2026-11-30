-- whether a pass gave pictures, packets or images (v1.57.0). Every recorded pass with a spectrogram
-- now keeps its page; the Captures page lists the ones with 0 as "nothing decoded".
ALTER TABLE decoded_passes ADD COLUMN decoded integer DEFAULT 1;
UPDATE decoded_passes SET decoded = 0 WHERE sat_type >= 3 AND IFNULL(img_count, 0) = 0;
