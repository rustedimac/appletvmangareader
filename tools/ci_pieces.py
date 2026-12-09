#!/usr/bin/env python3
"""Split a full UI suite into pieces of about equal length for the daily
full run (.github/workflows/daily.yml, docs/CI.md "Daily full run").

  ci_pieces.py tvos|ios <pieces> mac|hosted [--sample]
      Prints a JSON list, one entry per piece:
        {"piece": 1, "of": 3, "minutes": 46, "classes": "A B", "only": "-only-testing:T/A ..."}
      Classes are the *UITests.swift files of the platform's UI test folder
      (the same rule as tools/select_ui_tests.py). Each class's length on
      that side comes from tools/ui_test_seconds.json; a class with no time
      for the side takes the other side's time scaled by the platform's
      ratio, and a class with no time at all its test count times the
      average per test. Longest classes are placed first, each on the
      piece that is shortest so far, so the order is stable from run to run.
      --sample: each piece keeps only its shortest class (a quick check of
      the workflow's plumbing, used when a PR changes daily.yml).
  ci_pieces.py ipad
      Prints the iPad layout classes (tools/ios_ipad_ui_tests.txt) as
      -only-testing arguments.
  ci_pieces.py --self-test
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PLATFORMS = {
    "tvos": ("MangaReaderUITests", "App/UITests"),
    "ios": ("MangaReaderiOSUITests", "App/UITests-iOS"),
}
IPAD_LIST = ROOT / "tools/ios_ipad_ui_tests.txt"
SECONDS = ROOT / "tools/ui_test_seconds.json"


def classes(platform):
    folder = ROOT / PLATFORMS[platform][1]
    return sorted(p.stem for p in folder.glob("*UITests.swift"))


def test_count(platform, cls):
    text = (ROOT / PLATFORMS[platform][1] / f"{cls}.swift").read_text()
    return max(1, len(re.findall(r"^\s*func test\w*\s*\(", text, re.M)))


def ipad_classes():
    return [l.strip() for l in IPAD_LIST.read_text().splitlines() if l.strip() and not l.startswith("#")]


def estimates(platform, side, times):
    """{class: seconds} for every class of the platform on that side."""
    other = "hosted" if side == "mac" else "mac"
    both = [(v["mac"], v["hosted"]) for v in times.values() if "mac" in v and "hosted" in v]
    ratio = (sum(h for _, h in both) / sum(m for m, _ in both)) if both else 1.6
    scale = ratio if side == "hosted" else 1 / ratio
    known = {c: v[side] for c, v in times.items() if side in v}
    per_test = (sum(known.values()) / sum(test_count(platform, c) for c in known)) if known else 40
    out = {}
    for c in classes(platform):
        v = times.get(c, {})
        if side in v:
            out[c] = v[side]
        elif other in v:
            out[c] = v[other] * scale
        else:
            out[c] = test_count(platform, c) * per_test
    return out


def split(est, n):
    pieces = [[0.0, []] for _ in range(n)]
    for c in sorted(est, key=lambda c: (-est[c], c)):
        p = min(pieces, key=lambda p: p[0])
        p[0] += est[c]
        p[1].append(c)
    return pieces


def plan(platform, n, side, sample=False):
    times = json.loads(SECONDS.read_text()).get(platform, {})
    est = estimates(platform, side, times)
    target = PLATFORMS[platform][0]
    out = []
    for i, (secs, cls) in enumerate(split(est, n), 1):
        cls = sorted(cls)
        if sample:
            cls = [min(cls, key=lambda c: (est[c], c))]
            secs = est[cls[0]]
        out.append({"piece": i, "of": n, "minutes": round(secs / 60),
                    "classes": " ".join(cls),
                    "only": " ".join(f"-only-testing:{target}/{c}" for c in cls)})
    return out


def self_test():
    bad = 0
    for platform in PLATFORMS:
        allc = set(classes(platform))
        for side in ("mac", "hosted"):
            ps = plan(platform, 3, side)
            got = [c for p in ps for c in p["classes"].split()]
            if sorted(got) != sorted(allc):
                bad += 1
                print(f"FAIL {platform}/{side}: pieces don't cover every class exactly once", file=sys.stderr)
            mins = [p["minutes"] for p in ps]
            if max(mins) - min(mins) > max(10, max(mins) // 4):
                bad += 1
                print(f"FAIL {platform}/{side}: uneven pieces {mins}", file=sys.stderr)
            if plan(platform, 3, side) != ps:
                bad += 1
                print(f"FAIL {platform}/{side}: not stable", file=sys.stderr)
            s = plan(platform, 3, side, sample=True)
            if any(len(p["classes"].split()) != 1 for p in s):
                bad += 1
                print(f"FAIL {platform}/{side}: sample pieces must hold one class", file=sys.stderr)
    for c in ipad_classes():
        if c not in classes("ios"):
            bad += 1
            print(f"FAIL {IPAD_LIST.name}: {c} has no App/UITests-iOS/{c}.swift", file=sys.stderr)
    print("ci_pieces self-test: " + ("FAILED" if bad else "pass"), file=sys.stderr)
    return 1 if bad else 0


def main():
    a = sys.argv[1:]
    if a == ["--self-test"]:
        return self_test()
    if a == ["ipad"]:
        print(" ".join(f"-only-testing:{PLATFORMS['ios'][0]}/{c}" for c in ipad_classes()))
        return 0
    sample = "--sample" in a
    a = [x for x in a if x != "--sample"]
    if len(a) != 3 or a[0] not in PLATFORMS or a[2] not in ("mac", "hosted"):
        print(__doc__, file=sys.stderr)
        return 2
    ps = plan(a[0], int(a[1]), a[2], sample)
    for p in ps:
        print(f"{a[0]} piece {p['piece']}/{p['of']} on {a[2]}: ~{p['minutes']} min, {p['classes']}", file=sys.stderr)
    print(json.dumps(ps))
    return 0


if __name__ == "__main__":
    sys.exit(main())
