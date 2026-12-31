#!/usr/bin/env python3
"""T589 balance suite v3 (report only: it changes no stats). Runs all-bot matches in the background and
keeps every line they print; tools/balance/report_v3.py turns a run into the one-page report.

    run_v3.py [--run NAME] [--quick] [--jobs N] [--duels K] [--mixed M]

  SETUPS   every hangar mech x every weapon family that fits all its slots, plus its STOCK guns.
  DUELS    each setup's side vs a seeded random other setup (team sizes 1 / 3 / 5, beacons + deathmatch,
           every map), K per setup -- the matchup matrix.
  MIXED    M matches of seeded random squads (T209 style) -- every setup in mixed company.
  Every match runs twice from the same seed: aim=elite and aim=human (AIInputSource.HUMAN_AIM) -- skill
  sensitivity = how much a setup gains from Elite aim.
Raw data: build/balance/<run>/raw/<job id>.jsonl (one JSON per printed line + the job); resumable -- a job
with a raw file is skipped. Never run during a suite (CPU). --quick: a 16-setup spot check, 1v1, 3 min matches.
"""
import argparse
import hashlib
import json
import os
import random
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GODOT = os.environ.get("GODOT", os.path.expanduser("~/bin/godot"))
MAPS = ["MathTemple", "Badlands", "City", "Forest", "Giza", "Swamp", "Factory", "Corvette", "Glacier", "Caldera", "Quarry"]
SIZES = [1, 3, 5]
MODES = ["beacons", "deathmatch"]
AIMS = ["elite", "human"]


def catalog():
    """Lobby.gd -> ROSTER mech names, {family: {slot_size: path}}."""
    src = open(os.path.join(ROOT, "scripts", "Lobby.gd")).read()
    roster = re.findall(r'"res://resources/mechs/(\w+)\.tres"', src[src.index("const ROSTER"):src.index("const WEAPON_CATALOG")])
    fams = {}
    for name, size in re.findall(r'\{"name": "([A-Z]+) [A-Z]+",\s*"path": "[^"]+",\s*"long": "[^"]+",\s*"slot_size": (\d)\}', src):
        fams.setdefault(name, set()).add(int(size))
    return roster, fams


def slot_sizes(mech):
    src = open(os.path.join(ROOT, "resources", "mechs", mech + ".tres")).read()
    sizes = []
    for block in src.split("[sub_resource")[1:]:
        if "weapon_scene" in block:
            m = re.search(r"slot_size = (\d)", block)
            sizes.append(int(m.group(1)) if m else 0)
    return sizes


def setups():
    roster, fams = catalog()
    out = []
    for mech in roster:
        need = set(slot_sizes(mech))
        out.append(mech + ":STOCK")
        out += ["%s:%s" % (mech, f) for f in sorted(fams) if need <= fams[f]]
    return out


def plan(quick, duels, mixed, seed0=1):
    rng = random.Random(seed0)
    all_setups = setups()
    jobs = []
    pool = rng.sample(all_setups, 16) if quick else all_setups
    for s in pool:
        for _k in range(1 if quick else duels):
            o = rng.choice([x for x in all_setups if x != s])
            a, b = (s, o) if rng.random() < 0.5 else (o, s)  # sides alternate: no home-spawn bias
            jobs.append({"kind": "duel", "team0": a, "team1": b, "size": 1 if quick else rng.choice(SIZES),
                         "mode": rng.choice(MODES), "map": rng.choice(MAPS), "seed": rng.randrange(1 << 30)})
    for _k in range(4 if quick else mixed):
        jobs.append({"kind": "mixed", "team0": "random", "team1": "random", "size": 1 if quick else rng.choice(SIZES),
                     "mode": rng.choice(MODES), "map": rng.choice(MAPS), "seed": rng.randrange(1 << 30)})
    out = []
    for j in jobs:
        for aim in AIMS:  # same seed twice: the aim is the only difference
            jj = dict(j, aim=aim, max_s=180 if quick else 420)
            jj["id"] = hashlib.sha1(json.dumps(jj, sort_keys=True).encode()).hexdigest()[:12]
            out.append(jj)
    return out


