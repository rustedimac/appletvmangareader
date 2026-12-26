#!/usr/bin/env python3
"""Generates the app's brand colours from docs/colors/tokens.json.

John, 2026-12-06: Quiet tint on iPhone and iPad (system grounds and labels,
violet tint, orange only for reading progress), Brand surfaces on Apple TV
(midnight and ivory grounds), no gradients in the interface.

Writes, for each platform, one colour set per role (Any + Dark) into that
platform's own asset catalog, so Light/Dark and the Apple TV split stay
automatic:

  iPhone and iPad  App/Sources-iOS/Assets.xcassets/Brand/   (quietTint)
  Apple TV         App/Resources/Assets.xcassets/Brand/     (brandSurfaces)

and App/Sources/Shared/Design/AppColor.swift, the one Swift namespace views
use (`AppColor.tintFill`, `AppColor.progress`, ...). `tint` becomes the
catalog's AccentColor, so `.tint`, `Color.accentColor` and system controls
follow it with no code change.

iPhone and iPad keep Apple's own grounds, labels and status colours (that is
what Quiet tint means), so only the brand roles are generated there. Status
colours (success, warning, error, info) stay Apple's system colours on every
platform; only `successText` and `errorText`, Apple's green and red
deepened for text, are generated.

Never edit the colour sets or AppColor.swift by hand: change tokens.json and
run this again.

Run:   python3 tools/make_color_assets.py           (writes)
       python3 tools/make_color_assets.py --check   (CI: fails if out of date)
"""
import json
import pathlib
import shutil
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
TOKENS = REPO / "docs" / "colors" / "tokens.json"
SWIFT = REPO / "App" / "Sources" / "Shared" / "Design" / "AppColor.swift"

# Roles every platform gets: (token key, Swift name, colour set name, doc).
BRAND_ROLES = [
    ("tint", None, "AccentColor",
     "The tint (AccentColor): links, icons, switches, selection. Use `.tint` or `Color.accentColor`."),
    ("tintFill", "tintFill", "TintFill",
     "Fill of a filled (prominent) button. Deeper than the tint so a label on it passes 4.5:1."),
    ("onTintFill", "onTintFill", "OnTintFill",
     "Label on `tintFill`."),
    ("tintSoft", "tintSoft", "TintSoft",
     "Quiet tinted ground: a selected chip, a soft tinted button."),
    ("onTintSoft", "onTintSoft", "OnTintSoft",
     "Text and glyphs on `tintSoft`."),
    ("selection", "selection", "Selection",
     "Selected-row ground."),
    ("focus", "focus", "Focus",
     "Focus ring (Apple TV focus, iPad keyboard focus)."),
    ("progress", "progress", "Progress",
     "Reading progress on covers and sliders. Orange means where you are in a book, nothing else."),
    ("progressOnPage", "progressOnPage", "ProgressOnPage",
     "Reading progress drawn on a plain Light page (orange is too light there)."),
    ("progressTrack", "progressTrack", "ProgressTrack",
     "Track behind a progress bar on a plain page."),
    ("badge", "badge", "Badge",
     "Unread-count badge."),
    ("onBadge", "onBadge", "OnBadge",
     "Number on `badge`."),
    ("accentText", "accentText", "AccentText",
     "Orange text (reading progress words, \"3 new\")."),
    ("successText", "successText", "SuccessText",
     "Green text for a good status (signed in, up to date): Apple's green, deepened in Light so it passes 4.5:1 as text. Status glyphs use it too, never `.green`. John, 2026-12-06."),
    ("errorText", "errorText", "ErrorText",
     "Red text for warnings and failures (\"Not signed in\", a failed download): Apple's red, deepened in Light so it passes 4.5:1 as text. Status glyphs use it too, never `.red`. John, 2026-12-06: warnings are red, orange stays reading progress."),
]

# Apple TV only (Brand surfaces): the midnight / ivory grounds and labels.
SURFACE_ROLES = [
    ("bg", "background", "Background", "Page ground."),
    ("bgGrouped", "groupedBackground", "GroupedBackground", "Ground behind grouped cards."),
    ("card", "card", "Card", "Card and row ground."),
    ("cardRaised", "cardRaised", "CardRaised", "A card on a card."),
    ("fill", "fill", "Fill", "Neutral control fill."),
    ("separator", "separator", "Separator", "Hairlines between rows."),
    ("glass", "glass", "Glass", "Tint of a glass plate."),
    ("label", "label", "Label", "Primary text."),
    ("label2", "secondaryLabel", "SecondaryLabel", "Secondary text."),
    ("label3", "tertiaryLabel", "TertiaryLabel", "Tertiary text and placeholders (not body text)."),
    ("disabledFill", "disabledFill", "DisabledFill", "Fill of a disabled control."),
    ("onDisabled", "onDisabled", "OnDisabled", "Label on `disabledFill`."),
]

