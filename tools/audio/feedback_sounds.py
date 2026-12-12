"""T717: a short feedback sound, synthesized (a stand-in until the user's own sound files, handoff s7).
  (T727: the hit tick is gone -- the user found it annoying; a hit plays the impact thump.)
  reload_done.wav -- 140 ms clunk: a low thud (95 Hz, falling) under a metallic click-lock (two
                     inharmonic partials, 2.1 / 3.4 kHz) 25 ms later.
Both start at once (no leading silence: a late sound feels laggy).
    python3 tools/audio/feedback_sounds.py
"""
import math, random, struct, wave, os

RATE = 22050
ROOT = os.path.join(os.path.dirname(__file__), "..", "..", "audio", "sfx")


def write(path, xs, peak):
    m = max(abs(x) for x in xs) or 1.0
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(32767 * peak * x / m)) for x in xs))


def env(t, attack, decay):
    return min(1.0, t / attack) * math.exp(-t / decay)


def clunk():
    r = random.Random(7171)
    n = int(0.140 * RATE)
    out = []
    ph = 0.0
    for i in range(n):
        t = i / RATE
        ph += 2 * math.pi * (95 - 40 * t / 0.14) / RATE
        thud = env(t, 0.003, 0.035) * (math.sin(ph) + 0.15 * r.uniform(-1, 1))
        tc = t - 0.025
        click = 0.0 if tc < 0 else env(tc, 0.001, 0.012) * (math.sin(2 * math.pi * 2100 * tc) + 0.6 * math.sin(2 * math.pi * 3400 * tc))
        out.append(thud + 0.55 * click)
    return out


if __name__ == "__main__":
    c = clunk()
    assert abs(c[1]) > 0  # sound from the first samples
    write(os.path.join(ROOT, "mech", "reload_done.wav"), c, 0.8)
    print("wrote reload_done.wav (%d ms)" % (len(c) * 1000 // RATE))
