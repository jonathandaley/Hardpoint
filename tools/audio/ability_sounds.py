"""T713 / T716: ability and death / eject sounds, cut from the Kenney Sci-fi Sounds pack (CC0,
kenney.nl -- the user's copy in audio/import/Audio, git-ignored) into audio/sfx/abilities/*.wav (the death
and eject beats too).
Stand-ins for the user to judge by ear (they replace any file they don't like). Standard library
+ oggdec only. Sound starts at the first sample (no leading silence); loops get a crossfaded seam.
    python3 tools/audio/ability_sounds.py
"""
import math, os, struct, subprocess, tempfile, wave

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
SRC = os.path.join(ROOT, "audio", "import", "Audio")
OUT = os.path.join(ROOT, "audio", "sfx", "abilities")
RATE = 44100


def load(name):
    with tempfile.TemporaryDirectory() as d:
        wav = os.path.join(d, "x.wav")
        subprocess.run(["oggdec", "-Q", "-o", wav, os.path.join(SRC, name + ".ogg")], check=True)
        with wave.open(wav) as w:
            ch, sw, rate, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
            raw = w.readframes(n)
    assert sw == 2 and rate == RATE, (name, sw, rate)
    v = struct.unpack("<%dh" % (n * ch), raw)
    return [sum(v[i * ch:(i + 1) * ch]) / (ch * 32768.0) for i in range(n)]


def cut(s, t0, t1):
    return s[int(t0 * RATE):int(t1 * RATE)]


def fade(s, fin=0.005, fout=0.05):
    n, a, b = len(s), int(fin * RATE), int(fout * RATE)
    return [x * min(1.0, i / max(a, 1)) * min(1.0, (n - i) / max(b, 1)) for i, x in enumerate(s)]


def trim_lead(s, thr=0.01):
    for i, x in enumerate(s):
        if abs(x) > thr:
            return s[i:]
    return s


def pitch(s, k):  # resample: k > 1 = higher and shorter
    n = int(len(s) / k)
    out = []
    for i in range(n):
        p = i * k
        j = int(p)
        f = p - j
        out.append(s[j] * (1 - f) + (s[j + 1] if j + 1 < len(s) else 0.0) * f)
    return out


def mix(*parts):  # (samples, gain, offset s)
    n = max(len(s) + int(o * RATE) for s, g, o in parts)
    out = [0.0] * n
    for s, g, o in parts:
        o = int(o * RATE)
        for i, x in enumerate(s):
            out[o + i] += x * g
    return out


def norm(s, rms_db=-17.0, peak=0.89):  # even loudness (RMS), capped at the peak
    m = max(abs(x) for x in s) or 1.0
    r = math.sqrt(sum(x * x for x in s) / len(s)) or 1e-9
    g = min(10 ** (rms_db / 20) / r, peak / m)
    return [x * g for x in s]


def highpass(s, hz):  # one-pole: small speakers lose the lows anyway; keeps the thumps audible
    a = math.exp(-2 * math.pi * hz / RATE)
    out, px, py = [], 0.0, 0.0
    for x in s:
        py = a * (py + x - px)
        px = x
        out.append(py)
    return out


def seam(s, xf=0.5):  # loop: the last xf s fade out over the first (equal power), then are dropped
    n, L = int(xf * RATE), len(s)
    out = list(s[:L - n])
    for i in range(n):
        t = i / n
        out[i] = s[i] * math.sin(t * math.pi / 2) + s[L - n + i] * math.cos(t * math.pi / 2)
    return out  # out[-1] = s[L-n-1] runs on into out[0] = s[L-n]


def save(name, s):
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1.0, min(1.0, x)) * 32767)) for x in s))


