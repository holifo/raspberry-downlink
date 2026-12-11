#!/usr/bin/env python3

import sqlite3
from datetime import datetime
import os
import sys

if __name__ == "__main__":
    if len(sys.argv) not in (2, 3, 4):
        print("Usage: {} <database_path> [own_sdr: true|false [ON_SHARED_SDR]]".format(sys.argv[0]))
        sys.exit(1)

    database_path = os.path.expanduser(sys.argv[1])
    conn = sqlite3.connect(database_path)
    cursor = conn.cursor()

    # Meteor rows left from before the split (v1.0.0) are Raspberry-SatWX's business, not compared
    cursor.execute("SELECT sat_name, pass_start, pass_end, max_elev, is_active, pass_start_azimuth, direction, azimuth_at_max, at_job_id "
                   "FROM predict_passes WHERE sat_name NOT LIKE 'METEOR%' ORDER BY pass_start")
    passes = cursor.fetchall()
    # own_sdr: the satellites in ON_SHARED_SDR (comma-separated names: the 2 m ones that borrow
    # Raspberry-SatWX's Meteor dongle, sdr_2m: meteor) record on another RTL-SDR than the rest, so
    # each group is compared on its own; otherwise all of them compete for the one dongle
    own_sdr = len(sys.argv) >= 3 and sys.argv[2].lower() == "true"
    shared = set(n for n in (sys.argv[3] if len(sys.argv) == 4 else "").split(",") if n)
    if own_sdr:
        groups = [[p for p in passes if p[0] in shared], [p for p in passes if p[0] not in shared]]
    else:
        groups = [passes]

    def loser(a, b):
        """Of two overlapping passes (a starts first), the one to drop: the ISS wins over the other
        amateur satellites, otherwise the lower maximum elevation loses."""
        iss_a, iss_b = a[0] == "ISS", b[0] == "ISS"
        if iss_a != iss_b:
            return b if iss_a else a
        return b if a[3] > b[3] else a

    def drop_pass(p):
        """Remove a pass's at job (by its id; the old way removed every job of that minute, which
        could take a pass on the other dongle with it) and its row."""
        print("Overlapping pass at:", datetime.fromtimestamp(p[1]).strftime("%Y-%m-%d %H:%M:%S"), p[0])
        if p[8]:
            os.system("atrm {} 2>/dev/null".format(int(p[8])))
        cursor.execute("DELETE FROM predict_passes WHERE pass_start = ? AND sat_name = ?", (p[1], p[0]))
        conn.commit()

    # each pass is compared with the last pass that was kept, not just its neighbour: with a short
    # pass between two overlapping long ones, dropping the short one used to leave both long ones
    for group in groups:
        kept = None
        for p in group:
            if kept is not None and kept[1] < p[1] < kept[2]:
                drop = loser(kept, p)
                if drop[8] != 0:
                    drop_pass(drop)
                    if drop is kept:
                        kept = p
                    continue
            kept = p

    conn.close()
    print("Finished comparing and deleting rows based on max_elev and sat_name")
