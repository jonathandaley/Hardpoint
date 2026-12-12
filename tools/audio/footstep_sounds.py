"""T712: footstep stand-ins, synthesized (until the user's own files, handoff s7), 3 variations per weight class:
  audio/sfx/mech/footstep_{light,medium,heavy}_{0,1,2}.wav
A falling thud (light 150 Hz / 60 ms .. heavy 55 Hz / 180 ms) + a metal foot click; heavies get more low end
and a longer rumble tail. Mech.gd picks one at random, nudges its pitch and sets the floor's pitch / level.
Sound from the first sample (no leading silence).
    python3 tools/audio/footstep_sounds.py
"""
import math, os, random, struct, wave

RATE = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "audio", "sfx", "mech")
CLASSES = {  # thud Hz, thud decay s, click level, length s, tail level, scuff level
    # T726 (HUMAN_FOUND: "Footsteps noise is terrible for small mechs."): the light step lost its bright click
    # (a light steps often: a 2 kHz tick every plant grated) -- a soft muffled scuff + a small thud instead
    "light": (120, 0.03, 0.0, 0.14, 0.0, 0.8),
    "medium": (95, 0.06, 0.15, 0.26, 0.15, 0.4),
    "heavy": (55, 0.11, 0.2, 0.50, 0.35, 0.2),
}


def env(t, attack, decay):
    return min(1.0, t / attack) * math.exp(-t / decay)


def step(cls, var):
    f0, dec, click, length, tail, scuff = CLASSES[cls]
    r = random.Random("%s%d" % (cls, var))  # (str seeds are stable; hash() is salted per run)
    f0 *= r.uniform(0.92, 1.08)
    cf = r.uniform(1800, 2600)
    out, ph, lp, sc = [], 0.0, 0.0, 0.0
    for i in range(int(length * RATE)):
        t = i / RATE
        ph += 2 * math.pi * f0 * (1.0 - 0.35 * min(1.0, t / dec)) / RATE
        lp += 0.04 * (r.uniform(-1, 1) - lp)  # low rumble: lowpassed noise
        x = env(t, 0.002, dec) * math.sin(ph)
        x += click * env(t, 0.0008, 0.010) * (math.sin(2 * math.pi * cf * t) + 0.5 * r.uniform(-1, 1))
        x += tail * env(t, 0.01, length * 0.4) * lp * 4.0
        sc += 0.15 * (r.uniform(-1, 1) - sc)  # muffled noise: a pad on dirt, not a ping
        x += scuff * env(t, 0.003, 0.025) * sc * 3.0
        out.append(x)
    return out


def write(path, xs, peak):
    m = max(abs(x) for x in xs) or 1.0
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(32767 * peak * x / m)) for x in xs))


if __name__ == "__main__":
    for cls in CLASSES:
        for v in range(3):
            xs = step(cls, v)
            assert abs(xs[1]) > 0  # sound from the first samples
            write(os.path.join(OUT, "footstep_%s_%d.wav" % (cls, v)), xs, 0.8)
    print("wrote 9 footsteps")
