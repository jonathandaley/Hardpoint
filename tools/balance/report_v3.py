#!/usr/bin/env python3
"""T589: the balance suite v3 report -- one HTML page from a run_v3.py run (report only).

    report_v3.py build/balance/<run> [--recordings DIR]   -> <run>/report.html + <run>/lives.csv

Win rates are per match side in duels (unfinished matches left out), per life in the mixed matches; every
rate carries its 95% Wilson interval and n (counted per team per match, not per life). Damage per minute = dealt / time alive. SKILL SENSITIVITY = Elite
damage per minute / human-like damage per minute (same seeds). Flags: STRONG / WEAK = the interval clears
50% by 5 points; SKILL = sensitivity >= 1.3; FLAT = <= 1.1 (aim barely matters).
"""
import csv
import glob
import html
import json
import math
import os
import sys
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
BAND_NAMES = ["0-25 m", "25-50 m", "50-100 m", "100 m+"]


def wilson(k, n):
    if n == 0:
        return (float("nan"),) * 3
    z, p = 1.96, k / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return p, c - h, c + h


def mean_ci(v):
    if not v:
        return float("nan"), float("nan")
    m = sum(v) / len(v)
    if len(v) < 2:
        return m, float("nan")
    sd = math.sqrt(sum((x - m) ** 2 for x in v) / (len(v) - 1))
    return m, 1.96 * sd / math.sqrt(len(v))


def load(run):
    matches = []
    for path in sorted(glob.glob(os.path.join(run, "raw", "*.jsonl"))):
        rows = [json.loads(l) for l in open(path)]
        job = dict(rows[0])  # the first line is the job (run_v3.run_job)
        job["kind"] = job.get("match_kind", job["kind"])
        m = next((r for r in rows if r["kind"] == "bal-match"), None)
        if m is None:
            continue
        lives = [r for r in rows if r["kind"] == "bal"]
        for lv in lives:
            lv.update(aim=job["aim"], mode=job["mode"], size=job["size"], job=job["kind"], match=job["id"])
            lv["family"] = lv.get("setup", "?:?").split(":")[1]
            lv["dpm"] = lv["dealt"] / max(lv["alive_s"], 5.0) * 60.0
            lv["finished"] = m["winner"] >= 0  # unfinished matches (hit max_s) count for damage, not for wins
        matches.append({"job": job, "match": m, "lives": lives, "aim": next((r for r in rows if r["kind"] == "bal-aim"), {}),
                        "pairs": [r for r in rows if r["kind"] == "bal-pair"]})
    return matches


def side_win(ls):
    """Wilson over finished (match, team) sides, not lives: a 5-mech team's lives share one result."""
    sides = {(l["match"], l["team"]): l["won"] for l in ls if l["finished"]}
    return wilson(sum(sides.values()), len(sides))


def group_stats(lives, key):
    """key -> per aim: {n, dpm (mean, ci), acc, kpl, surv, win (p, lo, hi, n)}, sensitivity."""
    g = defaultdict(lambda: defaultdict(list))
    for lv in lives:
        g[key(lv)][lv["aim"]].append(lv)
    out = {}
    for k, by_aim in g.items():
        row = {}
        for aim, ls in by_aim.items():
            shots = sum(l["shots"] for l in ls)
            row[aim] = {"n": len(ls), "dpm": mean_ci([l["dpm"] for l in ls]),
                        "acc": sum(l["hits"] for l in ls) / shots if shots else float("nan"),
                        "kpl": sum(l["kills"] for l in ls) / len(ls), "apl": sum(l.get("assists", 0) for l in ls) / len(ls),
                        "surv": 1 - sum(1 for l in ls if l.get("died")) / len(ls),
                        "alive": sum(l["alive_s"] for l in ls) / len(ls),
                        "beacon": sum(l.get("beacon_s", 0) for l in ls) / max(1.0, sum(l["alive_s"] for l in ls)) * 60,
                        "caps": sum(l.get("caps", 0) for l in ls) / len(ls), "abil": sum(l.get("abil", 0) for l in ls) / len(ls),
                        "win": side_win(ls),
                        "band": [sum(l.get("band", [0] * 4)[i] for l in ls) for i in range(4)]}
        e, h = row.get("elite"), row.get("human")
        row["sens"] = e["dpm"][0] / h["dpm"][0] if e and h and h["dpm"][0] > 0 else float("nan")
        out[k] = row
    return out


