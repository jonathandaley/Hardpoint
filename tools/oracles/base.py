"""Shared loaders, comparison helpers, and verdict construction for oracles.

A "run" is one execution of run_scenario.py: a directory holding one
<role>.jsonl snapshot stream per peer (server, client_1, ...) and an optional
<role>.events.jsonl event stream. Oracles consume PeerLog objects plus the
scenario spec via a ctx dict; see tools/sync_compare.py for how ctx is built.

Verdict shape (the M1 contract, per docs/history/MP_AUTODEBUG_PLAN.md S4):
    {
      "oracle": "transform_desync",
      "verdict": "PASS" | "FAIL" | "SKIP",
      "pattern": "constant_offset|accumulating_drift|sudden_jump|none",
      "mech_id": "...", "first_tick": int, "magnitude": float,
      "field": "...", "note": "..."
    }
Only "oracle" and "verdict" are mandatory; the rest are diagnosis fields an
oracle fills in when it has something to say.
"""
import glob
import json
import os

PASS = "PASS"
FAIL = "FAIL"
SKIP = "SKIP"


def load_jsonl(path):
    out = []
    with open(path) as f:
        lines = [l.strip() for l in f if l.strip()]
    for i, line in enumerate(lines):
        try:
            out.append(json.loads(line))
        except ValueError:
            if i != len(lines) - 1:
                raise
            # T153: a SIGKILLed peer can leave its last line half-written; mid-file corruption still raises
    return out


class PeerLog:
    """One peer's snapshot + event streams, indexed for oracle access."""

    def __init__(self, role, snaps, events, beacons=None):
        self.role = role
        self.snaps = snaps
        self.events = events
        self.beacons = beacons or []  # M2.1: per-tick beacon rows, may be absent
        self.by_key = {(s["tick"], s["mech_id"]): s for s in snaps}
        self.ticks = sorted({s["tick"] for s in snaps})
        self.mech_ids = sorted({s["mech_id"] for s in snaps})
        self.beacon_by_key = {(b["tick"], b["beacon_id"]): b for b in self.beacons}
        self.beacon_ids = sorted({b["beacon_id"] for b in self.beacons})

    def at(self, tick, mech_id):
        return self.by_key.get((tick, mech_id))

    def has_ms(self):
        if not hasattr(self, "_ms"):
            pairs = sorted({(s["unix_ms"], s["tick"]) for s in self.snaps if "unix_ms" in s})
            self._ms = ([u for u, _ in pairs], [t for _, t in pairs])
        return bool(self._ms[0])

    def tick_at_ms(self, ms):
        """B122: this peer's tick nearest wall time `ms` (None out of its logged range)."""
        if not self.has_ms():
            return None
        times, ticks = self._ms
        if not times[0] - 50 <= ms <= times[-1] + 50:
            return None
        import bisect
        i = bisect.bisect_left(times, ms)
        j = min((k for k in (i - 1, i) if 0 <= k < len(times)), key=lambda k: abs(times[k] - ms))
        return ticks[j]

    def beacon_at(self, tick, beacon_id):
        return self.beacon_by_key.get((tick, beacon_id))


