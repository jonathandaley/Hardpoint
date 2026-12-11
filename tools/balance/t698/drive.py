import subprocess, os
from concurrent.futures import ThreadPoolExecutor
maps = ["Badlands","Caldera","City","Corvette","Factory","Forest","Giza","Glacier","MathTemple","Quarry","Swamp"]
jobs = [(m, f) for m in maps for f in ("fancy", "plain")]
out = "build/t698/logs"; os.makedirs(out, exist_ok=True)
def run(j):
    m, f = j
    p = f"{out}/{m}_{f}.log"
    ud = os.path.abspath(f"build/t698/ud/{m}_{f}")
    with open(p, "w") as fh:
        subprocess.run(["timeout", "600", "xvfb-run", "-a", "-s", "-screen 0 1280x720x24", os.path.expanduser("~/bin/godot"),
                        "--resolution", "1280x720", "--path", ".", "res://tools/balance/t698/run.tscn", "--", "seed=5", "size=5",
                        "max_s=200", "mode=beacons", f"map=res://resources/maps/{m}.tres", "diff=4", f],
                       stdout=fh, stderr=subprocess.STDOUT, env=dict(os.environ, XDG_DATA_HOME=ud))
with ThreadPoolExecutor(4) as ex:
    list(ex.map(run, jobs))
print("done")
