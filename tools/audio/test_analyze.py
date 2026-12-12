#!/usr/bin/env python3
"""Tests for analyze.py. Run: python3 tools/audio/test_analyze.py (stdlib only)."""
import math
import os
import random
import struct
import sys
import tempfile
import wave

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import analyze  # noqa: E402


def write_wav(path, samples, fs):
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(fs)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 32767)) for s in samples))


def sine(f, fs, secs, amp=1.0):
    return [amp * math.sin(2 * math.pi * f * i / fs) for i in range(int(fs * secs))]


def run(x, fs, tmp, name):
    p = os.path.join(tmp, name + ".wav")
    write_wav(p, x, fs)
    y, rate = analyze.read_wav(p)
    r = analyze.analyze(y, rate)
    return r, [f[1] for f in analyze.flags_for(name, r)]


def main():
    with tempfile.TemporaryDirectory() as tmp:
        r, _ = run(sine(1000, 48000, 2.0), 48000, tmp, "s48")
        print("1 kHz full-scale sine @48000: %.3f LUFS" % r["lufs"])
        assert abs(r["lufs"] - -3.01) < 0.1, r["lufs"]
        r, _ = run(sine(1000, 22050, 2.0), 22050, tmp, "s22")
        print("1 kHz full-scale sine @22050: %.3f LUFS" % r["lufs"])
        assert abs(r["lufs"] - -3.01) < 0.3, r["lufs"]

        r, fl = run([0.0] * 2400 + sine(1000, 48000, 0.3, 0.5), 48000, tmp, "lead")
        print("leading silence %.1f ms flags %s" % (r["lead"], fl))
        assert "LEADING_SILENCE" in fl and abs(r["lead"] - 50) < 2, r["lead"]

        sq = [1.0 if (i // 24) % 2 == 0 else -1.0 for i in range(24000)]
        _, fl = run(sq, 48000, tmp, "square")
        print("clipped square flags %s" % fl)
        assert "CLIPPING" in fl

        random.seed(1)
        _, fl = run([random.uniform(-0.5, 0.5) for _ in range(24000)], 48000, tmp, "noise")
        print("white noise flags %s" % fl)
        assert "HARSH" in fl
        _, fl = run(sine(60, 48000, 1.0, 0.5), 48000, tmp, "rumble")
        print("60 Hz sine flags %s" % fl)
        assert "MUDDY" in fl

        a, _ = run(sine(440, 48000, 0.5, 0.5), 48000, tmp, "a")
        b, _ = run(sine(440, 48000, 0.5, 0.5), 48000, tmp, "b")
        flags, pairs = analyze.group_flags({"g/a": a, "g/b": b})
        print("identical pair: %s" % pairs)
        assert pairs and any(f[1] == "TOO_ALIKE" for f in flags)
        c, _ = run(sine(3000, 48000, 0.5, 0.5), 48000, tmp, "c")
        assert not analyze.group_flags({"g/a": a, "g/c": c})[1]

        p = os.path.join(tmp, "x.png")
        analyze.spectrogram(sine(2000, 48000, 0.5), p)
        d = open(p, "rb").read()
        w, h = struct.unpack(">II", d[16:24])
        print("png signature ok, IHDR %dx%d" % (w, h))
        assert d[:8] == b"\x89PNG\r\n\x1a\n" and h == 256 and 0 < w <= 600
        analyze.write_png(p, 3, 2, [bytes(9), bytes(9)])
        d = open(p, "rb").read()
        assert d[:8] == b"\x89PNG\r\n\x1a\n" and struct.unpack(">II", d[16:24]) == (3, 2)
    print("ALL OK")


if __name__ == "__main__":
    main()
