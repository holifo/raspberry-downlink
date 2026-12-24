#!/usr/bin/env python3
"""~/.ground-station/downlink-passes.json, for the other projects on the same machine (v1.13.0).

    sqlite3 -json … | shared_passes.py        rows: sat, start, end, plan (pass_plan.py's JSON)

{"made", "passes": [{"sat", "start", "end", "serials": [the RTL-SDRs it records with]}]}
"serials" is left out when the plan doesn't name every one of them: then it may be any of ours."""
import json
import sys
import time


def serials(plan):
    try:
        bands = json.loads(plan or '')['sdrs'].values()
        used = [b.get('serial') for b in bands if not b.get('off')]
    except (ValueError, KeyError, TypeError, AttributeError):
        return None
    return sorted(set(used)) if used and all(used) else None


def passes(rows):
    out = []
    for r in rows:
        p = {k: r[k] for k in ('sat', 'start', 'end')}
        s = serials(r.get('plan'))
        out.append(dict(p, serials=s) if s else p)
    return out


if __name__ == '__main__':
    print(json.dumps({'made': int(time.time()), 'passes': passes(json.loads(sys.stdin.read() or '[]'))}))
