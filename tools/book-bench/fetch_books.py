#!/usr/bin/env python3
"""Downloads and unpacks the EPUBs the engine benchmark reads.

    python3 tools/book-bench/fetch_books.py [folder]

Default folder: ~/Developer/Agentic/_bookbench/books. Each book lands
unpacked in <folder>/<name>/ (the app reads unpacked EPUBs, as
LocalArchiveCache leaves them), with the source and licence in
<folder>/SOURCES.md. Nothing here is committed or shipped: the books are
local test material only (docs/BOOK_ENGINE_BENCH.md).

Every book is a published, human-made work that is in the public domain or
under a Creative Commons licence. No commercial and no AI-made books.
"""
import io
import os
import sys
import urllib.request
import zipfile

IDPF = "https://github.com/IDPF/epub3-samples/releases/download/20230704/"

# name, what it stands for, URL, licence note, required
BOOKS = [
    ("1-novel-moby-dick", "Plain novel, many chapters",
     IDPF + "moby-dick.epub",
     "Herman Melville, Moby-Dick (public domain text); IDPF epub3-samples packaging, CC BY-SA 3.0", True),
    ("2-illustrated-alice", "Illustrated novel (a picture every few pages)",
     "https://www.gutenberg.org/ebooks/28885.epub3.images",
     "Lewis Carroll, Alice's Adventures in Wonderland, illustrated by Arthur Rackham; Project Gutenberg #28885, public domain in the USA", False),
    ("3-css-heavy-wasteland", "Publisher CSS and embedded fonts",
     IDPF + "wasteland-otf.epub",
     "T. S. Eliot, The Waste Land (public domain text); IDPF epub3-samples, CC BY-SA 3.0", True),
    ("4-long-chapter-ulysses", "Very long chapters",
     "https://www.gutenberg.org/ebooks/4300.epub3.images",
     "James Joyce, Ulysses; Project Gutenberg #4300, public domain in the USA", False),
    ("4b-long-technical-accessible-epub3", "Long technical chapters with tables and code",
     IDPF + "accessible_epub_3.epub",
     "Matt Garrish, Accessible EPUB 3 (O'Reilly); IDPF epub3-samples, CC BY-NC-SA 3.0, local testing only", True),
    ("5-japanese-ruby-kusamakura", "Japanese, vertical writing, ruby (furigana)",
     IDPF + "kusamakura-japanese-vertical-writing.epub",
     "Natsume Soseki, Kusamakura (public domain text); IDPF epub3-samples, CC BY-SA 3.0", True),
    ("6-fixed-layout-voyage-of-life", "Fixed layout (pre-paginated)",
     IDPF + "cole-voyage-of-life.epub",
     "Thomas Cole, The Voyage of Life (public domain paintings); IDPF epub3-samples, CC BY-SA 3.0", True),
]


def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": "book-bench/1.0"})
    with urllib.request.urlopen(request, timeout=120) as response:
        return response.read()


def unpack(data, folder):
    root = os.path.realpath(folder)
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        for info in archive.infolist():
            if info.is_dir():
                continue
            target = os.path.realpath(os.path.join(root, info.filename))
            if not target.startswith(root + os.sep):
                continue  # never write outside the book's folder
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(target, "wb") as out:
                out.write(archive.read(info))


def main():
    folder = os.path.expanduser(sys.argv[1] if len(sys.argv) > 1 else "~/Developer/Agentic/_bookbench/books")
    os.makedirs(folder, exist_ok=True)
    lines = ["# Benchmark books", "", "Local test material only. Never commit or ship these files.", ""]
    missing = []
    for name, role, url, licence, required in BOOKS:
        target = os.path.join(folder, name)
        if os.path.exists(os.path.join(target, "META-INF", "container.xml")):
            print(f"have  {name}")
        else:
            try:
                data = fetch(url)
                if data[:2] != b"PK":
                    raise ValueError("not an EPUB (the site returned a web page)")
                unpack(data, target)
                print(f"got   {name} ({len(data) // 1024} KB)")
            except Exception as error:  # noqa: BLE001 - report and go on
                print(f"FAILED {name}: {error}", file=sys.stderr)
                if required:
                    missing.append(name)
                continue
        lines.append(f"- **{name}**: {role}. {licence}. <{url}>")
    with open(os.path.join(folder, "SOURCES.md"), "w") as out:
        out.write("\n".join(lines) + "\n")
    if missing:
        sys.exit("Missing required books: " + ", ".join(missing))


if __name__ == "__main__":
    main()
