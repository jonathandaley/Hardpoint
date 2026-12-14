#!/usr/bin/env python3
"""T660 (user 2026-12-09, spare-usage plan item 1, "test-testing part 2"): break one bot rule at a time and
see which probe goes red -- a mutation test of the bot probes. Each mutation patches scripts/AIInputSource.gd
(or Lobby.gd) in a scratch git worktree (.claude/worktrees/t660, never the main tree), runs the bot probes
--jobs wide at nice 19, and records which went red beyond the unmutated baseline. A rule nothing catches
(MISSED) needs a probe.

  python3 tools/mutate_ai.py                    # baseline + every mutation -> build/mutate_ai/report.md
  python3 tools/mutate_ai.py --only dash_never --jobs 4
  python3 tools/mutate_ai.py --self-test        # apply() mechanics + every mutation still fits the code
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WT = os.path.join(ROOT, ".claude", "worktrees", "t660")
OUT = os.path.join(ROOT, "build", "mutate_ai")
GODOT = os.environ.get("GODOT", os.path.expanduser("~/bin/godot"))
AI = "scripts/AIInputSource.gd"
LOBBY = "scripts/Lobby.gd"


def ret(fn, value=""):
    """Mutation: `return value` as fn's first statement (the rule never runs)."""
    return ("ret", fn, value)


def sub(old, new):
    """Mutation: replace one exact line fragment."""
    return ("sub", old, new)


# id, what breaks, file, edit
MUTATIONS = [
    ("stealth_never", "Cesh never cloaks", AI, ret("stealth_wanted", "false")),
    ("charge_never", "Taurus never charges", AI, ret("charge_wanted", "false")),
    ("jump_travel_never", "Pegasus never jumps to travel", AI, ret("jump_travel_wanted", "false")),
    ("avalanche_never", "Kanchenjunga never leaps (AVALANCHE, T680)", AI, ret("avalanche_target", "Vector3.INF")),
    ("field_repair_never", "Heron never repairs", AI, ret("field_repair_wanted", "false")),
    ("anchor_never", "Denali never anchors", AI,
     sub("_ability_press = has_target and _has_clear_shot and dist <= fire_range\n", "_ability_press = false\n")),
    ("wall_never", "Eiger never raises its WALL", AI, ret("wall_wanted", "false")),
    ("dash_never", "Swift never dashes", AI,
     sub("_ability_press = fighting and has_target and dist <= fire_range \\", "_ability_press = false and fighting and has_target and dist <= fire_range \\")),
    ("jump_heal_never", "Pegasus never jump-heals", AI,
     sub("_ability_press = bot_mech.health <= bot_mech.max_health - Mech.JUMP_HEAL or (fighting and own_hp_pct < 0.6) \\",
         "_ability_press = false and bot_mech.health <= bot_mech.max_health - Mech.JUMP_HEAL or false and (fighting and own_hp_pct < 0.6) \\")),
    ("never_fire", "no shot is ever worth taking", AI, ret("_shot_worth_taking", "false")),
    ("always_fire", "every shot is worth taking (fires into walls, without locks)", AI, ret("_shot_worth_taking", "true")),
    ("muzzle_blind", "the gun's own line is never checked (shoots into crests)", AI, ret("_muzzle_line_clear", "true")),
    ("no_lead", "never leads a moving target", AI,
     sub("if lead <= 0.0 or w == null or not (\"projectile_speed\" in w) or w.requires_lock:",
         "if true or lead <= 0.0 or w == null or not (\"projectile_speed\" in w) or w.requires_lock:")),
    ("fixed_range", "every gun keeps the same 30 m", AI, ret("_pref_range", "30.0")),
    ("no_retreat", "never gives ground (hurt / outnumbered)", AI,
     sub("var retreat := own_hp_pct < float(personality.get(\"retreat_hp\", 0.3)) or ally != null or rwf_cover",
         "var retreat := false")),
    ("no_regroup", "never regroups when outnumbered", AI, ret("_fallback_ally", "null")),
    ("no_heal_pull", "ignores the Heron's repair ring", AI, ret("_heal_anchor", "Vector3(INF, 0.0, INF)")),
    ("no_beacons", "takes no beacon objective at all", AI, ret("_pick_target_beacon", "null")),
    ("no_passing_beacon", "never grabs a beacon in passing", AI, ret("_passing_beacon", "null")),
    ("no_beaten_to", "races a teammate who gets to a free beacon first", AI, ret("_beaten_to", "false")),
    ("stands_on_owned", "a defender stands in its own beacon's ring", AI, ret("_beacon_goal", "beacon.global_position")),
    ("lone_defender_holds", "a lone defender sits on its beacon", AI,
     sub("var r := role if role != \"defender\" or _has_mate(bot_mech) else \"attacker\"", "var r := role")),
    ("no_search", "stands still with no enemy in sight", AI, ret("_search_goal", "bot_mech.global_position")),
    ("no_dodge", "never sidesteps a shot", AI, ret("_check_dodge")),
    ("no_strike_escape", "stays in an orbital strike ring", AI, ret("_strike_escape", "Vector2.ZERO")),
    ("no_pickups", "never fetches a pickup", AI, ret("wanted_pickup", "null")),
    ("no_hide", "never steps into cover out of ammo", AI, ret("_hide_wanted", "false")),
    ("no_cover_spot", "finds no cover spot", AI, ret("_cover_spot", "Vector3(INF, 0.0, INF)")),
    ("no_noticing", "never notices a stealthed mech", AI, ret("_tick_noticing")),
    ("nearest_target", "always targets the nearest enemy (no target scoring)", AI, ret("_pick_best_target", "_nearest_enemy(from)")),
    ("no_reload", "never reloads early", AI, ret("_wants_reload", "false")),
    ("no_rwf", "ignores reload-while-firing guns' rules", AI, ret("_update_rwf")),
    ("no_los_check", "line of sight never rechecked", AI, ret("_check_los")),
    ("no_stuck_escape", "never notices it's stuck", AI, sub("const STUCK_CHECK     := 0.5", "const STUCK_CHECK     := 9999.0")),
    ("elite_no_style", "Elites ignore their personality role", AI,
     sub("role = String(personality.get(\"role\", role))", "pass")),
    ("uniform_weapons", "bot weapons drawn uniformly (no per-mech weights)", LOBBY,
     sub("const BOT_WEAPON_WEIGHTS := {", "const BOT_WEAPON_WEIGHTS_OFF := {\n}\nconst BOT_WEAPON_WEIGHTS := {}\nconst _UNUSED_W := {")),
    ("no_bulwark", "no heavy-leaning pilots", LOBBY, sub("const BULWARK_SHARE := 0.25", "const BULWARK_SHARE := 0.0")),
]

