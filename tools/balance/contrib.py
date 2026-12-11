"""T679 contribution score (user 2026-12-10: random mixed matches put a tested mech on both sides; score what
each mech adds instead of its side's win rate).

    python3 tools/balance/contrib.py <run> [--mech NAME ...]    per mech, both modes, both aims
    python3 tools/balance/contrib.py --self-test

Per mode, a logistic fit learns how much each per-life stat (summed per side, per match minute, side 0 minus
side 1) moves the match result; a life's score is its stats times those weights. Per mech: score per minute alive
vs the average life, shown as "swap": the win chance of a side that fields this mech for 5 minutes in place of an
average one (50 = average), with its ~95% band. Each stat is also shown per minute vs the all-mech average
(100 = average), so a tank's damage taken or a scout's captures show even where the fit weighs them low.
A deathmatch that runs out (420 s) goes to the side ahead on kills; ties are left out.
"""
import math
import sys
from collections import defaultdict

sys.path.insert(0, "tools/balance")

FEATS = ["dealt", "taken", "kills", "assists", "died", "caps", "beacon_s", "contest_s", "healed", "attn_n", "drawn_n",
         "stomp_n", "soaked", "hold_s", "dmg_holders", "shield_blk", "wall_enemy", "wall_friendly", "traded", "setups"]
# the sign each weight may take (0: either): with ~100 matches a mode, a free fit read kills and contested time as
# losing (losing sides fight on their own beacons more) -- correlation, not what a kill is worth
SIGN = {"dealt": 1, "taken": 0, "kills": 1, "assists": 1, "died": -1, "caps": 1, "beacon_s": 1, "contest_s": 1, "healed": 1,
        "attn_n": 1, "drawn_n": 1, "stomp_n": 1, "soaked": 1, "hold_s": 1, "dmg_holders": 1, "shield_blk": 0,
        "wall_enemy": 1, "wall_friendly": -1, "traded": 1, "setups": 1}
FALL_DMG = 1e9  # Mech.FALL_KILL_Y: a mech out of the world takes 1e9 -- it lost its health, not a billion
SWAP_MIN = 5.0
L2 = 0.05


def stat(lv, f):
    if f == "died":
        return float(bool(lv.get("died")))
    v = float(lv.get(f, 0.0))
    return v - FALL_DMG if f == "taken" and v >= FALL_DMG else v


def outcome(m):
    """0 / 1 winner, or None. A deathmatch out of time goes to the side ahead on kills."""
    w = m["match"]["winner"]
    if w >= 0:
        return w
    if m["job"]["mode"] != "deathmatch":
        return None
    k = [sum(lv["kills"] for lv in m["lives"] if lv["team"] == t) for t in (0, 1)]
    return None if k[0] == k[1] else int(k[1] > k[0])


def fit(rows, iters=3000, lr=0.5):
    """rows: [(x list, y 0/1)]. Plain L2 logistic regression on standardized x; weights in raw-x units."""
    n, d = len(rows), len(FEATS)
    sd = [math.sqrt(sum(r[0][j] ** 2 for r in rows) / n) or 1.0 for j in range(d)]
    xs = [[r[0][j] / sd[j] for j in range(d)] for r in rows]
    w = [0.0] * d
    for _ in range(iters):
        g = [L2 * w[j] for j in range(d)]
        for x, (_, y) in zip(xs, rows):
            z = max(-30.0, min(30.0, sum(wj * xj for wj, xj in zip(w, x))))
            e = 1.0 / (1.0 + math.exp(-z)) - y
            for j in range(d):
                g[j] += e * x[j] / n
        w = [w[j] - lr * g[j] for j in range(d)]
        w = [max(0.0, wj) if SIGN[f] > 0 else min(0.0, wj) if SIGN[f] < 0 else wj for wj, f in zip(w, FEATS)]
    return [w[j] / sd[j] for j in range(d)]


def match_rows(matches):
    rows = []
    for m in matches:
        y = outcome(m)
        mins = max(m["match"]["t"], 30.0) / 60.0
        if y is None:
            continue
        side = [[0.0] * len(FEATS), [0.0] * len(FEATS)]
        for lv in m["lives"]:
            for j, f in enumerate(FEATS):
                side[lv["team"]][j] += stat(lv, f) / mins
        rows.append(([a - b for a, b in zip(side[0], side[1])], 1 - y))  # y = 1: side 0 won
    return rows


