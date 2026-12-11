import subprocess, os, sys, itertools
from concurrent.futures import ThreadPoolExecutor
maps = ["Badlands","Caldera","City","Corvette","Factory","Forest","Giza","Glacier","MathTemple","Quarry","Swamp"]
jobs = [(m, d, s) for m in maps for d in (4, 2) for s in (11, 12)]
out = "build/t696/logs"; os.makedirs(out, exist_ok=True)
def run(j):
    m, d, s = j
    f = f"{out}/{m}_d{d}_s{s}.log"
    if os.path.exists(f) and "[t696]" in open(f).read():
        return
    ud = os.path.abspath(f"build/t696/ud/{m}_{d}_{s}")
    env = dict(os.environ, XDG_DATA_HOME=ud)
    with open(f, "w") as fh:
        subprocess.run(["timeout", "900", os.path.expanduser("~/bin/godot"), "--headless", "--path", ".", "res://tools/balance/t696/run.tscn",
                        "--", f"seed={s}", "size=5", "max_s=240", "mode=beacons", f"map=res://resources/maps/{m}.tres", f"diff={d}"],
                       stdout=fh, stderr=subprocess.STDOUT, env=env)
with ThreadPoolExecutor(8) as ex:
    list(ex.map(run, jobs))
print("done", len(jobs))