def duel_sides(matches):
    """[(setup, opponent setup, aim, mode, map, size, won 0/1)] per finished duel side."""
    out = []
    for m in matches:
        j, w = m["job"], m["match"]["winner"]
        if j["kind"] != "duel" or w < 0:
            continue
        for side in (0, 1):
            out.append((j["team%d" % side], j["team%d" % (1 - side)], j["aim"], j["mode"], j["map"], j["size"], int(w == side)))
    return out


def flag_win(p):
    _, lo, hi = p
    return "STRONG" if lo > 0.55 else "WEAK" if hi < 0.45 else ""


def flag_sens(s):
    return "SKILL" if s >= 1.3 else "FLAT" if s <= 1.1 else ""


# ---- HTML ----

def f(x, fmt="%.0f"):
    return "–" if x != x else fmt % x


def pct(p):
    return "–" if p[0] != p[0] else "%.0f%% <small>%.0f–%.0f</small>" % (p[0] * 100, p[1] * 100, p[2] * 100)


def chip(text):
    return '<span class="chip %s">%s</span>' % (text.lower(), text) if text else ""


def stat_table(title, stats, label, note):
    rows = []
    for k in sorted(stats, key=lambda k: -(stats[k].get("elite", {}).get("dpm", (0,))[0] or 0)):
        r = stats[k]
        e, h = r.get("elite", {}), r.get("human", {})
        fl = " ".join(filter(None, [flag_win(e["win"]) if e else "", flag_sens(r["sens"])]))
        rows.append("<tr><th>%s</th><td>%s</td><td>%s <small>±%s</small></td><td>%s <small>±%s</small></td><td>%s</td>"
                    "<td>%s / %s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>" % (
                        html.escape(k), "%d / %d" % (e.get("n", 0), h.get("n", 0)),
                        f(e.get("dpm", (float("nan"),))[0]), f(e.get("dpm", (0, float("nan")))[1]),
                        f(h.get("dpm", (float("nan"),))[0]), f(h.get("dpm", (0, float("nan")))[1]),
                        f(r["sens"], "%.2f"), f(e.get("acc", float("nan")), "%.2f"), f(h.get("acc", float("nan")), "%.2f"),
                        f(e.get("kpl", float("nan")), "%.2f"), f(e.get("surv", float("nan")) * 100),
                        f(e.get("beacon", float("nan")), "%.1f"), pct(e.get("win", (float("nan"),) * 3)),
                        " ".join(chip(x) for x in fl.split()) or ""))
    return ('<section id="%s"><h2>%s</h2><p class="note">%s</p><div class="scroll"><table><thead><tr><th>%s</th>'
            "<th>lives E / H</th><th>dmg/min Elite</th><th>dmg/min human</th><th>skill ×</th><th>hits / shot E / H</th>"
            "<th>kills / life</th><th>survive %%</th><th>beacon s/min</th><th>win (Elite)</th><th></th></tr></thead><tbody>%s"
            "</tbody></table></div></section>") % (title.split()[0].lower(), title, note, label, "".join(rows))


