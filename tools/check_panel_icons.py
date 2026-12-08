#!/usr/bin/env python3
"""Fails when app code draws an Apple SF Symbol directly instead of a Panel icon.

The app's own icon set ("Panel", docs/DESIGN_GUIDE.md §9) replaces SF Symbols.
`App/Sources/Shared/Design/PanelSymbols.swift` maps each replaced SF Symbol
name to its Panel glyph, and these route a name through that map:

    Image(panelName: "house")          // instead of Image(systemName:)
    Label("Home", panelImage: "house") // instead of Label(_, systemImage:)
    Button("Add", panelImage: "plus") { … }
    UIImage(panelName: "…")            // instead of UIImage(systemName:)

A name the map doesn't list (a checkmark, a chevron, the warning triangle)
still draws Apple's symbol, so the router is always safe to use.

Rules for App/Sources, App/Sources-iOS and TopShelf:

1. direct-symbol: `Image(systemName:)`, `UIImage(systemName:)`, or a SwiftUI
   `Label`, `Button`, `Tab`, `Toggle`, `Menu`, `Picker`, `ContentUnavailableView`
   or `LabeledContent` built with `systemImage:`. Use the panel forms above.
   The app's own views that take a `systemImage:` name (settingsPage,
   SettingsPicker, IPadTabItem, …) route it themselves and are fine.
   A symbol that must stay Apple's on purpose (the launch splash, profile
   avatars) ends the line with `// system-symbol: <reason>`.
2. map-asset: every Panel glyph the map or the code names ("panel.…") must
   exist as a symbolset in App/Resources/PanelIcons.xcassets, so no icon
   draws blank.
3. hardware-kept: the map never lists a hardware picture (the Apple TV remote,
   Apple Pencil, game controllers, keyboards, devices). Those keep Apple's
   own symbols (John, 2026-12-06), like checkmarks and `person.*`.

Exit code 1 lists each problem as path:line.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIRS = ["App/Sources", "App/Sources-iOS", "TopShelf"]
MAP_FILE = "App/Sources/Shared/Design/PanelSymbols.swift"
CATALOG = "App/Resources/PanelIcons.xcassets"
SWIFTUI_CALLEES = {"Label", "Button", "Tab", "Toggle", "Menu", "Picker",
                   "ContentUnavailableView", "LabeledContent"}
MARK = "// system-symbol:"
HARDWARE = re.compile(r'^(appletv|appletvremote|applepencil|gamecontroller|keyboard|iphone|ipad|ipod|'
                      r'applewatch|airpods|homepod|macbook|macmini|macpro|display|tv\b|visionpro)')


def strip(src):
    """Blanks comments and string contents, keeping offsets and newlines."""
    out = list(src)
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith("//", i):
            j = src.find("\n", i)
            j = n if j < 0 else j
            for k in range(i, j):
                out[k] = " "
            i = j
        elif src.startswith("/*", i):
            j = src.find("*/", i + 2)
            j = n if j < 0 else j + 2
            for k in range(i, j):
                if out[k] != "\n":
                    out[k] = " "
            i = j
        elif c == '"':
            triple = src.startswith('"""', i)
            end = '"""' if triple else '"'
            j = i + len(end)
            while j < n and not src.startswith(end, j):
                if src[j] == "\\":
                    j += 1
                elif src[j] == "\n" and not triple:
                    break
                j += 1
            for k in range(i + len(end), min(j, n)):
                if out[k] != "\n":
                    out[k] = " "
            i = j + len(end)
        else:
            i += 1
    return "".join(out)


def callee(code, pos):
    """Name of the call whose argument list holds `pos`, or ''."""
    depth = 0
    i = pos - 1
    while i >= 0:
        c = code[i]
        if c in ")]}":
            depth += 1
        elif c in "([{":
            if depth == 0:
                if c != "(":
                    return ""
                j = i
                while j > 0 and (code[j - 1].isalnum() or code[j - 1] in "_."):
                    j -= 1
                return code[j:i].split(".")[-1]
            depth -= 1
        i -= 1
    return ""


def line_of(src, pos):
    return src.count("\n", 0, pos) + 1


def check_file(rel, problems):
    path = os.path.join(ROOT, rel)
    src = open(path, encoding="utf-8").read()
    code = strip(src)
    lines = src.split("\n")
    for m in re.finditer(r"\b(systemName|systemImage)\s*:", code):
        name = callee(code, m.start())
        bad = (m.group(1) == "systemName" and name in ("Image", "UIImage")) or \
              (m.group(1) == "systemImage" and name in SWIFTUI_CALLEES)
        if not bad:
            continue
        ln = line_of(src, m.start())
        # The marker may sit on the argument's line or the call's last line.
        window = lines[ln - 1:ln + 2]
        if any(MARK in l for l in window):
            continue
        problems.append(f"{rel}:{ln}: direct-symbol: {name}({m.group(1)}:) draws an SF Symbol; "
                        f"use the panel form (tools/check_panel_icons.py)")


def check_assets(problems, swift_files):
    if not os.path.exists(os.path.join(ROOT, MAP_FILE)):
        problems.append(f"{MAP_FILE}: missing")
    map_src = open(os.path.join(ROOT, MAP_FILE), encoding="utf-8").read() \
        if os.path.exists(os.path.join(ROOT, MAP_FILE)) else ""
    for m in re.finditer(r'^\s+"([^"]+)": "panel\.', map_src, re.M):
        if HARDWARE.match(m.group(1)):
            problems.append(f"{MAP_FILE}:{line_of(map_src, m.start())}: hardware-kept: {m.group(1)} is a "
                            f"hardware picture and keeps Apple's symbol; remove it from the map")
    have = {d[:-len(".symbolset")] for d in os.listdir(os.path.join(ROOT, CATALOG))
            if d.endswith(".symbolset")}
    for rel in swift_files:
        src = open(os.path.join(ROOT, rel), encoding="utf-8").read()
        for m in re.finditer(r'"(panel\.[a-z0-9-]+)"', src):
            if m.group(1) not in have:
                problems.append(f"{rel}:{line_of(src, m.start())}: map-asset: {m.group(1)} "
                                f"has no {CATALOG}/{m.group(1)}.symbolset")


def main():
    problems = []
    swift_files = []
    for d in DIRS:
        for base, _, files in os.walk(os.path.join(ROOT, d)):
            for f in sorted(files):
                if f.endswith(".swift"):
                    swift_files.append(os.path.relpath(os.path.join(base, f), ROOT))
    for rel in swift_files:
        if rel != MAP_FILE:
            check_file(rel, problems)
    check_assets(problems, swift_files)
    for p in problems:
        print(p)
    if problems:
        print(f"\n{len(problems)} problem(s). See the docstring of tools/check_panel_icons.py.")
        return 1
    print("check_panel_icons: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
