"""T719: the game's music from the user's Eleven Music WAVs (audio/import/, git-ignored, .gdignore'd)
-> audio/music/*.ogg (oggenc -q 4). Non-commercial license: audio/music/LICENSE-MUSIC.
  theme.ogg        Steel Legion Rising    title screen; starts at the loud entry (25.28 s, user: "start
                                          where the louder music starts, about 24 seconds in"), ends where
                                          its own fade-out is down to -60 dB, so a repeat sounds like the
                                          song starting over
  hangar_loop.ogg  Ascendant Awaiting     hangar / lobby loop
  match_loop.ogg   Iron Symphony          the regular match loop
  combat_loop.ogg  Iron Titans Unleashed  crossfaded in over match_loop around shots (SoundManager)
  countdown.ogg    Final Countdown Strike deathmatch's last minute (60 s, plays once)
Loops get their last LOOP_XF_S cross-faded (equal power) into their start, so the loop point has no seam.
    python3 tools/audio/music_prep.py
"""
import array, math, os, subprocess, tempfile, wave

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
SRC = os.path.join(ROOT, "audio", "import")
DST = os.path.join(ROOT, "audio", "music")
LOOP_XF_S = 1.5
TRACKS = [  # out name, source, start s, end s (None = the file's end), seamless loop
    ("theme", "Steel Legion Rising.wav", 25.298, 116.5, False),
    ("hangar_loop", "Ascendant Awaiting.wav", 0.0, None, True),
    ("match_loop", "Iron Symphony.wav", 0.0, None, True),
    ("combat_loop", "Iron Titans Unleashed.wav", 0.0, None, True),
    ("countdown", "Final Countdown Strike.wav", 0.0, None, False),
]


def read(path):
    with wave.open(path, "rb") as w:
        assert w.getsampwidth() == 2, path
        a = array.array("h")
        a.frombytes(w.readframes(w.getnframes()))
        return a, w.getframerate(), w.getnchannels()


def process(a, rate, ch, start, end, loop):
    i0 = int(start * rate) * ch
    i1 = len(a) if end is None else int(end * rate) * ch
    x = a[i0:i1]
    if start > 0:  # a 5 ms fade-in, so the cut can't click
        n = int(0.005 * rate)
        for f in range(n):
            for c in range(ch):
                x[f * ch + c] = int(x[f * ch + c] * f / n)
    if loop:
        xf = int(LOOP_XF_S * rate)
        n = len(x) // ch
        head, tail = x[:xf * ch], x[(n - xf) * ch:]
        y = x[:(n - xf) * ch]
        for f in range(xf):
            t = f / xf
            gi, go = math.sin(t * math.pi / 2), math.cos(t * math.pi / 2)
            for c in range(ch):
                v = head[f * ch + c] * gi + tail[f * ch + c] * go
                y[f * ch + c] = max(-32768, min(32767, int(v)))
        x = y
    return x


def main():
    for name, src, start, end, loop in TRACKS:
        a, rate, ch = read(os.path.join(SRC, src))
        x = process(a, rate, ch, start, end, loop)
        with tempfile.TemporaryDirectory() as td:
            tmp = os.path.join(td, name + ".wav")
            with wave.open(tmp, "wb") as w:
                w.setnchannels(ch); w.setsampwidth(2); w.setframerate(rate)
                w.writeframes(x.tobytes())
            out = os.path.join(DST, name + ".ogg")
            subprocess.run(["oggenc", "-Q", "-q", "4", "-o", out, tmp], check=True)
        print("%-12s %-28s %6.1f s  %4d KB" % (name, src, len(x) / ch / rate, os.path.getsize(out) // 1024))


def _check():
    # a loop's seam: the last sample flows into the first like neighbors in the source
    rate, ch = 100, 1
    a = array.array("h", [int(1000 * math.sin(i * 0.1)) for i in range(1000)])
    y = process(a, rate, ch, 0.0, None, True)
    assert len(y) == 1000 - int(LOOP_XF_S * rate)
    assert abs(y[0] - a[1000 - int(LOOP_XF_S * rate)]) < 2  # starts on the tail's first sample
    assert abs(y[-1] - a[1000 - int(LOOP_XF_S * rate) - 1]) == 0


if __name__ == "__main__":
    _check()
    main()