def heatmap(title, sides, key, note, min_n=3):
    cells = defaultdict(lambda: [0, 0])
    names = set()
    for s in sides:
        a, b = key(s[0]), key(s[1])
        names |= {a, b}
        cells[(a, b)][0] += s[6]
        cells[(a, b)][1] += 1
    names = sorted(names)
    head = "".join("<th class='rot'><span>%s</span></th>" % html.escape(n) for n in names)
    body = []
    for a in names:
        tds = []
        for b in names:
            k, n = cells.get((a, b), (0, 0))
            if n < min_n:
                tds.append('<td class="hm na" title="%s vs %s: n=%d">%s</td>' % (a, b, n, "" if n == 0 else "·"))
            else:
                p = k / n
                tds.append('<td class="hm" style="--p:%.2f" title="%s vs %s: %d/%d won">%.0f</td>' % (p, a, b, k, n, p * 100))
        body.append("<tr><th>%s</th>%s</tr>" % (html.escape(a), "".join(tds)))
    return ('<section id="%s"><h2>%s</h2><p class="note">%s</p><div class="scroll"><table class="heat"><thead><tr><th></th>%s'
            "</tr></thead><tbody>%s</tbody></table></div></section>") % (
        title.split()[0].lower(), title, note, head, "".join(body))


def split_table(title, lives, col_key, cols, note):
    g = defaultdict(lambda: defaultdict(list))
    for lv in lives:
        if lv["aim"] == "elite":
            g[lv["family"]][col_key(lv)].append(lv)
    rows = []
    for fam in sorted(g):
        tds = []
        for c in cols:
            ls = g[fam].get(c, [])
            fin = [l for l in ls if l["finished"]]
            w = wilson(sum(1 for l in fin if l["won"]), len(fin))
            tds.append("<td>%s<br><small>%s/min · n %d</small></td>" % (
                f(w[0] * 100) + "%" if ls else "–", f(mean_ci([l["dpm"] for l in ls])[0]), len(ls)))
        rows.append("<tr><th>%s</th>%s</tr>" % (fam, "".join(tds)))
    return ('<section><h2>%s</h2><p class="note">%s</p><div class="scroll"><table><thead><tr><th>family</th>%s</tr></thead>'
            "<tbody>%s</tbody></table></div></section>") % (title, note, "".join("<th>%s</th>" % c for c in cols), "".join(rows))


def bands_table(fam_stats):
    rows = []
    for fam in sorted(fam_stats):
        b = fam_stats[fam].get("elite", {}).get("band", [0, 0, 0, 0])
        tot = sum(b) or 1
        bars = "".join('<span class="seg s%d" style="width:%.1f%%" title="%s: %.0f%%"></span>' % (i, b[i] / tot * 100, BAND_NAMES[i], b[i] / tot * 100)
                       for i in range(4))
        rows.append("<tr><th>%s</th><td class='barcell'><div class='bar'>%s</div></td>%s</tr>" % (
            fam, bars, "".join("<td>%.0f%%</td>" % (b[i] / tot * 100) for i in range(4))))
    return ('<section id="range"><h2>Where the damage lands</h2><p class="note">Share of each family\'s damage (Elite aim) by the distance '
            "between shooter and target when it hit.</p><div class=\"scroll\"><table><thead><tr><th>family</th><th></th>%s</tr></thead>"
            "<tbody>%s</tbody></table></div></section>") % ("".join("<th>%s</th>" % n for n in BAND_NAMES), "".join(rows))


