#!/usr/bin/env python3
"""Sort a UI test run's screenshots into one folder per test.

    python3 tools/ci_shots.py <exported dir> <out dir>

<exported dir> is what `xcrun xcresulttool export attachments` wrote: the
attachment files under made-up names, plus manifest.json saying which test
each came from. <out dir> gets <Class>/<test>/<name>.png (names from the
attachment's own name, e.g. XCTAttachment(name:) in the test) and an
index.md listing every test and its pictures, so a thread can read the
index first and fetch only the pictures it needs.

Used by .github/workflows/screenshots.yml (docs/CI.md, "Screenshots on
request"). With no manifest it copies the files as they are.

    python3 tools/ci_shots.py --self-test     (UI lint runs it)
"""
import json
import os
import re
import shutil
import subprocess
import sys

SAFE = re.compile(r"[^A-Za-z0-9_.-]+")


def keep(src, dest):
    """Design audit: GitHub refuses a push with a file over 100 MB, pictures
    and all, so a long recording is made smaller, or left out."""
    if os.path.getsize(src) > 60_000_000:
        small = src + ".small.mp4"
        subprocess.run(["avconvert", "-p", "Preset960x540", "-s", src, "-o", small, "--replace"], capture_output=True)
        if not os.path.exists(small) or os.path.getsize(small) > 90_000_000:
            return print("left out, too big:", src)
        src = small
    shutil.copy2(src, dest)


def clean(name, fallback):
    name = SAFE.sub("_", name or "").strip("._")
    return name[:100] or fallback


def sort_shots(src, out):
    os.makedirs(out, exist_ok=True)
    rows = []
    manifest = os.path.join(src, "manifest.json")
    entries = []
    if os.path.exists(manifest):
        with open(manifest) as f:
            entries = json.load(f)
    seen = set()
    for e in entries:
        test = e.get("testIdentifier") or "unknown/unknown"
        test = test.replace("()", "")
        cls, _, method = test.rpartition("/")
        cls = clean(cls.split(".")[-1], "unknown")
        method = clean(method, "unknown")
        for i, a in enumerate(e.get("attachments") or []):
            fn = a.get("exportedFileName")
            if not fn or not os.path.exists(os.path.join(src, fn)):
                continue
            seen.add(fn)
            ext = os.path.splitext(fn)[1] or ".png"
            human = a.get("suggestedHumanReadableName") or fn
            # xcresulttool adds "_<n>_<UUID>" to the name; keep the name.
            human = re.sub(r"_\d+_[0-9A-Fa-f-]{36}(\.\w+)?$", "", os.path.splitext(human)[0])
            name = clean(human, f"shot{i + 1}")
            d = os.path.join(out, cls, method)
            os.makedirs(d, exist_ok=True)
            dest = os.path.join(d, name + ext)
            n = 2
            while os.path.exists(dest):
                dest = os.path.join(d, f"{name}-{n}{ext}")
                n += 1
            keep(os.path.join(src, fn), dest)
            failed = " (with a failure)" if a.get("isAssociatedWithFailure") else ""
            rows.append((cls, method, os.path.relpath(dest, out), failed))
    for fn in sorted(os.listdir(src)) if os.path.isdir(src) else []:
        if fn == "manifest.json" or fn in seen or not os.path.isfile(os.path.join(src, fn)):
            continue
        d = os.path.join(out, "unsorted")
        os.makedirs(d, exist_ok=True)
        keep(os.path.join(src, fn), os.path.join(d, clean(fn, "file")))
        rows.append(("unsorted", "", f"unsorted/{clean(fn, 'file')}", ""))
    with open(os.path.join(out, "index.md"), "w") as f:
        f.write(f"{len(rows)} attachments\n\n")
        last = None
        for cls, method, path, failed in sorted(rows):
            if (cls, method) != last:
                f.write(f"\n## {cls}/{method}\n" if method else f"\n## {cls}\n")
                last = (cls, method)
            f.write(f"- [{os.path.basename(path)}]({path}){failed}\n")
    return len(rows)


def self_test():
    import tempfile
    with tempfile.TemporaryDirectory() as t:
        src, out = os.path.join(t, "src"), os.path.join(t, "out")
        os.makedirs(src)
        for n in ("A.png", "B.png", "C.png", "D.txt"):
            open(os.path.join(src, n), "w").write(n)
        json.dump([
            {"testIdentifier": "HomeUITests/testRows()", "attachments": [
                {"exportedFileName": "A.png", "suggestedHumanReadableName": "Home rows_0_1F2E3D4C-0000-1111-2222-333344445555.png"},
                {"exportedFileName": "B.png", "suggestedHumanReadableName": "Home rows_1_1F2E3D4C-0000-1111-2222-333344445556.png", "isAssociatedWithFailure": True}]},
            {"testIdentifier": "MangaReaderUITests.Settings/../../x()", "attachments": [
                {"exportedFileName": "C.png", "suggestedHumanReadableName": "../evil"}]},
        ], open(os.path.join(src, "manifest.json"), "w"))
        assert sort_shots(src, out) == 4
        assert os.path.exists(os.path.join(out, "HomeUITests/testRows/Home_rows.png"))
        assert os.path.exists(os.path.join(out, "HomeUITests/testRows/Home_rows-2.png"))
        assert os.path.exists(os.path.join(out, "unsorted/D.txt"))
        for root, _, files in os.walk(out):
            assert os.path.realpath(root).startswith(os.path.realpath(out)), root
        idx = open(os.path.join(out, "index.md")).read()
        assert "(with a failure)" in idx and "## HomeUITests/testRows" in idx
    print("ci_shots self-test: ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        self_test()
    elif len(sys.argv) == 3:
        print(f"{sort_shots(sys.argv[1], sys.argv[2])} attachments sorted")
    else:
        sys.exit(__doc__)
