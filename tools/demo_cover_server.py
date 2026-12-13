#!/usr/bin/env python3
"""Serves demo series covers for GridScrollSpeedUITests (docs/MEASURING.md).

Any path ending in /<n>.jpg answers with one of the reader tutorial's
Pepper&Carrot pages (CC BY 4.0, David Revoy), at one of three sizes like real
servers hand out: 350x500 (Kavita-sized), 700x1000 and 1200x1660 (a big
source scan). Every URL is a different cover to the app, so a new path prefix
per run starts with nothing on the app's disk.

    python3 tools/demo_cover_server.py [--port 8765] [--latency-ms 15]

macOS only (uses sips). Stops with Ctrl-C.
"""
import argparse
import os
import subprocess
import tempfile
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
PAGES = os.path.join(HERE, "..", "App", "Resources", "Tutorial")
SIZES = [(350, 500), (700, 1000), None]  # None: the page as it is (1200x1660)


def make_covers(out):
    covers = []
    pages = sorted(f for f in os.listdir(PAGES) if f.endswith(".jpg"))
    for size in SIZES:
        for page in pages:
            src = os.path.join(PAGES, page)
            if size is None:
                covers.append(open(src, "rb").read())
                continue
            dst = os.path.join(out, f"{size[0]}-{page}")
            subprocess.run(["sips", "-z", str(size[1]), str(size[0]), src, "--out", dst],
                           check=True, capture_output=True)
            covers.append(open(dst, "rb").read())
    return covers


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--latency-ms", type=int, default=15)
    args = ap.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        covers = make_covers(tmp)

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                name = self.path.rsplit("/", 1)[-1].split("?")[0]
                if not name.endswith(".jpg") or not name[:-4].isdigit():
                    self.send_error(404)
                    return
                time.sleep(args.latency_ms / 1000)
                body = covers[int(name[:-4]) % len(covers)]
                self.send_response(200)
                self.send_header("Content-Type", "image/jpeg")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *a):
                pass

        server = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
        print(f"covers on http://127.0.0.1:{args.port}/ ({len(covers)} images)", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
