"""wall_desync oracle (T663): Eiger's WALL must stand at the same place, facing the same way and as tall on every
peer, over the same time -- the server places it and sends the numbers (Mech._rpc_wall); a client that built it from
its own view of the mech, or kept it after the server dropped it, shows a wall where shots and its own prediction
meet nothing on the server (or the reverse). Per mech, per client tick: the closest server sample within the
cross-peer window (base.cross_series: RPC latency is a short lag, not a gap); magnitude = 0 when both have no wall,
WALL_MISSING when only one has one, else the largest of position gap (m), yaw gap x 3 m (a wall end's swing) and
height gap. FAIL on a gap over `wall_eps` lasting `wall_persist_ticks`, and FAIL when no server mech ever had
`wall_min_count` walls at once (the run didn't exercise it -- memory: confirm a run exercised what the oracle checks).
T674 (2 charges, both may stand): sample field (SyncLog._mech_snapshot) "wall" = a list of [x, y, z, yaw, height],
oldest first, [] when none; a different count is WALL_MISSING, else the worst pair in order.
"""
import math

from . import base

NAME = "wall_desync"

DEFAULTS = {"wall_eps": 0.05, "wall_persist_ticks": 30, "wall_min_count": 1}
WALL_MISSING = 99.0


def _one(sw, cw):
    pos = math.dist(sw[:3], cw[:3])
    dyaw = abs((sw[3] - cw[3] + math.pi) % (2.0 * math.pi) - math.pi)
    return max(pos, dyaw * 3.0, abs(sw[4] - cw[4]))


def _gap(ss, cs):
    sw, cw = ss.get("wall") or [], cs.get("wall") or []
    if len(sw) != len(cw):
        return WALL_MISSING
    return max([_one(a, b) for a, b in zip(sw, cw)], default=0.0)


def run(ctx):
    primary = ctx["primary"]
    if "server" not in primary:
        return base.verdict(NAME, base.SKIP, note="no server stream")
    clients = base.client_roles(primary)
    if not clients:
        return base.verdict(NAME, base.SKIP, note="no client peers")
    th = {**DEFAULTS, **ctx.get("thresholds", {})}
    eps = float(th["wall_eps"])
    persist = int(th["wall_persist_ticks"])
    need = int(th["wall_min_count"])
    server = primary["server"]
    walled = set()
    for t in server.ticks:
        for mid in server.mech_ids:
            s = server.at(t, mid)
            if s is not None and len(s.get("wall") or []) >= need:
                walled.add(mid)
    if not walled:
        return base.verdict(NAME, base.FAIL, field="wall",
                            note="no mech ever had %d WALL(s) at once on the server: the run didn't exercise it" % need)
    worst = None
    checked = 0
    for role in clients:
        client = primary[role]
        for mid in client.mech_ids:
            series = base.cross_series(server, client, mid, _gap)
            if not series:
                continue
            checked += 1
            onset = base.first_persistent_run(series, eps, persist)
            if onset is None:
                continue
            pattern, ptick, peak = base.classify_pattern(series, eps)
            first_tick = onset if ptick is None else min(onset, ptick)
            what = "a wall on one side only" if peak >= WALL_MISSING else "the wall %.2f m / %.2f rad apart" % (peak, peak / 3.0)
            v = base.verdict(NAME, base.FAIL, mech_id=mid, first_tick=first_tick, field="wall",
                             magnitude=round(peak, 3), pattern=pattern, peer=role,
                             note="%s vs server: %s for >=%d ticks from tick %d" % (role, what, persist, onset))
            if worst is None or first_tick < worst[0]:
                worst = (first_tick, v)
    if worst is not None:
        return worst[1]
    return base.verdict(NAME, base.PASS, note="every peer's walls match the server's (%d mech series; walls on %s)"
                        % (checked, ", ".join(sorted(walled))))