# bot-behavior probes (the catchers); any probe a mutation turns red counts, these are the ones run
PROBES = """ai_dodge ai_passing_beacon ai_rules ai_strike anchor beacon_contest_clears beacon_rush bot_combat bot_drops
bot_fire_range bot_heron_team bot_jump_travel bot_loadouts bot_lock_weapons bot_muzzle_los bot_park bot_pickups
bot_plus bot_respawn_race bot_retarget bot_roster bot_rwf bot_spread bot_squad bot_start_spread charge dash
difficulty_steps elite_kits field_repair fixed_bots hard_bots hunt_role idle_target jump_heal_once peek_hide
search_ai sp_bots stealth_ai stealth_notice avalanche wall_ai""".split()


def apply(src, edit):
    if edit[0] == "sub":
        assert src.count(edit[1]) == 1, "sub target found %d times: %r" % (src.count(edit[1]), edit[1][:60])
        return src.replace(edit[1], edit[2])
    m = re.search(r"^(static )?func %s\(" % re.escape(edit[1]), src, re.M)
    assert m, "no func %s" % edit[1]
    end = src.index(":\n", m.end()) + 2  # the signature's end (it may span lines)
    line = "\treturn %s  # T660 mutation\n" % edit[2] if edit[2] else "\treturn  # T660 mutation\n"
    return src[:end] + line + src[end:]


def sh(*cmd, cwd=None):
    return subprocess.run(cmd, cwd=cwd, check=True, capture_output=True, text=True).stdout


def setup_worktree():
    head = sh("git", "rev-parse", "HEAD", cwd=ROOT).strip()
    if not os.path.isdir(WT):
        sh("git", "worktree", "add", "--detach", WT, head, cwd=ROOT)
    sh("git", "checkout", "-q", "--detach", head, cwd=WT)
    sh("git", "reset", "-q", "--hard", head, cwd=WT)
    # always (incremental): a .godot left by an interrupted import looked complete and every probe failed
    subprocess.run(["nice", "-n", "19", GODOT, "--headless", "--path", WT, "--import"],
                   capture_output=True, timeout=900)
    return head


