#!/usr/bin/env python3
"""Fails when a view uses a value the design guide says comes from a token.

Rules for App/Sources and App/Sources-iOS (see docs/DESIGN_GUIDE.md and docs/CONSISTENCY_AUDIT.md):

1. radius: no literal corner radius (`cornerRadius: 12`, `.cornerRadius(8)`).
   Use a `Radius` token, `Capsule()`, or the system shape.
2. font-size: no `.font(.system(size: N))` on text. Use a text style so Dynamic
   Type and Bold Text keep working. SF Symbol images may use a fixed size
   (the check skips a line within three lines of `Image(systemName:`,
   `Image(panelName:` or a Panel glyph `Image("panel.…")`).
3. text-style: no `.footnote`, `.subheadline` or `.title` (Title 1) on text.
   They aren't in the tvOS type table the guide uses; use `.caption`, `.body`
   or `.title2`. Symbol images are skipped as in rule 2. tvOS only: the
   iOS sources (App/Sources-iOS) use the iOS type table, where these exist.
4. section-header: no `Section("Title")` in a form. Use
   `Section(settingsHeader:)` so every settings header looks the same.
5. retry-label: a retry button says "Try Again", not "Retry".
6. header-text: a `header: { Text(…) }` section header. Use `SettingsHeader`
   so every settings header has the same size, color and case.
7. screen-margin: a literal side padding (`.padding(.horizontal, 20)`,
   `.padding(.leading, platformValue(tv: 40, touch: 16))`) or a literal
   `safeAreaPadding` / `contentMargins`. Screens get their side margins from
   the one rule in Shared/Design/ScreenLayout.swift (`screenMargins()`,
   `readableFormColumn()`, `readableScrollColumn()`; `tvPadding` for numbers
   only the TV layout has). Not checked in App/Sources/Reader (the reader's
   own chrome). Padding inside a small control (a badge) ends the line with
   `// margin-ok: <reason>`.
8. row-list: `.listStyle(.plain)` or a hand-drawn `chevron.right` outside
   Shared/Design. Lists of rows on iPhone and iPad are inset-grouped (a
   `Form`, `RowCard`, `cardRow`) and navigation rows use `rowChevron()`.
   `// row-ok: <reason>` allows one line (e.g. tvOS-only code).
9. colour: brand colours come from AppColor (Shared/Design/AppColor.swift,
   generated from docs/colors/tokens.json by tools/make_color_assets.py)
   or the tint (`.tint`, `Color.accentColor`). Rejected: a literal colour
   (`Color(red:…)`, `UIColor(hue:…)`, a "#RRGGBB" or 0xRRGGBB value);
   system blue or orange (orange is reading progress only, so it's
   `AppColor.progress`, `AppColor.badge` or `AppColor.accentText`; blue
   was the old progress bar); `.borderedProminent` (use
   `filledButtonStyle()`, the deeper violet that keeps a white label
   readable); a literal hue as a control's tint (`.tint(.purple)`).
   Apple's status colours (`.green`, `.red`, `.yellow`) and neutrals
   (`.black`, `.white`, `Color(white:)`) are fine. `// color-ok: <reason>`
   allows one line (page themes, code-drawn test patterns).
10. chrome-shape: glass chrome is a `Capsule()` or a `Circle()`; a floating
   panel is `RoundedRectangle(cornerRadius: Radius.group)` (`Radius.panel`
   in code Apple TV shares). Nothing else goes in `glassChrome(in:)`
   (DESIGN_GUIDE §5 "Shapes and corner radii", shape audit S10).
11. chrome-material: no system material (`.regularMaterial`, ...) in a
   `Capsule()` or `Circle()` on iPhone/iPad: chrome is `glassChrome(in:)`,
   information over a page is `infoPlate(in:)` (shape audit S6). iOS
   sources only; Apple TV keeps its materials.

To allow one line anyway, end it with `// design-ok: <reason>`.

Existing problems in files that open pull requests are still changing are
listed in BASELINE with how many each file may have. A file may never have
more than its baseline; when you fix one, lower (or delete) its entry so it
can't come back. New files start at zero.

Run: python3 tools/check_design_tokens.py   (CI runs it on every PR)
"""
import collections
import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
ROOTS = [REPO / "App" / "Sources", REPO / "App" / "Sources-iOS"]
# Rules that follow the tvOS type table, so they skip the iOS-only sources.
TVOS_ONLY = {"text-style"}
# Rules for the iOS-only sources (App/Sources-iOS).
IOS_ONLY = {"chrome-material"}