def run_job(job, raw, work):
    path = os.path.join(raw, job["id"] + ".jsonl")
    if os.path.exists(path):
        return "skip"
    args = ["seed=%d" % job["seed"], "size=%d" % job["size"], "max_s=%d" % job["max_s"], "mode=" + job["mode"],
            "map=res://resources/maps/%s.tres" % job["map"], "aim=" + job["aim"],
            "team0=" + job["team0"], "team1=" + job["team1"]] + ["%s=%s" % (k, job[k]) for k in ("ai0", "ai1") if k in job]
    env = dict(os.environ, XDG_DATA_HOME=os.path.abspath(os.path.join(work, job["id"])))  # never the player's profile
    os.makedirs(env["XDG_DATA_HOME"], exist_ok=True)  # T602: Godot uses the real profile if this is missing or relative
    try:
        p = subprocess.run([GODOT, "--headless", "--fixed-fps", "60", "--path", ROOT, "res://tools/balance/balance_match.tscn",
                            "--fixed-bots=Pegasus", "--"] + args, capture_output=True, text=True, timeout=1800, env=env)
        text, err = p.stdout, "exit %d\n%s" % (p.returncode, p.stderr[-4000:])
    except subprocess.TimeoutExpired as e:  # T636: keep what it printed, so a hang shows where it stopped
        dec = lambda b: b.decode(errors="replace") if isinstance(b, bytes) else (b or "")
        text, err = dec(e.stdout), "timeout\n" + dec(e.stderr)[-4000:]
    rows = [dict(job, match_kind=job["kind"], kind="job")]  # the first line: the job
    for ln in text.splitlines():
        m = re.match(r"\[(bal(?:-\w+)?)\] (\{.*\})$", ln)
        if m:
            rows.append(dict(json.loads(m.group(2)), kind=m.group(1)))
    if not any(r["kind"] == "bal-match" for r in rows):
        open(os.path.join(raw, job["id"] + ".err"), "w").write(text[-4000:] + "\n--- stderr ---\n" + err)
        return "fail"
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        for r in rows:
            f.write(json.dumps(r) + "\n")
    os.replace(tmp, path)  # whole files only: an interrupted run resumes cleanly
    return "ok"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", default=None, help="run name (build/balance/<run>); default: a new timestamp")
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--jobs", type=int, default=8)
    ap.add_argument("--duels", type=int, default=4, help="duels per setup (each x2 aims)")
    ap.add_argument("--mixed", type=int, default=60, help="random-squad matches (each x2 aims)")
    a = ap.parse_args()
    run = a.run or time.strftime("v3_%Y%m%d_%H%M%S") + ("_quick" if a.quick else "")
    out = os.path.join(ROOT, "build", "balance", run)
    raw, work = os.path.join(out, "raw"), os.path.join(out, "work")
    os.makedirs(raw, exist_ok=True)
    open(os.path.join(ROOT, "build", ".gdignore"), "a").close()
    jobs = plan(a.quick, a.duels, a.mixed)
    json.dump({"jobs": jobs, "args": vars(a)}, open(os.path.join(out, "plan.json"), "w"), indent=1)
    t0, done = time.time(), {"ok": 0, "skip": 0, "fail": 0}
    with ThreadPoolExecutor(a.jobs) as pool:
        for i, r in enumerate(pool.map(lambda j: run_job(j, raw, work), jobs)):
            done[r] += 1
            if (i + 1) % 10 == 0 or i + 1 == len(jobs):
                print("%d/%d  ok %d  skipped %d  failed %d  (%.0f min)" % (i + 1, len(jobs), done["ok"], done["skip"],
                      done["fail"], (time.time() - t0) / 60), flush=True)
    print(out)
    return 0 if done["fail"] == 0 else 1


def _self_test():
    s = setups()
    assert "Pegasus:RIFLE" in s and "Pegasus:STOCK" in s, s[:5]
    assert "Everest:MORTAR" in s and "Pegasus:MORTAR" not in s  # MORTAR is heavy-only; Pegasus is all light
    p = plan(True, 1, 1)
    assert len(p) == 2 * (16 + 4) and len({j["id"] for j in p}) == len(p)


if __name__ == "__main__":
    _self_test()
    sys.exit(main())
