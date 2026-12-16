"""T776 (user 2026-12-16, after the listen list: "Most of the ability sounds don't make any sense ... everything else
redone from scratch" -- Heron's activation, Pegasus and the death / eject rocket stay, ability_sounds.py; "Eiger is
especially bad"): ability sounds synthesized to match what each ability does. Standard library only; mono 44.1 kHz,
sound from the first sample, loops with a crossfaded seam, every sound at the same RMS (norm).
  dash          Swift: a thruster whoosh swelling in and rushing past (T779: no sharp start)
  charge_start  Taurus: a metal clank, the engine revving up, the ignition roar
  charge_loop   Taurus: the engine held at full, a throb in it
  cloak_on/off  Cesh: barely there -- a paper towel folded in half / unfolded (T779)
  anchor_lock   Denali: pistons squatting (T780): a pneumatic hiss falling as the legs compress, a dull chunk at the bottom
  anchor_release  Denali: pistons extending: the hiss rising, a lighter knock as they top out
  anchor_loop   Denali: a low hum held while anchored (T780)
  repair_loop   Heron: a soft electric hum with sparkles (under the kept repair_on)
  aval_windup   Kanchenjunga: a wind gust swirling up
  wall_raise    Eiger: a hydraulic ram shoving a steel slab up through the ground, a dead chunk as it locks (T779: no ring)
  wall_sink     Eiger: the slab grinding back down, a thunk
    python3 tools/audio/ability_synth.py
"""
import math, os, random, struct, wave

RATE = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "audio", "sfx", "abilities")
TAU = 2 * math.pi


def N(s):
    return int(s * RATE)


def noise(r, n):
    return [r.uniform(-1, 1) for _ in range(n)]


def biquad(xs, kind, f, q=0.7):  # RBJ cookbook; f a number or a per-sample list (a sweep)
    out, x1, x2, y1, y2 = [], 0.0, 0.0, 0.0, 0.0
    fs = f if isinstance(f, list) else None
    c = None
    for i, x in enumerate(xs):
        if fs is not None or c is None:
            w = TAU * min(fs[i] if fs is not None else f, RATE * 0.45) / RATE
            a = math.sin(w) / (2 * q)
            cw = math.cos(w)
            if kind == "lp":
                b0, b1, b2 = (1 - cw) / 2, 1 - cw, (1 - cw) / 2
            elif kind == "hp":
                b0, b1, b2 = (1 + cw) / 2, -(1 + cw), (1 + cw) / 2
            else:  # band (0 dB peak)
                b0, b1, b2 = a, 0.0, -a
            a0, a1, a2 = 1 + a, -2 * cw, 1 - a
            c = (b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)
        y = c[0] * x + c[1] * x1 + c[2] * x2 - c[3] * y1 - c[4] * y2
        x2, x1, y2, y1 = x1, x, y1, y
        out.append(y)
    return out


def env(n, attack, decay, hold=0.0):
    return [min(1.0, (i / RATE) / max(attack, 1e-4)) * (1.0 if i / RATE < attack + hold else
            math.exp(-(i / RATE - attack - hold) / decay)) for i in range(n)]


def sweep(n, a, b, curve=1.0):  # a -> b over n samples, exponential (curve shapes the timing)
    return [a * (b / a) ** ((i / max(n - 1, 1)) ** curve) for i in range(n)]


def osc(freqs, harm=(1.0,)):  # additive: amplitudes of harmonics 1, 2, 3 ...
    out, ph = [], 0.0
    for f in freqs:
        ph += TAU * f / RATE
        out.append(sum(a * math.sin((k + 1) * ph) for k, a in enumerate(harm) if a))
    return out


def ring(n, partials, decay, r=None):  # struck metal: inharmonic partials, the high ones dying first
    out = [0.0] * n
    for f, a in partials:
        d = decay * (300.0 / f) ** 0.4
        ph = r.uniform(0, TAU) if r else 0.0
        for i in range(n):
            t = i / RATE
            out[i] += a * math.sin(TAU * f * t + ph) * math.exp(-t / d) * min(1.0, t / 0.0005)
    return out


def thud(n, f0, f1, decay):
    return [x * e for x, e in zip(osc(sweep(n, f0, f1, 0.5)), env(n, 0.001, decay))]


