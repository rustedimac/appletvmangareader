#!/usr/bin/env python3
"""Fails when a series long-press menu is built outside the shared builder.

Every place a series can be held uses `.seriesMenu(...)` from
App/Sources/Series/SeriesMenu.swift, so the menus can't drift apart again
(John, 2026-12-20; docs/CONTROLS.md, "Series long-press menu"). A series
menu always has Favorite and Add to List and the whole-series marks, so
those building blocks may appear only in the builder (and ListMenus.swift,
which defines them):

- `CollectionMenuItems(` and `AddToListMenu(`
- the labels "Mark Series as Read" and "Mark Series as Unread"

To allow one line anyway (the series page's own "…" menu), end it with
`// series-menu-ok: <reason>`.

Run: python3 tools/check_series_menu.py   (CI runs it on every PR)
"""
import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
ROOTS = [REPO / "App" / "Sources", REPO / "App" / "Sources-iOS"]
ALLOWED = {"SeriesMenu.swift", "ListMenus.swift"}
# A chapter's menu is `ChapterMenuItems`, on the series page and beside the Mac's covers.
CHAPTER = re.compile(r'"Mark Previous as Read"')
PATTERN = re.compile(r'CollectionMenuItems\(|AddToListMenu\(|"Mark Series as (Read|Unread)"')

errors = []
for root in ROOTS:
    for path in sorted(root.rglob("*.swift")):
        if path.name in ALLOWED:
            continue
        for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if "series-menu-ok:" in line or line.strip().startswith("//"):
                continue
            if CHAPTER.search(line) and path.name != "SeriesDetailView.swift":
                errors.append(f"{path.relative_to(REPO)}:{n}: chapter menu built outside "
                              f"ChapterMenuItems; use it")
            if PATTERN.search(line):
                errors.append(f"{path.relative_to(REPO)}:{n}: series menu built outside "
                              f"SeriesMenu.swift; use .seriesMenu(...)")

for e in errors:
    print(e)
if errors:
    print(f"\n{len(errors)} problem(s). See tools/check_series_menu.py.")
    sys.exit(1)
print("Series menus: all use the shared builder.")
