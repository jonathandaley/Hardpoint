#!/usr/bin/env python3
"""M2.5 suite runner: execute every scenario in tools/scenarios/ and aggregate.

For each scenario: run it (twice when its oracle list includes `determinism`,
so the second run serves as the baseline), then evaluate with sync_compare.
This is the permanent multiplayer regression net -- rerun after every netcode
change. Exit 0 only if every scenario's aggregate verdict is PASS.

Usage:
    run_suite.py [out_root] [--godot PATH] [--timeout SEC] [--only NAME ...] [--jobs N]
"""
import argparse
import glob
import json
import os
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))


def sh(args, **kw):
    return subprocess.run([sys.executable] + args, **kw).returncode


KEEP_RUNS = 40  # T639: ~280 MB a run; 150 held 44 GB of the 84%-full root disk (2026-11-20: 813 runs filled it mid-sweep)
# T621 (user 2026-12-03: "Don't delete old suite runs, that data should be kept. There is lots of space for you to
# use in /media/harddisk/hardpoint_backups/"): runs past the newest KEEP_RUNS move to the backup disk, never deleted
ARCHIVE = "/media/harddisk/hardpoint_backups/suite_runs"


def prune_runs(root, archive=ARCHIVE):
    """Move the timestamped run folders (YYYYMMDD_HHMMSS) past the newest KEEP_RUNS to archive; named ones stay.
    No archive disk (its parent missing) -> they all stay where they are. Never deletes run data."""
    if not os.path.isdir(root):
        return
    runs = sorted(d for d in os.listdir(root) if len(d) == 15 and d[8] == "_" and d.replace("_", "").isdigit())
    old = runs[:-KEEP_RUNS] if len(runs) > KEEP_RUNS else []
    if not old:
        return
    if not os.path.isdir(os.path.dirname(archive)):
        print("[run_suite] %d old runs stay in %s: no backup disk at %s" % (len(old), root, archive))
        return
    os.makedirs(archive, exist_ok=True)
    for d in old:
        if not os.path.exists(os.path.join(archive, d)):  # never overwrite an archived run
            shutil.move(os.path.join(root, d), os.path.join(archive, d))  # across disks: copy, then remove the copied source


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out_root", nargs="?",
                    default=os.path.join(HERE, "..", "build", "suite_runs", time.strftime("%Y%m%d_%H%M%S")))
    ap.add_argument("--godot", default=None)
    ap.add_argument("--timeout", type=float, default=120.0)
    ap.add_argument("--only", action="append", default=None, help="scenario name(s) to run")
    ap.add_argument("--net", default=None,
                    help="T139/T151 chaos profile(s) for every scenario, comma-separated (e.g. lan,wifi,bad)")
    ap.add_argument("--no-probes", action="store_true", help="skip tools/gd_probes (e.g. for --net sweeps)")
    ap.add_argument("--soak", action="store_true", help="T152: also run 'soak' scenarios (one full match, ~15 min)")
    ap.add_argument("--jobs", type=int, default=6, help="T292: probes run this many at a time (1 = serial)")
    ap.add_argument("--scen-jobs", type=int, default=1, help="T293: MP scenarios side by side (ports moved +100 per worker)")
    args = ap.parse_args()
    # B117: run outputs (movement CSVs, logs) live under build/; without a .gdignore Godot's
    # importer treats every CSV as a translation (thousands of them) and crashed on --import
    build = os.path.join(HERE, "..", "build")
    os.makedirs(build, exist_ok=True)
    open(os.path.join(build, ".gdignore"), "a").close()
    prune_runs(os.path.join(build, "suite_runs"))

    scenarios = sorted(glob.glob(os.path.join(HERE, "scenarios", "*.json")))
    results = []
    # T151: one pass per profile; None = each scenario's own "net" (usually lossless loopback)
    profiles = args.net.split(",") if args.net else [None]
    for net in profiles:
        _run_scenarios(args, scenarios, net, len(profiles) > 1, results)

    # T146: engine-level probes (run once; network-independent)
    if not args.only and not args.no_probes:
        _run_probes(args, results)

    # T384: the security run -- a real dedicated server attacked from outside (tools/security),
    # plus the static rules' own self-test. Skipped by --only (unless "security") and --no-probes.
    if (not args.only and not args.no_probes) or (args.only and "security" in args.only):
        print("=== security ===", flush=True)
        sec = [os.path.join(HERE, "security", "run_security.py"), "--out",
               os.path.join(os.path.abspath(args.out_root), "security")]
        rc = sh(sec + (["--godot", args.godot] if args.godot else []))
        results.append(("security", "PASS" if rc == 0 else "FAIL"))
        # T639: every oracle's own red/green self-check (< 1 s together; two had rotted unseen while only
        # test_net_security ran here)
        tests = sorted(glob.glob(os.path.join(HERE, "oracles", "test_*.py")))
        bad = [t for t in tests if sh(["-m", "tools.oracles." + os.path.basename(t)[:-3]],
                                      cwd=os.path.dirname(HERE)) != 0]
        print("[run_suite] oracle self-tests: %d/%d ok%s" % (len(tests) - len(bad), len(tests),
              "" if not bad else ", FAILED: " + ", ".join(map(os.path.basename, bad))), flush=True)
        results.append(("oracle_selftests", "PASS" if tests and not bad else "FAIL"))
        # T580: US spelling in our own text (tools/us_spelling.py --fix rewrites)
        results.append(("us_spelling", "PASS" if sh([os.path.join(HERE, "us_spelling.py")]) == 0 else "FAIL"))

    print("\n=== suite summary ===")
    bad = 0
    for name, verdict in results:
        print("%-28s %s" % (name, verdict))
        bad += verdict != "PASS"
    if not results:
        print("no scenarios matched")
        return 2
    print("%d/%d scenarios pass" % (len(results) - bad, len(results)))
    return 1 if bad else 0


