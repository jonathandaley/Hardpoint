#!/usr/bin/env python3
"""T840: one bot behavior against another. Elite bots, identical seeded hangars, every map, both sides of each.

    ai_ab.py <run name> <a> <b> [seeds] [jobs]     raw data: build/balance/<run>/raw (resumable); SEED0=<n> other hangars;
    MODE=deathmatch (judge it by the kill lead: most matches run out the 10 minutes);
    TEAM=<a balance_match setup>, e.g. Denali:STOCK+random (one bot a side flies nothing but Denalis)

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
MODE = os.environ.get("MODE", "beacons")
TEAM = os.environ.get("TEAM", "heavylater")

run, a, b = sys.argv[1:4]
seeds, jobs = (int(x) for x in (sys.argv[4:] + ["1", "10"][len(sys.argv) - 4:]))
base = os.path.join(R.ROOT, "build", "balance", run)
raw = os.path.join(base, "raw")
os.makedirs(raw, exist_ok=True)
plan = []
for k in range(seeds * len(R.MAPS)):
    for side in (0, 1):
        ai = (a, b) if side == 0 else (b, a)
        j = {"id": "%d_%d" % (k, side), "kind": "ai", "seed": SEED0 + k, "size": 5, "max_s": 600, "mode": MODE,
             "map": R.MAPS[k % len(R.MAPS)], "aim": "elite", "team0": TEAM, "team1": TEAM,
             "ai0": ai[0], "ai1": ai[1]}
        plan.append(j)
with ThreadPoolExecutor(jobs) as ex:
    print(dict(Counter(ex.map(lambda j: R.run_job(j, raw, os.path.join(base, "work")), plan))))
won, tot, lead, pairs = Counter(), Counter(), {}, {}
for f in sorted(glob.glob(os.path.join(raw, "*.jsonl"))):
    rows = [json.loads(x) for x in open(f)]
    job, m = rows[0], next(r for r in rows if r["kind"] == "bal-match")
    k = [sum(r["kills"] for r in rows if r["kind"] == "bal" and r["team"] == t) for t in (0, 1)]
    for t in (0, 1):
        ai = job["ai%d" % t]
        won[ai] += m["winner"] == t
        tot[ai, "n"] += 1
        tot[ai, "caps"] += sum(r["caps"] for r in rows if r["kind"] == "bal" and r["team"] == t)
        tot[ai, "kills"] += k[t]
        by = k[t] - k[1 - t] if MODE == "deathmatch" else m["scores"][t] - m["scores"][1 - t]
        tot[ai, "lead"] += by
        pairs.setdefault(job["map"], {}).setdefault(ai, []).append(by)
        lead.setdefault(ai, []).append(by)
for ai in (a, b):
    n = max(1, tot[ai, "n"])
    print("ai %s: won %d of %d, %s lead %+.1f (ahead in %d, behind in %d), captures %.1f, kills %.1f a match" % (ai, won[ai], n,
          "kill" if MODE == "deathmatch" else "score", tot[ai, "lead"] / n, sum(x > 0 for x in lead[ai]), sum(x < 0 for x in lead[ai]),
          tot[ai, "caps"] / n, tot[ai, "kills"] / n))
print("lead per map (both sides), %s:" % a, {k: round(sum(v.get(a, [])) / max(1, len(v.get(a, []))), 1) for k, v in pairs.items()})
