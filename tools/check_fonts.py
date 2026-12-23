#!/usr/bin/env python3
"""Fails when app text uses a system font instead of the app's typefaces.

The app's text is Pretendard (Zen Kaku Gothic New in Japanese) and its
titles DM Serif Display, through `AppFont` and the `TextStyle` tokens
(docs/DESIGN_GUIDE.md, "Typefaces"; John 2026-12-15: the fonts didn't show
on iPhone because most screens still said `.font(.headline)`). This flags,
in App/Sources and App/Sources-iOS:

- a system text style as a font: `.font(.headline)`, `.font(.title3.bold())`,
  `Font.body`, `.font(.system(.callout))`, `.font(on ? .body.bold() : .body)`;
- UIKit system fonts (`.preferredFont(forTextStyle:)`, `.systemFont(ofSize:)`):
  use `AppFont.uiFont(_:weight:)`.

Allowed without a marker: `.font(.system(size:))` on an `Image(` line or
the line after one (it sizes a symbol, not text), and `Shared/Design/AppType.swift`,
which builds the fonts, and the book reader and demo pages, which draw
book text and page art in their own fonts. SF on purpose (the A-Z index, a code to type, a
measured system glyph) ends its line with `// font-ok: <reason>`. Numbers
that change in place use `AppFont.numbers`.

Run: python3 tools/check_fonts.py   (CI runs it on every PR)
"""
import pathlib
import re
import sys

APP = pathlib.Path(__file__).resolve().parent.parent / "App"
ROOTS = [APP / "Sources", APP / "Sources-iOS", APP / "Widgets-iOS", APP / "Notification-iOS"]
SKIP = {APP / "Sources" / "Shared" / "Design" / "AppType.swift"}
# Book text has its own fonts (BookFontLibrary); demo pages are drawn art.
SKIP_DIRS = [APP / "Sources" / "Reader" / "Book", APP / "Sources" / "Reader" / "Demo"]
OK = "font-ok:"

STYLE = r"(?:largeTitle|title|title2|title3|headline|subheadline|body|callout|footnote|caption|caption2)"
BAD = [
    re.compile(r"\.font\(\s*(?:Font)?\.(?:" + STYLE + r"|system)\b"),
    re.compile(r"(?<![\w.])Font\.(?:" + STYLE + r"|system)\b"),
    # UIKit: use AppFont.uiFont(_:weight:).
    re.compile(r"\.(?:preferredFont|systemFont|boldSystemFont|italicSystemFont)\("),
    # A style in a conditional: `.font(on ? .body.weight(.semibold) : .body)`.
    re.compile(r"\.font\((?!.*(?:AppFont|TextStyle)).*\s[?:]\s*\.(?:" + STYLE + r")\b"),
]
SYMBOL_SIZE = re.compile(r"\.font\(\s*\.system\(size:")

problems = []
for root in ROOTS:
    for path in sorted(root.rglob("*.swift")):
        if path in SKIP or any(d in path.parents for d in SKIP_DIRS):
            continue
        lines = path.read_text(encoding="utf-8").splitlines()
        for i, line in enumerate(lines):
            code = line.split("//")[0] if "//" in line and '"' not in line else line
            if OK in line or line.lstrip().startswith("//"):
                continue
            if not any(p.search(code) for p in BAD):
                continue
            if SYMBOL_SIZE.search(code) and ("Image(" in code or (i > 0 and "Image(" in lines[i - 1])):
                continue
            problems.append(f"{path.relative_to(APP.parent)}:{i + 1}: {line.strip()}")

if problems:
    print("System font in app text; use AppFont.ui(_:weight:), AppFont.title(_:for:),")
    print("AppFont.numbers(_:) or a TextStyle token (docs/DESIGN_GUIDE.md \"Typefaces\"),")
    print("or end the line with // font-ok: <reason>:\n")
    print("\n".join(problems))
    sys.exit(1)
print("check_fonts: ok")