def aim_table(matches, rec):
    pooled = {"elite": defaultdict(list), "human": defaultdict(list)}
    for m in matches:
        for band, v in m["aim"].items():
            if band != "kind" and len(v) > 1:
                pooled[m["job"]["aim"]][int(band)].append((v[0], v[1], v[2]))
    def med(aim, i):
        v = pooled[aim][i]
        n = sum(x[0] for x in v)
        return (sum(x[0] * x[1] for x in v) / n, sum(x[0] * x[2] for x in v) / n, n) if n else (float("nan"),) * 3
    rows = []
    for i, name in enumerate(BAND_NAMES):
        r = rec.get(i, (0, float("nan"), float("nan")))
        e, h = med("elite", i), med("human", i)
        rows.append("<tr><th>%s</th><td>%s° <small>p75 %s° · n %d</small></td><td>%s° <small>p75 %s° · n %d</small></td>"
                    "<td>%s° <small>p75 %s° · n %d</small></td></tr>" % (
                        name, f(r[1], "%.2f"), f(r[2], "%.2f"), r[0], f(h[0], "%.2f"), f(h[1], "%.2f"), h[2],
                        f(e[0], "%.2f"), f(e[1], "%.2f"), e[2]))
    return ('<section id="aim"><h2>Aim: recorded human vs the two models</h2><p class="note">Horizontal angle from the aim to '
            "the nearest enemy within 20° at each shot (median, p75). The human column comes from the recorded matches "
            "(Settings &gt; Record matches); the human-like model is tuned to it.</p><div class=\"scroll\"><table><thead><tr><th>range</th>"
            "<th>recorded human</th><th>human-like model</th><th>Elite</th></tr></thead><tbody>%s</tbody></table></div></section>") % "".join(rows)


def recordings(path):
    if not path:
        return {}
    sys.path.insert(0, HERE)
    import aim_calibrate as ac
    rows = []
    for d in ac.sessions([path]):
        rows += ac.errors(d)
    out = {}
    for i, (lo, hi) in enumerate(ac.BANDS):
        b = [r[1] for r in rows if r[0] == "human" and lo <= r[2] < hi]
        out[i] = (len(b), ac.pct(b, 0.5), ac.pct(b, 0.75))
    return out


CSS = """
:root{--bg:#f3f5f9;--panel:#ffffff;--fg:#141a26;--muted:#5b6578;--line:#d9dee8;--accent:#1f5fe0;--strong:#0f8a4b;--weak:#c0392b;--skill:#8a5a00;
--hm-lo:#c0392b;--hm-hi:#1f5fe0;--seg0:#1f5fe0;--seg1:#5d8ff0;--seg2:#9fbaf2;--seg3:#d4def3;
--display:"Black Ops One",Impact,system-ui,sans-serif;--body:"Inter",system-ui,-apple-system,sans-serif}
@media (prefers-color-scheme:dark){:root:not([data-theme="light"]){--bg:#0d0d14;--panel:#151824;--fg:#e8e8f0;--muted:#9099ad;--line:#262b3b;
--accent:#3380ff;--strong:#3ccf86;--weak:#ff6b5b;--skill:#f0b443;--seg0:#3380ff;--seg1:#2a5fb8;--seg2:#24427a;--seg3:#1c2a45;color-scheme:dark}}
:root[data-theme="dark"]{--bg:#0d0d14;--panel:#151824;--fg:#e8e8f0;--muted:#9099ad;--line:#262b3b;--accent:#3380ff;--strong:#3ccf86;--weak:#ff6b5b;
--skill:#f0b443;--seg0:#3380ff;--seg1:#2a5fb8;--seg2:#24427a;--seg3:#1c2a45;color-scheme:dark}
body{background:var(--bg);color:var(--fg);font-family:var(--body);line-height:1.5;padding-left:max(16px,env(safe-area-inset-left,0px));
padding-right:max(16px,env(safe-area-inset-right,0px));padding-block:24px 48px}
main{max-width:1180px;margin:0 auto;display:grid;gap:36px}
header h1{font-family:var(--display);font-weight:400;font-size:clamp(28px,5vw,44px);letter-spacing:.04em;margin:0;line-height:1.1}
header h1 b{color:var(--accent);font-weight:400}
header p{color:var(--muted);margin:8px 0 0;max-width:70ch}
.facts{display:flex;flex-wrap:wrap;gap:8px 24px;margin-top:14px;font-variant-numeric:tabular-nums}
.facts span{color:var(--muted);font-size:13px}.facts b{color:var(--fg);font-size:16px;margin-right:4px}
nav{display:flex;flex-wrap:wrap;gap:6px 16px;font-size:13px}nav a{color:var(--accent);text-decoration:none}nav a:hover{text-decoration:underline}
h2{font-family:var(--display);font-weight:400;letter-spacing:.05em;font-size:22px;margin:0 0 4px;text-wrap:balance}
.note{color:var(--muted);font-size:13px;margin:0 0 12px;max-width:80ch}
.scroll{overflow-x:auto;background:var(--panel);border:1px solid var(--line);border-radius:6px}
table{border-collapse:collapse;width:100%;font-size:13px;font-variant-numeric:tabular-nums}
th,td{padding:6px 10px;text-align:right;border-bottom:1px solid var(--line);white-space:nowrap}
thead th{font-size:11px;text-transform:uppercase;letter-spacing:.06em;color:var(--muted);font-weight:600;position:sticky;top:0;background:var(--panel)}
tbody th{text-align:left;font-weight:600}td small{color:var(--muted)}
.chip{display:inline-block;font-size:10px;font-weight:700;letter-spacing:.06em;padding:1px 6px;border-radius:3px;border:1px solid currentColor;margin-left:2px}
.chip.strong{color:var(--strong)}.chip.weak{color:var(--weak)}.chip.skill{color:var(--skill)}.chip.flat{color:var(--muted)}
table.heat td.hm{text-align:center;min-width:30px;padding:4px;color:var(--fg);
background:color-mix(in srgb,var(--hm-hi) calc(max(var(--p) - .5,0) * 180%),color-mix(in srgb,var(--hm-lo) calc(max(.5 - var(--p),0) * 180%),var(--panel)))}
table.heat td.na{color:var(--muted)}
th.rot{height:110px;vertical-align:bottom;padding:4px}th.rot span{writing-mode:vertical-rl;transform:rotate(180deg);text-transform:none;letter-spacing:0}
.barcell{width:40%;min-width:160px}.bar{display:flex;height:12px;border-radius:2px;overflow:hidden;background:var(--line)}
.seg.s0{background:var(--seg0)}.seg.s1{background:var(--seg1)}.seg.s2{background:var(--seg2)}.seg.s3{background:var(--seg3)}
a:focus-visible{outline:2px solid var(--accent);outline-offset:2px}
"""


