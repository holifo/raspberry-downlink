#!/usr/bin/env python3

import sqlite3
from datetime import datetime
import os
import sys

if __name__ == "__main__":
    if len(sys.argv) not in (3, 4, 5):
        print("Usage: {} <database_path> <prefer_meteor: true|false> [iss_own_sdr: true|false [ON_METEOR_SDR]]".format(sys.argv[0]))
        sys.exit(1)

    database_path = os.path.expanduser(sys.argv[1])
    prefer_meteor = sys.argv[2].lower() == "true"
    conn = sqlite3.connect(database_path)
    cursor = conn.cursor()

    cursor.execute("SELECT sat_name, pass_start, pass_end, max_elev, is_active, pass_start_azimuth, direction, azimuth_at_max, at_job_id FROM predict_passes ORDER BY pass_start")
    passes = cursor.fetchall()
    # the ISS on its own RTL-SDR (iss_sdr_device) records alongside the Meteors, and so do the
    # other amateur satellites (ham_sats), which use the ISS's dongle: then the Meteors are
    # compared among themselves and the ISS's dongle's satellites among themselves; with one RTL-SDR all of them compete for it. ON_METEOR_SDR
    # (comma-separated names) are satellites that record on the Meteors' dongle anyway (sdr_2m:
    # meteor, the 2 m ones): they go with the Meteors
    own_sdr = len(sys.argv) >= 4 and sys.argv[3].lower() == "true"
    on_meteor = set(n for n in (sys.argv[4] if len(sys.argv) == 5 else "").split(",") if n)
    if own_sdr:
        mine = lambda p: "METEOR" in p[0] or p[0] in on_meteor
        groups = [[p for p in passes if mine(p)], [p for p in passes if not mine(p)]]
    else:
        groups = [passes]

    def loser(a, b):
        """Of two overlapping passes (a starts first), the one to drop: Meteor wins over any other
        satellite when prefer_meteor, then the ISS over the other amateur satellites, otherwise
        the lower maximum elevation loses."""
        meteor_a, meteor_b = "METEOR" in a[0], "METEOR" in b[0]
        if prefer_meteor and meteor_a != meteor_b:
            return b if meteor_a else a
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

    # each pass is compared with the last pass that was kept, not just its neighbour: with an ISS
    # pass between two overlapping Meteor passes, dropping the ISS pass used to leave both Meteors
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
