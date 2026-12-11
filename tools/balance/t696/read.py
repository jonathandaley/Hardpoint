import json, glob, re, collections
rows = collections.defaultdict(lambda: {"held": collections.defaultdict(lambda: [0,0,0]), "why": collections.defaultdict(collections.Counter), "n": 0})
for f in sorted(glob.glob("build/t696/logs/*.log")):
    m = re.search(r"logs/(\w+)_d(\d)_s\d+\.log", f); key = (m.group(1), int(m.group(2)))
    line = [l for l in open(f, errors="replace") if l.startswith("[t696] ")]
    if not line:
        print("NO DATA", f); continue
    d = json.loads(line[-1][7:]); r = rows[key]; r["n"] += 1
    for b, h in d["held"].items():
        for i in range(3): r["held"][b][i] += h[i]
    for b, w in d["why"].items():
        r["why"][b].update(w)
for (mp, df), r in sorted(rows.items()):
    print(f"== {mp} {'Elite' if df == 4 else 'Medium'} ({r['n']} runs)")
    for b, h in sorted(r["held"].items()):
        t = sum(h) or 1
        w = r["why"][b]; tot = sum(w.values()) or 1
        print(f"  {b:>10}  neutral {100*h[2]//t:3d}%  t0 {100*h[0]//t:3d}% t1 {100*h[1]//t:3d}%  near(bot-s) {tot:5d}: " +
              ", ".join(f"{k} {100*v//tot}%" for k, v in w.most_common()))