def render(run, matches, rec):
    lives = [lv for m in matches for lv in m["lives"]]
    fam = group_stats(lives, lambda l: l["family"])
    mech = group_stats(lives, lambda l: l["mech"])
    setup = group_stats([l for l in lives if l["job"] == "duel"], lambda l: l["setup"])
    sides = [s for s in duel_sides(matches) if s[2] == "elite"]
    sim_h = sum(m["match"]["t"] for m in matches) / 3600
    modes = sorted({m["job"]["mode"] for m in matches})
    maps = sorted({m["match"]["map"] for m in matches})
    sizes = sorted({m["job"]["size"] for m in matches})
    # setups: only the flagged ones (too strong / too weak / skill-sensitive), else the table is 150 rows
    flagged = {k: v for k, v in setup.items() if (v.get("elite") and v["elite"]["n"] >= 5 and flag_win(v["elite"]["win"]))
               or flag_sens(v["sens"]) == "SKILL"}
    parts = [
        '<title>Hardpoint Balance v3</title><meta name="claude:viewport-fit-sides" content="cover">',
        '<link rel="preconnect" href="https://fonts.googleapis.com"><link rel="stylesheet" '
        'href="https://fonts.googleapis.com/css2?family=Black+Ops+One&family=Inter:wght@400;600;700&display=swap">',
        "<style>%s</style><main>" % CSS,
        "<header><h1>HARD<b>POINT</b> BALANCE v3</h1><p>All-bot matches, every match played twice from the same seed: once "
        "with Elite aim, once with a human-like aim calibrated on recorded play. Report only: no stats were changed.</p>"
        '<div class="facts"><span><b>%d</b>matches</span><span><b>%d</b>mech lives</span><span><b>%.1f</b>simulated hours</span>'
        "<span><b>%d</b>setups</span><span><b>%s</b>team sizes</span><span><b>%d</b>maps</span><span>run <b>%s</b></span></div></header>" % (
            len(matches), len(lives), sim_h, len(setup), " / ".join("%dv%d" % (s, s) for s in sizes), len(maps), html.escape(os.path.basename(run))),
        '<nav><a href="#aim">Aim</a><a href="#weapon">Weapon families</a><a href="#mechs">Mechs</a><a href="#setups">Setups</a>'
        '<a href="#family">Family matchups</a><a href="#mech">Mech matchups</a><a href="#modes">Modes</a><a href="#maps">Maps</a>'
        '<a href="#range">Range</a><a href="lives.csv">Raw data (lives.csv)</a></nav>',
        aim_table(matches, rec),
        stat_table("Weapon families", fam, "family", "Every life of a mech carrying that family, both match kinds. Win = the life's "
                   "side won a finished match (Elite runs). skill × = Elite dmg/min ÷ human-like dmg/min. Hits / shot counts every pellet or missile that lands, so spread and salvo weapons go above 1."),
        stat_table("Mechs and their guns", mech, "mech", "Every life of the mech, whatever it carried."),
        stat_table("Setups to look at", flagged, "setup", "Duels only (one setup for a whole side), flagged ones: win interval clear "
                   "of 50% by 5 points (n ≥ 5 lives) or skill × ≥ 1.3."),
        heatmap("Family matchups", sides, lambda s: s.split(":")[1], "Duels, Elite aim: row family's side win rate (%) against the "
                "column family's side. Blank / dot: fewer than 3 finished duels."),
        heatmap("Mech matchups", sides, lambda s: s.split(":")[0], "Duels, Elite aim: row mech's side win rate (%) against the column mech's side."),
        split_table("Modes", lives, lambda l: l["mode"], modes, "Win rate and dmg/min per family by game mode (Elite aim).").replace("<section>", '<section id="modes">'),
        split_table("Maps", lives, lambda l: l.get("map", "?"), maps, "Win rate and dmg/min per family by map (Elite aim).").replace("<section>", '<section id="maps">'),
        bands_table(fam),
        "</main>",
    ]
    return "\n".join(parts)


