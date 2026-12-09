#!/usr/bin/env python3
"""T651 (user 2026-12-08: "a test tester, to make sure that the bots are playing correctly"): reads a balance run
(build/balance/<run>/raw/*.jsonl, tools/balance/run_v3.py) and flags bots that don't play a mech / weapon the way it
is meant to be played, so the balance numbers can be trusted before any stat changes. Report only.

    python3 tools/balance/bot_check.py build/balance/<run>      # flags + the numbers behind them
    python3 tools/balance/bot_check.py --self-test              # a broken synthetic bot must be flagged

Per weapon family / mech, from each life's own-AI census (balance_match.gd, T651: target_s, ready_s = a target in
its gun's range with a clear shot, fire_s, claim_s = heading for a beacon) plus the older fields:
AI problems (the bot doesn't do what its mech / gun is for when it can):
  FIRE     fires < FIRE_MIN of the time it could (a target in its gun's range, clear shot)
  SILENT   lives that had >= 5 s in range with a clear shot and never fired > SILENT_MAX
  ABILITY  never used in > ABIL_ZERO_MAX of the lives that had the chance (STOMP: >= 5 s with an enemy within
           CLOSE_M; the rest: >= 20 s with a target), or > ABIL_SPAM a minute
  STUCK    median stall (share of 0.5 s samples it didn't move; anchored time not counted since T651) > STALL_MAX
  AIM      Elite aim hits less often than human-like aim (directly aimed guns only)
Balance signals (the user, 2026-12-08: "Inferno has such a short range that it could be reasonable" / "stomp is
hard to use, so bots using it ineffectively is a balance issue not an AI issue") -- reported, not AI bugs:
  REACH    a short-range gun (INFERNO, SHOTGUN) in range of its target < REACH_MIN of the time it has one
  OUTRANGE lives over 60 s that never got their target in range (never a chance to fire)
  CHANCE   an ability that rarely gets its chance (STOMP: lives with an enemy within CLOSE_M)
  ROLES    beacons teams of 3+ where every bot spent most of its life heading for beacons (the user: not every bot
           should; a Denali hunting can be the better play, esp. in rush)
Old runs without the T651 fields skip FIRE / REACH / ROLES.
"""
import collections
import glob
import json
import os
import statistics
import sys

FIRE_MIN = 0.4
REACH_MIN = 0.25
SHORT = {"Flamer", "Shotgun"}  # INFERNO / SHOTGUN (scene names as logged in "wpn")
# AIM compares aim levels only where the aim decides the hit: lock-on, lobbed and area weapons hit about the same
# either way (v3_r4: ARC / MORTAR / ORBITAL read "Elite worse" by 2-4 points)
AIMED = {"Rifle", "Sniper", "MachineGun", "Shotgun", "LaserCannon", "Patience"}
# T664: FrostBeam stays out of AIMED (its cone finds the target, like INFERNO's) and SHORT (40 / 50 m reach)
# FIRE samples the AI's trigger every 0.5 s; a charged gun releases in one tick (check1: PATIENCE "fires 0%" with 2,141
# shots), so it is judged by SILENT (lives with chances and no shot) only
CHARGED = {"Patience"}
SILENT_MAX = 0.25
ABIL_ZERO_MAX = 0.5
ABIL_SPAM = 6.0
STALL_MAX = 0.15
ROLE_CLAIM = 0.6  # a bot "goes for beacons" when it has a claim this share of its life
ABILITY_MECHS = {"Cesh", "Swift", "Pegasus", "Heron", "Taurus", "Denali", "Kanchenjunga"}
CLOSE_ABILITY = {"Kanchenjunga"}  # STOMP: its chance is an enemy within CLOSE_M
CLOSE_M = 9.0                     # = balance_match.gd CLOSE_M (0.75 x Mech.STOMP_R)
AI_KINDS = ("FIRE", "SILENT", "SILENT?", "ABILITY", "STUCK", "AIM")


def load(run):
    lives, teams = [], collections.defaultdict(list)
    for f in sorted(glob.glob(os.path.join(run, "raw", "*.jsonl"))):
        job = None
        for line in open(f):
            try:
                d = json.loads(line)
            except ValueError:
                continue
            if d.get("kind") == "job":
                job = d
            elif d.get("kind") == "bal" and job:
                d["_mode"], d["_aim"], d["_size"] = job["mode"], job["aim"], int(job.get("size", 1))
                lives.append(d)
                teams[(job["id"], d["team"])].append(d)
    return lives, teams