def run_probe(name, tag):
    xdg = os.path.join(OUT, "xdg", tag, name)
    shutil.rmtree(xdg, ignore_errors=True)
    os.makedirs(xdg)
    cmd = ["nice", "-n", "19", GODOT, "--headless", "--path", WT, "res://tools/gd_probes/%s.tscn" % name,
           "--quit-after", "20000", "--fixed-bots=Pegasus"]
    try:
        p = subprocess.run(cmd, env=dict(os.environ, XDG_DATA_HOME=xdg), capture_output=True, text=True, timeout=240)
    except subprocess.TimeoutExpired:
        return name, "timeout", ""
    txt = p.stdout + p.stderr
    ok = p.returncode == 0 and ("[probe] %s done" % name) in txt and " FAIL" not in txt and "SCRIPT ERROR" not in txt
    why = next((l.strip() for l in txt.splitlines() if " FAIL" in l or "SCRIPT ERROR" in l), "")
    return name, "pass" if ok else "red", why[:200]


def run_set(tag, jobs):
    with ThreadPoolExecutor(jobs) as ex:
        return {n: (st, why) for n, st, why in ex.map(lambda n: run_probe(n, tag), PROBES)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--jobs", type=int, default=6)
    ap.add_argument("--self-test", action="store_true")
    a = ap.parse_args()
    if a.self_test:
        return self_test()
    os.makedirs(OUT, exist_ok=True)
    head = setup_worktree()
    print("[mutate_ai] worktree at %s" % head[:7], flush=True)
    base = run_set("baseline", a.jobs)
    base_red = sorted(n for n, (st, _) in base.items() if st != "pass")
    print("[mutate_ai] baseline red: %s" % (base_red or "none"), flush=True)
    if len(base_red) > len(PROBES) // 4:  # a broken setup, not flakes: don't report every mutation MISSED
        print("[mutate_ai] STOP: %d of %d probes red unmutated -- check the worktree (%s)" % (len(base_red), len(PROBES), WT))
        return 1
    results = []
    for mid, what, f, edit in MUTATIONS:
        if a.only and mid not in a.only:
            continue
        path = os.path.join(WT, f)
        sh("git", "checkout", "-q", "--", f, cwd=WT)
        orig = open(path).read()
        open(path, "w").write(apply(orig, edit))
        try:
            got = run_set(mid, a.jobs)
        finally:
            open(path, "w").write(orig)
        caught = {n: why for n, (st, why) in got.items() if st != "pass" and n not in base_red}
        results.append({"id": mid, "what": what, "caught_by": caught})
        print("[mutate_ai] %-20s %s" % (mid, ", ".join(sorted(caught)) or "MISSED"), flush=True)
    json.dump({"head": head, "baseline_red": base_red, "results": results}, open(os.path.join(OUT, "report.json"), "w"), indent=1)
    with open(os.path.join(OUT, "report.md"), "w") as md:
        md.write("# Bot mutation test (T660) at %s\n\nBaseline red: %s\n\n| mutation | what breaks | caught by |\n|---|---|---|\n"
                 % (head[:7], ", ".join(base_red) or "none"))
        for r in results:
            md.write("| %s | %s | %s |\n" % (r["id"], r["what"], ", ".join(sorted(r["caught_by"])) or "**MISSED**"))
    missed = [r["id"] for r in results if not r["caught_by"]]
    print("[mutate_ai] %d mutations, %d missed: %s" % (len(results), len(missed), ", ".join(missed) or "none"))


def self_test():
    src = "func a(x: int,\n\t\ty := 2) -> int:\n\treturn x\n\nstatic func b() -> void:\n\tpass\n"
    out = apply(src, ret("a", "0"))
    assert "-> int:\n\treturn 0  # T660 mutation\n\treturn x" in out, out
    out = apply(src, ret("b"))
    assert "-> void:\n\treturn  # T660 mutation\n\tpass" in out, out
    assert apply("abc\n", sub("b", "X")) == "aXc\n"
    for bad in [sub("zzz", "y"), ret("nope")]:
        try:
            apply(src, bad)
            raise SystemExit("apply accepted %r" % (bad,))
        except AssertionError:
            pass
    for mid, _w, f, edit in MUTATIONS:  # every mutation still fits today's code
        apply(open(os.path.join(ROOT, f)).read(), edit)
    for n in PROBES:
        assert os.path.exists(os.path.join(ROOT, "tools", "gd_probes", n + ".tscn")), n
    assert len({m[0] for m in MUTATIONS}) == len(MUTATIONS)
    print("mutate_ai self-test OK (%d mutations, %d probes)" % (len(MUTATIONS), len(PROBES)))


if __name__ == "__main__":
    sys.exit(main())
