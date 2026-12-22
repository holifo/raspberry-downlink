-- v1.9.0: what each pass says about its RTL-SDR (freq_offset.py, ppm.py) and recordings that
-- ended early (receive_sat.sh)
CREATE TABLE IF NOT EXISTS freq_checks (
  id integer PRIMARY KEY AUTOINCREMENT,
  ts integer NOT NULL,              -- the pass's start
  sat_name text,
  band text,
  serial text,                      -- the RTL-SDR's serial ('' when it has none)
  mhz real,                         -- the frequency the offset was measured at
  offset_hz integer,                -- where the signal sat, after the Doppler shift (+ = above)
  snr real,
  applied_ppm integer,              -- the correction the recording was made with (rtl_sdr -p)
  ideal_ppm real                    -- the correction that would have put it in the middle
);
CREATE INDEX IF NOT EXISTS freq_checks_serial ON freq_checks (serial, ts);
CREATE TABLE IF NOT EXISTS rec_stops (
  id integer PRIMARY KEY AUTOINCREMENT,
  ts integer NOT NULL,              -- when the recording stopped
  pass_start integer,
  sat_name text,
  band text,
  serial text,
  planned integer,                  -- seconds it should have run
  got integer,                      -- seconds it ran
  reason text,                      -- satwx, other_pass, usb_gone, sdr_error, unknown
  detail text,
  resumed integer DEFAULT 0         -- 1 when the rest of the pass was recorded after it
);
CREATE INDEX IF NOT EXISTS rec_stops_ts ON rec_stops (ts);
