#!/usr/bin/env python3
"""Fails when text can be cut short with no word on how to see all of it.

John (2026-12-08): "when something got cut short, there should always be a
way to see the full info on any screen." See docs/DESIGN_GUIDE.md,
"Cut-off text", and App/Sources/Shared/Design/FullText.swift.

Every `.lineLimit(` and `.truncationMode(` in the app's sources carries a
`// full-text: <how>` note, on its own line or one of the two lines above,
saying where the whole text is. The usual answers:

- `long-press menu`: the view's long-press menu starts with
  `FullTextSection`, or the view has `.fullTextMenu(...)` (iPhone, iPad).
- `focus`: use `.fullTextOnFocus(n)` instead, which needs no note
  (Apple TV shows the whole text while the row has focus).
- `opens <screen>`: a tap opens a screen that shows it whole.
- `menu lists it`: a menu or picker whose open list shows the whole value.
- `ExpandableText` / `wraps`: shown whole another way.
- `fixed label`: the app's own short text (a count, a date, "Settings")
  that fits at every size the app runs at; never a title or a name.

Run: python3 tools/check_full_text.py   (CI runs it on every PR)
"""
import pathlib
import re
import sys

APP = pathlib.Path(__file__).resolve().parent.parent / "App"
DIRS = ["Sources", "Sources-iOS", "Sources-tvOS"]
CUT = re.compile(r"\.(lineLimit|truncationMode)\(")
NOTE = "full-text:"

errors = []
for d in DIRS:
    root = APP / d
    if not root.exists():
        continue
    for path in sorted(root.rglob("*.swift")):
        lines = path.read_text(encoding="utf-8").splitlines()
        for i, line in enumerate(lines):
            code = line.split("//")[0] if "//" in line and NOTE not in line else line
            if not CUT.search(code):
                continue
            window = lines[max(0, i - 2): i + 1]
            if any(NOTE in w for w in window):
                continue
            rel = path.relative_to(APP.parent)
            errors.append(f"{rel}:{i + 1}: cut-off text needs a `// {NOTE} <how>` note "
                          f"(or use .fullTextOnFocus / FullTextSection): {line.strip()}")

if errors:
    print("\n".join(errors))
    print(f"\n{len(errors)} place(s) cut text with no way to the whole of it. "
          "See docs/DESIGN_GUIDE.md, \"Cut-off text\".")
    sys.exit(1)
print("check_full_text: every cut-off text says where the whole text is")
