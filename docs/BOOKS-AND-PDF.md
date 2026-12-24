# Reading PDFs and ebooks

The app is not manga-only. Libraries also hold western comics, PDF
magazines and text ebooks (EPUB, plain text). This note records what each
backend serves for those formats, what tvOS can render, and what the app
does with it.

## What the backends serve

### Kavita (verified against Kavita's source, `Kareadita/Kavita` develop, late 2026)

Every series and chapter has a format, Kavita's `MangaFormat` enum:
`Image = 0`, `Archive = 1` (cbz/cbr/zip/rar/7z), `Unknown = 2`,
`Epub = 3`, `Pdf = 4`. `SeriesDto.format` carries it for a series and
`ChapterDto.files[].format` for each chapter (`ChapterDto.Format` is just the
first file's format). Library types (`LibraryType`) are `Manga = 0`,
`Comic = 1`, `Book = 2`, `Image = 3`, `LightNovel = 4`, `ComicVine = 5`.
EPUB and PDF can live in any library type, so the app goes by the file
format, not the library type.

**Archives and images** use `api/Reader/image?chapterId=&page=&apiKey=` (what
the manga readers already use).

**PDF.** Two ways in. The app uses the second one.

- `api/Reader/image?...&extractPdf=true` renders PDF pages to images on the
  server, and `api/Reader/file-dimensions?chapterId=&extractPdf=true` gives
  every page's size. Mihon's Kavita extension reads PDFs this way. It is slow
  for anything but a short PDF: Kavita's `CacheService.Ensure` draws **every**
  page to a 1080x1920 PNG (`BookService.ExtractPdfImages`) before the first
  request answers, so a long volume takes minutes and the app's requests time
  out (measured on Kavita 0.9.1.4 on an M-series Mac: about 23 ms a page,
  so 11 s for 470 pages before the first one shows; a NAS is several times
  slower). Kavita's current source also has no lock around that drawing and
  returns early when the chapter's cache folder exists, which can serve
  "no-image-for-page" to requests that arrive mid-way; 0.9.1.4 made them wait
  in our test. The app still uses this for a chapter whose format it
  doesn't know.
- `api/Reader/pdf?chapterId=&apiKey=` sends the original file (Kavita's web
  reader feeds it to pdf.js; it needs an authenticated call (the key header works on 0.9.1.4) and
  supports byte ranges). `KavitaClient.pdfPages(for:)` downloads it once into
  `LocalArchiveCache` (`pdfPages(for:transport:)`, as for OPDS and Calibre),
  and `LocalPDFRenderer` draws each page with CoreGraphics (`CGPDFDocument`;
  tvOS has no PDFKit, but CoreGraphics reads PDFs) the first time it's read,
  at 2400 px on the long side, sharper than Kavita's renders. Page sizes come
  from the file. The reader shows the download as a bar with "34 of 120 MB"
  and Cancel (`DownloadProgress`, `ReaderDownloadCard`); closing the reader
  stops the download unless something else (the preloader) still wants it.
  The next open reads the kept file.
  **Read while it downloads.** Kavita answers range requests, so
  `KavitaClient` calls `LocalArchiveCache.streamingPDFPages`: `RangedFile`
  fetches only the pieces CoreGraphics asks for (a `CGDataProvider` with
  direct-access callbacks, `RangedPDF`), in 128 KB blocks with 1 MB read
  ahead, into `book.partial.pdf`. The page list needs the file's index (the
  end of the file) and the page tree; the first page needs its own objects.
  On a 207 MB, 470-page PDF that was 0.08 MB for the page count and 0.17 MB
  for page 1. Only the first page's size is read up front (all sizes would
  touch the whole file); the readers fill the rest in as pages draw. The
  rest of the file downloads behind in 4 MB requests and is renamed
  `book.pdf` when complete. CoreGraphics blocks while a piece arrives, so
  pages are drawn on a dispatch queue (`URLSessionTransport`), never on the
  main thread or Swift concurrency's threads. A server that ignores ranges
  (200) or a PDF CoreGraphics can't open in pieces falls back to the whole
  download with the progress card. Measurements and other options
  (byte-range first page, server-side cache warm-up) are in the project's
  `plan/pdf-loading.md`.
  The same file (finished or still arriving) gives the PDF's outline for
  its chapter list (below).

**EPUB.** Kavita does not render EPUBs to images. Its book reader API
(`BookController`) serves the book one spine item ("page") at a time:

| Endpoint | Returns |
| --- | --- |
| `GET api/Book/{chapterId}/book-info` | `BookInfoDto`: `bookTitle`, `seriesName`, `seriesFormat`, `pages` (the spine item count), `libraryId`, `volumeId`, `seriesId`, `chapterNumber`, `chapterTitle`, `isSpecial`. |
| `GET api/Book/{chapterId}/chapters` | The table of contents: `[BookChapterItem]` with `title`, `part` (an anchor id inside the page), `page` (spine index) and nested `children`. |
| `GET api/Book/{chapterId}/book-page?page=N` | One spine item as an HTML fragment: the `<body>` content wrapped in a `<div>`, with styles scoped and inlined, links rewritten to `kavita-page`/`kavita-part` attributes, and image `src` rewritten to `//host/api/book/{chapterId}/book-resources?apiKey=…&file=…` (protocol-relative, with an image-only key). With `Accept: application/json` it comes back as a JSON string. |
| `GET api/Book/{chapterId}/book-resources?file=` | An image, font or stylesheet from inside the EPUB. |

All of these need the user's JWT (`Authorization: Bearer`), except that
resource URLs carry their own key. Progress uses the same
`POST api/Reader/progress` as images: `pageNum` is the spine index, and
`bookScrollId` (optional) is an XPath Kavita's web reader uses to
return to the exact paragraph, such as `id("wrap")/p[1]` (read back with
`GET api/Reader/get-progress?chapterId=`, often null).

The whole EPUB comes from `GET api/Download/chapter?chapterId=`
(`DownloadController`), which Share Book… uses. Kavita lets only users with
its Download role (or admins) call it: the rest get 403 from the controller's
`RequireDownloadRole` policy or 400 "You do not have permission". It sends
the chapter's one file as it is on disk; a chapter of several files comes as
one ZIP of them.

### Suwayomi

