#!/usr/bin/env python3
"""Minimal read-only WebDAV server for simulator tests (PROPFIND Depth 0/1,
GET with Range, HEAD). Usage: webdav_serve.py <folder> [port]. Test use only."""
import os, sys, email.utils, urllib.parse, html
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler

ROOT = os.path.abspath(sys.argv[1]); PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8095

class H(SimpleHTTPRequestHandler):
    def __init__(self, *a, **k): super().__init__(*a, directory=ROOT, **k)
    def local(self):
        p = urllib.parse.unquote(urllib.parse.urlparse(self.path).path)
        full = os.path.abspath(os.path.join(ROOT, p.lstrip('/')))
        return full if full.startswith(ROOT) else None
    def entry(self, href, full):
        st = os.stat(full); d = os.path.isdir(full)
        rt = '<d:resourcetype><d:collection/></d:resourcetype>' if d else '<d:resourcetype/>'
        ln = '' if d else f'<d:getcontentlength>{st.st_size}</d:getcontentlength>'
        lm = email.utils.formatdate(st.st_mtime, usegmt=True)
        return f'<d:response><d:href>{html.escape(href)}</d:href><d:propstat><d:prop>{rt}{ln}<d:getlastmodified>{lm}</d:getlastmodified></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
    def do_PROPFIND(self):
        full = self.local()
        if not full or not os.path.exists(full): self.send_error(404); return
        base = urllib.parse.urlparse(self.path).path
        if os.path.isdir(full) and not base.endswith('/'): base += '/'
        parts = [self.entry(base, full)]
        if os.path.isdir(full) and self.headers.get('Depth', '1') != '0':
            for name in sorted(os.listdir(full)):
                child = os.path.join(full, name)
                parts.append(self.entry(base + urllib.parse.quote(name) + ('/' if os.path.isdir(child) else ''), child))
        body = ('<?xml version="1.0" encoding="utf-8"?><d:multistatus xmlns:d="DAV:">' + ''.join(parts) + '</d:multistatus>').encode()
        self.send_response(207); self.send_header('Content-Type', 'application/xml; charset=utf-8')
        self.send_header('Content-Length', str(len(body))); self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        full = self.local(); rng = self.headers.get('Range')
        if not full or not os.path.isfile(full) or not rng: return super().do_GET()
        size = os.path.getsize(full); a, b = rng.replace('bytes=', '').split('-')
        start = int(a) if a else size - int(b); end = min(size - 1, int(b)) if (a and b) else size - 1
        with open(full, 'rb') as f: f.seek(start); data = f.read(end - start + 1)
        self.send_response(206); self.send_header('Content-Range', f'bytes {start}-{end}/{size}')
        self.send_header('Content-Length', str(len(data))); self.end_headers(); self.wfile.write(data)
    def log_message(self, *a): pass

ThreadingHTTPServer(('0.0.0.0', PORT), H).serve_forever()
