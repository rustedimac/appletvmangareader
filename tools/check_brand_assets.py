#!/usr/bin/env python3
"""App icon and Top Shelf images are the Ato logo files, at Apple's sizes.

The images come from John's v6.40 handoff zip (project files
design/logo/handoff-zips/Ato_logo_v6_40_handoff.zip, v6_40/Medium/exports/),
copied unchanged (App/Sources-iOS/AppIcon.icon is the zip's
v6_40/Medium/Ato.icon). The exceptions are the Apple TV Middle and Front layers
(all three sizes) and both Top Shelf images (@1x, @2x): John's 2026-12-07
square bracket frame, rendered with resvg from the zip's v6_40/Medium masters
with two edits (brackets form a 650-unit
square centred on 415, 523.5 in the masters' inner space; the wordmark group
scaled 1.2 about that centre). resvg reproduces the zip's own exports pixel
for pixel. Don't copy from the package folder: the project-files mount
adds a C2PA block to images saved there, so those copies differ. This check
keeps them right without needing that package:

- every image has the exact pixel size Xcode expects;
- the iOS icon, the Apple TV back layers and both Top Shelf images are
  opaque (no alpha channel, no tRNS chunk); front and middle layers may be
  transparent;
- no script that draws placeholder art comes back (tools/make_brand_assets.py,
  tools/make_ios_icon.py drew the old placeholders).

Standard library only. Run from the repo root: python3 tools/check_brand_assets.py
"""
import os
import struct
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BRAND = "App/Resources/Assets.xcassets/App Icon & Top Shelf Image.brandassets"
STACK = BRAND + "/App Icon.imagestack"
STORE = BRAND + "/App Icon - App Store.imagestack"

# path -> (width, height, must be opaque)
EXPECTED = {
    "App/Sources-iOS/Assets.xcassets/AppIcon.appiconset/icon-1024.png": (1024, 1024, True),
    # Icon Composer layers (v6_40/Medium/Ato.icon), iOS 26 looks.
    "App/Sources-iOS/AppIcon.icon/Assets/0_background_dark_gradient.png": (1024, 1024, True),
    BRAND + "/Top Shelf Image.imageset/top_shelf_image.png": (1920, 720, True),
    BRAND + "/Top Shelf Image.imageset/top_shelf_image@2x.png": (3840, 1440, True),
    BRAND + "/Top Shelf Image Wide.imageset/top_shelf_image_wide.png": (2320, 720, True),
    BRAND + "/Top Shelf Image Wide.imageset/top_shelf_image_wide@2x.png": (4640, 1440, True),
}
for layer, opaque in (("Back", True), ("Middle", False), ("Front", False)):
    name = layer.lower()
    base = "/%s.imagestacklayer/Content.imageset/" % layer
    EXPECTED[STACK + base + name + ".png"] = (400, 240, opaque)
    EXPECTED[STACK + base + name + "@2x.png"] = (800, 480, opaque)
    EXPECTED[STORE + base + name + ".png"] = (1280, 768, opaque)

GONE = ("tools/make_brand_assets.py", "tools/make_ios_icon.py")


def png_info(path):
    """(width, height, colour type, has tRNS) from the PNG chunks."""
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG")
    pos, width, height, ctype, trns = 8, None, None, None, False
    while pos + 8 <= len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            width, height = struct.unpack(">II", body[:8])
            ctype = body[9]
        elif kind == b"tRNS":
            trns = True
        elif kind == b"IEND":
            break
        pos += 12 + length
    return width, height, ctype, trns


def main():
    problems = []
    for rel, (w, h, opaque) in sorted(EXPECTED.items()):
        path = os.path.join(ROOT, rel)
        if not os.path.exists(path):
            problems.append("%s: missing" % rel)
            continue
        try:
            pw, ph, ctype, trns = png_info(path)
        except ValueError as e:
            problems.append("%s: %s" % (rel, e))
            continue
        if (pw, ph) != (w, h):
            problems.append("%s: %dx%d, expected %dx%d" % (rel, pw, ph, w, h))
        if opaque and (ctype in (4, 6) or trns):
            problems.append("%s: has transparency, must be opaque" % rel)
    for rel in GONE:
        if os.path.exists(os.path.join(ROOT, rel)):
            problems.append("%s: placeholder art script is back; the icons are the logo files now" % rel)
    if problems:
        print("Brand asset problems (see tools/check_brand_assets.py):")
        for p in problems:
            print("  " + p)
        return 1
    print("Brand assets OK: %d images at Apple's sizes" % len(EXPECTED))
    return 0


if __name__ == "__main__":
    sys.exit(main())