def check(lives, teams):
    flags = []
    by_wpn, by_mech = collections.defaultdict(list), collections.defaultdict(list)
    for d in lives:
        by_wpn[d["wpn"]].append(d)
        by_mech[d["mech"]].append(d)
    new = any("ready_s" in d for d in lives)
    for w, ls in sorted(by_wpn.items()):
        if new:
            ready = sum(d.get("ready_s", 0.0) for d in ls)
            fire = sum(d.get("fire_s", 0.0) for d in ls)
            target = sum(d.get("target_s", 0.0) for d in ls)
            if w not in CHARGED and ready >= 30.0 and fire / ready < FIRE_MIN:
                flags.append(("FIRE", w, "fires %.0f%% of the %.0f s it could (in range, clear shot)" % (100 * fire / ready, ready)))
            if w in SHORT and target >= 30.0 and ready / target < REACH_MIN:
                flags.append(("REACH", w, "in range of its target %.0f%% of the %.0f s it has one" % (100 * ready / target, target)))
        long_lives = [d for d in ls if d["alive_s"] > 60]
        if new:
            chance = [d for d in ls if d.get("ready_s", 0.0) >= 5.0]
            if len(chance) >= 10:
                z = sum(1 for d in chance if d["shots"] == 0) / len(chance)
                if z > SILENT_MAX:
                    flags.append(("SILENT", w, "%.0f%% of %d lives with >= 5 s in range never fired" % (100 * z, len(chance))))
            if len(long_lives) >= 10:
                z = sum(1 for d in long_lives if d.get("ready_s", 0.0) == 0.0) / len(long_lives)
                if z > SILENT_MAX:
                    flags.append(("OUTRANGE", w, "%.0f%% of %d lives over 60 s never had their target in range" % (100 * z, len(long_lives))))
        elif len(long_lives) >= 10:  # old runs: can't tell "couldn't" from "didn't"
            z = sum(1 for d in long_lives if d["shots"] == 0) / len(long_lives)
            if z > SILENT_MAX:
                flags.append(("SILENT?", w, "%.0f%% of %d lives over 60 s never fired (old run: in range or not unknown)" % (100 * z, len(long_lives))))
        hits = {a: [sum(d["hits"] for d in ls if d["_aim"] == a), sum(d["shots"] for d in ls if d["_aim"] == a)] for a in ("elite", "human")}
        if w in AIMED and all(n >= 200 for _, n in hits.values()):
            he, hh = hits["elite"][0] / hits["elite"][1], hits["human"][0] / hits["human"][1]
            if he < hh:
                flags.append(("AIM", w, "Elite hits %.0f%% vs human-like %.0f%%" % (100 * he, 100 * hh)))
    for m, ls in sorted(by_mech.items()):
        stall = statistics.median(d["stall"] for d in ls) if ls else 0.0
        if stall > STALL_MAX:
            flags.append(("STUCK", m, "median stall %.0f%%" % (100 * stall)))
        if m in ABILITY_MECHS:
            if m in CLOSE_ABILITY and new:
                fighting = [d for d in ls if d.get("close_s", 0.0) >= 5.0]
                if len(ls) >= 10:
                    share = len(fighting) / len(ls)
                    flags.append(("CHANCE", m, "%.0f%% of %d lives ever had an enemy within %.0f m for 5 s" % (100 * share, len(ls), CLOSE_M)))
            else:
                fighting = [d for d in ls if d.get("target_s", d["alive_s"]) >= 20.0]
            if len(fighting) >= 10:
                zero = sum(1 for d in fighting if d["abil"] == 0) / len(fighting)
                mins = sum(d.get("target_s", d["alive_s"]) for d in fighting) / 60.0
                rate = sum(d["abil"] for d in fighting) / max(mins, 1e-6)
                if zero > ABIL_ZERO_MAX:
                    flags.append(("ABILITY", m, "never used in %.0f%% of %d lives that had the chance" % (100 * zero, len(fighting))))
                if rate > ABIL_SPAM:
                    flags.append(("ABILITY", m, "%.1f uses a fighting minute (spam?)" % rate))
    # per setup and mode too: a mech's median hid check1's Vesuvius:SWARM standing still 32% in deathmatch
    by_setup = collections.defaultdict(list)
    for d in lives:
        if d["alive_s"] > 30:
            by_setup[(d["mech"] + ":" + d["wpn"], d["_mode"])].append(d)
    for (setup, mode), ls in sorted(by_setup.items()):
        if len(ls) >= 8:
            stall = statistics.median(d["stall"] for d in ls)
            if stall > STALL_MAX:
                idle = sum(max(0.0, d["alive_s"] - d.get("target_s", d["alive_s"])) for d in ls) / max(1.0, sum(d["alive_s"] for d in ls))
                flags.append(("STUCK", setup, "%s: median stall %.0f%% over %d lives (%.0f%% of their time with no target)"
                              % (mode, 100 * stall, len(ls), 100 * idle)))
    if new:
        all_cap = total = 0
        for (_, _), ls in teams.items():
            if not ls or ls[0]["_mode"] == "deathmatch" or len(ls) < 3:
                continue
            total += 1
            if all(d.get("claim_s", 0.0) >= ROLE_CLAIM * max(d["alive_s"], 1.0) for d in ls):
                all_cap += 1
        if total:
            flags.append(("ROLES", "beacons", "%d of %d teams of 3+: every bot spent most of its life heading for beacons" % (all_cap, total)))
    return flags


