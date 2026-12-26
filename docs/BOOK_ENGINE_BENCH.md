# EPUB engine benchmark

Which way of drawing EPUB text is fastest on each platform? John
(2026-12-04): "whichever's the fastest on each platform is better for the
user experience." This benchmark gives the numbers for that choice
(an EPUB engine decision). It is a developer tool: the code only exists
in a build made with the `BOOK_BENCH` condition and never ships.

## The three engines

| Engine | What it is | Platforms |
|---|---|---|
| `native` | Our HTML parser, TextKit 1 pagination, the page drawn as a picture (`BookTextKit1Columns`, `BookPageCanvasView`) | iPhone, iPad, Apple TV |
| `textkit2` | Apple TV's reader: the same parser, attributed text and drawn page, paginated with TextKit 2 (`BookTextKit2Columns`). The results below are from its first version, which showed each column in a read-only text view | iPhone, iPad, Apple TV |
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
and read `Documents/BookBench/results-<engine>.json` (on a real Apple TV, `Library/Caches/BookBench/`: tvOS does not keep an app's Documents folder).

## Results: real devices, 2026-12-05

Release build with `BOOK_BENCH`, installed as a separate app
(`.bookbench` bundle ID) with the maintainer's OK. iPhone 16 Pro (iOS 27.2.1,
portrait), iPad Air 13-inch M2 (iPadOS 27.2.1, landscape, two columns),
Apple TV 4K 3rd generation (tvOS 27.2.1, 1080p). Three launches per engine,
medians, times in ms. Raw JSON stays on the Mac.

**Long chapter (Ulysses, 249 KB):**

| | Drawn page (today) | Real text (TextKit 2) | WebKit |
|---|---:|---:|---:|
| iPhone 16 Pro: open | 1667 | 340 | 83 |
| iPhone 16 Pro: text size change | 2047 | 370 | 123 |
| iPad Air 13: open | 1200 | 417 | 67 |
| iPad Air 13: text size change | 1453 | 430 | 126 |
| Apple TV 4K: open | 3086 | 469 | no WebKit |
| Apple TV 4K: text size change | 3926 | 474 | no WebKit |

**Across the ten books:**

- Ordinary chapters open in 15 to 150 ms on every engine and device. The
  long chapter is where they differ.
- WebKit's first open after launch, which starts the web content process,
  took 258 ms (iPhone) and 161 ms (iPad), not the 3.5 to 4.3 s of the
  simulator.
- Turns: drawn page about 22 ms on iPhone and Apple TV (12 to 20 ms on the
  60 Hz iPad), TextKit 2 21 to 31 ms (40 to 55 ms on Japanese), WebKit 5 to
  9 ms. WebKit's turn waits for the web page's own frame while the others
  wait for the app's display link, so the turn columns are not like for
  like; all of them are within about two frames.
- App memory: the drawn page jumps on picture-heavy books (up to 79 MB on
  Apple TV) where TextKit 2 stays at 3 to 30 MB. WebKit's web process
  memory couldn't be sampled on a device (about 225 MB on the simulator).
- Page counts match the simulator; WebKit still about 20 to 30% fewer.
- Battery and thermal state: devicectl doesn't report them, so energy is
  still unmeasured.

**Fixes the device runs needed** (benchmark only): WebKit refused every book
as "outside the sandbox" until the chapter path and the allowed folder were
resolved the same way (`/private/var` vs `/var`) and covered the whole
BookBench folder; a real Apple TV removed the app's Documents folder between
launches, so on tvOS the books and results live in `Library/Caches/BookBench`.

**Engine per platform** (decision 9, John 2026-12-04: "whichever's the
fastest on each platform"): **WebKit on iPhone and iPad, TextKit 2 on Apple
TV.** WebKit opens and re-lays out long chapters 4 to 6 times faster than
TextKit 2 and 15 to 20 times faster than today's drawn page, and already
does vertical Japanese and furigana. Apple TV has no WebKit; there TextKit 2
is 6 to 8 times faster than today on long chapters and uses less memory.
iPhone and iPad read with WebKit and Apple TV with TextKit 2
(BOOKS-AND-PDF.md, "Book engine"). WebKit counts fewer pages
than the drawn page for the same text (likely line height), vertical
books page across, and energy use isn't measured.

## Results: simulators, 2026-12-05

Release builds on iOS/iPadOS/tvOS 27.2 simulators (iPhone 17, iPad Pro
13-inch, iPad mini, Apple TV 4K) on the maintainer's Mac, three launches per
engine, medians. Other jobs shared the Mac, so treat a difference under
about 2x as noise. Times in ms. WebKit rows are from the second run (one
kept web view, one frame per turn, the same font as the native page).

**Long chapter (Ulysses, 249 KB), the hardest case:**

| | Drawn page (today) | Real text (TextKit 2) | WebKit |
|---|---:|---:|---:|
| iPhone: open | 1767 | 417 | 117 |
| iPhone: text size change | 2375 | 394 | 125 |
| iPad 13: open | 733 | 350 | 84 |
| iPad 13: text size change | | | 112 |
| iPad mini: open | 950 | 350 | 83 |
| iPad mini: text size change | | | 106 |
| Apple TV: open | 2150 | 381 | no WebKit |
| Apple TV: text size change | 2657 | 394 | no WebKit |

**Across the ten books:**

- Page turns: drawn page about 8 ms on every device (one frame); real text
  11 to 12 ms on iPhone, about 22 ms on iPad and Apple TV; WebKit 6 to
  15 ms (one or two frames; slowest 5% 13 to 28 ms).
- Opening a chapter: the drawn page and real text 30 to 170 ms for
  ordinary chapters; WebKit 50 to 84 ms for any chapter, long ones
  included. The exception is WebKit's first open after launch, 3.5 to
  4.3 s, which pays for starting the web content process (a reader would
  start it while the book list is on screen).
- App memory added per book: real text 4 to 23 MB, the drawn page 7 to
  71 MB (most on picture-heavy books). WebKit adds under 1 MB to the app
  (10 MB with its first open) but runs a web content process that peaked
  at 224 MB (iPhone), 227 MB (iPad 13) and 233 MB (iPad mini).
- Page counts: the two TextKit engines match within a page or two; WebKit
  still comes out about 20% fewer with the same font forced. Likely cause
  (not yet checked): CSS `line-height` multiplies the font size, while
  TextKit's line height multiple multiplies the font's own line height,
  which is about 1.2 times the size, so WebKit's lines are tighter.

**Direction and Japanese (iPhone screenshots):**

- WebKit lays out the vertical Japanese book (gariban) and Kusamakura in
  vertical columns running right to left, with furigana beside the
  characters. But the harness's horizontal CSS columns clip them: text
  runs off the left and bottom edges. A real WebKit reader would page
  vertical books along the other axis.
- Real text (TextKit 2) shows both Japanese books as horizontal left to
  right text, and prints furigana inline after the characters. Vertical
  text and ruby would have to be built (Core Text can draw both).
- Hebrew is right to left and inside the margins in both engines.

**What it says:** today's drawn page (TextKit 1) is fine for turns but
slow to open and re-lay out long chapters, on Apple TV most of all. On
iPhone and iPad, WebKit is now the fastest to open any chapter and to
re-lay out, turns within a frame of the drawn page, and is the only engine
that already does vertical Japanese and furigana; its costs are a 3.5 to
4.3 s web process start once per launch and about 225 MB of extra memory.
On Apple TV (no WebKit), real text with TextKit 2 opens long chapters 5 to
6 times faster than today and uses less memory. Not measured yet: energy
and real devices (installs approved 2026-12-05, running).