def grains(r, n, count, spread, decay, lo, hi, start=0.0):  # sparse cracks: gravel, rock, ice
    band = biquad(biquad(noise(r, n), "hp", lo), "lp", hi)
    out = [0.0] * n
    for c in range(count):
        at = int((start + r.uniform(0, spread)) * RATE)
        g = r.uniform(0.3, 1.0)
        for i in range(at, min(n, at + int(decay * 6 * RATE))):
            u = (i - at) / RATE
            out[i] += g * min(1.0, u / 0.0005) * math.exp(-u / decay) * band[i]
    return out


def mul(a, b):
    return [x * y for x, y in zip(a, b)]


def at(n, *parts):  # (samples, gain, offset s) summed into n samples
    out = [0.0] * n
    for s, g, off in parts:
        o = N(off)
        for i, x in enumerate(s):
            if o + i < n:
                out[o + i] += g * x
    return out


def fade(s, fin=0.003, fout=0.05):
    n, a, b = len(s), N(fin), N(fout)
    return [x * min(1.0, i / max(a, 1)) * min(1.0, (n - i) / max(b, 1)) for i, x in enumerate(s)]


def seam(s, xf=0.4):  # loop: the tail crossfades (equal power) into the head, then is dropped
    k = N(xf)
    body = s[:-k]
    for i in range(k):
        u = i / k
        body[i] = body[i] * math.sin(u * math.pi / 2) + s[len(s) - k + i] * math.cos(u * math.pi / 2)
    return body


def norm(s, rms_db=-17.0, peak=0.89):
    rms = math.sqrt(sum(x * x for x in s) / len(s)) or 1.0
    g = min(10 ** (rms_db / 20) / rms, peak / (max(abs(x) for x in s) or 1.0))
    return [x * g for x in s]


def dash():  # T779 (user: "starts a little too sharply, make it more of a whoosh"): a swell, a pass, a fade
    r = random.Random("dash")
    n = N(0.6)
    swell = [math.sin(0.5 * math.pi * min(1.0, (i / RATE) / 0.14)) ** 2 * (1.0 if i / RATE < 0.14 else
             math.exp(-(i / RATE - 0.14) / 0.16)) for i in range(n)]
    swell = [0.03 + 0.97 * x for x in swell]
    whoosh = mul(biquad(noise(r, n), "bp", [900 * (1 + 1.8 * x) for x in swell], 1.2), swell)
    air = mul(biquad(noise(r, n), "lp", 700), swell)
    return fade(at(n, (whoosh, 1.0, 0.0), (air, 0.35, 0.0)), 0.001, 0.12)


def _engine(n, freqs, r, throb=0.0, throb_hz=7.0):
    tone = osc(freqs, (0.5, 0.8, 0.9, 0.7, 0.6, 0.45, 0.35, 0.25, 0.2, 0.12))
    if throb:
        tone = [x * (1 - throb + throb * (0.5 + 0.5 * math.sin(TAU * throb_hz * i / RATE))) for i, x in enumerate(tone)]
    tone = biquad(biquad(tone, "lp", 2200), "hp", 140)
    roar = biquad(biquad(noise(r, n), "lp", 2000), "hp", 300)
    return [a + 0.5 * b for a, b in zip(tone, roar)]


def charge_start():
    r = random.Random("charge")
    n = N(0.75)
    rev = mul(_engine(n, sweep(n, 42, 110, 0.7), r), [min(1.0, (i / RATE) / 0.25) for i in range(n)])
    ignite = mul(biquad(noise(r, n), "bp", sweep(n, 400, 1800), 1.0), env(n, 0.15, 0.25))
    clank = ring(N(0.4), [(190, 1.0), (447, 0.6), (980, 0.35), (1650, 0.2)], 0.12, r)
    return fade(at(n, (rev, 0.8, 0.0), (ignite, 0.5, 0.1), (clank, 0.7, 0.0)), 0.001, 0.06)


def charge_loop():
    r = random.Random("charge_loop")
    n = N(2.4)
    return seam(_engine(n, [110.0] * n, r, 0.18), 0.4)


def _crinkle(r, n, count, at0, spread):  # a few soft paper creaks: low band, slow little attacks (T786: dense fast
    # cracks read as a rip)
    return grains(r, n, count, spread, 0.007, 900, 3000, at0)


def _swish(r, n, f0, f1, attack, decay):  # paper sliding on paper: a soft band of air
    return mul(biquad(noise(r, n), "bp", sweep(n, f0, f1), 0.9), env(n, attack, decay))


def _press(r, n, attack, decay):  # the fold pressed flat: a muffled pat
    return mul(biquad(biquad(noise(r, n), "hp", 150), "lp", 900), env(n, attack, decay))


