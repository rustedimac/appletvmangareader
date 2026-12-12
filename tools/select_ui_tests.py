#!/usr/bin/env python3
"""Print the xcodebuild -only-testing arguments for a PR's UI test run.

Usage: select_ui_tests.py [--ios] <base-commit>   (CI passes HEAD^1 of the PR merge commit)

PRs run the smoke classes in tools/ui_smoke_tests.txt (Apple TV) or, with
--ios, tools/ios_ui_smoke_tests.txt (iPhone, John 2026-12-04: "Smoke set on
PRs") plus every UI test class whose file the PR changes or adds. A PR never
runs the full suite (2026-12-09): one that changes project.yml or a shared
test helper gets the smoke set too, and the daily full run covers the rest
(docs/CI.md).
"""
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TVOS = ("MangaReaderUITests", "App/UITests/", "tools/ui_smoke_tests.txt")
IOS = ("MangaReaderiOSUITests", "App/UITests-iOS/", "tools/ios_ui_smoke_tests.txt")


def main() -> int:
    args = sys.argv[1:]
    ios = "--ios" in args
    args = [a for a in args if a != "--ios"]
    TARGET, UITESTS, SMOKE = IOS if ios else TVOS
    base = args[0]
    changed = subprocess.run(
        ["git", "diff", "--name-only", base, "HEAD"],
        cwd=ROOT, check=True, capture_output=True, text=True,
    ).stdout.split()
    # Shared test code (any Swift file in the UI test folder that isn't a
    # *UITests.swift class, e.g. UITestHelpers, UITestSupport) and
    # project.yml can break any test. The smoke set still runs on the PR;
    # the daily full run checks the rest.
    shared = sorted(p for p in changed if p == "project.yml" or (
        p.startswith(UITESTS) and p.endswith(".swift") and not p.endswith("UITests.swift")))
    if shared:
        print("Changes every UI test depends on (" + ", ".join(shared)
              + "): smoke set here, the daily full run covers the rest", file=sys.stderr)
    classes = [
        line.strip()
        for line in (ROOT / SMOKE).read_text().splitlines()
        if line.strip() and not line.startswith("#")
    ]
    for path in changed:
        p = ROOT / path
        if path.startswith(UITESTS) and path.endswith("UITests.swift") and p.exists():
            if p.stem not in classes:
                classes.append(p.stem)
    for name in classes:
        if not (ROOT / UITESTS / f"{name}.swift").exists():
            print(f"error: {name} in {SMOKE} has no {UITESTS}{name}.swift", file=sys.stderr)
            return 1
    print("UI test classes: " + ", ".join(classes), file=sys.stderr)
    print(" ".join(f"-only-testing:{TARGET}/{c}" for c in classes))
    return 0


if __name__ == "__main__":
    sys.exit(main())
