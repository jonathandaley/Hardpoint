#!/usr/bin/env python3
"""T846: LAN matches on a real release build. Run it before every release (docs/DEVELOPING.md, "Releasing").

The suite runs the debug engine, which reports a call on a null or freed object and goes on; an exported game dies of it
without a word (T843). This exports a commit with --export-release, its main scene swapped for release_check/lan.gd, and
has host + client pairs play it side by side, both visiting the hangar from the lobby before every match.

    release_check.py [--ref HEAD] [--pairs 4] [--matches 5]

A process that crashes, hangs or stops short fails it, and its core and the binary stay with the logs. T611's rare
engine crash (audio thread) can turn it red too: see SPEC, and run it again. Half the clients render (Xvfb), the rest are headless.
Logs: build/release_check/<time>_<commit>/. Exit code 0 = all pairs passed.
"""
import argparse
import os
import random
import re
import resource
import shutil
import socket
import subprocess
import sys
import tempfile
import time

from run_scenario import DEFAULT_GODOT, REPO

WALK = os.path.join(REPO, "tools", "release_check")
CRASH = re.compile(r"\[Walk\] FAIL.*|handle_crash.*|Program crashed.*|.*Segmentation fault.*|.*SCRIPT ERROR.*")


def export(ref, out):
    """The commit's files + the walker, exported to `out`. The copy is ours, in build/, and goes away afterwards."""
    exe = os.path.join(out, "walk.x86_64")
    with tempfile.TemporaryDirectory(prefix="src_", dir=os.path.dirname(out)) as src:
        tar = subprocess.Popen(["git", "-C", REPO, "archive", ref], stdout=subprocess.PIPE)
        subprocess.run(["tar", "-x", "-C", src], stdin=tar.stdout, check=True)
        if tar.wait() != 0:
            sys.exit("[release_check] git archive %s failed" % ref)
        subprocess.run(["cp", "-a", "--reflink=auto", os.path.join(REPO, ".godot"), src], check=True)  # imports done
        shutil.copytree(WALK, os.path.join(src, "release_check"))
        project = os.path.join(src, "project.godot")
        text, n = re.subn(r'run/main_scene="[^"]*"', 'run/main_scene="res://release_check/lan.tscn"', open(project).read())
        assert n == 1, "no main scene in project.godot"
        open(project, "w").write(text)
        with open(os.path.join(out, "export.log"), "w") as log:
            subprocess.run([DEFAULT_GODOT, "--headless", "--path", src, "--export-release", "Linux", exe],
                           stdout=log, stderr=subprocess.STDOUT, timeout=600)
    if not os.path.exists(exe) or "Parse Error" in open(os.path.join(out, "export.log"), errors="replace").read():
        sys.exit("[release_check] the export failed, see %s/export.log" % out)
    return exe


def free_ports(n):
    """Free TCP ports (the game's WebSocket), at random: two checks started together took the same ones."""
    out = []
    for p in random.sample(range(9300, 9900), 600):
        with socket.socket() as s:
            try:
                s.bind(("", p))
                out.append(p)
            except OSError:
                pass
        if len(out) == n:
            break
    return out


def start(exe, out, name, port, matches, rendered):
    env = dict(os.environ, ROLE=name.split("_")[0], PORT=str(port), MATCHES=str(matches),
               XDG_DATA_HOME=os.path.join(out, "userdata", name))
    head = ["xvfb-run", "-a", "-s", "-screen 0 1280x720x24", exe] if rendered else [exe, "--headless"]
    hard = resource.getrlimit(resource.RLIMIT_CORE)[1]  # a crash leaves its core in `out`
    return subprocess.Popen(["timeout", "-k", "5", str(60 + 45 * matches)] + head + ["--audio-driver", "Dummy"], env=env,
                            stdout=open(os.path.join(out, name + ".log"), "w"), stderr=subprocess.STDOUT,
                            cwd=out, preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CORE, (hard, hard)))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--ref", default="HEAD")
    ap.add_argument("--pairs", type=int, default=4)
    ap.add_argument("--matches", type=int, default=5)
    a = ap.parse_args()
    sha = subprocess.check_output(["git", "-C", REPO, "rev-parse", "--short", a.ref + "^{commit}"], text=True).strip()
    out = os.path.join(REPO, "build", "release_check", time.strftime("%Y%m%d_%H%M%S_") + sha)
    os.makedirs(out)
    t0 = time.time()
    exe = export(a.ref, out)
    print("[release_check] %s exported in %d s; %d pairs, %d matches each" % (sha, time.time() - t0, a.pairs, a.matches))
    ports = free_ports(a.pairs)
    procs = {}
    for i, port in enumerate(ports):
        for role in ("host", "client"):
            name = "%s_%d" % (role, i)
            procs[name] = start(exe, out, name, port, a.matches, role == "client" and i % 2 == 0)
    died = {}  # pair -> who failed first: the other one would only wait for it
    while any(p.poll() is None for p in procs.values()):
        time.sleep(0.5)
        for name, p in procs.items():
            pair = name.split("_")[1]
            if p.poll() and pair not in died:
                died[pair] = name
                for other in ("host_" + pair, "client_" + pair):
                    if procs[other].poll() is None:
                        procs[other].terminate()  # `timeout` passes it on
    bad = 0
    for name, p in procs.items():
        code = p.returncode
        text = open(os.path.join(out, name + ".log"), errors="replace").read()
        found = [m.group(0) for m in CRASH.finditer(text)]
        ok = code == 0 and "[Walk] done %d" % a.matches in text and not found
        bad += not ok
        if died.get(name.split("_")[1], name) != name:
            print("  %-9s stopped, its partner failed" % name)
            continue
        if code in (-11, 139, 134, -6):
            found.append("crashed " + ("while quitting" if "[Walk] done" in text else "in play"))
        print("  %-9s %s  exit %d" % (name, "ok  " if ok else "FAIL", code) + "".join("\n      " + x[:300] for x in found[:4]))
    if not bad:
        os.remove(exe)  # kept beside a core: its addresses mean nothing without it
    print("[release_check] %s in %d s, logs in %s" % ("FAIL: %d of %d" % (bad, len(procs)) if bad else "PASS",
                                                    time.time() - t0, os.path.relpath(out, REPO)))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
