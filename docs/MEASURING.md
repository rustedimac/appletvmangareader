# Measuring speed

How to see how long the app's heavy work takes, before and after a change.
The ranked list of speed work is in the speed audit (linked from the
tracker row T-perf-audit); this page is about measuring it.

## Timing markers (signposts)

`MangaCore/Diagnostics/Signposts.swift` puts named intervals in Instruments'
**Points of Interest** track (subsystem `com.rustedimac.MangaReader`). When
nothing is recording they cost a few nanoseconds, so they stay in release
builds.

| Interval | Where | What it times |
| --- | --- | --- |
| Image download | `ImagePipeline.fetch` | One page or poster download, one attempt |
| Disk cache read | `DiskImageCache.data(for:)` | Reading a cached page from Caches |
| Image decode | `ImageDecoder.decode` | ImageIO downsample plus the display-format copy |
| Border crop | `PageCropCache.crop` | Finding a page's white or black margins |
| Picture clean-up | `PictureProcessor.process` | Scan Clean-Up, Noise Reduction, upscale and sharpen on the GPU |
| Page turn | `PageTurnTiming` (from `ReaderSession`) | A press or tap to the new spread's images being set on screen (the next frame draws them); ends early if another turn starts first |
| Chapter open | `ChapterOpenTiming` (from `ReaderSession`) | Opening a chapter to its opening spread's images being set on screen; also chapter changes in the reader. The `-turnTimingLog` line backdates the first open to the tap and splits it: `task` (the reader's task runs), `client`, `session`, `start`, `load`, `run` (the page-list task runs on the main actor), `fetched` (page list back), `list` (page list applied) |
| Book open | `BookOpenTiming` (from `BookReaderView` and `BookReaderSession`) | No signpost; with `-turnTimingLog` one `book-open engine=webkit ms=…` line per open, from the book reader appearing (or another chapter opening) to its first page on screen |
| Page list | `ChapterOpenTiming` | From the page-list request to the list being applied |
| State save | `StateStore.write` | Encoding and storing the whole saved state, on its background queue (every page turn records the page) |
| Cover load | `RemoteImage` | One poster or cover from asking the pipeline to having the image (memory, disk or network) |

To record: Xcode > Product > Profile, pick **Time Profiler** or **Animation
Hitches**, add the **Points of Interest** instrument, then read or scroll a
chapter. Use `Signposts.interval("Name") { … }` for new work and add it to the
table.

## Tests that time things

`ImageDecodePerformanceTests` (MangaCore) decodes a code-drawn grayscale
page with `XCTClockMetric` and `XCTMemoryMetric`. There are no baselines:
compare runs on the same machine (the Mac queue), not with a device.

`StateSaveSpeedTests` (MangaCore) times one page turn's state work on a
heavy reader's state (200 series, 60 read chapters each, about 170 KB of
JSON) and prints `TURN-STATE` lines.

`PageTurnSpeedUITests` (tvOS and iOS UI tests) turn 15 pages of the demo
reader with real scanned pages, steadily, quickly, and with Crop Borders,
and print `TURN-SPEED` lines (median, 90th percentile, slowest, turns cut
short by the next one). The app writes one line per turn to the file given
by `-turnTimingLog <path>`; the tests use `build/turn-timing/` in the clone. On a
device, give a bare file name (`-turnTimingLog timing.log`): it lands in the
app's Documents folder, and `xcrun devicectl device copy from --domain-type
appDataContainer` brings it back.
On Apple TV `testTurnsOverTheApp` opens a series from Home in the real app
with a heavy reader's saved state, turns pages and prints a `TURN-FRAMES`
line: late frames per second of reading, from `-frameTimingLog`.
Set `TEST_RUNNER_MR_COVER_BASE` (below) to include the backdrop: demo series
have no covers without it.

`BookOpenSpeedUITests` (iOS UI tests) is a budget, not just a report: it
opens a long demo chapter (`-readerBookLong`) three times and fails if a
book opens without WebKit, the first open takes 1.5 s or more on a device
(a simulator, where WebKit's first page alone takes 4 to 11 s, only prints it), or the
faster reopen 0.8 s or more, after waiting for the web view made at launch (`book-web-warm`). It prints a `BOOK-OPEN` line.
On Apple TV `BookTextKit2UITests` opens the same chapter with TextKit 2 and
with TextKit 1 and fails unless TextKit 2 is at least twice as fast.

`ChapterOpenSpeedUITests` (tvOS and iOS UI tests) open the demo reader's
first chapter three launches over: once cold, then closed and reopened
twice, on the first page and resuming mid-chapter, with page lists and pages
answering at once or after 40 ms (`-readerDemoLatency <ms>`, like a LAN
server). They print `OPEN-SPEED` lines (cold and warm median and slowest,
and the cold page-list time) and write `open` lines to
`build/turn-timing/`. Under XCUITest the app's first open also loads the
accessibility bundles on a background thread, which slows the cold page
list; compare cold opens only with each other.

`GridScrollSpeedUITests` (tvOS and iOS UI tests) scroll a 400-series
library grid steadily and quickly, twice: the first launch has no covers on
disk, the second finds them there. They print `GRID-SPEED` lines: hitch
time per second of scrolling (Apple's guide: under 5 ms/s is good, over 10
is noticeable), the worst hitch, memory, where covers came from (memory,
disk, network) and decoded pixels per pixel shown. Nothing is asserted
about speed. They need covers from the Mac:

    python3 tools/demo_cover_server.py --port 8791 &
    TEST_RUNNER_MR_COVER_BASE=http://127.0.0.1:8791/ xcodebuild test-without-building … \
      -only-testing:MangaReaderiOSUITests/GridScrollSpeedUITests

and are skipped without `MR_COVER_BASE`. The launch arguments they use work
on their own too: `-demoSeriesCount <n>` (demo library size),
`-demoCoverBase <url>` (demo covers from a server), `-frameTimingLog
<path>` (a line per late frame and the memory footprint each second) and
`-imageStatsLog <path>` (a line per cover: source, original, decoded and
target size).

`ScrollFeelUITests` (tvOS) measure how the remote feels. In the library
grid it presses Down 12 times 0.18 s apart (and Up, and slow Downs) and
prints `GRID-PRESS` lines: rows moved and each press's delay until focus
moved, from the grid's focus lines in `-frameTimingLog` (`focus=<index>
cols=<n>`). It holds Down for 6 s in a Recently Added sort and in title order
(`GRID-HOLD`, rows covered; focus lines stop while the system slides the
grid and come back where Down is let go). In the vertical reader it clicks
Down 8 times mid-glide, then holds Down and Up, and prints the frame meter
(`FRAME METER (tv remote)`), whose `jumps=` counts frames where the strip's
speed changed sharply from the frame before (a skip that isn't a late
frame). `-uiTestingLibrarySort <sort>` sets the libraries' default sort.

## Display format

Pages and posters are decoded into 32-bit BGRA sRGB (`DisplayReady`), the
format Core Animation shows without converting. To check a screen for
images that still get converted: Simulator > Debug > **Color Copied
Images**; anything tinted is converted on the main thread when drawn.

## On a device

- Vertical reader: the Frame Rate Meter (Settings > Diagnostics) once #170 lands.
- iPhone and iPad: MetricKit can report hitch rate, launch time and memory
  from real use. Not on tvOS.
