"""T712: footstep stand-ins, synthesized (until the user's own files, handoff s7), 3 variations per weight class:
  audio/sfx/mech/footstep_{light,medium,heavy}_{0,1,2}.wav
A falling thud (light 150 Hz / 60 ms .. heavy 55 Hz / 180 ms) + a metal foot click; heavies get more low end
and a longer rumble tail. Mech.gd picks one at random, nudges its pitch and sets the floor's pitch / level.
Sound from the first sample (no leading silence).
T747: + a quiet surface layer per floor family (step_<family>_{0,1}.wav: metal ring, grit, dirt crumble, soft
sand / snow hush, ice tick, mud squelch, water splash) that Mech.gd plays under the thud, and a servo whir (servo_whir_{0,1}.wav)
for the leg lift.
    python3 tools/audio/footstep_sounds.py [out_dir]
"""
import math, os, random, struct, sys, wave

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


def bp_noise(r, n, lo, hi):  # crude band: one-pole highpass(lo) of a two-pole lowpass(hi)
    k_lp, k_hp = 1 - math.exp(-2 * math.pi * hi / RATE), math.exp(-2 * math.pi * lo / RATE)
    out, l1, lp, px, hp = [], 0.0, 0.0, 0.0, 0.0
    for _ in range(n):
        l1 += k_lp * (r.uniform(-1, 1) - l1)
        lp += k_lp * (l1 - lp)
        hp = k_hp * (hp + lp - px)
        px = lp
        out.append(hp)
    return out


def grains(r, n, count, spread, decay, lo, hi):  # sparse little clicks: gravel, crunch, cracks
    noise = bp_noise(r, n, lo, hi)
    out = [0.0] * n
    for c in range(count):
        at, g = (0 if c == 0 else int(r.uniform(0, spread) * RATE)), r.uniform(0.4, 1.0)  # the first on the plant
        for i in range(at, min(n, at + int(decay * 6 * RATE))):
            u = (i - at) / RATE
            out[i] += g * min(1.0, u / 0.0007) * math.exp(-u / decay) * noise[i]
    return out


# T747 (user: "more dependent on floor material, but still subtle"): one texture per floor family, played
# under the thud at a fixed lower level (Mech.FLOOR_STEP). Length s each.
def surface(fam, var):
    r = random.Random("surf%s%d" % (fam, var))
    # T776 (user 2026-12-16: "Floor-specifics are ok, increase the variation."): LAYER_TAKES takes per family, each
    # drawn wider (partials, decays, grain counts, bands)
    if fam == "metal":  # a dull clank: inharmonic partials, short ring
        n = int(0.22 * RATE)
        base = r.uniform(480, 700)
        fs = [base, base * r.uniform(2.3, 2.7), base * r.uniform(4.0, 4.8)]
        amps = (1.0, r.uniform(0.35, 0.8), r.uniform(0.15, 0.45))
        dec = r.uniform(0.035, 0.07)
        return [sum(a * math.sin(2 * math.pi * f * i / RATE) for f, a in zip(fs, amps)) * env(i / RATE, 0.001, dec)
                for i in range(n)]
    if fam == "grit":  # concrete / rock: a few hard gravel ticks
        return grains(r, int(0.12 * RATE), r.randint(5, 14), r.uniform(0.03, 0.08), r.uniform(0.003, 0.006),
                      r.uniform(700, 1200), r.uniform(2800, 4200))
    if fam == "dirt":  # a soft low crumble
        n = int(0.16 * RATE)
        return [a + b for a, b in zip(grains(r, n, r.randint(8, 18), r.uniform(0.05, 0.11), 0.008, r.uniform(150, 300), r.uniform(1100, 1900)),
                                      [0.3 * x * env(i / RATE, 0.004, 0.04) for i, x in enumerate(bp_noise(r, n, 150, 800))])]
    if fam == "soft":  # sand / snow: a hush with a slow attack and a fine crunch
        n = int(0.24 * RATE)
        hush = [x * env(i / RATE, 0.03, 0.07) for i, x in enumerate(bp_noise(r, n, r.uniform(500, 900), r.uniform(2200, 3200)))]
        return [a + r.uniform(0.25, 0.6) * b for a, b in zip(hush, grains(r, n, r.randint(15, 35), 0.12, 0.002, 1500, 4000))]
    if fam == "ice":  # a bright tick and a small crack
        n = int(0.18 * RATE)
        tf, td = r.uniform(2100, 3300), r.uniform(0.008, 0.018)
        tick = [0.6 * math.sin(2 * math.pi * tf * i / RATE) * env(i / RATE, 0.0005, td) for i in range(n)]
        return [a + b for a, b in zip(tick, grains(r, n, r.randint(3, 8), 0.1, 0.006, 1200, 3500))]
    if fam == "wet":  # T779 (user: wet "is transient and not squelchy"): mud sucking at the foot -- a soft splat, a
        # resonant gurgle sweeping up as the foot pulls free, a few bubbles popping
        n = int(r.uniform(0.34, 0.42) * RATE)
        f0, f1, rise = r.uniform(180, 260), r.uniform(600, 900), r.uniform(0.18, 0.26)
        src = bp_noise(r, n, 80, 2500)
        out, low, band, gur = [], 0.0, 0.0, 0.0
        for i in range(n):
            t = i / RATE
            fc = f0 * (f1 / f0) ** min(1.0, t / rise)
            f = 2 * math.sin(math.pi * fc / RATE)
            high = src[i] - low - 0.18 * band  # Chamberlin state-variable filter, Q ~5.5
            band += f * high
            low += f * band
            gur += 0.02 * (r.uniform(-1, 1) - gur)  # a slow wobble in the suck
            suck = math.sin(math.pi * min(1.0, t / (rise + 0.06))) if t < rise + 0.06 else 0.0
            splat = env(t, 0.004, 0.03) * src[i] * 0.6
            out.append(0.35 * band * suck * (0.6 + 6.0 * abs(gur)) + splat)
        for _ in range(r.randint(2, 5)):  # bubbles: a short upward chirp each
            at, bf = int(r.uniform(0.06, rise + 0.08) * RATE), r.uniform(350, 900)
            ph = 0.0
            for i in range(at, min(n, at + int(0.05 * RATE))):
                u = (i - at) / RATE
                ph += 2 * math.pi * bf * (1.0 + 12.0 * u) / RATE
                out[i] += r.uniform(0.15, 0.35) * math.sin(ph) * env(u, 0.001, 0.012)
        return out
    if fam == "splash":  # T812 (user: "Muddy ground sound is great, make the actual water more splashy"): the foot slaps
        # the surface, a sheet of spray goes up and falls back, drops plink down after it -- no suck, unlike the mud
        n = int(r.uniform(0.6, 0.72) * RATE)
        slap, spray = bp_noise(r, n, 250, 2600), bp_noise(r, n, r.uniform(1300, 1900), r.uniform(6000, 8000))
        up = r.uniform(0.05, 0.08)
        out, wob = [], 0.0
        for i in range(n):
            t = i / RATE
            wob += 0.01 * (r.uniform(-1, 1) - wob)  # the spray breaks up as it falls
            out.append(0.9 * slap[i] * env(t, 0.003, 0.035) + 1.1 * spray[i] * env(t, up, 0.13) * (0.7 + 5.0 * abs(wob)))
        for _ in range(r.randint(7, 13)):  # drops: a short chirp up each, smaller (higher) and quieter later on
            t0 = r.uniform(0.1, 0.52)
            at, bf, g = int(t0 * RATE), r.uniform(700, 1300) * (1.0 + t0), r.uniform(0.1, 0.28) * (1.1 - t0)
            ph = 0.0
            for i in range(at, min(n, at + int(0.045 * RATE))):
                u = (i - at) / RATE
                ph += 2 * math.pi * bf * (1.0 + 14.0 * u) / RATE
                out[i] += g * math.sin(ph) * env(u, 0.001, 0.010)
        k = int(0.06 * RATE)
        return [x * min(1.0, (n - i) / k) for i, x in enumerate(out)]
    raise ValueError(fam)


