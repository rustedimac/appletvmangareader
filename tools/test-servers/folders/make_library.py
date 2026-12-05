#!/usr/bin/env python3
"""Code-drawn test library for Folder covers (docs/FOLDERS.md): PDFs drawn
with PDF operators, EPUBs (EPUB 3 cover-image, EPUB 2 meta cover, SVG
first page) and CB7s (LZMA2, one password-protected) whose pictures are
flat shapes drawn pixel by pixel. No real books, no AI art.

    python3 make_library.py <folder>     # CB7s need 7zz/7z on the PATH
    python3 webdav_serve.py <folder> 8095

Then add a Folder server at http://localhost:8095/ (simulators), e.g. with
MR_ADD_SERVERS='[{"kind":"folder","name":"Test Shelf","url":"http://localhost:8095/"}]'."""
import os, sys, zlib, struct, zipfile, subprocess, math, random
OUT = os.path.abspath(sys.argv[1]); random.seed(7)

def png(w, h, painter):
    rows = []
    for y in range(h):
        row = bytearray(b'\x00')
        for x in range(w): row += bytes(painter(x, y))
        rows.append(bytes(row))
    def ch(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    return b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(b''.join(rows), 6)) + ch(b'IEND', b'')

def cover_painter(bg, fg, accent, shape):
    def p(x, y):
        u, v = x / 300, y / 450
        if shape == 'sun' and (u - .5) ** 2 + (v - .38) ** 2 < .06: return accent
        if shape == 'waves' and abs(v - .62 - .04 * math.sin(u * 12)) < .025: return accent
        if shape == 'stripes' and int((u + v) * 10) % 2 == 0 and .2 < v < .8: return accent
        if v > .82: return fg
        if .08 < v < .14 and .1 < u < .9: return fg
        return bg
    return p

