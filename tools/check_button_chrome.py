#!/usr/bin/env python3
"""Fails when something that isn't a button is dressed like one.

John (2026-11-28): "Never put things that are not buttons in button style."
Only things that do something when pressed get button chrome (a platter,
an outlined or glass capsule, a focus highlight). Information, labels,
counts, badges, stats and credits are plain text, or a flat tag with no
outline. See docs/DESIGN_GUIDE.md, "Not a button, no button look", and
docs/HIG_AUDIT.md (B1). Rules for App/Sources and App/Sources-iOS:

1. No button with an empty action (`Button("x") {}`, `Button {} label:`,
   `action: {}`): a button that does nothing is information in disguise.
   Alert buttons with a `role:` (`Button("OK", role: .cancel) {}`) are
   fine: the alert closes itself.
2. No `.disabled(true)` written as a constant: a control that can never be
   used is a label; draw it as text.
3. Outlined or glass shapes (`Capsule().strokeBorder(...)`,
   `RoundedRectangle(...).stroke(...)`, `.glassEffect(`) read as buttons
   (iOS 26 buttons are outlined glass capsules). Only inside a ButtonStyle
   or on a line marked `// chrome-ok: <reason>`.
4. `.focusable()` outside App/Sources/Shared makes a view take focus like a
   control. Only where the screen needs a focus target and the view shows
   no highlight (an empty state, or Down scrolling an explanation into
   view), marked `// focus-ok: <reason>` on that line or the line above.

Run: python3 tools/check_button_chrome.py   (CI runs it on every PR)
"""
import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
ROOTS = [REPO / "App" / "Sources", REPO / "App" / "Sources-iOS"]

EMPTY_ACTION = re.compile(r"\bButton\s*(\([^()]*\))?\s*\{\s*\}|action:\s*\{\s*\}")
DISABLED_CONST = re.compile(r"\.disabled\(\s*true\s*\)")
OUTLINE = re.compile(r"\b(Capsule|RoundedRectangle)\([^()]*\)\s*\.stroke(Border)?\(|\.glassEffect\(")
FOCUSABLE = re.compile(r"(^|[\s.])focusable\(\s*(true)?\s*\)")

# Existing cases waiting on another change: path -> how many outline hits
# are allowed. Lower the number when you fix one; never raise it.
# SeriesPoster: the unread badge's rim (docs/HIG_AUDIT.md B1); PR #106
# edits that badge, the fix follows it.
BASELINE = {"App/Sources/Series/SeriesPoster.swift": 1}

errors = []


def button_style_ranges(text: str):
    """Line ranges (1-based, inclusive) of `ButtonStyle` / `PrimitiveButtonStyle`
    types, where outlines are the button's own chrome."""
    ranges = []
    for m in re.finditer(r"struct\s+\w+\s*:\s*[^{]*\b(Primitive)?ButtonStyle\b[^{]*\{", text):
        depth = 0
        for i in range(m.end() - 1, len(text)):
            if text[i] == "{":
                depth += 1
            elif text[i] == "}":
                depth -= 1
                if depth == 0:
                    ranges.append((text.count("\n", 0, m.start()) + 1, text.count("\n", 0, i) + 1))
                    break
    return ranges


for root in ROOTS:
    if not root.exists():
        continue
    for path in sorted(root.rglob("*.swift")):
        rel = path.relative_to(REPO).as_posix()
        text = path.read_text(encoding="utf-8")
        lines = text.splitlines()
        styles = button_style_ranges(text)
        outline_hits = []
        for n, line in enumerate(lines, 1):
            stripped = line.lstrip()
            if stripped.startswith("//"):
                continue
            code = line.split("//")[0]
            if EMPTY_ACTION.search(code) and "role:" not in code:
                errors.append(f"{rel}:{n}: button with an empty action; if it only shows information, "
                              "make it plain text (docs/DESIGN_GUIDE.md, \"Not a button, no button look\")")
            if DISABLED_CONST.search(code):
                errors.append(f"{rel}:{n}: .disabled(true) as a constant; a control that can never be "
                              "used is a label, draw it as text")
            if OUTLINE.search(code) and "chrome-ok:" not in line and not any(a <= n <= b for a, b in styles):
                outline_hits.append(n)
            if FOCUSABLE.search(code) and not rel.startswith("App/Sources/Shared/"):
                above = lines[n - 2] if n > 1 else ""
                if "focus-ok:" not in line and "focus-ok:" not in above:
                    errors.append(f"{rel}:{n}: .focusable() makes this take focus like a control; "
                                  "information isn't focusable (mark a real need with // focus-ok: <reason>)")
        allowed = BASELINE.get(rel, 0)
        if len(outline_hits) > allowed:
            for n in outline_hits:
                errors.append(f"{rel}:{n}: outlined/glass shape outside a ButtonStyle reads as a button; "
                              "use a flat tag (no outline) for badges and labels, or mark // chrome-ok: <reason>")

for rel in BASELINE:
    if not (REPO / rel).exists():
        errors.append(f"{rel}: in BASELINE but missing; remove the entry")

if errors:
    print("\n".join(errors))
    print(f"\n{len(errors)} problem(s). Only things that act when pressed get button chrome.")
    sys.exit(1)
print("check_button_chrome: OK")
