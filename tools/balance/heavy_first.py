#!/usr/bin/env python3
"""T836: does opening a match in a heavy cost anything? Elite bots, identical seeded hangars on both sides; one side opens
in a heavy, the other in a light / medium, and each seed is played twice with the sides swapped.

    heavy_first.py <seeds per mode> [jobs] [run name]      raw data: build/balance/<run>/raw (resumable)
"""
import glob
import json
import os
import random
import sys
from collections import Counter
from concurrent.futures import ThreadPoolExecutor

import run_v3 as R

n, jobs, run = int(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 8, sys.argv[3] if len(sys.argv) > 3 else "heavy_first"
base = os.path.join(R.ROOT, "build", "balance", run)
raw = os.path.join(base, "raw")
os.makedirs(raw, exist_ok=True)
plan = []
for k in range(n):
    for mode in ("beacons", "deathmatch"):
        for side in (0, 1):
            spec = ["heavylater", "heavylater"]
            spec[side] = "heavyfirst"
            plan.append({"id": "%s_%d_%d" % (mode, k, side), "kind": "order", "seed": 8360 + k, "size": 5, "max_s": 600, "mode": mode,
                         "map": R.MAPS[k % len(R.MAPS)], "aim": "elite", "team0": spec[0], "team1": spec[1]})
with ThreadPoolExecutor(jobs) as ex:
    print(dict(Counter(ex.map(lambda j: R.run_job(j, raw, os.path.join(base, "work")), plan))))

for mode in ("beacons", "deathmatch"):
    won, over, diffs, kd, lead = Counter(), 0, {}, {}, Counter()
    op = {"heavyfirst": [0.0, 0.0, 0], "heavylater": [0.0, 0.0, 0]}  # the heavies' own damage, seconds, lives
    for f in glob.glob(os.path.join(raw, mode + "_*.jsonl")):
        rows = [json.loads(x) for x in open(f)]
        job, m = rows[0], next(r for r in rows if r["kind"] == "bal-match")
        h = 0 if job["team0"] == "heavyfirst" else 1
        won["first" if m["winner"] == h else "later" if m["winner"] == 1 - h else "time up"] += 1
        d, k = [0, 0], [0, 0]
        for r in rows:
            if r["kind"] == "bal":
                d[r["team"]] += r["dealt"]
                k[r["team"]] += r["kills"]
                if r["mech"] in ("Denali", "Eiger", "Everest", "Kanchenjunga", "Vesuvius"):
                    o = op[job["team%d" % r["team"]]]
                    o[0] += r["dealt"]; o[1] += r["alive_s"]; o[2] += 1
        diffs.setdefault(job["seed"], []).append((d[h] - d[1 - h]) / max(1, sum(d)))
        kd.setdefault(job["seed"], []).append(k[h] - k[1 - h])

    def ci(x):  # 95% by resampling whole seeds (both sides of a seed share its hangars)
        v = [sum(a) / len(a) for a in x.values()]
        rng = random.Random(1)
        b = sorted(sum(rng.choices(v, k=len(v))) / len(v) for _ in range(4000))
        return sum(v) / len(v), b[100], b[3900]
    print("%s: won by heavy first / later: %s" % (mode, dict(won)))
    print("   kills, heavy first minus later: %+.2f a match (95%% %+.2f to %+.2f)" % ci(kd))
    print("   share of all damage, first minus later: %+.1f%% (95%% %+.1f to %+.1f)" % tuple(100 * x for x in ci(diffs)))
    for s, (dm, sec, c) in op.items():
        print("   heavies on the %s side: %.0f damage/min over %d lives" % (s, 60 * dm / max(1, sec), c))