## T779 (user: "Cloak sounds should be very subtle. Like folding a paper towel in half."); T786 ("Cesh sounds like a rip
## instead of a fold"): a slow soft swish, a couple of creaks, a muffled pat as it lies flat. Kept quiet by the mix.
def cloak_on():
    r = random.Random("cloak_on")
    n = N(0.5)
    return fade(at(n, (_swish(r, N(0.35), 900, 1500, 0.1, 0.09), 1.0, 0.0), (_crinkle(r, n, 5, 0.05, 0.2), 0.35, 0.0),
                   (_press(r, N(0.15), 0.006, 0.035), 0.8, 0.28)), 0.01, 0.06)


def cloak_off():  # unfolding: a lighter swish opening out, a couple of creaks, no pat
    r = random.Random("cloak_off")
    n = N(0.45)
    return fade(at(n, (_swish(r, N(0.4), 1100, 1900, 0.08, 0.12), 1.0, 0.0), (_crinkle(r, n, 4, 0.03, 0.25), 0.35, 0.0)),
                0.01, 0.06)


def _hiss(r, n, lo, hi, attack, decay):
    return mul(biquad(biquad(noise(r, n), "hp", lo), "lp", hi), env(n, attack, decay))


def _chunk(r, n, f, decay):  # T779: a dead, damped knock -- a thud and a burst of low-mid noise, no ringing partials
    burst = mul(biquad(biquad(noise(r, n), "lp", f * 6), "hp", f * 0.8), env(n, 0.0008, decay * 0.6))
    return at(n, (thud(n, f, f * 0.7, decay * 0.6), 0.3, 0.0), (burst, 1.3, 0.0), (grains(r, n, 8, 0.04, 0.004, 500, 3000), 0.4, 0.0))


def _piston(r, n, f0, f1, curve):  # pneumatic: a hiss band sliding f0 -> f1, a little valve flutter
    band = biquad(noise(r, n), "bp", sweep(n, f0, f1, curve), 2.0)
    return [x * (0.85 + 0.15 * math.sin(TAU * 31 * i / RATE)) for i, x in enumerate(band)]


def anchor_lock():  # T780: "a piston squat" -- the legs compress (falling hiss), bottom out with a chunk
    r = random.Random("anchor_lock")
    n = N(0.8)
    down = N(0.4)
    hiss = mul(_piston(r, down, 2600, 700, 0.8), [min(1.0, (i / RATE) / 0.03) * (1 - 0.5 * i / down) for i in range(down)])
    body = mul(_engine(down, sweep(down, 70, 45), r), env(down, 0.03, 0.2))
    return fade(at(n, (hiss, 0.9, 0.0), (body, 0.15, 0.0), (_chunk(r, N(0.4), 110, 0.09), 1.0, 0.36)), 0.002, 0.12)


def anchor_release():  # "unsquat": the pistons extend (rising hiss), a lighter knock as they top out
    r = random.Random("anchor_release")
    n = N(0.7)
    up = N(0.38)
    hiss = mul(_piston(r, up, 800, 2400, 1.2), [min(1.0, (i / RATE) / 0.05) * (0.6 + 0.4 * i / up) for i in range(up)])
    body = mul(_engine(up, sweep(up, 45, 75), r), env(up, 0.05, 0.2))
    return fade(at(n, (hiss, 0.9, 0.0), (body, 0.3, 0.0), (_chunk(r, N(0.3), 130, 0.05), 0.6, 0.36)), 0.002, 0.12)


def anchor_loop():  # T780 ("an ongoing low hum"): the planted frame humming -- a 55 Hz drone carried by its harmonics
    r = random.Random("anchor_loop")
    n = N(2.4)
    hum = osc([55.0] * n, (0.15, 0.6, 0.8, 0.6, 0.45, 0.3, 0.15))
    hum = [x * (0.85 + 0.15 * math.sin(TAU * 0.8333 * i / RATE)) for i, x in enumerate(hum)]  # a slow breath (2 per loop)
    air = biquad(biquad(noise(r, n), "lp", 500), "hp", 120)
    return seam([a + 0.25 * b for a, b in zip(hum, air)], 0.4)


def repair_loop():
    r = random.Random("repair_loop")
    n = N(2.4)
    hum = osc([220.0] * n, (0.6, 0.5, 0.4, 0.3, 0.25, 0.15))
    hum = [x * (0.8 + 0.2 * math.sin(TAU * 1.25 * i / RATE)) for i, x in enumerate(hum)]  # a slow beat
    sparks = [0.0] * n
    for _ in range(22):
        o, f = N(r.uniform(0, 2.3)), r.uniform(2800, 5200)
        for i in range(o, min(n, o + N(0.06))):
            u = (i - o) / RATE
            sparks[i] += r.uniform(0.3, 1.0) * math.sin(TAU * f * u) * math.exp(-u / 0.012)
    return seam([0.5 * a + 0.4 * b for a, b in zip(hum, sparks)], 0.4)


