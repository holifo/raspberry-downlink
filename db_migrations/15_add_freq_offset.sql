-- the receiver's frequency error on a Meteor pass, Hz after the Doppler shift (spectrogram.py
-- freq_offset), and the PPM correction it was recorded with (v2.17.0, the PPM advisor)
ALTER TABLE decoded_passes ADD COLUMN freq_offset integer;
ALTER TABLE decoded_passes ADD COLUMN ppm real;
-- the pass across the sky, [[azimuth, elevation, % locked, peak SNR], …] every 10 s (spectrogram.py
-- sky_track), for the horizon map
ALTER TABLE decoded_passes ADD COLUMN sky text;