def main(argv):
    if "--self-test" in argv:
        return self_test()
    lives, teams = load(argv[1])
    print("bot_check: %d lives in %s" % (len(lives), argv[1]))
    flags = check(lives, teams)
    ai = [f for f in flags if f[0] in AI_KINDS]
    for title, fs in (("AI problems", ai), ("Balance signals", [f for f in flags if f[0] not in AI_KINDS])):
        print("%s (%d):" % (title, len(fs)))
        for kind, who, note in fs:
            print("  %-8s %-14s %s" % (kind, who, note))
    return 0


def self_test():
    def life(wpn, mech, shots, fire_s, ready_s=100.0, aim="elite", abil=2):
        return {"wpn": wpn, "mech": mech, "shots": shots, "hits": shots // 2, "abil": abil, "alive_s": 120.0, "stall": 0.02,
                "target_s": 120.0, "ready_s": ready_s, "fire_s": fire_s, "claim_s": 0.0, "_mode": "deathmatch", "_aim": aim,
                "_size": 1, "team": 0}
    healthy = [life("Rifle", "Hornet", 50, 80.0) for _ in range(20)]
    assert not [f for f in check(healthy, {}) if f[0] in ("FIRE", "SILENT")], check(healthy, {})
    broken = healthy + [life("Flamer", "Taurus", 0, 0.0) for _ in range(20)]  # in range, never fires: AI
    kinds = {(f[0], f[1]) for f in check(broken, {})}
    assert ("FIRE", "Flamer") in kinds and ("SILENT", "Flamer") in kinds, kinds
    far = healthy + [life("Flamer", "Taurus", 0, 0.0, ready_s=0.0) for _ in range(20)]  # never in range: balance
    kinds = {(f[0], f[1]) for f in check(far, {})}
    assert ("OUTRANGE", "Flamer") in kinds and ("SILENT", "Flamer") not in kinds and ("FIRE", "Flamer") not in kinds, kinds
    lazy = [life("Rifle", "Denali", 50, 80.0, abil=0) for _ in range(20)]  # an ability never pressed
    assert ("ABILITY", "Denali") in {(f[0], f[1]) for f in check(lazy, {})}
    stompy = [dict(life("Shotgun", "Kanchenjunga", 50, 80.0, abil=0), close_s=30.0) for _ in range(20)]  # close, no stomp
    assert ("ABILITY", "Kanchenjunga") in {(f[0], f[1]) for f in check(stompy, {})}
    kept_off = [dict(life("Sniper", "Kanchenjunga", 50, 80.0, abil=0), close_s=0.0) for _ in range(20)]  # never close
    kinds = {(f[0], f[1]) for f in check(kept_off, {})}
    assert ("ABILITY", "Kanchenjunga") not in kinds and ("CHANCE", "Kanchenjunga") in kinds, kinds
    print("bot_check self-test OK")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