Suwayomi serves only images. Online sources are image chapters. The local
source reads folders, zip/cbz, rar/cbr and EPUB, but it treats an EPUB as a
container of images (the way Mihon's local source does), so text EPUBs show
up as empty or image-only chapters. There's no PDF support. Everything from
Suwayomi goes through the image readers; format labels don't apply.

### OPDS, Komga, Calibre and other sources

- **OPDS 1.2 / OPDS-PSE** (Kavita, Komga, Calibre-web, Ubooquity, Internet
  Archive): feeds list acquisition links with MIME types
  (`application/epub+zip`, `application/pdf`, `application/x-cbz`,
  `text/plain`). The page streaming extension (PSE) gives image URLs per page
  for comics, and Komga and Kavita also render PDF pages through PSE. For EPUB
  and plain text, OPDS offers only the whole file, so the app would download
  it and parse it on device (zip + OPF + XHTML), then feed the same
  `BookSection` model the Kavita path produces.
- **Komga** has its own API: `/api/v1/books/{id}/pages/{n}` renders PDF pages
  and `/api/v1/books/{id}/manifest` is a Readium WebPub manifest with
  per-resource URLs for EPUBs, so it maps directly onto `BookProviding`.
- **Internet Archive** public-domain books: IIIF gives page images for
  scanned books (image readers); many also have EPUB and plain-text
  derivatives (text reader).

## What tvOS can render

| Option | On tvOS? | Notes |
| --- | --- | --- |
| WebKit (`WKWebView`) | No | Not available on tvOS, so no HTML rendering and no pdf.js. |
| `NSAttributedString(html:)` | Avoid | Uses WebKit under the hood, main thread only, slow and unsupported in practice on tvOS. |
| PDFKit | No | iOS, macOS and visionOS only. |
| CoreGraphics `CGPDFDocument` | Yes | Can draw PDF pages into bitmaps if a source only offers the raw file. Not needed for Kavita (server-rendered pages). |
| TextKit 1 (`NSLayoutManager`, `NSTextContainer`) | Yes | Lays attributed text out into a chain of page-sized containers, which is exactly pagination. Supports image attachments, paragraph styles and hyphenation. Slow on long chapters. |
| TextKit 2 (`NSTextLayoutManager`) | Yes | Lays attributed text out in one long column that the app cuts into pages. 6 to 8 times faster than TextKit 1 on a long chapter (BOOK_ENGINE_BENCH.md). |
| SwiftUI `Text` | Yes | Fine for short text, but has no way to report where a page ends. |

## What the app does (first version)

- **Formats in the model.** `ContentFormat` (`images`, `pdf`, `epub`,
  `text`) on `SeriesSummary` and `Chapter`. Kavita maps `MangaFormat` into
  it; Suwayomi is always `images`. Posters and chapter rows show a small
  PDF / EPUB badge, and the series detail line names the format. Image
  content (manga, comics, archives) shows no badge, so manga flows look the
  same as before.
- **PDF** goes through the existing paged and vertical readers as
  server-rendered pages. Nothing new to learn: spreads, preloading, the menu
  and progress all work.
- **EPUB and text** open in a new book reader (`Reader/Book/`):
  - `BookProviding` (MangaCore) is the backend capability: a manifest
    (title, section count, table of contents) and one section at a time.
    `KavitaClient` implements it with the book API above.
  - `HTMLBookParser` (MangaCore) turns Kavita's HTML fragment into
    `BookBlock`s (headings, paragraphs with bold/italic runs, block quotes,
    list items, preformatted text, rules and images). It's a small tolerant
    tokenizer, because the HTML isn't always well-formed XML, and it drops
    scripts, styles and Kavita's injected bookmark/annotation markup.
    `PlainTextBookParser` does the same for `.txt` (blank lines separate
    paragraphs).
  - The app builds an attributed string from the blocks with the reader's
    font, size, line spacing and theme, and TextKit splits it into
    screen-sized pages (one or two columns; `BookPageGeometry`). On
    iPhone and iPad text is drawn at half the TV point size (34 → 17 pt),
    margins are 9% of the width, two columns only when each is at least
    400 pt wide (then the side margins are 4.5% and the gap between the
    columns 9%, so column and gap make exactly half the screen and the web
    page's columns tile page by page), otherwise one column of at most
    600 pt. Columns is
    Automatic by default (one upright, two on a wide screen, like the
    manga reader's Page Layout), or One or Two. Left/right turns the page and
    crosses into the next or previous section seamlessly; the next section
    is fetched ahead of time. One that didn't load is asked for again on the
    next turn, and a turn that needs it says "Couldn't load this part of the
    book" and stays on the page; a fixed-layout spread needs both its pages.
    A jump (Contents, the slider, a link) while a turn waits ends the turn.
    When a chapter doesn't open, Try Again opens it where it was asked
    to: at its end when turning back, at a bookmark's place.
  - Settings apply live and are saved per profile, like a Kindle, not per
    book (the rows with a Default choice are this series' own), in three
    groups: Text (size, Language, Font, Bold Text, Publisher Styles), Color (Theme
    Automatic / Black / Dark / Gray / Sepia / Light, Text Color, Dim Pictures on Dark: pictures at 80%
    brightness on the dark themes, off by default; and on iPhone and iPad Slide for
    Brightness, the page reader's setting, per series with its default in
    Default Reader Settings: up or down on the left or right quarter sets the
    screen's brightness and never turns or closes) and Layout (Direction, Margins, First-line
    Indent, line spacing, Character Spacing, Word Spacing, columns, Justify,
    Hyphenation).
  - Theme, Bold Text, Publisher Styles, Margins, First-line Indent and
    Hyphenation have their defaults in Default Reader Settings > Books
    (`BookSettings`); a series keeps only what was changed for it
    (`seriesStyles`, `BookSeriesStyle`), and Default removes it.
    `BookReaderSession.saved` is what gets edited and saved;
    `BookReaderSession.settings` is `saved.resolved(for:appIsDark:)`, for
    drawing only.
    - Publisher Styles off: WebKit keeps the book's stylesheets loaded but
      removes from each rule, and from `style` attributes, everything that
      isn't meaning (`layoutScript`: emphasis, writing mode, upright
      numbers, furigana, hidden parts and sizes stay), and puts the rules
      back when it's on again. TextKit skips the parser's `blockStyles`
      and alignment.
    - Margins change `BookPageGeometry`: the side margins and the widest
      single column (600 pt, Narrow 720, Wide 480; Apple TV 1250, 1500,
      1000).
    - First-line Indent On is 1.5 em (1 em in Chinese, Japanese and
      Korean) and leaves centered lines, quotes, lists, tables and
      paragraphs that open with a full-width space alone.
    - Bold Text uses the typeface's bold; one without a bold gets thicker
      outlines (WebKit's own synthetic bold, a stroke in TextKit).
  - Character Spacing and Word Spacing (`BookTextSpacing`): Normal, Wide
    or Wider. Character Spacing adds 0.05 or 0.1 em after every letter,
    Word Spacing 0.1 or 0.2 em to every space (Wider is about the WCAG
    1.4.12 text-spacing level). WebKit sets `letter-spacing` and
    `word-spacing`; TextKit kerns the letters and the spaces. Word Spacing
    shows only for scripts that put spaces between words (Western and
    Korean, `BookScript.spacesWords`). Saved with the other book settings;
    older settings read as Normal.
  - Theme Automatic (the default) follows the app's look: the Dark Theme
    row's pick (Dark, Gray or Black) while the app is dark, and the Light Theme row's pick (Light or Sepia, under
    Theme while Automatic is on) while it's light. The page redraws in
    place when the app turns, keeping the spot. Picking any other choice
    fixes the theme; settings saved before Automatic keep theirs
    (`BookSettings.automaticTheme`, `lightTheme`, `darkTheme`).
  - Search in book (`BookSearch`, `BookSearchPane`): iPhone/iPad open it
    from the Chapters panel's magnifier, Apple TV from the drawer's Search
    tab. Every section's text is read (cached sections first, others
    fetched), matches ignore case and don't overlap, up to 300 places.
    Opening a place finds the same n-th match on the laid-out page: TextKit
    counts matches page by page, WebKit walks the page's text (skipping
    `rt` readings) with a pattern that reads the file's line breaks as
    spaces and passes over soft hyphens (`BookSearch.pagePattern`), never
    across paragraphs, and turns the match's position into a screen page.
  - Time left: each screen is timed until it is turned forward (skims
    under 1 s and pauses over 3 min don't count; time behind the options
    or a panel doesn't either), and the median is the profile's pace for
    the series, kept on the device with the manga pace but in its own
    bucket (`ReadingPaceBook.bookBucket`). The position line (and the top
    bar's subtitle on iPhone/iPad) then adds "6 min left · 3 hr 40 min in
    book": the rest of this section, and the rest of the book with
    sections not laid out yet counted as the average of those that are
    (`TimeLeft.bookScreensLeft`). Reading time for Stats is recorded
    elsewhere.
  - Direction: books turn left to right unless Settings > Default Reader
    Settings > Books > Book Direction says otherwise (`BookSettings.direction`);
    the reader's Direction row sets it for one series
    (`seriesDirections`), and Default goes back. Automatic turns right to
    left only for a Japanese book (series Language, `dc:language`, or its
    text) whose package declares `page-progression-direction="rtl"`
    (`BookDirection.resolved`). Kavita serves no package file, so there
    Automatic reads left to right. Right to left mirrors the tap zones,
    the remote's and keyboard's left/right, the iPhone/iPad slider and
    the sideways swipe.
  - Fonts per language (2026-12-04, John: "serif, sans serif only works on
    english"). A Latin serif has no CJK characters, so Japanese, Korean and
    Chinese text used to fall back to the system gothic. Now the book's
    script (`BookScript`: Latin, Japanese, Korean, Chinese Simplified /
    Traditional) comes from the series' Language setting when set by hand,
    else the EPUB's `dc:language`, else the text itself
    (`BookScript.detect`: kana means Japanese, hangul Korean, Han only
    Chinese, Simplified vs Traditional by common differing characters).
    The Font row picks for that script and each script keeps its own pick
    (`BookSettings.fonts`); the other scripts' picks are the font's cascade
    list, and the text carries the language attribute so shared Han
    characters take the right regional form.
    - Choices (`BookTypeface.choices`): Latin Serif (New York), Sans Serif,
      Georgia, Charter, Baskerville, Avenir Next; Japanese Koburi Mincho,
      Shippori Mincho, Zen Old Mincho (shipped), Zen Kaku Gothic, Hiragino
      Mincho, Gothic (Hiragino Sans), Maru Gothic, Klee; Korean Nanum
      Myeongjo, MaruBuri, RIDIBatang (shipped), Pretendard, Gothic (Apple
      SD Gothic Neo), AppleMyungjo, Nanum Gothic; Chinese Hei (PingFang),
      Song (Songti), Kai (Kaiti). Zen Kaku Gothic and Pretendard are the
      app's own UI fonts (`App/Fonts`, iPhone and iPad only), so Apple TV
      doesn't list them.
      The first one the device has is the default, so Japanese books open
      in Koburi Mincho and Korean books in Nanum Myeongjo.
    - Shipped fonts (`BookTypeface.Source.bundled`): the files and their
      OFL 1.1 licence texts are in `App/Resources/Fonts` (about 77 MB,
      Regular and Bold where the family has a Bold), on every device
      including Apple TV. `BookFontLibrary` registers them for the process
      the first time a book needs one. Korean block quotes are set in Gowun
      Batang (`BookTypeface.quoteTypeface`), which isn't in the menu. A
      MangaCore test checks every listed file is in the folder with a
      licence beside it.
    - `BookFontLibrary` lists only what the device has. Apple TV has fewer
      system fonts (no Hiragino Mincho, no Korean system serif, no
      Charter), so its lists are shorter. iPhone and iPad also list Apple's downloadable system fonts
      ("Myeongjo (Download)"); picking one downloads it, the page changes
      when it arrives, and each launch registers it again (instant once
      downloaded). A picked font the device lacks reads in the script's
      first available font.
  - Text Color: Theme (the theme's own) or a preset, kept per theme
    (`BookSettings.textColors`) and offered only where it reaches 7:1 on
    that page (`BookTextColor.choices(for:)`), so a dark ink picked for
    Sepia never lands on the Dark page.
  - Reader Options over Light and Sepia pages sit on a solid dark ground
    (iPhone/iPad sheet and popover; Apple TV drawer under its glass): the
    light page showing through the glass washed out the white titles and
    blue values.
  - Contents: on Apple TV the drawer's Contents tab lists the table of
    contents and jumps there. On iPhone and iPad the list is the bottom
    bar's Chapters panel (below), not a tab of the options. Both start
    with Cover and Start of Text when the book names them (EPUB landmarks,
    docs/EPUB3.md), and a book opened for the first time opens at the start
    of its text.
  - Chapters inside a book (`BookChapterNav`): the Contents rows are the
    book's chapters (its sections when it has no table of contents).
    Previous and Next Chapter go to the start of the one before or after
    the chapter you're in; entries that start at the same place (a part
    and its first chapter) count once. iPhone and iPad: the Chapters
    panel's ⏮ and ⏭ (bottom bar, below). Apple TV: a click of Down opens Contents with the current chapter
    focused. Game controllers: L1 / R1.
  - Bottom bar on iPhone and iPad (`BookPageBar`; John, 2026-12-04): the
    same bar as the image readers'. Left to right: **Chapters** (where
    they have Pages), **Read Aloud** (docs/READ_ALOUD.md), the position
    slider, the percent read (the printed page, "p. 123", in a book that
    lists them; a tap on it is Go to Page), Reader Options. Chapters slides a panel up
    above the bar with the Contents list (current chapter in the middle and
    marked "Now"), "3 of 24", Search, Images and ⏮ / ⏭, which keep the
    panel open; a row opens its chapter and closes the panel. Images (in
    the Chapters panel, John 2026-12-15) slides up a strip of the book's
    illustrations in reading order, the same thumbnail sizes as the Pages
    strip; a tap opens the page a picture is on. The strip fills as the
    book's sections are read (one request per section on Kavita, only
    when Images is first opened); pictures under 160 px on a side
    (ornaments, scene breaks) and repeats of a file are left out
    (`BookGallery`). The slider runs over the whole book by section
    (`BookScrubber`; a book's total page count isn't known until every
    section is laid out); while a finger is on it a label shows the
    chapter and percent it would open, and the book jumps on release. The
    top bar's second line is the chapter's name and "Page 4 of 12" in the
    current section. A panel closes from its button, a drag down on its
    top, a tap outside, or Esc.
  - Progress: the section index goes to Kavita as `pageNum`, so other
    Kavita clients pick up the right chapter; the position inside the
    section is kept locally (as a fraction of the section), so reopening a
    book lands on the same screen page even after the font size changes.
    When Kavita's own web reader saved a paragraph (`bookScrollId`) in the
    section the book reopens in, and the app has no place there or an
    older one, the book opens on the screen page holding that paragraph
    (`BookScrollMark`): iPhone and iPad find the path's element in the
    page; Apple TV goes to the `id("…")` the path starts from. On iPhone and
    iPad, closing a book also sends the
    paragraph at the top of the screen in the same form (`id("…")`, or `//body`
    when no element above it has an id, then `/tag[n]` steps,
    `BookScrollMark.kavitaPath`) with the section,
    through the usual `api/Reader/progress` call (`BookScrollSaving`),
    once and only if the place moved, with the login of whoever closed it;
    only the series' next save or reload waits for it. It waits in the
    progress queue (`PendingProgress.path`) until Kavita has it. A finished
    chapter's isn't sent, so the chapter stays read. The paragraph this
    device sent (`BookPosition.sentPath`) never moves the book: it often
    starts a page before the place kept here. Paths count from the book
    file's own `body`: Kavita serves each page as one `div` around what the
    `body` holds, and its web reader counts from that `div` (checked on
    Kavita's own reader), so a path means the same paragraph in Kavita's
    page and in a downloaded copy.

## Book engine

iPhone and iPad draw EPUB and text books with WebKit; Apple TV, which has
no WebKit, with the TextKit renderer above (John, 2026-12-05: "whichever's
the fastest on each platform"; numbers in BOOK_ENGINE_BENCH.md).

- **Apple TV's TextKit renderer.** `BookSectionLayout` answers everything
  about places in a section (highlights, bookmarks, search, pictures,
  Contents) from the character each column starts at; `BookColumnText`
  finds those characters and draws a column. Apple TV uses
  `BookTextKit2Columns`: the section in one long column, cut where a line
  would cross the page's bottom. `BookTextKit1Columns` (a container per
  column) draws the books iPhone and iPad can't give WebKit, and Apple TV
  when the app is launched with `-bookTextKit1 YES`. A saved place is a
  count of characters, so it lands on the same words with either.

- **The page.** `BookProviding.bookDocument(_:of:)` hands over a section
  as the web engine loads it (`BookDocument`): an unpacked EPUB's own
  XHTML file, Kavita's HTML page, or a small page made from plain text or
  a picture. A server that returns `nil` is read with the TextKit
  renderer instead, for the whole chapter. An HTML file that names no
  encoding is read as UTF-8 when its bytes are UTF-8.
- **One web view per section** (`BookWebSection`, `App/Sources-iOS/BookWeb/`).
  The current section and its neighbours stay loaded in `BookWebStage`, so
  turning into the next section is instant. A turn sets the scroll
  position; nothing is drawn again. Web views are reused (`BookWebPool`): one is made
  shortly after launch and pages go back to the pool when they're done,
  because starting a new web content process for each page took seconds.
  A page gives its web view back only while it is still that view's page.
- **Pages.** The app's own script sets a style on the page: CSS columns as
  wide as `BookPageGeometry`'s, the reader's text size, line spacing,
  theme colours and margins (`!important`, so they win over the book's),
  and the writing (below). It waits for the book's fonts, then measures the
  page count (strip length over screen size), the page of every `id`
  (Contents entries) and of every picture (Images).
- **Vertical writing** (Book Writing, `BookWriting`). Settings > Default
  Reader Settings > Books > Book Writing (Automatic default, Horizontal, Vertical)
  and the reader's Writing row for one series (`seriesWritings`; Default
  goes back). Automatic sets a section vertically when the book reads as
  Japanese and the section's own style is `vertical-rl` (on `html`,
  `body` or its first child, read before the reader's style goes on), so
  it needs no package file. Vertical: `writing-mode: vertical-rl` on the page, one column a
  screen, its lines as tall as the text area; the columns stack down, so
  a screen page is one viewport tall and turning scrolls down
  (`BookWebSection.step`, `offset(ofPage:)`; every page-finding script
  measures with `atoAlong`). The book keeps its own writing inside
  (upright digits with `text-combine-upright`, sideways tables); WebKit
  sets ruby beside the line. A book with a vertical section turns right to
  left whatever Book Direction says (`BookReaderSession.readingDirection`),
  so tap zones, swipe, keys and the bar's slider follow. Places are kept as
  a share of the section's pages, as before. Apple TV draws books across
  (TextKit); the Writing rows are iPhone/iPad only. Not built: two
  vertical pages side by side on a wide screen.
- **Right-to-left text.** Pages are counted from the left, and CSS columns
  follow the direction of the box that carries them. A section whose `body`
  is right to left (`dir`, or `direction` in its style, read before the
  reader's style goes on) has its columns on `html`, set left to right, and
  `body` keeps its direction, so the text, lists and tables stay right to
  left. It shows one column a screen, also with Columns set to Two. A
  picture alone (a cover) is laid out as in a left-to-right book. A
  fixed-layout page's `html` is set left to right too, so the page stays in
  its place. The text VoiceOver reads (and a bookmark is named after) runs
  from the page's first letter to its last, found as Read Aloud finds them
  (`readAloudIndex`). Which way pages turn is up to Book Direction, not the
  page.
- **Fonts.** The page's font is the one picked for the book's script
  (`BookFontLibrary`), with the other CJK picks as fallbacks; Korean
  block quotes use the quote face. WebKit can't see fonts the app
  registers for itself, so the fonts it ships load into the page as
  `@font-face` rules from `atobook://appfont/` (`BookWebFonts`). The
  book's own fonts still win where its CSS names them. Text colour is
  the picked one or the theme's. A page with no `lang` gets the book's
  script, and the first page's text tells the script when the book
  doesn't say.
- **Loading safely.** Pages load under the app's `atobook:` scheme
  (`BookWebResources`): a book on the device reads only files inside its
  own folder; a Kavita page fetches from the server address the app was
  given, signed in. Web addresses never load (`BookWebRules`; if those
  rules can't be compiled, the book opens in the native renderer instead),
  `dns-prefetch` and `preconnect` links are removed and DNS prefetching is
  off, links don't navigate, and the book's scripts are off. If iOS ends
  WebKit's page process in the background, the page loads again at the
  same place; if it doesn't load, the next turn asks for it and stays
  there. The page takes no touches:
  taps, swipes and holds go to the reader's own controls.
- **Links** (`BookWebLink`). The page script lists the links on the screen
  page with their line boxes; a tap within 10 pt of one follows it,
  whatever the Tap Zones. `BookLink.tapped` reads it as the parser does
  (Kavita's `kavita-page`, `#id`, another file of the book by its path in
  `BookManifest.sectionPaths`, web and mail addresses).
  - A **footnote reference** (`epub:type="noteref"`, or a short superscript
    link such as "1" or "*" to an `id`) opens the note over the page in a
    glass card (`BookNoteCard`): the note's text from the page, or from the
    parsed section for a note in another file (`BookSection.noteText`).
    Go to Note opens it in the book; a tap outside, a swipe down or Escape
    closes it. Notes stay on the page too, as the book places them.
  - A **place in the book** opens there and shows the bars, with ↩ and the
    percent it came from above the bar's leading end (`ReaderReturnCapsule`,
    the image readers' Return to page). It goes after three page turns or
    another jump.
  - A **web or mail address** asks first: Open, Copy Link, Cancel.
  - VoiceOver lists each link as its own element (`book.link.<n>`), after
    the paragraph it sits in.
  - The Apple TV and TextKit pages don't follow links.
- **Swipe to turn** (`BookPageSwipe.swift`). A sideways swipe turns by the
  image readers' rules (`ReaderTouch.swipeTurn`): left for the next page,
  right for the previous one, mirrored in a book read right to left. The
  page slides with the finger (the neighbouring screen pages are the same
  web view's columns; at a section's edge the next section's web view slides
  in beside it); past the chapter's first or last page it moves a third as
  far, and the turn opens the end card. TextKit and fixed-layout pages and
  right-to-left books turn on release.
  The direction is decided at the first move, so a swipe down still
  closes the book.
- **Hold to pick text** (`BookTextSelection.swift`, `BookSelectionMenu.swift`).
  A hold on text (0.45 s; a recognizer on the window, like the picture
  zoom's, that never begins on a picture) picks the word under the finger
  with WebKit's word breaking; dragging on stretches the pick from that
  word. The page script returns the text and its line boxes, which the
  reader tints itself. On lift a glass menu sits above the lines: Copy,
  Look Up (the app's Look Up panel, as from the Word List) and Share. A
  tap, a page turn or a new
  hold drops the pick; while a finger holds text, swipes don't turn or
  close.
- **Bookmarks** (`BookReaderSession` "Bookmarks"). The top bar's bookmark
  button marks the page in view, as in the image readers. A book bookmark
  is a place in the text: `Bookmark.page` holds the section and
  `bookOffset` the first character on screen, counted as Read Aloud counts
  (`BookWebSection.textRange`: spaces and furigana readings left out), so
  it opens on the right screen page at any text size or orientation
  (`page(forTextOffset:)`). Lists show the page's first words
  (`excerpt`). Book bookmarks stay in the app: Kavita and Suwayomi
  bookmark sync never sends or drops them. Apple TV: a click of Up (or a
  controller's Y) bookmarks the TextKit page on screen, a red ribbon marks
  it and the notice says "Press Up again to remove"; the drawer's
  Bookmarks tab lists the series' book bookmarks (first words, chapter,
  note read-only) and opens one on its text. TextKit pages count places
  with `BookTextIndex` (MangaCore), the same count over the parsed text
  (readings marked `BookSectionLayout.readingKey`); list markers the parser
  writes out can put a TV place a few characters off the web count.
- **Highlights** (`BookWebHighlights.swift`, `BookHighlightCard.swift`;
  MangaCore `BookHighlight`). Highlight in the text menu marks the pick in
  the colour used last in the chapter (yellow at first: five colours,
  `BookHighlightColor`) and opens its card at the bottom: colours, Add a
  Note, Copy, Remove (with Undo). A tap on a mark opens its card. A
  highlight is saved per profile as the section and a range counted like
  a bookmark's place, plus the words as they read, so it stays on the
  same words at any text size, orientation or theme. The page draws the
  marks with CSS Custom Highlights (`::highlight(ato-hl-<colour>)`), so
  they follow the text through every new layout. Apple TV's TextKit page
  draws each placed highlight under its text in the same colours
  (`BookSectionLayout.paint`) and makes them a sentence at a time
  (`BookTVHighlights.swift`): a click of Select marks the page's first
  sentence (`BookSectionLayout.sentences`, cut at the page's edges) in its
  colour to be, with a bar under each line and a hint where the position
  line goes; Left and Right move the mark, Down takes in the next
  sentence, Up lets the last one go; Select highlights it in the colour
  used last and opens its panel, sliding in from the right like a
  setting's choices (the words, five colour rows, Add a Note, Remove
  Highlight). Marked words already inside a highlight open that one's
  panel, which is how one is recoloured, noted or removed there. Back
  drops the mark or closes the panel. A highlight made on Apple TV stays
  in the app: Kavita needs paths into its page, which only the web page
  can name; a colour, note or removal on a server's highlight goes to it.
- **Kavita highlights** (`BookHighlightSync.swift`,
  `KavitaClient+Annotations.swift`; Kavita 0.8.8 and later). Opening a
  Kavita book fetches the chapter's annotations (`api/Annotation/all`) and
  merges them (`AppState.mergeServerHighlights`): the server decides for
  every highlight with a `serverID`; new ones arrive unplaced (`start`
  -1). Kavita's page wraps each of the user's highlights in
  `<app-epub-highlight data-annotation-id>`, so when a section opens the
  wrapped text gives its range (`serverHighlightPlaces`). A highlight made
  in the app is sent (`api/Annotation/create`) once its section is open,
  with XPaths to its first and last blocks counted from Kavita's wrapping
  `div` (`serverPaths`); colour (Kavita's five slots: blue, green, yellow,
  pink, purple for its cyan, green, yellow, orange, magenta) and note
  (`update`, the note as a Quill delta and HTML) and Remove (`DELETE`)
  follow. Downloaded books and guests don't sync. Apple TV only fetches
  and merges; with no wrappers on a TextKit page, it places a new one by
  its words (the first run of them in its section, `textRange(of:)`),
  a guess kept in memory and never saved, so iPhone and iPad still place
  it exactly.
- **The list** (`BookMarksPanel.swift`). The Chapters panel's bookmark
  button opens Bookmarks and Highlights above the bar: the book's
  bookmarks and highlights in reading order with their notes; a row opens
  its place (`BookReaderSession.jump(to:)`). Its share button sends the
  book's highlights, bookmarks and notes as Markdown in reading order
  (`BookNotesExport`), when the `bookNotesExport` gate is open, which it
  is in every build.
  Collection > Bookmarks lists every book's highlights too, under their
  series after its bookmarks, filtered by the search box and the content
  levels like bookmarks.
- **Keeping the place.** A new text size, setting or screen size goes back
  to the first character that was on screen before the first of those
  changes (not to the same share of the section), so turning sideways and
  back lands on the same text; a turn or jump starts afresh. Both engines
  (WebKit and Apple TV's TextKit).
- **VoiceOver** (`BookWebAccessibility.swift`). The web view's own
  accessibility stays hidden (it holds the whole section in columns).
  Instead the page script measures what's on the screen page, and
  `book.page` lists it in the book's order:
  - its text, one element per block (paragraph, heading, list item, cell…;
    `book.block.<n>`, furigana left out); `h1`-`h6` and `role="heading"`
    are headings, so the Headings rotor jumps between them;
  - each link after the paragraph it's in (`book.link.<n>`, Links rotor);
  - each picture (`book.picture.<n>`, the book's description or
    "Picture"; Images rotor); activating it opens the picture viewer;
  - audio and video, after the rest (`book.media.<n>`); activating one
    plays it in the system player.
  A double tap on text taps the middle of the screen, so it shows or hides
  the bars as a tap there does. A three-finger swipe turns the page (left
  goes on in a left-to-right book, mirrored right to left), and VoiceOver
  says "Page 4 of 12, 35 percent". The last element on the page turns the
  page when Read All reaches it, so Read All goes on to the chapter's end
  card. The two-finger double tap (magic tap) starts or pauses Read Aloud;
  while Read Aloud reads this book the page lists nothing, so VoiceOver
  never reads over it. `book.page`'s value is "<section>.<page>" for UI
  tests. TextKit pages and Apple TV keep one element with the page's text.
- **Open time** is measured from the reader appearing to the first page on
  screen (`BookOpenTiming`, `-turnTimingLog`). `BookOpenSpeedUITests` opens
  a long chapter (about 200,000 characters) three times and fails if the
  first open takes 1.5 s or more, or the faster reopen 0.8 s or more. It first waits for the web view the app makes a second after launch (`book-web-warm` in the log), as a person opens a book later than that.

## Picture zoom

### iPhone and iPad

Pictures zoom; text never does (John, 2026-12-08: the text size is a
setting, and a pinch on text does nothing). The rules are MangaCore
`BookPictureZoom` (`BookPictureZoomTests`); `BookPictureViewer`
(`App/Sources-iOS/BookWeb/`) draws them.

- **Which pictures.** Each time a page is shown, the page script lists the
  pictures on it (`img` and top-level `svg`) with where they're drawn (for
  a letterboxed `img`, the picture itself, not its box), their file and
  their `alt` or SVG title (`BookWebPicture`). Pictures under 44 pt on both
  sides are ornaments and don't zoom. A touch within 12 pt of a picture's
  edge counts as on it.
- **Pinch.** A pinch that starts on a picture lifts it out of the page, no
  tap first; it follows the fingers like Photos, and a patch of page colour
  covers its place. Below its own size it gives a little, then stops. Let
  go under 1.25x (or closing quickly) and it settles back into the page;
  let go bigger (or spreading quickly) and it stays as the viewer, as big
  as it was (up to 4x of fit), slid inside the screen.
- **Hold, double tap.** Holding a finger on a picture (0.45 s) opens the
  viewer, and so does a double tap where Double Tap to Zoom listens, as on
  a manga page: Center Only (the default) where a tap shows the bars,
  Everywhere, or Off. A single tap there waits 0.3 s for the second one;
  with Center Only a tap that turns the page acts at once, picture or not.
- **The viewer** covers the reader, bars and status bar included, on the
  page's colour. The picture opens fitted to the screen; pinch and pan up
  to 4x, double tap zooms to 2.5x and back. A tap, a swipe down at fit,
  a pinch to under 0.8x of fit, or Esc puts it back into the page. Turned
  sideways, the viewer fits the picture to the new screen, and putting it
  back fades instead of flying to a place the page no longer has. With
  Reduce Motion it fades in and out.
- **Detail.** The lifted picture starts as the page drew it, then the
  viewer swaps in the picture's own file, read the way the page read it
  (`BookWebResources.data(at:)`) and decoded to at most 4,096 pixels. An
  SVG drawing, or a file the device can't decode, is drawn again by the
  page at up to four times its size.
- **The recognizers** are on the window, as in the paged reader
  (`WindowPinch`), and begin only on a picture, so a pinch or hold on text
  leaves the reader's taps and swipes alone. While a picture is out, the
  reader's taps, swipe down to close and keys wait.

### Apple TV

The TextKit page lists its pictures in reading order
(`BookSectionLayout.pictures(onPage:)`, ornaments under 44 pt left out;
each picture's file rides on its attachment), and `BookTVPictureZoom`
shows one over the page on the page's colour (John, 2026-12-08):

- **Press and hold Select** (0.5 s, while still held: `SelectHoldCatcher`)
  on a page with a picture: its first picture shows in its first view,
  fitted to the screen by whichever side reaches the edge first, or at its
  own size when it's smaller (never enlarged). On a page without
  pictures, Select is left alone.
- **Clicks** step 1.5x, 2x of the first view, then back to it, and round.
- **Left and right** (clicks) move to the page's other pictures, each in
  its first view; "2 of 3" shows at the bottom when there are several.
  Zoomed past the screen, a swipe on the touch surface pans instead.
- **Back** returns to the book on the same page. Hold Play/Pause (the
  options) and Down (Contents) wait while a picture is up.
- **Detail.** The picture starts as the page drew it, then its own file
  loads at up to 3,840 pixels. Its own size is the file's pixels, known
  from the page's own load, so the first view never changes size when the
  detail arrives.

## PDF chapters (the outline)

A PDF's own chapter list is its outline (the Bookmarks sidebar in a PDF
viewer). Ebooks and papers usually have one; scanned comics usually don't.
John chose (2026-12-03) to fetch the whole PDF once in the background to
read it where the server only serves pages as pictures (Komga). Kavita
PDFs are drawn on the device from their own file, so the outline comes from
that file.

- `PDFOutlineEntry.outline(ofPDFAt:)` (MangaCore) reads it with
  CoreGraphics (`CGPDFDocument`, so Apple TV too): `First`/`Next` items,
  explicit destinations, GoTo actions and named destinations (`Dests`
  dictionary or the `Names` tree), mapped to zero-based pages.
- `PDFOutlineLoader` finds it once per server and chapter and keeps it (or
  the fact there is none) in Caches/PDFOutlines. PDFs drawn on the device
  (Kavita, OPDS, Calibre, folders: page files beside `book.pdf`, or beside
  the file still downloading) are read in place with
  `LocalPDFRenderer.pdfDocument(forPageAt:)` on a dispatch queue, which
  fetches only the outline's pieces while the file is still arriving (an
  empty answer then isn't remembered). Komga (`api/v1/books/{id}/file`)
  conforms to `PDFFileSource`: the file is streamed to a temporary file
  (never into memory), read and deleted. The server's size answer is
  checked first; files over `PDFOutlineLoader.maxDownloadBytes` (750 MB, above
  the largest PDF in a real 2,925-PDF library) are skipped.
  A failed or skipped fetch isn't remembered, so it's tried again next time.
- The image readers (`ReaderSession.pdfOutline`): the options' Chapters
  tab lists the PDF's own chapters first, under "In This Book", with the
  one you're in focused (only for a PDF with two or more chapters), then
  the series' chapters under "All Chapters" (a fourth tab didn't fit an
  iPhone sheet); on iPhone and iPad the Pages panel's header shows the
  chapter you're in (tap for that list) with Previous and Next Chapter beside it; controllers' L1 / R1
  move between the PDF's chapters, then on to the next or previous book.
- Not yet: downloaded PDFs on iPhone and iPad keep only page pictures, so
  offline they show the outline only if it was read before.

## PDF text search

A PDF with text (an ebook, a paper, a comic with a text layer) can be
searched in the image readers, on Apple TV too. tvOS has no PDFKit, so the
words are read with CoreGraphics' content-stream scanner.

- `PDFText` / `PDFTextReader` (MangaCore) read each page's text with
  `CGPDFScanner`: text operators (`Tj`, `TJ`, `'`, `"`), text and line
  matrices, `cm` and the graphics-state stack, and form XObjects (`Do`,
  up to 8 deep). `PDFFontMap` turns a font's codes into text: the
  `ToUnicode` CMap first (`PDFCMap`: code space, `bfchar`, `bfrange`), then
  the encoding (WinAnsi, MacRoman, Standard, with `Differences` read by
  glyph name in `PDFEncoding`), then the `-UCS2`/`-UTF16` Unicode CMaps.
  A composite `Identity-H`/`-V` font with no `ToUnicode` map is read
  through its embedded TrueType or OpenType program's own `cmap` table
  (`SFNTCmap`, via `CIDToGIDMap`). A bare CFF program has no `cmap`,
  as in the stand-in font Apple's PDF writer saves for Japanese drawn in
  a Latin font (AppleSDGothicNeo, whose CIDs are Adobe-Korea1 numbers):
  its CIDs are read through the font of the same PostScript name
  installed on the device (`InstalledFontGlyphs`), via that font's CFF
  charset when it is CID-keyed in the same collection (`CFFCharset`),
  else as its glyph ids when the PDF says `Identity`. A device without
  that font can't read that text. Widths from `Widths` or a composite font's `W`/`DW`, and vertical CMaps
  (`-V`, `WMode 1`) advance down the column. Gaps wider than a fifth of the
  font size become spaces, a new line becomes a space (none between two
  Chinese or Japanese characters), a hyphen at a line's end joins the word,
  and ligatures (fi, fl) are spelled out.
- `PDFTextLoader` finds the file where `PDFOutlineLoader` does: a PDF drawn
  on the device (Kavita, OPDS, Calibre, folders) is read in place, finished
  or still downloading; a `PDFFileSource` server (Komga) has its file
  streamed to a temporary file once, read and deleted (files over
  `PDFOutlineLoader.maxDownloadBytes` are skipped). Pages are read one at a
  time on a dispatch queue and handed back as they're done; once the whole
  file has been read the text is kept in Caches/PDFText by server and
  chapter, so a second search is instant.
- `ReaderTextSearch` (the open chapter's search, on `ReaderSession`)
  matches the way the book reader does (`BookSearch`: case ignored,
  up to 300 places) over the pages read so far, so places show
  while the rest is read ("Searching… page 12 of 40"). A PDF with no text
  at all (scanned pages) says "This PDF has no text to search"; one that
  can't be opened says so.
- Where: Apple TV, a Search tab in the drawer for a PDF chapter (other
  chapters keep three tabs); iPhone and iPad, the magnifier in the Pages
  panel's header, which turns the panel into Search, as the book reader's
  Chapters panel does (the Pages button brings the strip back). Both use
  the book reader's search view (`TextSearchPane`): the field, the status
  line, then each place under its page ("The Storm · Page 3" when the PDF
  has chapters of its own), the match in bold. Picking one opens that page
  and closes the drawer or panel.
- Not yet: downloaded PDFs on iPhone and iPad keep only page pictures, so
  offline they can be searched only if they were searched before.
- Tests: `PDFTextTests` (simple and composite fonts, `ToUnicode`,
  `Differences`, kerning gaps, hyphens, vertical columns, forms, a PDF
  CoreText drew, the cache); UI tests `BookPageBarUITests.testPDFSearchOpensAPage`
  (iPhone/iPad) and `ReaderMenuUITests.testPDFHasASearchTab` (Apple TV) on
  the demo PDF (`-readerDemoPDF 1`, "lighthouse" on pages 4 and 6).

## PDF highlights

On iPhone and iPad the words of a PDF page with real text are picked from
the PDF itself (docs/LOOKUP.md, "PDF text"); the pick's menu also offers
**Highlight** (`ReaderPageMenu`, `PDFTextSelection`).

- Highlight marks the picked words in the colour used last in the chapter
  (yellow at first) and opens the book reader's highlight card above the
  bottom bar (`BookHighlightCard`: colours, Add a Note, Copy, Remove with
  Undo); a tap off the card closes it and keeps the note.
- A highlight is a `BookHighlight` like a book's: `section` is the PDF
  page and `start..<end` the characters in that page's text
  (`PDFPage.string`), so it stays on its words at any zoom, crop,
  orientation or page layout. It's saved per profile and listed in
  Collection > Bookmarks, which opens the PDF on its page.
- The page draws its highlights under the words like a marker pen
  (`LookupPageOverlay`, from `LookupSession.pdfMarks`, which the PDF's
  lines fill whenever a highlight is added, recoloured or removed), in
  the paged and vertical readers, Look Up on or off.
- Holding words inside a highlight offers **Edit Highlight**, which opens
  its card; that's how a PDF highlight is recoloured, noted or removed.
- Only PDFs with words on the device (the same as picking text). They
  stay in the app: no server keeps PDF highlights. Apple TV (no PDFKit)
  doesn't draw them; Collection > Bookmarks lists them there too.
- Tests: iOS `BookPageBarUITests.testPDFHighlight`,
  `testPDFHighlightDarkLandscape` (demo PDF, `-readerDemoPDF 1`).

## Downloaded books (OPDS, Calibre, Komga EPUBs)

Servers that only hand out the whole file (OPDS catalogs such as
Calibre-Web, Calibre's content server, and Komga for text EPUBs) conform
to `DownloadsBookFiles`. `DownloadedBook` downloads the file once into its
own folder in `LocalArchiveCache` (Caches, trimmed oldest first) and reads
it on the device. The download is streamed to disk
(`HTTPTransport.download`, a `URLSession` download task), never held in
memory, so there's no size cap: a 706 MB PDF opens like a 7 MB one, just
after a longer download. Archives are memory-mapped while they unpack.
Wrapping transports (`FailoverTransport`, `PasswordAuthTransport`,
`AnswerReportingTransport`, `FolderTransport`) forward `download`; one that
doesn't falls back to `send` (in memory).

| File | How it reads |
| --- | --- |
| CBZ / ZIP | Unpacked to page images (as before). |
| PDF | Kept as `book.pdf`. Page sizes come from `CGPDFDocument` up front, so spreads pair; each page is drawn to a JPEG (longer side 2400 px) the first time `URLSessionTransport` reads its `p0000.jpg` URL (`LocalPDFRenderer`), then cached like any page. Password-protected PDFs say so. |
| EPUB | Unzipped. `EPUBPackage` reads `container.xml`, the OPF (title, manifest, spine) and the contents from the EPUB 3 nav document or the EPUB 2 NCX. Each spine item is a section, parsed with `HTMLBookParser` (only the `<body>`), with images as `file://` URLs inside the book. |
| Picture-only EPUB | Every section is one image (comics packed with Kindle Comic Converter and the like): `BookManifest.isImageOnly`, and `ReaderView` switches to the image readers, which get the pictures from `pages(for:)`. |
| TXT | Split into sections of about 40,000 characters at blank lines, parsed with `PlainTextBookParser`. |

The OPDS client prefers a comic archive, then EPUB, then PDF, then text
when an entry offers several (`OPDSEntry.preferredAcquisition`); Calibre
the same (`CalibreClient.formatPreference`). Komga keeps rendering PDF pages
itself; only EPUBs that aren't DiViNa-compatible are downloaded.

Progress for these books is kept on the device (none of these servers
take EPUB positions from other apps); the section index and the position
inside it are saved like Kavita books.

## Share Book… (iPhone and iPad)

A book chapter's original EPUB or PDF goes to the system share sheet, so
Books, Files, Mail or AirDrop can take it. It is the server's own file,
byte for byte: not the pages the reader drew from a PDF and not the
unpacked EPUB.

| Where | What |
|---|---|
| Chapter hold menu | Share Book…, between Download and Delete Download (`ChapterMenuItems`, `ChapterDownloadContext.shareBook`). |
| Book reader options | The share button at the header's trailing end (`BookShareButton`), where the image reader has Share Page. |
| Image reader options, a PDF | The share button opens a menu: Share Page and Share Book… (`ReaderShareButton`). Picture chapters keep the one-tap Share Page. |

Which servers: those whose `unfiltered` client is `BookExporting`
(MangaCore `BookExport.swift`): Folder sources, OPDS catalogs and Calibre
(EPUB and PDF), Komga (EPUB and PDF, its `api/v1/books/{id}/file`), Kavita
(PDF through `api/Reader/pdf`, EPUB through `api/Download/chapter`; the
reader still reads its EPUBs section by section) and the demo server under
`-downloadsDemoBooks`. Picture chapters, comic archives and text books have
no Share Book…; Apple TV has none.

Kavita turns `api/Download/chapter` down for an account without its
Download role. Its 400 or 403 there isn't a failed sign-in: the sheet says
"Your Kavita account isn't allowed to download files. A Kavita admin can
turn on the Download role for your user." (`DownloadError.kavitaDownloadNotAllowed`),
and the app doesn't sign in again. A 401 signs in again as every Kavita
call does.

Where the file comes from (`BookExport.write`), the first that applies:

1. A downloaded EPUB's `book.epub` (`DownloadStore.offlineBookFile`).
2. A PDF the reader already holds whole (`LocalArchiveCache.keptPDF`).
3. The server, streamed to disk with the sign-in, while the sheet shows
   "Getting the Book" with a bar and "34 of 120 MB" for a big file, and
   Cancel.

The copy goes in a temporary folder as "Series – Chapter.epub" (just
"Series.pdf" when the chapter has the series' name; slashes, colons and
line breaks become spaces) and is deleted when the share sheet closes.
A file that isn't an EPUB (a ZIP with `META-INF/container.xml`) or a PDF
("%PDF") isn't shared: the sheet says "Couldn't Share the Book" with the
reason, like any failed download. A ZIP of several EPUBs (Kavita's answer
for a chapter of several files) says so.
A PDF that Downloads saved is page pictures only, so it is fetched again.

## Books (iPhone and iPad)

An EPUB, PDF or comic archive (CBZ, CBR, CB7) that another app opens in
the app (Open in ato。Reader from a share sheet, or from Files) is copied
into Books, a library only the app manages, and opens in the reader. The
original stays where it was.

| Part | What it does |
|---|---|
| File types | `project.yml` lists EPUB (`org.idpf.epub-container`), PDF (`com.adobe.pdf`) and three imported comic types (`com.rustedimac.MangaReader.cbz`, `.cbr`, `.cb7`, by extension and MIME type) in `CFBundleDocumentTypes`, with `LSHandlerRank` Alternate, so the app is offered but never becomes the default app for them. |
| Opening | `RootView.onOpenURL` hands a file URL to `AppModel.openBook(from:)` (`App/Sources-iOS/AppModel+BooksLibrary.swift`). It reads the file with its security scope through `NSFileCoordinator` (so a book in iCloud Drive is downloaded first), copies it with `BooksStore.importBook`, adds Books on the first book, and opens the reader through the same route as a Top Shelf link (`DeepLink.read`, `DeepLinkGate`). A copy the system put in Documents/Inbox is deleted. |
| The folder | Application Support/Books (`BooksLibrary.folder`), not Documents, so the Files app doesn't show it. `.books.json` lists each book with its SHA-256: opening the same book again opens the copy already there. |
| The library | A Folder server with a fixed id (`BooksLibrary.serverID`), read by `FolderLibraryClient` as one library named Books, its series as folders. It isn't synced (`SyncMapper` leaves it out of the servers it sends and takes): its books stay on the iPhone or iPad they were opened on. Where the folder doesn't exist (Apple TV) it says "Books are kept on the iPhone or iPad they were opened on." |

Where a book goes (MangaCore `BooksLibrary.swift`, `BookInspection`):

- EPUB: into a folder named after its series, from EPUB 3
  `belongs-to-collection` (type series, or no type) or calibre's
  `calibre:series`, as "Vol. 2 - Title.epub". The number is left off when
  the title already has it. A collection of type set isn't a series.
- CBZ, CBR, CB7: into its ComicInfo.xml series.
- A PDF, and any book without a series: loose in Books, a series of its own.
- A name that's taken gets " (2)". Names lose `/`, `:` and a leading dot.

Refused, with one line in an alert, and nothing copied
(`BookImportError`):

- A copy-protected EPUB: `META-INF/rights.xml` or `sinf.xml`, or an
  `encryption.xml` that encrypts more than fonts (font obfuscation is fine).
- A PDF locked with a password.
- A RAR or 7z whose pages can't be read (locked with a
  password, or a 7z packed with BZip2).
- Anything that isn't an EPUB, PDF or comic archive, and a damaged EPUB.
- Anything during a guest session: "End the guest session to add books
  to Books."

Inside the app:

- A Books series has no Download: no round button, no Download in a
  chapter's hold menu or the selection bar, and `DownloadManager` and the
  Look-Ahead Cache skip it.
- Delete Book, in a chapter's hold menu beside Share Book…, asks "Delete
  “Title”?" and deletes the copy. When it was its series' last book, the
  series page closes.
- Settings → Folders lists Books as "In ato。Reader" and opens
  `BooksSettingsView`: what Books is, how many books it holds, and Remove
  Books, which asks first and deletes its books from the device. The next
  book opened adds Books back.
- Apple TV has no Books.

## Later

- Calibre: write positions back through its viewer API
  (`book-set-last-read-position`), if people want them shared with
  Calibre's own reader.
- Footnote pop-ups (`epub:type="noteref"`), and CSS beyond bold, italic and
  alignment.
- CB7 files compressed with LZMA (most of them), and password-protected
  archives. CBR/RAR now opens through the bundled libarchive.
