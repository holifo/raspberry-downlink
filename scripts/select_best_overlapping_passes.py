#!/usr/bin/env python3
"""Drop the lower of two passes that overlap on one RTL-SDR (select_best_overlapping_passes).

    select_best_overlapping_passes.py DB [NAME=INDEX,...]

NAME=INDEX gives each satellite's main-band RTL-SDR (schedule.sh, v1.5.0): passes on different
dongles don't compete; without it, every pass competes with every other. Of two overlapping passes
on one dongle the one with the lower maximum elevation goes, its `at` job and its row (CLASH_RULE
elevation); with CLASH_RULE history (v1.9.0, the default) the one less likely to give anything:
each satellite's share of decoded passes over the last 60 days on this station, (decoded + 1) /
(recorded + 2) so a satellite with little history counts as 50 %, times (0.5 + elevation / 180).
With no history both are 50 % and the higher pass stays, as before. A pass's
second band (the other band of a satellite with both, on its own dongle) is not compared: at the
pass, a main band takes the dongle from another pass's second band (receive_sat.sh).
"""
import os
import sqlite3
import sys
from datetime import datetime

if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        print(__doc__)
        sys.exit(1)

    conn = sqlite3.connect(os.path.expanduser(sys.argv[1]))
    cursor = conn.cursor()
    # Meteor rows left from before the split (v1.0.0) are Raspberry-SatWX's business, not compared
    cursor.execute("SELECT sat_name, pass_start, pass_end, max_elev, is_active, pass_start_azimuth, direction, azimuth_at_max, at_job_id "
                   "FROM predict_passes WHERE sat_name NOT LIKE 'METEOR%' ORDER BY pass_start")
    passes = cursor.fetchall()
    sdr = {}
    for pair in (sys.argv[2] if len(sys.argv) == 3 else "").split(","):
        name, _, idx = pair.partition("=")
        if name and idx:
            sdr[name] = idx
    rule = os.environ.get("CLASH_RULE", "history")
    rate = {}
    if rule == "history":
        try:
            since = int(datetime.now().timestamp()) - 60 * 86400
            for sat, n, ok in cursor.execute(
                    "SELECT COALESCE(d.sat_name, p.sat_name), COUNT(*), SUM(CASE WHEN d.decoded = 1 THEN 1 ELSE 0 END) "
                    "FROM decoded_passes d LEFT JOIN predict_passes p ON p.pass_start = d.pass_start "
                    "WHERE d.pass_start > ? AND d.sat_type >= 3 GROUP BY 1", (since,)).fetchall():
                if sat:
                    rate[sat] = (int(ok or 0) + 1) / (int(n) + 2)
        except sqlite3.Error:
            rate = {}

    def worth(p):
        """How much a pass is worth: its satellite's decode rate weighed with its height."""
        if rule != "history":
            return float(p[3])
        return rate.get(p[0], 0.5) * (0.5 + min(float(p[3]), 90.0) / 180.0)

    groups = {}
    for p in passes:
        groups.setdefault(sdr.get(p[0], "-"), []).append(p)

    def drop_pass(p):
        """Remove a pass's at job (by its id) and its row."""
        print("Overlapping pass at:", datetime.fromtimestamp(p[1]).strftime("%Y-%m-%d %H:%M:%S"), p[0])
        if p[8]:
            os.system("atrm {} 2>/dev/null".format(int(p[8])))
        cursor.execute("DELETE FROM predict_passes WHERE pass_start = ? AND sat_name = ?", (p[1], p[0]))
        conn.commit()

    # each pass is compared with the last pass that was kept, not just its neighbour: with a short
    # pass between two overlapping long ones, dropping the short one used to leave both long ones
    for group in groups.values():
        kept = None
        for p in group:
            if kept is not None and kept[1] < p[1] < kept[2]:
                drop = p if (worth(kept), kept[3]) >= (worth(p), p[3]) else kept
                if drop[8] != 0:
                    drop_pass(drop)
                    if drop is kept:
                        kept = p
                    continue
            kept = p

    conn.close()
    print("Finished comparing and deleting rows ({})".format(
        "decode history and max_elev" if rule == "history" else "max_elev"))
