#!/usr/bin/env python3
"""Rebuilds the two EPUB test fixtures from real public-domain material
(docs/TEST_SAMPLES.md):

  Fixtures/book-text.epub      Alice's Adventures in Wonderland (Lewis Carroll,
                               1865), opening of chapters I and II, with one
                               Tenniel illustration. EPUB 3 nav with a nested
                               anchor entry, a landmarks nav, a space in a file
                               name, a stylesheet and a head title that must
                               not show.
  Fixtures/book-pictures.epub  Two of John Tenniel's Alice illustrations as
                               picture pages. EPUB 2 with an NCX.

Pictures: Project Gutenberg eBook #114 ("The Tenniel Illustrations for
Carroll's Alice in Wonderland"), files byte-identical:
  https://www.gutenberg.org/files/114/114-h/images/alice02a.gif  (White Rabbit)
  https://www.gutenberg.org/files/114/114-h/images/alice03a.gif  (tiny door)
Text: the 1865 text (public domain), from Project Gutenberg eBook #11.
The Project Gutenberg name and licence header are not reused (their rule
for changed copies).

    python3 tools/fixtures/make_book_epubs.py <folder with alice02a.gif and alice03a.gif>

Both are stored (not deflated) ZIPs so they unpack on every platform."""
import os, sys, zipfile

SRC = sys.argv[1]
OUT = os.path.join(os.path.dirname(__file__), '..', '..', 'Packages', 'MangaCore', 'Tests', 'MangaCoreTests', 'Fixtures')
rabbit = open(os.path.join(SRC, 'alice02a.gif'), 'rb').read()
door = open(os.path.join(SRC, 'alice03a.gif'), 'rb').read()
assert rabbit[:6] == b'GIF87a' and door[:6] == b'GIF87a'

def write(name, files):
    with zipfile.ZipFile(os.path.join(OUT, name), 'w', zipfile.ZIP_STORED) as z:
        for path, data in files:
            info = zipfile.ZipInfo(path, date_time=(2026, 12, 6, 0, 0, 0))
            z.writestr(info, data if isinstance(data, bytes) else data.encode('utf-8'))

CONTAINER = '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="%s" media-type="application/oebps-package+xml"/></rootfiles>
</container>
'''

write('book-text.epub', [
    ('mimetype', 'application/epub+zip'),
    ('META-INF/container.xml', CONTAINER % 'OEBPS/content.opf'),
    ('OEBPS/content.opf', '''<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">alice-test-excerpt</dc:identifier>
    <dc:title>Alice's Adventures in Wonderland</dc:title>
    <dc:creator>Lewis Carroll</dc:creator>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="c1" href="text/chapter%201.xhtml" media-type="application/xhtml+xml"/>
    <item id="c2" href="text/chapter2.xhtml" media-type="application/xhtml+xml"/>
    <item id="img" href="images/rabbit.gif" media-type="image/gif"/>
    <item id="css" href="style.css" media-type="text/css"/>
  </manifest>
  <spine><itemref idref="c1"/><itemref idref="c2"/></spine>
</package>
'''),
    ('OEBPS/nav.xhtml', '''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>Contents</title></head>
<body>
<nav epub:type="toc" id="toc"><h1>Contents</h1>
<ol>
  <li><a href="text/chapter%201.xhtml">Chapter I: Down the Rabbit-Hole</a></li>
  <li><a href="text/chapter2.xhtml">Chapter II: The Pool of Tears</a>
    <ol><li><a href="text/chapter2.xhtml#curiouser">Curiouser and curiouser!</a></li></ol>
  </li>
</ol>
</nav>
<nav epub:type="landmarks"><ol><li><a href="text/chapter2.xhtml">Start</a></li></ol></nav>
</body></html>
'''),
    ('OEBPS/text/chapter 1.xhtml', '''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Alice's Adventures in Wonderland, Chapter I</title>
<link rel="stylesheet" href="../style.css"/></head>
<body><h1>Down the Rabbit-Hole</h1>
<p>Alice was beginning to get very tired of sitting by her sister on the bank, and of having nothing to do: once or twice she had peeped into the book her sister was reading, but it had no pictures or conversations in it, “and what is the use of a book,” thought Alice “without pictures or conversations?”</p>
<p>There was nothing so <i>very</i> remarkable in that; nor did Alice think it so <i>very</i> much out of the way to hear the Rabbit say to itself, “Oh dear! Oh dear! I shall be late!”</p>
<p><img src="../images/rabbit.gif" alt="White Rabbit checking watch"/></p>
</body></html>
'''),
    ('OEBPS/text/chapter2.xhtml', '''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Chapter II</title></head>
<body><h1>The Pool of Tears</h1><p id="curiouser">“Curiouser and curiouser!” cried Alice (she was so much surprised, that for the moment she quite forgot how to speak good English).</p></body></html>
'''),
    ('OEBPS/images/rabbit.gif', rabbit),
    ('OEBPS/style.css', 'p{}'),
])

PAGE = '''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Page %d</title></head>
<body><div><img src="img/00%d.gif" alt="%s"/></div></body></html>
'''
write('book-pictures.epub', [
    ('mimetype', 'application/epub+zip'),
    ('META-INF/container.xml', CONTAINER % 'content.opf'),
    ('content.opf', '''<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Tenniel's Alice Illustrations</dc:title><dc:creator>John Tenniel</dc:creator><dc:identifier id="id">tenniel-pictures</dc:identifier></metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="p1" href="p1.xhtml" media-type="application/xhtml+xml"/>
    <item id="p2" href="p2.xhtml" media-type="application/xhtml+xml"/>
    <item id="i1" href="img/001.gif" media-type="image/gif"/>
    <item id="i2" href="img/002.gif" media-type="image/gif"/>
  </manifest>
  <spine toc="ncx"><itemref idref="p1"/><itemref idref="p2"/></spine>
</package>
'''),
    ('toc.ncx', '''<?xml version="1.0" encoding="utf-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><navMap>
<navPoint id="a" playOrder="1"><navLabel><text>White Rabbit</text></navLabel><content src="p1.xhtml"/></navPoint>
<navPoint id="b" playOrder="2"><navLabel><text>The Tiny Door</text></navLabel><content src="p2.xhtml"/></navPoint>
</navMap></ncx>
'''),
    ('p1.xhtml', PAGE % (1, 1, 'White Rabbit checking watch')),
    ('p2.xhtml', PAGE % (2, 2, 'Alice finding tiny door behind curtain')),
    ('img/001.gif', rabbit),
    ('img/002.gif', door),
])
print('wrote book-text.epub and book-pictures.epub')
