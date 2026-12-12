#!/usr/bin/env python3
"""On-demand audio review aid (T718). Standard library only.

Usage: python3 tools/audio/analyze.py [--out build/audio_check] [paths...]
Writes <out>/report.txt and <out>/spec/<group>_<name>.png. Always exits 0;
flags are candidates for a human listen, not verdicts. Never plays audio.
"""
import argparse
import cmath
import math
import os
import struct
import subprocess
import sys
import tempfile
import wave
import zlib

FLOOR_DB = -120.0


# ---------- loading ----------

def read_wav(path):
    """Return (mono float samples -1..1, sample rate)."""
    with wave.open(path, "rb") as w:
        ch, width, rate, n = w.getnchannels(), w.getsampwidth(), w.getframerate(), w.getnframes()
        raw = w.readframes(n)
    if width == 1:
        vals = [(b - 128) / 128.0 for b in raw]
    elif width == 2:
        vals = [v / 32768.0 for v in struct.unpack("<%dh" % (len(raw) // 2), raw)]
    elif width == 3:
        vals = []
        for i in range(0, len(raw) - 2, 3):
            v = raw[i] | (raw[i + 1] << 8) | (raw[i + 2] << 16)
            if v >= 0x800000:
                v -= 0x1000000
            vals.append(v / 8388608.0)
    elif width == 4:
        vals = [v / 2147483648.0 for v in struct.unpack("<%di" % (len(raw) // 4), raw)]
    else:
        raise ValueError("unsupported sample width %d" % width)
    if ch > 1:
        vals = [sum(vals[i:i + ch]) / ch for i in range(0, len(vals) - ch + 1, ch)]
    return vals, rate


def load_audio(path, tmpdir):
    if path.lower().endswith(".ogg"):
        out = os.path.join(tmpdir, os.path.basename(path) + ".wav")
        subprocess.run(["oggdec", "-Q", "-o", out, path], check=True)
        path = out
    return read_wav(path)


# ---------- loudness (ITU-R BS.1770) ----------

def k_filters(fs):
    """Biquads (b, a) for the K-weighting shelf and RLB high-pass at rate fs."""
    g, q, fc = 3.999843853973347, 0.7071752369554196, 1681.9744509555319
    k = math.tan(math.pi * fc / fs)
    vh = 10 ** (g / 20)
    vb = vh ** 0.4996667741545416
    a0 = 1 + k / q + k * k
    shelf = ([(vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0],
             [1.0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0])
    q, fc = 0.5003270373238773, 38.13547087613982
    k = math.tan(math.pi * fc / fs)
    a0 = 1 + k / q + k * k
    hp = ([1.0, -2.0, 1.0], [1.0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0])
    return shelf, hp


def biquad(x, b, a):
    y = []
    x1 = x2 = y1 = y2 = 0.0
    b0, b1, b2, a1, a2 = b[0], b[1], b[2], a[1], a[2]
    for v in x:
        o = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, v, y1, o
        y.append(o)
    return y


def lufs(x, fs):
    """Return (LUFS, short) where short means measured as one block."""
    if not x:
        return FLOOR_DB, True
    shelf, hp = k_filters(fs)
    y = biquad(biquad(x, *shelf), *hp)
    sq = [0.0]
    for v in y:
        sq.append(sq[-1] + v * v)
    blk, step = int(round(0.4 * fs)), int(round(0.1 * fs))
    short = len(y) < blk
    if short:
        blocks = [sq[-1] / len(y)]
    else:
        blocks = [(sq[i + blk] - sq[i]) / blk for i in range(0, len(y) - blk + 1, step)]

    def lk(z):
        return -0.691 + 10 * math.log10(z) if z > 0 else FLOOR_DB

    kept = [z for z in blocks if lk(z) > -70]
    if not kept:
        return FLOOR_DB, short
    rel = lk(sum(kept) / len(kept)) - 10
    kept = [z for z in kept if lk(z) > rel]
    if not kept:
        return FLOOR_DB, short
    return lk(sum(kept) / len(kept)), short


# ---------- time-domain measures ----------

def peak_db(x):
    p = max((abs(v) for v in x), default=0.0)
    return 20 * math.log10(p) if p > 0 else FLOOR_DB


def is_clipping(x):
    run = 0
    for v in x:
        if abs(v) >= 0.999:
            run += 1
            if run >= 3:
                return True
        else:
            run = 0
    return False


def onset_index(x):
    for i, v in enumerate(x):
        if abs(v) > 0.01:
            return i
    return None


def attack_ms(x, fs):
    """Onset (first |x| > 0.01) to first 5 ms RMS window reaching 90% of max."""
    on = onset_index(x)
    if on is None:
        return 0.0
    win, hop = max(1, int(0.005 * fs)), max(1, int(0.001 * fs))
    sq = [0.0]
    for v in x:
        sq.append(sq[-1] + v * v)
    env = [(i, (sq[i + win] - sq[i]) / win) for i in range(0, max(1, len(x) - win + 1), hop)]
    top = max(e for _, e in env)  # mean square; 90% amplitude = 81% power
    for i, e in env:
        if e >= 0.81 * top:
            return max(0.0, (i + win - on) * 1000.0 / fs)
    return 0.0


# ---------- FFT / spectra ----------

_twiddle = {}


def fft(a):
    """Iterative radix-2 FFT, len(a) a power of two."""
    n = len(a)
    a = list(a)
    j = 0
    for i in range(1, n):
        bit = n >> 1
        while j & bit:
            j ^= bit
            bit >>= 1
        j |= bit
        if i < j:
            a[i], a[j] = a[j], a[i]
    if n not in _twiddle:
        _twiddle[n] = [cmath.exp(-2j * math.pi * k / n) for k in range(n // 2)]
    tw = _twiddle[n]
    size = 2
    while size <= n:
        half, stride = size // 2, n // size
        for s in range(0, n, size):
            for k in range(half):
                u = a[s + k]
                v = a[s + k + half] * tw[k * stride]
                a[s + k] = u + v
                a[s + k + half] = u - v
        size *= 2
    return a


def hann(n):
    return [0.5 - 0.5 * math.cos(2 * math.pi * i / n) for i in range(n)]


def frame_starts(length, size, hop, max_frames):
    n = max(1, 1 + (length - size) // hop) if length >= size else 1
    idx = range(n) if n <= max_frames else [int(i * n / max_frames) for i in range(max_frames)]
    return [i * hop for i in idx]


def frame_at(x, start, size, win):
    seg = x[start:start + size]
    seg = seg + [0.0] * (size - len(seg))
    return [s * w for s, w in zip(seg, win)]


def mean_power_spectrum(x, size=1024, hop=512, max_frames=300):
    """Averaged power per bin (bins 0..size/2). Long files use evenly spaced frames."""
    win = hann(size)
    acc = [0.0] * (size // 2 + 1)
    starts = frame_starts(len(x), size, hop, max_frames)
    for st in starts:
        f = fft(frame_at(x, st, size, win))
        for k in range(size // 2 + 1):
            acc[k] += f[k].real ** 2 + f[k].imag ** 2
    return [v / len(starts) for v in acc]


def band_shares(ps, fs, size=1024):
    lo = mid = hi = 0.0
    for k, v in enumerate(ps):
        f = k * fs / size
        if f < 150:
            lo += v
        elif f < 5000:
            mid += v
        else:
            hi += v
    tot = lo + mid + hi
    if tot <= 0:
        return 0.0, 0.0, 0.0
    return 100 * lo / tot, 100 * mid / tot, 100 * hi / tot


def band_profile(ps, fs, size=1024, bands=24):
    """24 log-spaced band energies from 50 Hz to Nyquist, unit-length vector."""
    top = fs / 2
    prof = [0.0] * bands
    for k, v in enumerate(ps):
        f = k * fs / size
        if f < 50:
            continue
        b = min(bands - 1, int(bands * math.log(f / 50) / math.log(top / 50)))
        prof[b] += v
    norm = math.sqrt(sum(v * v for v in prof))
    return [v / norm for v in prof] if norm > 0 else prof


def cosine(a, b):
    return sum(p * q for p, q in zip(a, b))


# ---------- spectrogram PNG ----------

def color_ramp(t):
    """t in 0..1 -> black/blue to purple to orange to near-white."""
    stops = [(0.0, (0, 0, 8)), (0.25, (50, 10, 100)), (0.5, (170, 40, 90)),
             (0.75, (250, 150, 20)), (1.0, (255, 255, 220))]
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1:
            u = (t - t0) / (t1 - t0)
            return tuple(int(c0[i] + (c1[i] - c0[i]) * u) for i in range(3))
    return stops[-1][1]


_ramp = [bytes(color_ramp(i / 255)) for i in range(256)]


def write_png(path, width, height, rows):
    """rows: list of height byte strings of width*3 RGB bytes."""
    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
    raw = b"".join(b"\x00" + r for r in rows)
    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(raw, 6))
           + chunk(b"IEND", b""))
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "wb") as f:
        f.write(png)


def spectrogram(x, path, size=512, hop=256, max_w=600):
    win = hann(size)
    starts = frame_starts(len(x), size, hop, max_w)
    cols = []
    for st in starts:
        f = fft(frame_at(x, st, size, win))
        cols.append([abs(f[k]) for k in range(size // 2)])  # 256 bins
    top = max((v for c in cols for v in c), default=0.0)
    if top <= 0:
        top = 1.0
    h = size // 2
    rows = []
    for k in range(h - 1, -1, -1):  # low frequencies at the bottom
        row = bytearray()
        for c in cols:
            db = 20 * math.log10(c[k] / top) if c[k] > 0 else -90.0
            db = min(0.0, max(-90.0, db))
            row += _ramp[int((db + 90) / 90 * 255)]
        rows.append(bytes(row))
    write_png(path, len(cols), h, rows)


# ---------- per-file analysis ----------

def analyze(x, fs):
    ps = mean_power_spectrum(x)
    lo, mid, hi = band_shares(ps, fs)
    on = onset_index(x)
    lead = (on if on is not None else len(x)) * 1000.0 / fs
    lu, short = lufs(x, fs)
    return {
        "ms": len(x) * 1000.0 / fs, "peak": peak_db(x), "clip": is_clipping(x),
        "lufs": lu, "short": short, "lead": lead, "attack": attack_ms(x, fs),
        "lo": lo, "mid": mid, "hi": hi, "profile": band_profile(ps, fs),
    }


def flags_for(name, r):
    out = []
    if r["clip"]:
        out.append((name, "CLIPPING", "3+ consecutive samples at |x| >= 0.999, peak %.2f dBFS" % r["peak"]))
    if r["lead"] > 10:
        out.append((name, "LEADING_SILENCE", "%.1f ms before first sample over 0.01" % r["lead"]))
    if r["hi"] > 35:
        out.append((name, "HARSH", "%.1f%% of energy above 5 kHz" % r["hi"]))
    if r["lo"] > 55:
        out.append((name, "MUDDY", "%.1f%% of energy below 150 Hz" % r["lo"]))
    return out


def median(v):
    s = sorted(v)
    n = len(s)
    return s[n // 2] if n % 2 else (s[n // 2 - 1] + s[n // 2]) / 2


def group_flags(results):
    """LOUDNESS_OUTLIER vs group median, and TOO_ALIKE pairs. results: name -> dict."""
    flags, pairs = [], []
    groups = {}
    for name in results:
        groups.setdefault(name.rsplit("/", 1)[0], []).append(name)
    for names in groups.values():
        med = median([results[n]["lufs"] for n in names])
        for n in names:
            d = results[n]["lufs"] - med
            if abs(d) > 6:
                flags.append((n, "LOUDNESS_OUTLIER", "%.1f LUFS is %+.1f LU from group median %.1f" % (results[n]["lufs"], d, med)))
    names = list(results)
    for i in range(len(names)):
        for j in range(i + 1, len(names)):
            c = cosine(results[names[i]]["profile"], results[names[j]]["profile"])
            if c > 0.985:
                pairs.append((names[i], names[j], c))
                flags.append((names[i], "TOO_ALIKE", "cosine %.4f with %s" % (c, names[j])))
    return flags, pairs


# ---------- driver ----------

def find_default_paths():
    found = []
    for root in ("audio/sfx", "audio/music"):
        for dp, _, fns in os.walk(root):
            for fn in fns:
                if fn.lower().endswith((".wav", ".ogg")):
                    found.append(os.path.join(dp, fn))
    return sorted(found)


def sound_name(path):
    """group/name, e.g. weapons/rifle_fire (group = parent folder)."""
    p = os.path.normpath(path)
    return os.path.basename(os.path.dirname(p)) + "/" + os.path.splitext(os.path.basename(p))[0]


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--out", default="build/audio_check")
    ap.add_argument("paths", nargs="*")
    args = ap.parse_args()
    paths = args.paths or find_default_paths()
    results, specs = {}, {}
    with tempfile.TemporaryDirectory() as tmp:
        for p in paths:
            name = sound_name(p)
            try:
                x, fs = load_audio(p, tmp)
                results[name] = analyze(x, fs)
                group, base = name.split("/")
                specs[name] = os.path.join(args.out, "spec", "%s_%s.png" % (group, base))
                spectrogram(x, specs[name])
            except Exception as e:  # keep going; it is a review aid
                print("skipped %s: %s" % (p, e), file=sys.stderr)
    flags = []
    for name, r in results.items():
        flags += flags_for(name, r)
    gf, pairs = group_flags(results)
    flags += gf
    head = ["FLAGGED (%d)" % len(flags), ""]
    head += ["  %-34s %-17s %s" % f for f in flags] or ["  (none)"]
    lines = list(head)
    lines += ["", "SOUNDS (%d); LUFS marked 's' = shorter than 400 ms, one block" % len(results), ""]
    lines.append("%-34s %8s %7s %8s %7s %7s %5s %5s %5s  %s" % (
        "sound", "len_ms", "peak", "LUFS", "lead_ms", "atk_ms", "low%", "mid%", "hi%", "spectrogram"))
    for name, r in results.items():
        lines.append("%-34s %8.0f %7.1f %7.1f%s %7.1f %7.1f %5.1f %5.1f %5.1f  %s" % (
            name, r["ms"], r["peak"], r["lufs"], "s" if r["short"] else " ", r["lead"],
            r["attack"], r["lo"], r["mid"], r["hi"], specs.get(name, "")))
    lines += ["", "TOO_ALIKE pairs (%d)" % len(pairs), ""]
    lines += ["  %s  ~  %s  (cosine %.4f)" % p for p in pairs] or ["  (none)"]
    os.makedirs(args.out, exist_ok=True)
    with open(os.path.join(args.out, "report.txt"), "w") as f:
        f.write("\n".join(lines) + "\n")
    print("\n".join(head))
    print("wrote %s" % os.path.join(args.out, "report.txt"))


if __name__ == "__main__":
    main()
    sys.exit(0)
