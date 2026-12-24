"""start_sync oracle (audit 2026-12-24): once the start is over, every peer has the same mechs in play.

A client that loaded a few seconds after the host missed the start's one-time RPCs (drops, landings, start
picks, respawns): on it first mechs stayed staged -- unseen, collision layer 0, not targetable --, a swapped
first mech never existed, and later spawns sat one list index off (snapshots address mechs by index).
Harness action mech_report prints `[Harness] mech_report [[team 0 rows], [team 1 rows]]`, a row = [name, dead,
dropping, staged, visible, stealthy, collision layer], in team list order. FAIL when a client's list isn't the
server's or a mech's row differs. Report at about the same moment, before the fighting (a respawn would differ).
"""
import glob
import json
import os
import re

from . import base

NAME = "start_sync"
_LINE = re.compile(r"\[Harness\] mech_report (.*)")
FIELDS = ("name", "dead", "dropping", "staged", "visible", "stealthy", "layer")


def _report(path):
    got = _LINE.findall(open(path, errors="replace").read())
    return json.loads(got[-1]) if got else None


def compare(server, client):
    """First difference as text, or None."""
    for t in range(2):
        s, c = server[t], client[t]
        for i in range(max(len(s), len(c))):
            a, b = (x[i] if i < len(x) and x[i] else ["missing"] for x in (s, c))
            if a[0] != b[0]:
                return "team %d mech %d is %s, on the server %s" % (t, i, b[0], a[0])
            if a[0] == "missing" or a[1] and b[1]:
                continue  # dead on both: how it looks doesn't matter
            for k in range(1, len(FIELDS)):
                if a[k] != b[k]:
                    return "%s: %s is %s, on the server %s" % (a[0], FIELDS[k], b[k], a[k])
    return None


def run(ctx):
    run_dir = ctx.get("run_dir") or ""
    srv = os.path.join(run_dir, "server.log")
    server = _report(srv) if os.path.exists(srv) else None
    if server is None:
        return base.verdict(NAME, base.SKIP, note="no mech_report on the server")
    n = 0
    for path in sorted(glob.glob(os.path.join(run_dir, "client_*.log"))):
        role = os.path.basename(path)[: -len(".log")]
        client = _report(path)
        if client is None:
            return base.verdict(NAME, base.FAIL, peer=role, note="%s never reported its mechs" % role)
        why = compare(server, client)
        if why:
            return base.verdict(NAME, base.FAIL, peer=role, note="%s: %s" % (role, why))
        n += 1
    return base.verdict(NAME, base.PASS, note="%d client(s) have the server's %d mechs in play" % (n, len(server[0]) + len(server[1])))