def _gust(r, n, f0, f1, peak_at, q=3.0):
    band = biquad(noise(r, n), "bp", sweep(n, f0, f1, 0.7), q)
    return mul(band, [0.2 + 0.8 * math.sin(math.pi * min(1.0, (i / n) / (2 * peak_at))) if i / n < peak_at else
                      math.exp(-(i / n - peak_at) * 4.0) for i in range(n)])


def aval_windup():
    r = random.Random("aval_windup")
    n = N(1.1)
    return fade(at(n, (_gust(r, n, 300, 1600, 0.45, 2.0), 1.0, 0.0), (_gust(r, n, 900, 2600, 0.5, 9.0), 0.35, 0.0)), 0.02, 0.15)


## T776 (user: "Avalanche impact sound should be more hissy (snowstorm) but also keep the rumble."): the snow blast laid
## over the kept impact (ability_sounds.py mixes it in): a broad hiss with a slow tail, fine snow crunch, a rumble.
def snow_blast():
    r = random.Random("snow_blast")
    n = N(1.5)
    hiss = mul(biquad(biquad(noise(r, n), "hp", 1400), "lp", 8000), env(n, 0.012, 0.45))
    gust = _gust(r, n, 2200, 700, 0.15, 1.5)
    rumble = mul(biquad(noise(r, n), "lp", 110), env(n, 0.01, 0.5))
    return at(n, (hiss, 1.0, 0.0), (gust, 0.6, 0.0), (grains(r, n, 40, 0.5, 0.004, 2000, 7000), 0.5, 0.0), (rumble, 1.6, 0.0))


def _grind(r, n, f0, f1):  # steel on steel and rock: a scraping band, a low grind, rock cracks
    scrape = biquad(noise(r, n), "bp", sweep(n, f0, f1), 4.0)
    low = biquad(noise(r, n), "lp", 260)
    rough = [0.7 + 0.3 * math.sin(TAU * 23 * i / RATE + 2 * math.sin(TAU * 5 * i / RATE)) for i in range(n)]
    return [(1.2 * a + 0.5 * b) * c for a, b, c in zip(scrape, low, rough)]


def wall_raise():
    r = random.Random("wall_raise")
    n = N(1.2)
    up = N(0.75)
    grind = mul(_grind(r, up, 180, 520), [min(1.0, (i / RATE) / 0.08) for i in range(up)])
    ram = mul(_engine(up, sweep(up, 55, 85), r), [0.5] * up)
    return fade(at(n, (grind, 0.9, 0.0), (ram, 0.6, 0.0), (grains(r, up, 18, 0.7, 0.005, 400, 3000), 0.5, 0.0),
                    (_chunk(r, N(0.45), 95, 0.11), 1.2, 0.72)), 0.004, 0.12)


def wall_sink():
    r = random.Random("wall_sink")
    n = N(1.1)
    down = N(0.85)
    grind = mul(_grind(r, down, 480, 160), [min(1.0, (i / RATE) / 0.05) * (1 - 0.6 * i / down) for i in range(down)])
    return fade(at(n, (grind, 1.0, 0.0), (grains(r, down, 12, 0.8, 0.006, 300, 2400), 0.5, 0.0),
                    (_chunk(r, N(0.3), 120, 0.08), 0.5, 0.82)), 0.004, 0.12)


SOUNDS = {"dash": dash, "charge_start": charge_start, "charge_loop": charge_loop, "cloak_on": cloak_on,
          "cloak_off": cloak_off, "anchor_lock": anchor_lock, "anchor_release": anchor_release, "anchor_loop": anchor_loop,
          "repair_loop": repair_loop, "aval_windup": aval_windup, "wall_raise": wall_raise, "wall_sink": wall_sink}


def save(path, s):
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", max(-32767, min(32767, int(32767 * x)))) for x in s))


if __name__ == "__main__":
    for name, fn in SOUNDS.items():
        s = norm(fn())
        assert max(abs(x) for x in s[:N(0.01)]) > 0.001, name  # sound from the first samples
        save(os.path.join(OUT, name + ".wav"), s)
        print("%-15s %.2f s" % (name, len(s) / RATE))
