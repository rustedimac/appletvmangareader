#!/usr/bin/env python3
"""Join the site into one HTML file with the CSS and JS inlined.

    python3 website/tools/bundle.py out.html             # a whole page
    python3 website/tools/bundle.py out.html --fragment  # no <html>/<head>/<body>

The fragment form is for hosts that wrap the page themselves (the
claude.ai preview). The site itself needs no build: open index.html.
"""
import base64
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TYPES = {".woff2": "font/woff2", ".svg": "image/svg+xml", ".png": "image/png", ".ico": "image/x-icon"}


def data_uri(rel):
    """Inline a font or image so the single file works anywhere."""
    path = ROOT / rel
    return f"data:{TYPES[path.suffix]};base64," + base64.b64encode(path.read_bytes()).decode()


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 1:
        sys.exit(__doc__)
    fragment = "--fragment" in sys.argv
    html = (ROOT / "index.html").read_text(encoding="utf-8")
    css = "\n".join((ROOT / "css" / n).read_text(encoding="utf-8") for n in ("tokens.css", "site.css"))
    js = (ROOT / "js" / "site.js").read_text(encoding="utf-8")
    title = re.search(r"<title>.*?</title>", html, re.S).group(0)
    body = re.search(r"<!-- page:start -->(.*)<!-- page:end -->", html, re.S).group(1)
    css = re.sub(r'url\("\.\./(fonts/[^"]+)"\)', lambda m: f'url("{data_uri(m.group(1))}")', css)
    body = re.sub(r'src="(brand/[^"]+)"', lambda m: f'src="{data_uri(m.group(1))}"', body)
    page = f"{title}\n<style>\n{css}</style>\n{body}\n<script>\n{js}</script>\n"
    if fragment:
        page = '<meta name="claude:viewport-fit-sides" content="cover">\n' + page
    else:
        head = html.split("<!-- page:start -->")[0]
        head = re.sub(r'<link rel="(stylesheet|preload)"[^>]*>\n', "", head).replace(title + "\n", "")
        head = re.sub(r'href="(brand/[^"]+)"', lambda m: f'href="{data_uri(m.group(1))}"', head)
        page = head + page + "</body>\n</html>\n"
    pathlib.Path(args[0]).write_text(page, encoding="utf-8")


if __name__ == "__main__":
    main()