CATALOGS = [
    # (folder, token set, roles, label)
    (REPO / "App" / "Sources-iOS" / "Assets.xcassets", "quietTint", BRAND_ROLES, "iPhone and iPad"),
    (REPO / "App" / "Resources" / "Assets.xcassets", "brandSurfaces", BRAND_ROLES + SURFACE_ROLES, "Apple TV"),
]

GROUP = "Brand"


def components(hex_value):
    h = hex_value.lstrip("#")
    if len(h) != 6:
        sys.exit(f"error: {hex_value} is not a #RRGGBB colour")
    r, g, b = (int(h[i:i + 2], 16) for i in (0, 2, 4))
    # Hex components keep the exact sRGB byte (no rounding through decimals).
    return {"red": f"0x{r:02X}", "green": f"0x{g:02X}", "blue": f"0x{b:02X}", "alpha": "1.000"}


def colorset(light, dark):
    entry = lambda value: {"color-space": "srgb", "components": components(value)}
    return {
        "colors": [
            {"color": entry(light), "idiom": "universal"},
            {"appearances": [{"appearance": "luminosity", "value": "dark"}],
             "color": entry(dark), "idiom": "universal"},
        ],
        "info": {"author": "xcode", "version": 1},
    }


def dump(obj):
    return json.dumps(obj, indent=2) + "\n"


def planned_files(tokens):
    """Returns {path: text} for every generated file."""
    files = {}
    for folder, token_set, roles, _ in CATALOGS:
        scheme = tokens["semantic"][token_set]
        group = folder / GROUP
        files[group / "Contents.json"] = dump({"info": {"author": "xcode", "version": 1}})
        for key, _, name, _ in roles:
            light, dark = scheme["light"].get(key), scheme["dark"].get(key)
            if not light or not dark:
                sys.exit(f"error: tokens.json {token_set} has no light/dark `{key}`")
            files[group / f"{name}.colorset" / "Contents.json"] = dump(colorset(light, dark))
    files[SWIFT] = swift_source()
    return files


def swift_source():
    def lines(roles):
        out = []
        for _, swift, name, doc in roles:
            if swift is None:
                continue
            out.append(f"    /// {doc}")
            out.append(f"    static let {swift} = Color(\"{name}\")")
        return out

    return "\n".join([
        "// Generated by tools/make_color_assets.py from docs/colors/tokens.json.",
        "// Don't edit by hand: change tokens.json and run the script again.",
        "",
        "import SwiftUI",
        "",
        "/// The app's brand colours (docs/DESIGN_GUIDE.md, \"Colour\").",
        "/// iPhone and iPad use Quiet tint: Apple's grounds, labels and status",
        "/// colours, a violet tint, orange only for reading progress. Apple TV",
        "/// uses Brand surfaces: midnight and ivory grounds as well. The tint",
        "/// itself is the catalog's AccentColor, so `.tint` and `Color.accentColor`",
        "/// already follow it. Status text and glyphs use `successText` / `errorText`, not `.green` / `.red`.",
        "enum AppColor {",
        *lines(BRAND_ROLES),
        "",
        "    #if os(tvOS)",
        "    // Brand surfaces (Apple TV only).",
        *lines(SURFACE_ROLES),
        "    #endif",
        "}",
        "",
    ])


def main():
    check = "--check" in sys.argv[1:]
    tokens = json.loads(TOKENS.read_text(encoding="utf-8"))
    files = planned_files(tokens)
    stale = []
    for path, text in files.items():
        current = path.read_text(encoding="utf-8") if path.exists() else None
        if current != text:
            stale.append(path)
            if not check:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(text, encoding="utf-8")
    # Colour sets for roles no longer in tokens.json.
    for folder, *_ in CATALOGS:
        group = folder / GROUP
        if not group.exists():
            continue
        for child in group.iterdir():
            if child.suffix == ".colorset" and child / "Contents.json" not in files:
                stale.append(child)
                if not check:
                    shutil.rmtree(child)
    rel = lambda p: p.relative_to(REPO)
    if check:
        if stale:
            for p in stale:
                print(f"error: {rel(p)} is out of date with docs/colors/tokens.json")
            print("\nRun: python3 tools/make_color_assets.py")
            sys.exit(1)
        print("Colour assets match tokens.json.")
        return
    for p in stale:
        print(f"wrote {rel(p)}")
    print(f"{len(files)} files checked, {len(stale)} changed.")


if __name__ == "__main__":
    main()
