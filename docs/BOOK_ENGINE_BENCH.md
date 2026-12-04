# EPUB engine benchmark

Which way of drawing EPUB text is fastest on each platform? John
(2026-12-04): "whichever's the fastest on each platform is better for the
user experience." This benchmark gives the numbers for that choice
(decision 9 in the EPUB plan). It is a developer tool: the code only exists
in a build made with the `BOOK_BENCH` condition and never ships.

## The three engines

| Engine | What it is | Platforms |
|---|---|---|
| `native` | Today's reader: our HTML parser, TextKit 1 pagination, the page drawn as a picture (`BookLayoutEngine`, `BookPageCanvasView`) | iPhone, iPad, Apple TV |
| `textkit2` | Real text: the same parser and attributed text, paginated with TextKit 2 and shown in one read-only text view per column (selectable on iPhone and iPad) | iPhone, iPad, Apple TV |
| `webkit` | A minimal web reader: the chapter's own XHTML in a `WKWebView`, paged with CSS columns, the book's scripts off, its stylesheets and fonts on | iPhone, iPad (tvOS has no WebKit) |

All three use the same column width, margins, text size and line height.

## What is measured

Per book, per engine, one engine per app launch, three launches each (the
table shows the median):

- **Open the book**: from the unpacked EPUB to the first page of the first
  real chapter on screen. For WebKit the first book of a launch includes
  starting the web content process.
- **Open a long chapter**: the same for the book's biggest chapter, three
  times per launch.
- **Page turn**: 40 turns in that chapter, each timed until the next display
  frame (so about one frame, 8 to 17 ms, is the floor). Typical (median) and
  the slowest 5%.
- **Text size change**: laying the chapter out again one size larger.
- **Memory**: what the app's own footprint grew by. WebKit's page lives in a
  separate web content process; `run.sh` samples its size from the Mac and
  the report lists it on its own line.

Energy isn't measured here: it needs a real device (Instruments, or
Settings, Battery after a fixed session).

Unpacking the EPUB (unzip) is the same work for every engine and is left
out.

## Books

`tools/book-bench/fetch_books.py` downloads them to
`~/Developer/Agentic/_bookbench/books` with their sources and licences in
`SOURCES.md`: a plain novel, an illustrated novel, a book with publisher CSS
and embedded fonts, long chapters, Japanese with ruby and vertical writing,
and a fixed-layout book. All are published public-domain or Creative Commons
works (IDPF's EPUB 3 samples and Project Gutenberg). They are local test
material: never committed, never shipped, never in screenshots for the
store.

## Running it (the Mac, through the queue)

```
QUEUE=~/Developer/Agentic/_ci/mac_slot.py
python3 $QUEUE build -- tools/book-bench/run.sh build ios
python3 $QUEUE build -- tools/book-bench/run.sh build tv
python3 $QUEUE run --sim <UDID> --lock ~/Developer/Agentic/_bookbench/dd-ios -- \
    tools/book-bench/run.sh sim ios <UDID> iphone
python3 $QUEUE run --sim <UDID> --lock ~/Developer/Agentic/_bookbench/dd-tv -- \
    tools/book-bench/run.sh sim tv <UDID> appletv
tools/book-bench/run.sh report
```

The build is Release (a Debug build would make our Swift parser look far
slower than it is next to WebKit, which is always optimized). Use your own
simulators and delete them afterwards with `mac_slot.py delete-sim`.

## Reading the numbers

Simulator numbers run on the Mac's processor with the Mac's memory, so they
only rank the engines roughly. The choice uses numbers from a real iPhone,
iPad and Apple TV, which need John's go-ahead before anything is installed
on hardware. On a device, launch the bench build with the same arguments
and read `Documents/BookBench/results-<engine>.json`.

Results: see the table in the pull request that added this page, and the
plan (`plan/epub-pdf-readers.md`, section 11c) once device numbers exist.