def _run_scenarios(args, scenarios, net, label, results):
    # T293: --scen-jobs N runs N scenarios side by side. Each worker k > 0 runs a copy of its
    # scenario moved to port + 100*k (scenario ports are consecutive; the proxy +1000 of
    # neighbours would collide). Results print in scenario order.
    import queue
    from concurrent.futures import ThreadPoolExecutor
    todo = []
    for spath in scenarios:
        with open(spath) as f:
            scen = json.load(f)
        name = scen.get("name", os.path.basename(spath))
        if args.only and name not in args.only:
            continue
        if scen.get("soak") and not (args.soak or (args.only and name in args.only)):
            continue  # T152: soaks run on request (--soak / --only), not every verify
        if scen.get("review") and not (args.only and name in args.only):
            continue  # T156: rendered screenshot runs are for review, not verdicts
        if scen.get("own_net") and net is not None:
            continue  # T558: its point is its own net (an outage); a --net profile would replace it
        todo.append((spath, scen, name))
    slots = queue.Queue()
    for k in range(max(1, args.scen_jobs)):
        slots.put(k)

    def one(job):
        k = slots.get()
        try:
            return _run_one_scenario(args, job, net, label, k)
        finally:
            slots.put(k)

    with ThreadPoolExecutor(max(1, args.scen_jobs)) as pool:
        for rows in pool.map(one, todo):
            results.extend(rows)


def _run_one_scenario(args, job, net, label, slot):
    spath, scen, name = job
    results = []
    out = os.path.join(os.path.abspath(args.out_root), name + ("@" + net if label else ""))
    if slot > 0:  # T293: a copy on its own port block
        os.makedirs(out, exist_ok=True)
        moved = dict(scen, port=int(scen.get("port", 8900)) + 100 * slot)
        spath = os.path.join(out, "scenario_slot%d.json" % slot)
        with open(spath, "w") as f:
            json.dump(moved, f)
    run_args = ["--timeout", str(max(args.timeout, 1800.0) if scen.get("soak") else args.timeout)]
    if args.godot:
        run_args += ["--godot", args.godot]
    if net is not None:
        run_args += ["--net", net]
    print("=== %s ===" % name, flush=True)
    rc = sh([os.path.join(HERE, "run_scenario.py"), spath, os.path.join(out, "run1")] + run_args)
    cmp_args = [os.path.join(HERE, "sync_compare.py"), spath, os.path.join(out, "run1")]
    # T151: a second run only means something on a lossless link (random delay shifts input ticks)
    if rc == 0 and "determinism" in scen.get("oracles", []) and net in (None, "none"):
        rc = sh([os.path.join(HERE, "run_scenario.py"), spath, os.path.join(out, "run2")] + run_args)
        cmp_args += ["--baseline-run", os.path.join(out, "run2")]
    if rc != 0:
        print("!!! %s: run_scenario failed (exit %d)" % (name, rc))
        results.append((name + ("@" + net if label else ""), "ERROR"))
        return results
    rc = sh(cmp_args)
    results.append((name + ("@" + net if label else ""), "PASS" if rc == 0 else "FAIL"))
    # T163: match 2+ of a multi-match scenario, judged on its own logs (Game writes run1/match<n>/)
    for n in range(2, int(scen.get("matches", 1)) + 1):
        mdir = os.path.join(out, "run1", "match%d" % n)
        ok = os.path.exists(os.path.join(mdir, "server.jsonl")) and sh(cmp_args[:2] + [mdir]) == 0
        results.append((name + "#m%d" % n + ("@" + net if label else ""), "PASS" if ok else "FAIL"))
    return results


