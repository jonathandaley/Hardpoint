"""T682: RIME's loop -- a breathy hiss (user 2026-12-10: "a breathy sound instead of copying the laser").
White noise through a gentle band (high-pass ~600 Hz, low-pass ~5 kHz, one-pole each), a slow breath swell, the
loop's ends cross-faded so it repeats without a click. Writes a WAV, then oggenc -> audio/sfx/weapons/rime_loop.ogg.
    python3 tools/audio/rime_hiss.py   (needs oggenc)
"""
import math, random, struct, subprocess, wave, os

RATE, SECS, XF = 22050, 2.0, 0.25
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "audio", "sfx", "weapons", "rime_loop")


def hiss(n, seed=682):
    r = random.Random(seed)
    a_lp = 1.0 - math.exp(-2 * math.pi * 5000 / RATE)
    a_hp = math.exp(-2 * math.pi * 600 / RATE)
    lp = hp = prev = 0.0
    out = []
    for i in range(n):
        x = r.uniform(-1, 1)
        lp += a_lp * (x - lp)
        hp = a_hp * (hp + lp - prev)
        prev = lp
        t = i / RATE
        swell = 0.75 + 0.25 * math.sin(2 * math.pi * t / SECS)  # one breath per loop: seamless
        out.append(hp * swell)
    return out


def main():
    n, xf = int(RATE * SECS), int(RATE * XF)
    s = hiss(n + xf)
    for i in range(xf):  # the tail fades into the head
        k = i / xf
        s[i] = s[i] * k + s[n + i] * (1 - k)
    s = s[:n]
    peak = max(abs(v) for v in s) or 1.0
    with wave.open(OUT + ".wav", "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(v / peak * 0.5 * 32767)) for v in s))
    subprocess.run(["oggenc", "-Q", "-q", "3", "-o", OUT + ".ogg", OUT + ".wav"], check=True)
    os.remove(OUT + ".wav")


if __name__ == "__main__":
    assert len(hiss(100)) == 100 and max(abs(v) for v in hiss(2000)) > 0.0  # self-check
    main()
