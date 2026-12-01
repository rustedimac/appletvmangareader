#!/usr/bin/env python3
"""Fails when a slide-up sheet skips the shared tap-outside-to-close rule.

Every slide-up sheet and panel on iPhone and iPad closes on a tap anywhere
outside it, and that tap does nothing else (John, 2026-11-30; see
App/Sources-iOS/SlideUpSheet.swift and docs/DESIGN_GUIDE.md, "Slide-up
sheets"). Rules for App/Sources and App/Sources-iOS:

1. detents: no `.presentationDetents(` outside SlideUpSheet.swift. Use
   `.slideUpSheet()` (half height, grabber, tap outside closes).
2. background: no `.presentationBackgroundInteraction(.enabled`. A live
   background takes the outside tap instead of closing the sheet.

To allow one line anyway (a system share sheet with its own header, Look Up,
which keeps bubbles tappable and closes on any other tap in the reader), end
it with `// sheet-ok: <reason>`.

Run: python3 tools/check_sheets.py   (CI runs it on every PR)
"""
import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
ROOTS = [REPO / "App" / "Sources", REPO / "App" / "Sources-iOS"]
ALLOWED = {"SlideUpSheet.swift"}
RULES = {
    "detents": (re.compile(r"\.presentationDetents\("), "use .slideUpSheet() (SlideUpSheet.swift)"),
    "background": (re.compile(r"\.presentationBackgroundInteraction\(\s*\.enabled"),
                   "a live background keeps the outside tap from closing the sheet"),
}

errors = []
for root in ROOTS:
    for path in sorted(root.rglob("*.swift")):
        if path.name in ALLOWED:
            continue
        for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if "sheet-ok:" in line or line.strip().startswith("//"):
                continue
            for rule, (pattern, hint) in RULES.items():
                if pattern.search(line):
                    errors.append(f"{path.relative_to(REPO)}:{n}: [{rule}] {hint}")

if errors:
    print("\n".join(errors))
    print(f"\n{len(errors)} sheet(s) skip the tap-outside rule. See tools/check_sheets.py.")
    sys.exit(1)
print("Sheets: every slide-up sheet closes on a tap outside it.")