def _run_probes(args, results):
    # T146: engine-level probes (tools/gd_probes/*.tscn) -- tiny scenes that drive
    # one code path headless and must exit 0, print their done line, and log no
    # engine errors (crash_scan rules). T292: each has its own userdata dir, so they
    # run --jobs at a time (9 min serial -> ~2); results still print in name order.
    from concurrent.futures import ThreadPoolExecutor
    sys.path.insert(0, HERE)
    from oracles import crash_scan
    godot = args.godot or os.environ.get("GODOT", os.path.expanduser("~/bin/godot"))

    # engine ERROR lines a probe is meant to provoke (the refusal IS the pass)
    # T839: sp_match_end quits right after a team wipe; now and then the headless (dummy) renderer then says this, 3 or 6 times
    PROBE_EXPECTED = {"sp_match_end": r'Parameter "material" is null'}

    def one(probe):
        name = "probe:" + os.path.basename(probe)[:-5]
        out = os.path.join(os.path.abspath(args.out_root), name.replace(":", "_"))
        os.makedirs(out, exist_ok=True)
        log = os.path.join(out, "probe.log")
        env = dict(os.environ, XDG_DATA_HOME=os.path.join(out, "userdata"))
        with open(log, "w") as f:
            try:
                # 180 s: room for the ~110 s map_stuck_big when probes share the CPU
                # T346: render_* probes need GL (renderer leaks): a virtual display, not --headless
                # ponytail: xvfb-run -a can race when two start at once; one render_ probe so far
                head = (["xvfb-run", "-a", "-s", "-screen 0 1280x720x24", godot, "--audio-driver", "Dummy"] if os.path.basename(probe).startswith("render_")
                        else [godot, "--headless"])
                rc = subprocess.run(head + ["--path", os.path.dirname(HERE),
                                     "res://tools/gd_probes/" + os.path.basename(probe), "--quit-after", "20000",
                                     "--fixed-bots=Pegasus"],  # T376: regular bots fly fixed squads in probes  # frames, ~135 a second headless: past the 180 s timeout below (T397: difficulty_steps runs 95 s)
                                    stdout=f, stderr=subprocess.STDOUT, env=env, timeout=180).returncode
            except subprocess.TimeoutExpired:
                rc = -1
        done = "[probe]" in open(log, errors="replace").read()
        hit = crash_scan.scan_log(log, PROBE_EXPECTED.get(name[6:]))
        ok = rc == 0 and done and hit is None
        return name, ok, "" if ok else " (exit %s, done=%s, %s)" % (rc, done, hit)

    probes = sorted(glob.glob(os.path.join(HERE, "gd_probes", "*.tscn")))
    with ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        for name, ok, why in pool.map(one, probes):
            print("=== %s === %s%s" % (name, "PASS" if ok else "FAIL", why), flush=True)
            results.append((name, "PASS" if ok else "FAIL"))

def _self_test():
    """T621: prune_runs moves the oldest past KEEP_RUNS, keeps the newest + named ones, and keeps all with no disk."""
    import tempfile
    global KEEP_RUNS
    KEEP_RUNS = 3
    t = tempfile.mkdtemp()
    root = os.path.join(t, "runs")
    for d in ["20261101_000001", "20261101_000002", "20261101_000003", "20261101_000004", "20261101_000005", "T158_fix_bad"]:
        os.makedirs(os.path.join(root, d))
        open(os.path.join(root, d, "x.log"), "w").write(d)
    prune_runs(root, os.path.join(t, "no_disk", "suite_runs"))
    assert len(os.listdir(root)) == 6
    arch = os.path.join(t, "disk", "suite_runs")
    os.makedirs(os.path.dirname(arch))
    prune_runs(root, arch)
    assert sorted(os.listdir(root)) == ["20261101_000003", "20261101_000004", "20261101_000005", "T158_fix_bad"]
    assert sorted(os.listdir(arch)) == ["20261101_000001", "20261101_000002"]
    assert open(os.path.join(arch, "20261101_000001", "x.log")).read() == "20261101_000001"
    shutil.rmtree(t)  # the test's own temp folder
    print("run_suite self-test OK")


if __name__ == "__main__":
    if "--self-test" in sys.argv:
        sys.exit(_self_test())
    sys.exit(main())