def tick_offset(server_snaps, client_snaps):
    """T151: client->server tick offset from the shared `unix_ms` wall clock:
    median of (server tick at the same wall time - client tick). 0 when the log
    predates unix_ms. Per-peer tick clocks start at each peer's own match-start
    receipt; a lost-and-resent reliable start packet skews them by up to ~1 s."""
    import bisect
    srv = sorted({(s["unix_ms"], s["tick"]) for s in server_snaps if "unix_ms" in s})
    if not srv:
        return 0
    times = [u for u, _ in srv]
    seen, diffs = set(), []
    for s in client_snaps:
        if "unix_ms" not in s or s["tick"] in seen:
            continue
        if not times[0] <= s["unix_ms"] <= times[-1]:
            continue  # T152: client logged while the server wasn't -- no counterpart
        seen.add(s["tick"])
        i = bisect.bisect_left(times, s["unix_ms"])
        best = min((j for j in (i - 1, i) if 0 <= j < len(times)), key=lambda j: abs(times[j] - s["unix_ms"]))
        diffs.append(srv[best][1] - s["tick"])
    if not diffs:
        return 0
    diffs.sort()
    return diffs[len(diffs) // 2]


def _shift(rows, off):
    for r in rows:
        r["tick_local"] = r["tick"]
        r["tick"] = r["tick"] + off
    return rows


# T557: a client back from a gap in its log (it left the match and rejoined) shows the late state it got at
# its hello -- as old as its load took -- until the server's catch-up and first snapshots arrive, ~1 round
# trip after its Arena is built (12 ticks on loopback). The desync oracles would flag that settle as a
# divergence; a real one (a catch-up that never came) lasts. ponytail: a flat second, not per net profile.
REJOIN_GAP_TICKS = 30
REJOIN_SETTLE_TICKS = 60


def _drop_rejoin_settle(snaps):
    ticks = sorted({s["tick"] for s in snaps})
    back = [b for a, b in zip(ticks, ticks[1:]) if b - a > REJOIN_GAP_TICKS]
    if not back:
        return snaps
    return [s for s in snaps if not any(b <= s["tick"] < b + REJOIN_SETTLE_TICKS for b in back)]


def load_run(run_dir):
    """Return {role: PeerLog} for every <role>.jsonl in run_dir. T151: client
    snapshot/event/beacon ticks are renumbered onto the server's tick timeline
    (tick_offset); the original stays in `tick_local`. PeerLog.offset records it."""
    raw = {}
    for p in sorted(glob.glob(os.path.join(run_dir, "*.jsonl"))):
        if p.endswith((".events.jsonl", ".beacons.jsonl", ".hud.jsonl")):  # side streams, not peers
            continue
        role = os.path.basename(p)[: -len(".jsonl")]
        snaps = load_jsonl(p)
        epath = os.path.join(run_dir, role + ".events.jsonl")
        events = load_jsonl(epath) if os.path.exists(epath) else []
        bpath = os.path.join(run_dir, role + ".beacons.jsonl")
        beacons = load_jsonl(bpath) if os.path.exists(bpath) else []
        raw[role] = (snaps, events, beacons)
    server_snaps = raw.get("server", ([],))[0]
    peers = {}
    for role, (snaps, events, beacons) in raw.items():
        off = 0
        if role != "server":
            # T555 (chaos_20 / chaos_22): each stretch between gaps (a rejoin) gets its own offset -- the
            # client's tick counter counts physics frames, and a stalled load (2.6 s on Badlands) between
            # the stretches put the second one 158 ticks behind the wall clock: one offset for the whole
            # log was the second stretch's (the longer one) and shifted the first by 2.6 s
            ticks = sorted({s["tick"] for s in snaps})
            cuts = [b for a, b in zip(ticks, ticks[1:]) if b - a > REJOIN_GAP_TICKS]
            bounds = [None] + cuts + [None]
            segs = [(bounds[k], bounds[k + 1]) for k in range(len(bounds) - 1)]

            def seg_of(t):
                return next(k for k, (lo, hi) in enumerate(segs) if (lo is None or t >= lo) and (hi is None or t < hi))
            offs = [tick_offset(server_snaps, [s for s in snaps if seg_of(s["tick"]) == k]) for k in range(len(segs))]
            off = offs[0]
            for rows in (snaps, events, beacons):  # all offsets from the raw ticks first, then shift
                for r in rows:
                    o = offs[seg_of(r["tick"])]
                    r["tick_local"] = r["tick"]
                    r["tick"] = r["tick"] + o
            snaps = _drop_rejoin_settle(snaps)
        peers[role] = PeerLog(role, snaps, events, beacons)
        peers[role].offset = off
    return peers


def vmax_diff(a, b):
    """Max abs componentwise difference of two equal-length numeric arrays."""
    return max((abs(x - y) for x, y in zip(a, b)), default=0.0)


def quat_angle(a, b):
    """Angular distance in radians between two [x,y,z,w] quaternions.

    Componentwise diff is wrong for rotations: q and -q are the same rotation
    (double cover) but differ by up to 2.0 per component, which fires false
    positives the moment a mech's yaw wraps past pi (caught by kill_confirm's
    full-circle sweep). 2*acos(|dot|) is the true rotation angle between them.
    """
    import math
    dot = abs(sum(x * y for x, y in zip(a, b)))
    return 2.0 * math.acos(min(1.0, dot))


def is_local(snap):
    """True if this snapshot's mech is simulated locally by the logging peer
    (owner == peer), hence authoritative and bit-deterministic. Networked mechs
    on a client are interpolated (V38) and carry transport-timing jitter."""
    return snap.get("owner") == snap.get("peer")


def verdict(oracle, status, **extra):
    v = {"oracle": oracle, "verdict": status}
    v.update(extra)
    return v


def client_roles(primary):
    """Networked peers (everything but the authoritative server), sorted."""
    return sorted(r for r in primary if r != "server")


# V45/B41: peer tick clocks start at each peer's own match-start receipt, so the
# same tick number is a different moment on each peer. Measured client->server
# offsets (latency included) span -6..+5 ticks (3-process kill_confirm hit -6).
CROSS_PEER_SKEW_TICKS = 8
# T151: with ticks aligned by wall clock (load_run), a client's view of a mech is
# BEHIND the server by Mech.INTERP_DELAY (150 ms = 9 ticks, T150) plus one-way
# latency, by design -- so the window also reaches this much further back.
INTERP_LAG_TICKS = 12

# T151/T152: on an impaired link a lost reliable packet is resent after ENet's
# timeout, which doubles per consecutive loss (soak on 'bad': a 2-loss streak took
# ~2 s), so "converges within N ticks" becomes "within ~3 s". Permanent loss of
# change-driven state is caught statically by rpc_modes (B49). Merged as the more
# lenient value when meta.json shows an impaired net profile.
IMPAIRED_NET_THRESHOLDS = {
    "persist_ticks": 30, "hp_persist_ticks": 180, "lock_persist_ticks": 180, "ammo_persist_ticks": 180,
    "active_set_persist_ticks": 180, "reload_persist_ticks": 180, "hit_confirm_max_delay_ticks": 180,
    "beacon_lag_ticks": 180, "interp_max_stall": 0.2,
    "pred_p95_m": 0.6,  # T205: late or lost input packets (measured `bad` p95 <= 0.39 m)
}


def cross_series(server, client, mech_id, mag_fn, skew=CROSS_PEER_SKEW_TICKS):
    """Per-tick (tick, magnitude) for one mech over the client's ticks, where
    magnitude = min of mag_fn(server_snap, client_snap) over server ticks within
    [-skew - INTERP_LAG_TICKS, +skew] (V45, T151): a real desync has no close
    server value anywhere nearby; clock jitter and designed client lag do.
    Ordered by tick."""
    out = []
    for t in client.ticks:
        cs = client.at(t, mech_id)
        if cs is None:
            continue
        # B122: center on the server tick at this snapshot's wall time -- a client that ran slow
        # under load drifts 20+ ticks from load_run's one median offset over a minute
        tc = t
        if "unix_ms" in cs and server.has_ms():
            tc = server.tick_at_ms(cs["unix_ms"])
            if tc is None:
                continue  # T152: logged while the server wasn't -- no counterpart
        best = None
        for dt in range(-skew - INTERP_LAG_TICKS, skew + 1):
            ss = server.at(tc + dt, mech_id)
            if ss is not None:
                m = mag_fn(ss, cs)
                best = m if best is None else min(best, m)
        if best is not None:
            out.append((t, best))
    return out


def first_persistent_run(ticks_mags, eps, persist):
    """Start tick of the first run of >= persist consecutive entries with
    magnitude > eps, or None. ticks_mags is ordered by tick."""
    run_start = None
    run_len = 0
    for t, m in ticks_mags:
        if m > eps:
            if run_start is None:
                run_start = t
            run_len += 1
            if run_len >= persist:
                return run_start
        else:
            run_start = None
            run_len = 0
    return None


def by_tick(peerlog):
    """{tick: {mech_id: snapshot}} for whole-tick lookups (e.g. is a lock
    target alive at this tick)."""
    d = {}
    for s in peerlog.snaps:
        d.setdefault(s["tick"], {})[s["mech_id"]] = s
    return d


def classify_pattern(ticks_mags, eps):
    """Classify a per-tick magnitude trajectory into one of the S4 patterns.

    ticks_mags: list of (tick, magnitude) over the common ticks for a single
    mech/field. eps: the divergence threshold for that field.

    Returns (pattern, first_tick, peak):
      none              -- never exceeds eps
      sudden_jump       -- a brief spike that then recovers below eps
      accumulating_drift-- magnitude grows materially from onset to end
      constant_offset   -- steps up and stays roughly flat
    Heuristic; the magnitude/first_tick it reports matter more than the label.
    """
    over = [(t, m) for t, m in ticks_mags if m > eps]
    if not over:
        return "none", None, 0.0
    first_tick = over[0][0]
    mags = [m for _, m in over]
    peak = max(mags)
    total = len(ticks_mags)
    # Brief relative to the whole window and clearly a spike -> sudden_jump.
    if len(over) <= max(2, int(0.1 * total)) and peak > 2 * eps:
        return "sudden_jump", first_tick, peak
    n = len(mags)
    third = max(1, n // 3)
    head = sum(mags[:third]) / third
    tail = sum(mags[-third:]) / third
    if tail > head * 1.5 + eps:
        return "accumulating_drift", first_tick, peak
    return "constant_offset", first_tick, peak