def build():
    thr1, thr3, thr4 = load("thrusterFire_001"), load("thrusterFire_003"), load("thrusterFire_004")
    out = {}
    # SWIFT dash: a short bright thruster burst
    out["dash"] = norm(fade(highpass(pitch(cut(thr4, 1.3, 1.9), 1.6), 300), 0.004, 0.12))
    # TAURUS charge: a thruster kick into a low engine loop (while charging)
    out["charge_start"] = norm(fade(highpass(cut(thr1, 1.2, 1.9), 120), 0.004, 0.25))
    out["charge_loop"] = norm(seam(cut(load("spaceEngineLow_001"), 0.0, 5.0)))
    # PEGASUS jump heal: a thruster kick + a rising force-field chime (the heal)
    ff2 = trim_lead(load("forceField_002"))
    out["jump_heal"] = norm(fade(mix((cut(thr3, 1.2, 1.7), 1.0, 0.0), (pitch(ff2, 1.3), 0.5, 0.08)), 0.004, 0.15))
    # CESH stealth: the shimmer swells in (reversed) / out (forward)
    ff4 = trim_lead(load("forceField_004"))
    out["cloak_on"] = norm(fade(trim_lead(list(reversed(pitch(ff4, 0.85)))), 0.01, 0.05))
    out["cloak_off"] = norm(fade(pitch(ff4, 0.85), 0.004, 0.1))
    # DENALI anchor: a heavy clank + a hydraulic hiss (lock) / the hiss alone, lower (release)
    out["anchor_lock"] = norm(fade(mix((load("impactMetal_002"), 1.0, 0.0), (trim_lead(load("doorClose_000")), 0.35, 0.05)), 0.002, 0.1))
    out["anchor_release"] = norm(fade(pitch(load("doorOpen_000"), 0.8), 0.004, 0.1), -20.0)
    # HERON field repair: a chirp as the drone starts, then its hum (loop while it runs)
    out["repair_on"] = norm(fade(cut(load("computerNoise_001"), 0.0, 0.45), 0.004, 0.1))
    out["repair_loop"] = norm(seam(cut(load("engineCircular_002"), 0.0, 5.0)))
    # KANCHENJUNGA avalanche: the windup + leap whoosh (rising) / the landing: a deep boom + debris
    out["aval_windup"] = norm(fade(highpass(pitch(cut(load("spaceEngineLarge_002"), 0.3, 1.3), 1.4), 150), 0.05, 0.15))
    out["aval_land"] = norm(fade(mix((load("impactMetal_001"), 1.0, 0.0),
                                    (highpass(load("explosionCrunch_002"), 120), 0.6, 0.0)), 0.002, 0.3))
    # EIGER wall: a force-field thunk as it rises / lower as it sinks
    ff1 = trim_lead(load("forceField_001"))
    out["wall_raise"] = norm(fade(highpass(mix((ff1, 1.0, 0.0), (load("impactMetal_003"), 0.5, 0.0)), 90), 0.002, 0.15))
    out["wall_sink"] = norm(fade(pitch(trim_lead(load("forceField_003")), 0.75), 0.004, 0.2), -19.0)
    # T716 death / eject beats (all at the death: it is instant). The pod: a two-beep warning alarm with the
    # pyro bang under it, then the rocket's whoosh riding the canister. The wreck: a deep boom + metal debris.
    beep = fade(pitch(load("laserRetro_004"), 0.8), 0.003, 0.04)
    out["eject_pop"] = norm(fade(mix((beep, 0.35, 0.0), (beep, 0.35, 0.18),
                                     (highpass(cut(load("explosionCrunch_002"), 0.0, 0.35), 200), 1.0, 0.04)), 0.002, 0.08))
    out["eject_whoosh"] = norm(fade(highpass(cut(load("thrusterFire_002"), 1.2, 2.5), 150), 0.03, 0.5), -19.0)
    out["death_boom"] = norm(fade(mix((trim_lead(load("lowFrequency_explosion_000")), 1.0, 0.0),
                                      (load("explosionCrunch_000"), 0.6, 0.0),
                                      (load("impactMetal_000"), 0.25, 0.35), (load("impactMetal_003"), 0.2, 0.62),
                                      (pitch(load("impactMetal_004"), 1.2), 0.18, 0.9)), 0.002, 0.4))
    return out


def main():
    for name, s in build().items():
        save(name, s)
        print("%-15s %5.2f s" % (name, len(s) / RATE))


if __name__ == "__main__":
    main()
