#!/usr/bin/env python3
"""T840: one bot behavior against another. Elite bots, identical seeded hangars, every map, both sides of each.

    ai_ab.py <run name> <a> <b> [seeds] [jobs]     raw data: build/balance/<run>/raw (resumable); SEED0=<n> other hangars

While trying something out, give AIInputSource a `var ab := 0` and branch on it; each team's bots get a or b. Take it
out again once it's settled. 22 matches, 10 jobs: about 8 minutes; under ~16 of 22 is within luck.
"""
import glob
import json
import os
import sys
from collections import Counter
from concurrent.futures import ThreadPoolExecutor

import run_v3 as R

SEED0 = int(os.environ.get("SEED0", "8400"))

run, a, b = sys.argv[1:4]
seeds, jobs = (int(x) for x in (sys.argv[4:] + ["1", "10"][len(sys.argv) - 4:]))
base = os.path.join(R.ROOT, "build", "balance", run)
raw = os.path.join(base, "raw")
os.makedirs(raw, exist_ok=True)
plan = []
for k in range(seeds * len(R.MAPS)):
    for side in (0, 1):
        ai = (a, b) if side == 0 else (b, a)
        j = {"id": "%d_%d" % (k, side), "kind": "ai", "seed": SEED0 + k, "size": 5, "max_s": 600, "mode": "beacons",
             "map": R.MAPS[k % len(R.MAPS)], "aim": "elite", "team0": "heavylater", "team1": "heavylater",
             "ai0": ai[0], "ai1": ai[1]}
        plan.append(j)
with ThreadPoolExecutor(jobs) as ex:
    print(dict(Counter(ex.map(lambda j: R.run_job(j, raw, os.path.join(base, "work")), plan))))
won, margin, caps, kills, pairs = Counter(), Counter(), Counter(), Counter(), {}
for f in sorted(glob.glob(os.path.join(raw, "*.jsonl"))):
    rows = [json.loads(x) for x in open(f)]
    job, m = rows[0], next(r for r in rows if r["kind"] == "bal-match")
    for t in (0, 1):
        ai = job["ai%d" % t]
        won[ai] += m["winner"] == t
        won[ai, "n"] += 1
        margin[ai] += m["scores"][t] - m["scores"][1 - t]
        pairs.setdefault(job["map"], {}).setdefault(ai, []).append(m["scores"][t] - m["scores"][1 - t])
        for r in rows:
            if r["kind"] == "bal" and r["team"] == t:
                caps[ai] += r["caps"]
                kills[ai] += r["kills"]
for ai in (a, b):
    n = max(1, won[ai, "n"])
    print("ai %s: won %d of %d, score lead %+.0f, captures %.1f, kills %.1f a match" % (ai, won[ai], n, margin[ai] / n, caps[ai] / n, kills[ai] / n))
mean = lambda v: round(sum(v) / len(v)) if v else None
print("score lead per map (both sides), %s:" % a, {k: mean(v.get(a, [])) for k, v in pairs.items()})
