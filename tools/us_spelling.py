#!/usr/bin/env python3
"""T580 (user 2026-11-28: "Standardize spelling (licence/license etc)"): US English in our own text.

    us_spelling.py          check: list British forms, exit 1 if any (run by run_suite)
    us_spelling.py --fix    rewrite them in place

Covers every tracked text file except design/ (imported kit), LICENSE / THIRD_PARTY.md (third-party texts)
and HUMAN_FOUND_ISSUES.md (the user's inbox). Quoted text is left alone in .md files and in code comments --
those quote people (the user's own words stay as written); strings in code (UI text) are fixed. Names that
other files load stay (KEEP: scene / file names).
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKIP_PREFIX = ("design/",)
SKIP_FILES = {"LICENSE", "THIRD_PARTY.md", "HUMAN_FOUND_ISSUES.md", "tools/us_spelling.py"}
TEXT_EXT = (".gd", ".py", ".sh", ".md", ".tscn", ".tres", ".json", ".cfg", ".txt", ".html", ".js", ".godot", ".gdshader")
COMMENT = {".gd": "#", ".py": "#", ".sh": "#", ".cfg": ";", ".godot": ";", ".gdshader": "//", ".js": "//"}
KEEP = ("ProjectileGrey", "centre_corridor")  # file / scene names other files load

# stem -> US stem; matched at a word start, case kept (centre/Centre/CENTRE)
PAIRS = [
    ("centre", "center"), ("colour", "color"), ("grey", "gray"), ("behaviour", "behavior"),
    ("licence", "license"), ("armour", "armor"), ("favour", "favor"), ("honour", "honor"),
    ("metre", "meter"), ("kilometre", "kilometer"), ("centimetre", "centimeter"), ("millimetre", "millimeter"),
    ("optimis", "optimiz"), ("recognis", "recogniz"), ("initialis", "initializ"), ("normalis", "normaliz"),
    ("organis", "organiz"), ("minimis", "minimiz"), ("maximis", "maximiz"), ("visualis", "visualiz"),
    ("realise", "realize"), ("realised", "realized"), ("realising", "realizing"),
    ("analyse", "analyze"), ("analysed", "analyzed"), ("analysing", "analyzing"),
    ("travelled", "traveled"), ("travelling", "traveling"), ("cancelled", "canceled"), ("cancelling", "canceling"),
    ("labelled", "labeled"), ("labelling", "labeling"), ("modelled", "modeled"), ("modelling", "modeling"),
]
# whole-stem prefixes need a word start; -is- verbs also need is[eaei] after (optimise, optimising, optimisation)
_alts = sorted({b for b, _ in PAIRS}, key=len, reverse=True)
RX = re.compile(r"(?<![A-Za-z])(" + "|".join(_alts) + r")(?=[a-z]|\b|_)", re.I)
US = {b: u for b, u in PAIRS}
# ponytail: "metre" must not eat "parameter" (meter, not metre) -- it can't; nor "-is" stems eat "optimist"
_IS_OK = re.compile(r"(e|es|ed|ing|ation|ations|er|ers)\b", re.I)


def _case(src, us):
    if src.isupper():
        return us.upper()
    if src[0].isupper():
        return us[0].upper() + us[1:]
    return us


def _sub(text):
    for k, name in enumerate(KEEP):  # mask names other files load
        text = text.replace(name, "\x00%d\x00" % k)
    out, i = [], 0
    for m in RX.finditer(text):
        word = m.group(1)
        rest = text[m.end():m.end() + 12]
        if word.lower().endswith("is") and not _IS_OK.match(rest):
            continue
        out.append(text[i:m.start()])
        out.append(_case(word, US[word.lower()]))
        i = m.end()
    out.append(text[i:])
    text = "".join(out)
    for k, name in enumerate(KEEP):
        text = text.replace("\x00%d\x00" % k, name)
    return text


def _outside_quotes(text):
    """Fix only outside "..." spans (quoted people stay as written)."""
    parts = re.split(r'("[^"\n]*")', text)
    return "".join(p if p.startswith('"') and p.endswith('"') and len(p) > 1 else _sub(p) for p in parts)


def fix_line(line, ext):
    if ext == ".md":
        return _outside_quotes(line)
    c = COMMENT.get(ext)
    if c is None:
        return _sub(line)
    # split code / comment at the first comment marker outside a string
    q = None
    for k in range(len(line)):
        ch = line[k]
        if q:
            if ch == "\\":
                continue
            if ch == q:
                q = None
        elif ch in "\"'":
            q = ch
        elif line.startswith(c, k):
            return _sub(line[:k]) + _outside_quotes(line[k:])
    return _sub(line)


def files():
    out = subprocess.run(["git", "ls-files"], cwd=ROOT, capture_output=True, text=True).stdout.split("\n")
    for f in out:
        if f and f.endswith(TEXT_EXT) and not f.startswith(SKIP_PREFIX) and f not in SKIP_FILES:
            yield f


def main():
    fix = "--fix" in sys.argv
    hits = 0
    for f in files():
        p = os.path.join(ROOT, f)
        try:
            src = open(p, encoding="utf-8").read()
        except (OSError, UnicodeDecodeError):
            continue
        ext = os.path.splitext(f)[1]
        lines = src.split("\n")
        new = [fix_line(ln, ext) for ln in lines]
        for n, (a, b) in enumerate(zip(lines, new)):
            if a != b:
                hits += 1
                if not fix:
                    print("%s:%d: %s" % (f, n + 1, a.strip()[:140]))
        if fix and new != lines:
            open(p, "w", encoding="utf-8").write("\n".join(new))
    print("us_spelling: %d line(s) %s" % (hits, "fixed" if fix else "with British spelling"))
    return 1 if hits and not fix else 0


def _self_test():
    assert fix_line('label.text = "CENTRE of the colour"', ".gd") == 'label.text = "CENTER of the color"'
    assert fix_line('# the centre (user: "the centre")', ".gd") == '# the center (user: "the centre")'
    assert fix_line("x = 'a#b'  # grey", ".gd") == "x = 'a#b'  # gray"
    assert fix_line('ProjectileGrey.tscn, grey', ".tscn") == 'ProjectileGrey.tscn, gray'
    assert fix_line('optimised optimisation optimist parameter metres', ".md") == 'optimized optimization optimist parameter meters'
    assert fix_line('the analysis analysed it; realistic', ".md") == 'the analysis analyzed it; realistic'
    assert fix_line('he said "licence" not licence', ".md") == 'he said "licence" not license'


if __name__ == "__main__":
    _self_test()
    sys.exit(main())