SURFACES = ("metal", "grit", "dirt", "soft", "ice", "wet", "splash")
LAYER_TAKES = 5  # T776 (was 2); Mech.STEP_LAYER_TAKES


# T776 (user 2026-12-16: "Servos are not [good]"; was T747's geared motor whine): a hydraulic actuator on each leg
# lift -- a short valve hiss swelling and closing, a soft low knock as the ram tops out. Mech.gd pitches it per weight
# class (lights higher) and keeps it well under the steps.
def servo(var):
    r = random.Random("hydraulic%d" % var)
    n = int(0.3 * RATE)
    hiss = bp_noise(r, n, r.uniform(700, 1000), r.uniform(2600, 3600))
    end, kf = r.uniform(0.17, 0.22), r.uniform(130, 170)
    out = []
    for i in range(n):
        t = i / RATE
        sw = math.sin(math.pi * min(1.0, t / end)) if t < end else 0.0  # the valve opening and closing
        x = 0.8 * hiss[i] * sw
        u = t - end  # the knock
        if u >= 0:
            x += 0.5 * math.sin(2 * math.pi * kf * u) * math.exp(-u / 0.025) * min(1.0, u / 0.001)
        out.append(x)
    return out


def write(path, xs, peak):
    m = max(abs(x) for x in xs) or 1.0
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(32767 * peak * x / m)) for x in xs))


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else OUT
    for cls in CLASSES:
        for v in range(3):
            xs = step(cls, v)
            assert abs(xs[1]) > 0  # sound from the first samples
            write(os.path.join(out, "footstep_%s_%d.wav" % (cls, v)), xs, 0.8)
    for v in range(LAYER_TAKES):
        for fam in SURFACES:
            xs = surface(fam, v)
            assert max(abs(x) for x in xs[:int(0.01 * RATE)]) > 0  # no leading silence
            write(os.path.join(out, "step_%s_%d.wav" % (fam, v)), xs, 0.7)
    for v in range(2):
        write(os.path.join(out, "servo_whir_%d.wav" % v), servo(v), 0.7)
    print("wrote 9 footsteps, %d surface layers, 2 servo whirs" % (LAYER_TAKES * len(SURFACES)))