def write_csv(run, matches):
    keys = ["match", "job", "aim", "mode", "map", "size", "team", "mech", "family", "setup", "won", "died", "alive_s", "dealt",
            "taken", "dpm", "kills", "assists", "shots", "hits", "abil", "beacon_s", "caps", "stall", "lock_s", "lock_opp_s", "band"]
    with open(os.path.join(run, "lives.csv"), "w", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(keys)
        for m in matches:
            for lv in m["lives"]:
                w.writerow([round(lv[k], 2) if isinstance(lv.get(k), float) else ("/".join(map(str, lv[k])) if k == "band" else lv.get(k, ""))
                            for k in keys])


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    run = sys.argv[1]
    rec = recordings(sys.argv[sys.argv.index("--recordings") + 1] if "--recordings" in sys.argv else "")
    matches = load(run)
    if not matches:
        print("no finished matches under %s/raw" % run)
        return 1
    write_csv(run, matches)
    open(os.path.join(run, "report.html"), "w").write(render(run, matches, rec))
    print(os.path.join(run, "report.html"))
    return 0


def _self_test():
    p, lo, hi = wilson(50, 100)
    assert abs(p - 0.5) < 1e-9 and 0.40 < lo < 0.41 and 0.59 < hi < 0.61
    assert flag_win((0.7, 0.6, 0.8)) == "STRONG" and flag_win((0.3, 0.2, 0.4)) == "WEAK" and flag_win((0.5, 0.4, 0.6)) == ""
    assert mean_ci([1.0, 3.0])[0] == 2.0


if __name__ == "__main__":
    _self_test()
    sys.exit(main())
