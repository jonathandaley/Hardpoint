"""early_return oracle (T729): a player who presses BACK TO LOBBY on the results lands in the lobby at
once (was: held until everyone pressed or 30 s), and there every peer still on the results shows
[STATS] where [RDY] goes. Harness action back_to_lobby logs `[Harness] early_return in N ms, S [STATS]
rows of P`; the n-th to press (by tick) sees P - n peers still on the results.
"""
import glob
import os
import re

from . import base

NAME = "early_return"
_LINE = re.compile(r"\[Harness\] early_return in (\d+) ms, (\d+) \[STATS\] rows of (\d+)")
MAX_MS = 3000


def run(ctx):
    scen = ctx.get("scenario") or {}
    who = [a.get("peer") for a in sorted(scen.get("actions", []), key=lambda a: a.get("tick", 0))
           if a.get("action") == "back_to_lobby"]
    if not who:
        return base.verdict(NAME, base.SKIP, note="no back_to_lobby action")
    # the harness's "client_<n>" is the n-th to join, not the process that logs as client_<n>.log: read them all
    got = []
    for path in sorted(glob.glob(os.path.join(ctx.get("run_dir") or "", "*.log"))):
        got += [tuple(map(int, m.groups())) for m in _LINE.finditer(open(path, errors="replace").read())]
    if len(got) < len(who):
        return base.verdict(NAME, base.FAIL, note="%d pressed BACK TO LOBBY, %d reached the lobby" % (len(who), len(got)))
    slow = [ms for ms, _, _ in got if ms > MAX_MS]
    if slow:
        return base.verdict(NAME, base.FAIL, note="lobby took %d ms (> %d)" % (max(slow), MAX_MS))
    want = sorted(p - n for n, (_, _, p) in enumerate(got, 1))
    if sorted(st for _, st, _ in got) != want:
        return base.verdict(NAME, base.FAIL, note="[STATS] rows %s, want %s" % (sorted(st for _, st, _ in got), want))
    return base.verdict(NAME, base.PASS, note="%s back at once, the rest marked [STATS]" % ", ".join(who))