RULES = {
    "radius": (re.compile(r"cornerRadius:\s*\d|\.cornerRadius\(\s*\d"),
               "literal corner radius; use a Radius token, Capsule() or the system shape"),
    "font-size": (re.compile(r"\.font\(\.system\(size:"),
                  "fixed font size on text; use a text style (.body, .caption, ...)"),
    "text-style": (re.compile(r"\.font\(\.(footnote|subheadline|title)\b(?!2|3)"),
                   "text style outside the tvOS table; use .caption, .body or .title2"),
    "section-header": (re.compile(r"\bSection\(\s*\""),
                       "Section(\"…\") header; use Section(settingsHeader:)"),
    "retry-label": (re.compile(r"Button\(\s*\"Retry\""),
                    "retry buttons say \"Try Again\""),
    # Checked on the line after `header: {` (see below).
    "header-text": (re.compile(r"^\s*Text\("),
                    "plain Text section header; use SettingsHeader(…)"),
    "screen-margin": (re.compile(r"\.padding\(\s*\.(horizontal|leading|trailing)\s*,\s*"
                                 r"(-?\d|platformValue\(\s*tv:[^,]*,\s*touch:\s*-?\d)"
                                 r"|(safeAreaPadding|contentMargins)\([^)]*\b\d"),
                      "literal side margin; use screenMargins() / readableFormColumn() / tvPadding (ScreenLayout.swift)"),
    "row-list": (re.compile(r"\.listStyle\(\s*(\.plain|PlainListStyle)|\"chevron\.right\""),
                 "plain list or hand-drawn chevron; use an inset-grouped list, RowCard and rowChevron()"),
    "colour": (re.compile(r"\b(UI|CG)?Color\(\s*(red|hue|hex)\s*:"
                          r"|\"#[0-9A-Fa-f]{6}\b|\b0x[0-9A-Fa-f]{6}\b"
                          r"|\.(blue|orange)\b|systemBlue|systemOrange"
                          r"|\.borderedProminent\b"
                          r"|\.tint\(\s*(Color\.)?(purple|indigo|pink|teal|cyan|mint|brown)\b"),
               "literal or off-brand colour; use AppColor (tokens.json), .tint, or filledButtonStyle()"),
    "chrome-shape": (re.compile(r"glassChrome\(in:(?!\s*(Capsule\(\)|Circle\(\)"
                                r"|RoundedRectangle\(cornerRadius:\s*Radius\.(group|panel)\b))"),
                     "glass chrome is Capsule() or Circle(); a floating panel is RoundedRectangle(cornerRadius: Radius.group)"),
    "chrome-material": (re.compile(r"Material\s*,\s*in:\s*(Capsule|Circle)\("),
                        "system material on chrome; use glassChrome(in:) for controls, infoPlate(in:) for information"),
}
# Rules with their own allow comment, and the folders they skip.
RULE_ALLOW = {"screen-margin": "margin-ok:", "row-list": "row-ok:", "colour": "color-ok:"}
RULE_SKIP_DIRS = {"screen-margin": ("App/Sources/Reader/", "App/Sources/Shared/Design/ScreenLayout.swift"), "row-list": ("App/Sources/Shared/Design/",),
                  "colour": ("App/Sources/Shared/Design/AppColor.swift",)}

# (file, rule) -> problems allowed. Only for files open PRs are changing;
# fix them once those PRs merge. Keep this list shrinking.
# 2026-11-28 to 2026-12-06: empty (the reader cases were fixed after #67).
# colour (rule 9, 2026-12-06): the
# avatar palette, the sepia book theme, the demo pages (ink palette, touch
# marks), the JLPT level colours and an OCR mask draw literal hues.
BASELINE = {
    ("App/Sources-iOS/AnnotationGestureDemo.swift", "colour"): 4,
    ("App/Sources-iOS/Lookup/PageTextRecognizer.swift", "colour"): 1,
    ("App/Sources/Profiles/ProfileAvatarView.swift", "colour"): 8,
    ("App/Sources/Reader/Demo/ReaderDemo.swift", "colour"): 2,
}

counts = collections.Counter()
lines_by_key = collections.defaultdict(list)
for path in sorted(p for root in ROOTS for p in root.rglob("*.swift")):
    rel = str(path.relative_to(REPO))
    ios_only = rel.startswith("App/Sources-iOS/")
    lines = path.read_text(encoding="utf-8").splitlines()
    for i, line in enumerate(lines):
        if "design-ok:" in line:
            continue
        code = line.split("//", 1)[0]
        for rule, (pattern, _) in RULES.items():
            if (ios_only and rule in TVOS_ONLY) or (not ios_only and rule in IOS_ONLY):
                continue
            if rule in RULE_ALLOW and (RULE_ALLOW[rule] in line or rel.startswith(RULE_SKIP_DIRS[rule])):
                continue
            if rule == "header-text":
                prev = next((l for l in reversed(lines[:i]) if l.strip()), "")
                if not prev.rstrip().endswith("header: {"):
                    continue
            if not pattern.search(code):
                continue
            if rule in ("font-size", "text-style") and any(("Image(systemName" in l or "Image(panelName" in l or 'Image("panel.' in l)
                                                                for l in lines[max(0, i - 3):i + 1]):
                continue
            counts[(rel, rule)] += 1
            lines_by_key[(rel, rule)].append(i + 1)

errors = []
for key, n in sorted(counts.items()):
    allowed = BASELINE.get(key, 0)
    if n > allowed:
        rel, rule = key
        where = ", ".join(str(l) for l in lines_by_key[key])
        errors.append(f"{rel}:{lines_by_key[key][0]}: [{rule}] {RULES[rule][1]} "
                      f"({n} in this file at lines {where}; {allowed} allowed)")

stale = [key for key, allowed in BASELINE.items() if counts.get(key, 0) < allowed]

for e in errors:
    print(f"error: {e}")
for rel, rule in stale:
    print(f"note: {rel} now has {counts.get((rel, rule), 0)} [{rule}] problems; "
          f"lower its BASELINE entry ({BASELINE[(rel, rule)]}) in tools/check_design_tokens.py")
if errors:
    print(f"\n{len(errors)} design-token problem(s). See tools/check_design_tokens.py for the rules.")
    sys.exit(1)
print("Design tokens OK.")