def score(matches, key=lambda lv: lv["mech"]):
    """-> weights per mode, {(name, mode, aim): [score-min list of (score, minutes)]}, per-stat rates."""
    weights = {}
    for mode in ("beacons", "rush", "deathmatch"):  # T650 round 3: BEACON RUSH fit on its own
        rows = match_rows([m for m in matches if m["job"]["mode"] == mode])
        if len(rows) >= 10:
            weights[mode] = fit(rows)
    lives = defaultdict(list)
    for m in matches:
        w = weights.get(m["job"]["mode"])
        if w is None:
            continue
        for lv in m["lives"]:
            mins = lv["alive_s"] / 60.0
            if mins < 0.25:
                continue
            s = sum(wj * stat(lv, f) for wj, f in zip(w, FEATS))
            for g in ((key(lv), m["job"]["mode"], lv["aim"]), (key(lv), "all", lv["aim"]), ("*", m["job"]["mode"], lv["aim"]),
                      ("*", "all", lv["aim"])):
                lives[g].append((s, mins, lv))
    return weights, lives


def rate(ls):
    """Score per minute over lives (time-weighted) and its ~95% half-band."""
    t = sum(x[1] for x in ls)
    r = sum(x[0] for x in ls) / t
    if len(ls) < 3:
        return r, float("inf")
    per = [x[0] / x[1] for x in ls]
    mu = sum(per) / len(per)
    sd = math.sqrt(sum((p - mu) ** 2 for p in per) / (len(per) - 1))
    return r, 1.96 * sd / math.sqrt(len(per))


def swap(d):
    return 100.0 / (1.0 + math.exp(-max(-30.0, min(30.0, d * SWAP_MIN))))


def report(run, only=None):
    from report_v3 import load
    matches = load(run)
    weights, lives = score(matches)
    print("contrib: %d matches in %s" % (len(matches), run))
    for mode, w in weights.items():
        print("weights %-10s " % mode + "  ".join("%s %+.3g" % (f, wj) for f, wj in zip(FEATS, w)))
    names = sorted({g[0] for g in lives if g[0] != "*"})
    for mode in ("all", "beacons", "rush", "deathmatch"):
        print("\n== %s   swap = win %% fielding it 5 min in place of an average mech (50 = average); stats per min vs average (100)" % mode)
        print("%-13s %-6s %5s %-13s " % ("mech", "aim", "lives", "swap (band)") + " ".join("%8s" % f[:8] for f in FEATS))
        for name in names:
            if only and name not in only:
                continue
            for aim in ("elite", "human"):
                ls, avg = lives.get((name, mode, aim)), lives.get(("*", mode, aim))
                if not ls or not avg:
                    continue
                r, h = rate(ls)
                a, _ = rate(avg)
                tm, ta = sum(x[1] for x in ls), sum(x[1] for x in avg)
                rel = []
                for f in FEATS:
                    mine, base = sum(stat(x[2], f) for x in ls) / tm, sum(stat(x[2], f) for x in avg) / ta
                    rel.append("%8s" % ("%.0f" % (100 * mine / base) if base > 0 else "-"))
                print("%-13s %-6s %5d %3.0f (%2.0f-%2.0f) " % (name, aim, len(ls), swap(r - a), swap(r - a - h), swap(r - a + h))
                      + " ".join(rel))


def self_test():
    """Synthetic run: each side wins on dealt + caps; mech "Dud" never deals or caps -> it must score lowest,
    and dealt / caps must weigh positive."""
    import random
    rng = random.Random(1)
    skill = {"Ace": 3.0, "Mid": 2.0, "Low": 1.0, "Dud": 0.0}
    matches = []
    for i in range(400):
        lives, tot = [], [0.0, 0.0]
        for team in (0, 1):
            for _ in range(3):
                mech = rng.choice(list(skill))
                lv = {f: 0.0 for f in FEATS}
                lv.update(mech=mech, team=team, aim="elite", alive_s=120.0, died=True, kills=0)
                lv["dealt"] = skill[mech] * rng.uniform(50, 150)
                lv["caps"] = float(rng.random() < skill[mech] / 4)
                lv["taken"] = rng.uniform(100, 300)
                tot[team] += lv["dealt"] + 200 * lv["caps"]
                lives.append(lv)
        w = int(tot[1] > tot[0])
        matches.append({"job": {"mode": "beacons"}, "match": {"winner": w, "t": 240.0}, "lives": lives})
    weights, lives = score(matches)
    wd = dict(zip(FEATS, weights["beacons"]))
    assert wd["dealt"] > 0 and wd["caps"] > 0, wd
    r = {k: rate(lives[(k, "all", "elite")])[0] for k in skill}
    assert min(r, key=r.get) == "Dud" and max(r, key=r.get) == "Ace", r
    print("contrib self-test ok", {k: round(v, 3) for k, v in r.items()})


if __name__ == "__main__":
    if "--self-test" in sys.argv:
        self_test()
    else:
        only = sys.argv[sys.argv.index("--mech") + 1:] if "--mech" in sys.argv else None
        report(sys.argv[1], only)
