#!/usr/bin/env python3
"""T589: how far off a HUMAN aims when they fire, from session recordings (Settings > RECORD MATCHES).

    aim_calibrate.py <session dir> [...]      (a dir holding server.jsonl + server.events.jsonl, or its parent)

At every shot ("fired" event) of a mech: the horizontal angle between its torso's aim and the bearing to
the enemy nearest that aim (within 20 deg, 400 m) -- the target it was most likely shooting at. T683: shots
fired through the scope (the event's "zoom" > 1) count apart, as "human scoped". Prints the
error's median / p75 / p90 (deg) for the human (owner 1) vs the bots (owner 0) in the same matches, split
by range band and by how fast the target crossed the line of fire (tracking). The human-like aim preset
(AIInputSource.HUMAN_AIM) is tuned so balance runs show the same numbers.
"""
import json
import math
import os
import sys

BANDS = [(0, 25), (25, 50), (50, 100), (100, 400)]
CROSS = [(0, 2), (2, 5), (5, 99)]  # target speed across the line of fire, m/s


def _yaw_fwd(q):
    """Torso global rotation quaternion [x, y, z, w] -> flat forward (-Z)."""
    x, y, z, w = q
    fx = -(2 * (x * z + w * y))
    fz = -(1 - 2 * (x * x + y * y))
    n = math.hypot(fx, fz) or 1.0
    return fx / n, fz / n


def sessions(paths):
    for p in paths:
        for root, _dirs, files in os.walk(p):
            if "server.jsonl" in files and "server.events.jsonl" in files:
                yield root


def _row(ln):
    try:
        return json.loads(ln)
    except ValueError:  # the last line of a game that was killed
        return {}


def errors(d):
    fires = {}
    with open(os.path.join(d, "server.events.jsonl")) as f:
        for ln in f:
            if '"fired"' not in ln:
                continue
            e = _row(ln)
            if e.get("type") == "fired":
                fires.setdefault(e["tick"], {})[e["mech_id"]] = float(e.get("payload", {}).get("zoom", 1.0))
    snaps = {}
    with open(os.path.join(d, "server.jsonl")) as f:
        for ln in f:
            r = _row(ln)
            if r.get("tick") in fires and "mech_id" in r:
                snaps.setdefault(r["tick"], {})[r["mech_id"]] = r
    out = []  # (who, err deg, dist, cross speed)
    for t, shooters in fires.items():
        now = snaps.get(t, {})
        for sid, zoom in shooters.items():
            s = now.get(sid)
            if s is None or s["health"] <= 0:
                continue
            fx, fz = _yaw_fwd(s["rot_global"])
            best = None
            for o in now.values():
                if o["team"] == s["team"] or o["health"] <= 0:
                    continue
                dx, dz = o["pos"][0] - s["pos"][0], o["pos"][2] - s["pos"][2]
                dist = math.hypot(dx, dz)
                if dist < 1 or dist > 400:
                    continue
                err = math.degrees(math.atan2(fx * dz - fz * dx, fx * dx + fz * dz))
                if abs(err) <= 20 and (best is None or abs(err) < abs(best[0])):
                    vx, vz = o["vel"][0], o["vel"][2]
                    cross = abs(vx * dz - vz * dx) / dist
                    best = (err, dist, cross)
            if best:
                who = ("human scoped" if zoom > 1.0 else "human") if s.get("owner") == 1 else "bot"
                out.append((who, abs(best[0]), best[1], best[2]))
    return out


def pct(v, p):
    v = sorted(v)
    return v[min(len(v) - 1, int(p * len(v)))] if v else float("nan")


def summary(rows):
    res = {}
    for who in ("human", "human scoped", "bot"):
        mine = [r for r in rows if r[0] == who]
        if not mine and who == "human scoped":
            continue
        res[who] = {"n": len(mine), "all": [pct([r[1] for r in mine], p) for p in (0.5, 0.75, 0.9)]}
        for lo, hi in BANDS:
            b = [r[1] for r in mine if lo <= r[2] < hi]
            res[who]["range %d-%d m" % (lo, hi)] = (len(b), pct(b, 0.5), pct(b, 0.75))
        for lo, hi in CROSS:
            b = [r[1] for r in mine if lo <= r[3] < hi]
            res[who]["crossing %d-%d m/s" % (lo, hi)] = (len(b), pct(b, 0.5), pct(b, 0.75))
    return res


def main():
    rows = []
    for d in sessions(sys.argv[1:]):
        rows += errors(d)
    res = summary(rows)
    for who, r in res.items():
        print("%s: %d shots, error median %.2f / p75 %.2f / p90 %.2f deg" % (who, r["n"], *r["all"]))
        for k, v in r.items():
            if k not in ("n", "all"):
                print("   %-22s n=%-6d median %.2f  p75 %.2f" % (k, *v))
    return 0


def _self_test():
    # facing +X (yaw -90 deg: q = (0, sin(-45), 0, cos(-45))), a target dead ahead on +X -> 0 error
    q = [0.0, math.sin(math.radians(-45)), 0.0, math.cos(math.radians(-45))]
    fx, fz = _yaw_fwd(q)
    assert abs(fx - 1.0) < 1e-6 and abs(fz) < 1e-6, (fx, fz)
    assert pct([1, 2, 3, 4], 0.5) == 3


if __name__ == "__main__":
    _self_test()
    sys.exit(main())