def page_painter(i, accent):
    def p(x, y):
        # four panels with gutters, a different shape in each
        if x % 150 < 6 or y % 225 < 6: return (250, 250, 248)
        px, py = (x % 150) / 150, (y % 225) / 225
        k = (x // 150) + 2 * (y // 225) + i
        if k % 3 == 0 and (px - .5) ** 2 + (py - .5) ** 2 < .08: return accent
        if k % 3 == 1 and abs(px - py) < .06: return accent
        if k % 3 == 2 and .3 < px < .7 and .3 < py < .7: return accent
        return (232, 230, 224)
    return p

def pdf(path, title, color, pages=3, noise=0):
    objs = []
    def add(b): objs.append(b); return len(objs)
    font = add(b'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>')
    kids = []
    pages_id = len(objs) + 1 + 0  # placeholder fixed below
    content_ids = []
    r, g, b = [c / 255 for c in color]
    for n in range(pages + noise):
        if n == 0:
            s = (f'{r:.3f} {g:.3f} {b:.3f} rg 0 0 400 600 re f 1 1 1 rg 40 380 320 6 re f '
                 f'1 1 1 rg 200 250 m 260 250 l 230 300 l f '
                 f'BT /F1 34 Tf 1 1 1 rg 40 420 Td ({title}) Tj ET '
                 f'BT /F1 14 Tf 1 1 1 rg 40 60 Td (A test book drawn in code) Tj ET').encode()
        elif n < pages:
            s = (f'0 0 0 rg BT /F1 14 Tf 40 540 Td (Chapter {n}) Tj ET '
                 + ''.join(f'BT /F1 10 Tf 40 {500 - k * 16} Td (Line {k + 1} of a code-made page.) Tj ET ' for k in range(25))).encode()
        else:
            raw = bytes(random.getrandbits(8) for _ in range(256 * 256 * 3))
            img = add(b'<< /Type /XObject /Subtype /Image /Width 256 /Height 256 /ColorSpace /DeviceRGB /BitsPerComponent 8 /Length %d >>\nstream\n' % len(raw) + raw + b'\nendstream')
            s = b'q 400 0 0 600 0 0 cm /Im0 Do Q'
            content_ids.append(('img', img))
        cid = add(b'<< /Length %d >>\nstream\n' % len(s) + s + b'\nendstream')
        content_ids.append(('c', cid))
    # pages
    page_ids = []
    pending = []
    for kind, oid in content_ids:
        if kind == 'img': pending.append(oid); continue
        res = b'<< /Font << /F1 %d 0 R >>' % font
        if pending: res += b' /XObject << /Im0 %d 0 R >>' % pending.pop()
        res += b' >>'
        page_ids.append((oid, res))
    root_pages = len(objs) + len(page_ids) + 1
    pids = []
    for oid, res in page_ids:
        pids.append(add(b'<< /Type /Page /Parent %d 0 R /MediaBox [0 0 400 600] /Contents %d 0 R /Resources %s >>' % (root_pages, oid, res)))
    assert add(b'<< /Type /Pages /Kids [' + b' '.join(b'%d 0 R' % p for p in pids) + b'] /Count %d >>' % len(pids)) == root_pages
    catalog = add(b'<< /Type /Catalog /Pages %d 0 R >>' % root_pages)
    out = bytearray(b'%PDF-1.4\n'); offs = []
    for i, o in enumerate(objs):
        offs.append(len(out)); out += b'%d 0 obj\n' % (i + 1) + o + b'\nendobj\n'
    x = len(out)
    out += b'xref\n0 %d\n0000000000 65535 f \n' % (len(objs) + 1) + b''.join(b'%010d 00000 n \n' % o for o in offs)
    out += b'trailer\n<< /Size %d /Root %d 0 R >>\nstartxref\n%d\n%%%%EOF\n' % (len(objs) + 1, catalog, x)
    os.makedirs(os.path.dirname(path), exist_ok=True); open(path, 'wb').write(out)

def epub(path, title, cover_png, style):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with zipfile.ZipFile(path, 'w') as z:
        z.writestr(zipfile.ZipInfo('mimetype'), 'application/epub+zip')
        z.writestr('META-INF/container.xml', '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>')
        meta = '<meta name="cover" content="img-front"/>' if style == 'epub2' else ''
        props = ' properties="cover-image"' if style == 'epub3' else ''
        first = 'text/cover.xhtml' if style == 'svg' else 'text/ch1.xhtml'
        manifest = (f'<item id="logo" href="images/logo.png" media-type="image/png"/>'
                    f'<item id="img-front" href="images/front.png" media-type="image/png"{props}/>'
                    f'<item id="cov" href="text/cover.xhtml" media-type="application/xhtml+xml"/>'
                    f'<item id="ch1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>')
        spine = '<itemref idref="cov"/><itemref idref="ch1"/>' if style == 'svg' else '<itemref idref="ch1"/>'
        z.writestr('OEBPS/content.opf', f'<?xml version="1.0" encoding="UTF-8"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">test-{title}</dc:identifier><dc:title>{title}</dc:title><dc:language>en</dc:language>{meta}</metadata><manifest>{manifest}</manifest><spine>{spine}</spine></package>')
        z.writestr('OEBPS/images/logo.png', png(40, 40, lambda x, y: (120, 120, 120)))
        z.writestr('OEBPS/images/front.png', cover_png)
        z.writestr('OEBPS/text/cover.xhtml', '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:xlink="http://www.w3.org/1999/xlink"><body><svg><image width="300" height="450" xlink:href="../images/front.png"/></svg></body></html>')
        z.writestr('OEBPS/text/ch1.xhtml', f'<html xmlns="http://www.w3.org/1999/xhtml"><body><h1>{title}</h1>' + ''.join(f'<p>Paragraph {i} of a code-made test book.</p>' for i in range(40)) + '</body></html>')

SEVEN_ZIP = next((t for t in ('7zz', '7z', '7za') if subprocess.run(['which', t], capture_output=True).returncode == 0), None)

def cb7(path, accent, pages=6, extra=None):
    if not SEVEN_ZIP:
        print('no 7z tool: skipping', path); return
    tmp = path + '.d'; os.makedirs(tmp, exist_ok=True)
    for i in range(pages):
        painter = cover_painter((30, 30, 40), (240, 240, 240), accent, 'stripes') if i == 0 else page_painter(i, accent)
        open(os.path.join(tmp, f'{i + 1:03d}.png'), 'wb').write(png(300, 450, painter))
    open(os.path.join(tmp, 'ComicInfo.xml'), 'w').write('<ComicInfo><Genre>Adventure</Genre><AgeRating>Everyone</AgeRating></ComicInfo>')
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if os.path.exists(path): os.remove(path)
    subprocess.run([SEVEN_ZIP, 'a', '-bd', '-m0=lzma2'] + (extra or []) + [path, tmp + '/*'], check=True, stdout=subprocess.DEVNULL)
    subprocess.run(['rm', '-rf', tmp])

pdf(f'{OUT}/Books/Harbor Notes.pdf', 'Harbor Notes', (24, 110, 120))
pdf(f'{OUT}/Books/Night Train.pdf', 'Night Train', (40, 40, 90), pages=3, noise=30)
pdf(f'{OUT}/Books/Field Recipes/Field Recipes 1.pdf', 'Field Recipes', (170, 80, 40))
pdf(f'{OUT}/Books/Field Recipes/Field Recipes 2.pdf', 'Field Recipes 2', (170, 80, 40))
epub(f'{OUT}/Books/Paper Lanterns.epub', 'Paper Lanterns', png(300, 450, cover_painter((200, 60, 50), (250, 235, 210), (250, 200, 80), 'sun')), 'epub3')
epub(f'{OUT}/Books/Old Clockwork.epub', 'Old Clockwork', png(300, 450, cover_painter((60, 90, 60), (230, 220, 190), (200, 170, 90), 'stripes')), 'epub2')
epub(f'{OUT}/Books/Tide Tables.epub', 'Tide Tables', png(300, 450, cover_painter((30, 70, 130), (230, 240, 250), (120, 200, 230), 'waves')), 'svg')
cb7(f'{OUT}/Comics/Moth and Lamp/Vol 1.cb7', (230, 160, 40))
cb7(f'{OUT}/Comics/Moth and Lamp/Vol 2.cb7', (230, 160, 40))
cb7(f'{OUT}/Comics/Tidepools.cb7', (60, 170, 160))
cb7(f'{OUT}/Comics/Locked.cb7', (150, 150, 150), pages=2, extra=['-pabc', '-mhe=on'])
print('ok')
