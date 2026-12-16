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
    # T776 (user 2026-12-16: "Most of the ability sounds don't make any sense"): only the kept ones are cut from the
    # pack now -- Heron's activation, Pegasus, the avalanche impact, the death and the eject rocket; the rest are
    # synthesized by ability_synth.py. "Remove the eject-pop sound entirely": gone.
    from ability_synth import snow_blast
    thr3 = load("thrusterFire_003")
    out = {}
    # PEGASUS jump heal: a thruster kick + a rising force-field chime (the heal)
    ff2 = trim_lead(load("forceField_002"))
    out["jump_heal"] = norm(fade(mix((cut(thr3, 1.2, 1.7), 1.0, 0.0), (pitch(ff2, 1.3), 0.5, 0.08)), 0.004, 0.15))
    # HERON field repair: a chirp as the drone starts (its hum: ability_synth.repair_loop)
    out["repair_on"] = norm(fade(cut(load("computerNoise_001"), 0.0, 0.45), 0.004, 0.1))
    # KANCHENJUNGA avalanche landing: the deep boom + debris (the drop pod's impact keeps just that: pod_land) and,
    # T776 ("more hissy (snowstorm) but also keep the rumble"), the snow blast over it
    boom = fade(mix((load("impactMetal_001"), 1.0, 0.0), (highpass(load("explosionCrunch_002"), 120), 0.6, 0.0)), 0.002, 0.3)
    out["pod_land"] = norm(boom)
    out["aval_land"] = norm(fade(mix((boom, 1.0, 0.0), (snow_blast(), 0.8, 0.0)), 0.002, 0.4))
    # T716 death beats: the rocket's whoosh riding the eject canister; the wreck: a deep boom + metal debris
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
