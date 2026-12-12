#!/usr/bin/env python3
"""Draws the iPhone and iPad launch screen's mark (LaunchMark.pdf).

The launch screen (App/Sources-iOS/Launch/LaunchScreen.storyboard) is the
launch splash's first frame: the iOS icon pose of the logo, in the splash's
1024-unit square. LaunchMark-frame0.svg is that frame, taken from the logo
masters (v6.40) at the splash motion's 0 ms positions (the same numbers as
LaunchSplashMark). Rebuild the PDF after changing either:

    pip install cairosvg
    python3 tools/launch/make_launch_mark.py

The backdrop (LaunchBackdrop.png) is the logo package's
0_background_dark_gradient.png, unchanged.
"""
import pathlib

import cairosvg

HERE = pathlib.Path(__file__).resolve().parent
OUT = HERE.parent.parent / "App/Sources-iOS/Assets.xcassets/LaunchMark.imageset/LaunchMark.pdf"

cairosvg.svg2pdf(url=str(HERE / "LaunchMark-frame0.svg"), write_to=str(OUT))
print(OUT)
