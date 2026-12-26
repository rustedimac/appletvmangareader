#!/usr/bin/env python3
"""Apple TV text is readable from the couch (docs/DESIGN_GUIDE.md §4, "Text sizes on Apple TV").

Checks the code that builds into the Apple TV app (App/Sources, skipping
`#if os(iOS)` blocks and the `#else` of `#if os(tvOS)`):

1. small-style: no raw `.caption`, `.caption2` or `.footnote` font (UIKit:
   `forTextStyle: .caption1/.caption2/.footnote`). Pick a
   `TextStyle` token instead (Shared/Design/DesignTokens.swift): `detail`
   (body, 29 pt) for anything a person reads, `caption` (25 pt) for poster
   titles and the reader's info pills, `badge` (23 pt, the HIG minimum)
   for badges and the lines under a poster title.
2. settings-detail: settings pages, forms, drawers and sheets (the folders
   in SETTINGS_SCOPE) use nothing below `TextStyle.detail`: no
   `TextStyle.caption` or `TextStyle.badge` there. John (2026-11-30): the
   Kavita username under a server in Settings was caption size, too small.
3. fixed-size: no `.system(size: N)` or `systemFont(ofSize: N)` under 23 pt.
4. shrink: no `.minimumScaleFactor(x)` below 1 on Apple TV (it can scale
   text under the minimum); use `platformValue(tv: 1, touch: x)`.
5. footer-text: a form section footer is `SettingsFooter(…)`, not `Text(…)`.
   The system footer style is caption size on Apple TV.
6. touch-settings: the iPhone/iPad code in SETTINGS_SCOPE has no raw
   `.caption`, `.caption2` or `.footnote` either. Use `TextStyle.detail`
   (subheadline on touch). John (2026-12-01): server-row subtitles, the
   username and footers were too small on iPad and iPhone.
7. long-footer: help text under settings (`SettingsFooter`, `PanelFootnote`,
   a `footnote`) is at most 180 characters, on every device. Say what the
   rows' names don't, in one or two short sentences (John 2026-12-21).

End a line with `// text-size-ok: <reason>` to allow it anyway (for text
nobody reads, such as a UI-test probe).

Run: python3 tools/check_tv_text_size.py   (CI ui-lint runs it on every PR)
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCES = ROOT / "App" / "Sources"
TOKENS_FILE = "App/Sources/Shared/Design/DesignTokens.swift"
MIN_POINTS = 23
MAX_FOOTER = 180

# Pages where every line is read like body text: Settings and its pages,
# profiles and PINs, the welcome, sync and backup, the reader's options
# drawer, library Sort & View, and the shared settings rows.
SETTINGS_SCOPE = (
    "App/Sources/Settings/",
    "App/Sources/Profiles/",
    "App/Sources/AppleTVUsers/",
    "App/Sources/Welcome/",
    "App/Sources/Sync/",
    "App/Sources/Reader/Menu/",
    "App/Sources/Library/LibraryOptions",
    "App/Sources/Shared/Design/PanelRows.swift",
    "App/Sources/Shared/Design/SettingsPage.swift",
    "App/Sources/Shared/Design/SettingsPicker.swift",
    "App/Sources/Shared/Design/CharacterLimit.swift",
    "App/Sources/Shared/Design/ActionRow.swift",
)

SMALL_STYLE = re.compile(r"\.font\(\s*(Font)?\.(caption2?|footnote)\b|\bFont\.(caption2?|footnote)\b"
                         r"|forTextStyle:\s*\.(caption1|caption2|footnote)\b")
SMALL_TOKEN = re.compile(r"TextStyle\.(caption|badge)\b")
FIXED_SIZE = re.compile(r"(?:\.system\(\s*size|systemFont\(\s*ofSize):\s*(\d+(?:\.\d+)?)")
SHRINK = re.compile(r"\.minimumScaleFactor\(\s*(0?\.\d+|0)\s*\)")
FOOTER_LINE = re.compile(r"SettingsFooter\(|PanelFootnote\(|[fF]oot(?:note|er)\b.*[=:]|^\s*[?:] \"")
# A string literal, `\(…)` interpolations (one level of nested parentheses) included.
STRING = re.compile(r'"((?:\\\((?:[^()]|\([^()]*\))*\)|\\.|[^"\\])*)"')
OS_TV = re.compile(r"\bos\(tvOS\)")
OS_OTHER = re.compile(r"\bos\((iOS|macOS|visionOS|watchOS)\)|targetEnvironment\(macCatalyst\)")


def tv_lines(lines):
    """Yields (index, line) for the lines compiled into the tvOS app."""
    # Each entry: (this branch builds for tvOS, condition named tvOS).
    stack = []
    for i, line in enumerate(lines):
        s = line.strip()
        if s.startswith("#if"):
            cond = s[3:]
            if OS_TV.search(cond):
                active = not cond.strip().startswith("!")
            elif OS_OTHER.search(cond):
                active = cond.strip().startswith("!")
            else:
                active = True  # DEBUG and friends: both ways build for tvOS
            stack.append([active, OS_TV.search(cond) or OS_OTHER.search(cond)])
            continue
        if s.startswith("#elseif"):
            cond = s[7:]
            if stack:
                stack[-1][0] = bool(OS_TV.search(cond)) and not cond.strip().startswith("!")
            continue
        if s.startswith("#else"):
            if stack and stack[-1][1]:
                stack[-1][0] = not stack[-1][0]
            continue
        if s.startswith("#endif"):
            if stack:
                stack.pop()
            continue
        if all(active for active, _ in stack):
            yield i, line


def check(path: pathlib.Path) -> list[str]:
    rel = str(path.relative_to(ROOT))
    lines = path.read_text(encoding="utf-8").splitlines()
    in_settings = rel.startswith(SETTINGS_SCOPE)
    errors = []
    footer_indent = None
    tv_indices = set()
    for i, line in tv_lines(lines):
        tv_indices.add(i)
        if "text-size-ok:" in line:
            continue
        code = line.split("//", 1)[0]
        where = f"{rel}:{i + 1}"
        # Footer blocks: from `footer: {` to the brace that closes it.
        if footer_indent is not None:
            indent = len(line) - len(line.lstrip())
            if line.strip().startswith("}") and indent <= footer_indent:
                footer_indent = None
            elif re.search(r"(^\s*|\{\s*)Text\(", code):
                errors.append(f"{where}: [footer-text] form footer drawn with Text(…); use SettingsFooter(…) "
                              "(the system footer style is caption size on Apple TV)")
        if code.rstrip().endswith("footer: {"):
            footer_indent = len(line) - len(line.lstrip())
        if rel != TOKENS_FILE and SMALL_STYLE.search(code):
            errors.append(f"{where}: [small-style] raw caption/footnote font; use TextStyle.detail "
                          "(29 pt on Apple TV), or TextStyle.caption/.badge for poster captions and badges")
        if in_settings and SMALL_TOKEN.search(code):
            errors.append(f"{where}: [settings-detail] settings pages, forms and drawers use TextStyle.detail "
                          "or larger, never TextStyle.caption/.badge")
        m = FIXED_SIZE.search(code)
        if m and float(m.group(1)) < MIN_POINTS:
            errors.append(f"{where}: [fixed-size] {m.group(1)} pt is under the {MIN_POINTS} pt Apple TV minimum")
        if SHRINK.search(code):
            errors.append(f"{where}: [shrink] minimumScaleFactor below 1 can shrink Apple TV text under the "
                          "minimum; use platformValue(tv: 1, touch: x)")
    if in_settings:
        for i, line in enumerate(lines):
            if i in tv_indices or "text-size-ok:" in line:
                continue
            if SMALL_STYLE.search(line.split("//", 1)[0]):
                errors.append(f"{rel}:{i + 1}: [touch-settings] raw caption/footnote font in settings on "
                              "iPhone/iPad; use TextStyle.detail (subheadline on touch)")
    return errors


def main() -> int:
    errors = []
    for path in sorted(SOURCES.rglob("*.swift")):
        errors += check(path)
    for path in sorted((ROOT / "App").glob("Sources*/**/*.swift")):
        for i, line in enumerate(path.read_text(encoding="utf-8").splitlines()):
            if "text-size-ok:" in line or not FOOTER_LINE.search(line):
                continue
            longest = max((len(m[1]) for m in STRING.finditer(line)), default=0)
            if longest > MAX_FOOTER:
                errors.append(f"{path.relative_to(ROOT)}:{i + 1}: [long-footer] help text is {longest} characters; "
                              f"keep it to {MAX_FOOTER}, one or two short sentences")
    for e in errors:
        print(f"error: {e}")
    if errors:
        print(f"\n{len(errors)} Apple TV text size problem(s). See docs/DESIGN_GUIDE.md §4 "
              "\"Text sizes on Apple TV\".")
        return 1
    print("Apple TV text sizes OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
