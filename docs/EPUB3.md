# EPUB 3 support

What the app does with each part of EPUB 3 today, where the code is, and
how it is tested. Background on the book reader itself is in
[BOOKS-AND-PDF.md](BOOKS-AND-PDF.md).

Two engines draw books (BOOKS-AND-PDF.md, "Book engine"):

- **iPhone and iPad: WebKit.** Each section is the book's own page
  (`BookDocument`, `BookWebSection`), with its stylesheets, fonts,
  pictures, furigana, tables, SVG and MathML, cut into screen pages with
  CSS columns. The reader's text size, line spacing, theme colours and
  margins override the book's.
- **Apple TV: native.** tvOS has no WebKit: `EPUBPackage` reads the book
  file, `HTMLBookParser` turns each page into blocks, and TextKit lays
  them out. iPhone and iPad use it too when a server can't hand over the
  page itself.

In the table, "(Apple TV)" or "(iPhone, iPad)" marks a row that differs
by engine.

## Test books

- **W3C EPUB 3 test books** ([w3c/epub-tests](https://github.com/w3c/epub-tests),
  W3C licence): 209 small books, one feature each. Every one of them
  opens. Unit tests in `EPUBDetailsTests` write books shaped like them.
- **Standard Ebooks** (CC0 public-domain editions) for real, full-length
  EPUB 3 books.
- No commercial or AI-made books, in tests or screenshots.

## Scoreboard

Status: **Shown** = works in the reader. **Read** = MangaCore understands
it (tested); the reader doesn't use it. **Not supported** = on purpose.
Parts not listed are not handled.

| EPUB 3 part | Status | Where |
|---|---|---|
| Package: manifest, spine, title, authors, cover | Shown | `EPUBPackage` |
| Contents: EPUB 3 nav, EPUB 2 NCX | Shown | `NavDocument`, `NCXDocument` |
| Reflowable text: headings, paragraphs, lists, quotes, pre, rules, images, inline styles | Shown | `HTMLBookParser` |
| Picture-only EPUBs open in the image readers | Shown | `EPUBPackage.imagePages` |
| Page direction (`page-progression-direction`, older `primary-writing-mode`) | Shown for Japanese books | Book Direction Automatic turns right to left when a Japanese book declares it (`BookDirection`, `BookManifest.pageProgression`). Writing mode: read (`EPUBDetails.writingMode`); vertical books turn right to left (Book Writing) |
| Fixed layout (`rendition:layout`, per-page overrides, `rendition:spread`, page sides, page size; older Apple and Kindle switches) | Shown (iPhone, iPad); read (Apple TV) | `BookFixedLayout`, `BookWebSection.fixed`. Each fixed page is one screen, drawn at its own size (`<meta name="viewport">` or the SVG `viewBox`) with the book's own styles and scaled to fit; a page that doesn't say its size fills the screen. In landscape (or always, for `spread-both`) two pages share the screen as a spread, paired from the first page by their sides and meeting in the middle; `page-spread-center` and `spread-none` pages stand alone. Spreads turn as one. A pinch, hold or double tap zooms the whole page (picture viewer). A declared right-to-left fixed-layout book turns right to left under Book Direction Automatic, in any language. The reader's text settings don't apply to fixed pages. Books whose every page is one picture still open in the image readers. Books read from the file (folders, OPDS, Komga, Calibre, downloads) only: Kavita streams pages without the package file, so its books read as reflowable |
| `rendition:orientation` | Read | `EPUBDetails.orientation` |
| Pages outside the reading order (`linear="no"`) | Read | `EPUBDetails.readingOrder` |
| Foreign spine items with a manifest fallback | Shown | `OPFDetails.readableID` |
| Landmarks (start of text, cover), EPUB 2 guide | Shown | A first open goes to the start of the text (`BookPositionStore.isFirstOpen`); Contents starts with Cover (unless it already lists that page) and Start of Text (`BookManifest.landmarkEntries`) |
| Print page numbers (`page-list`) | Shown; Go to Page on iPhone and iPad only | "p. 123" in the bottom bar (iPhone, iPad) and the position line, for the last printed page that starts on the screen or before it (`BookReaderSession.printPage`). A tap on the bar's number is Go to Page (`EPUBDetails.pageNumber`) |
| Recorded narration (media overlays, SMIL), durations, active class | Shown (iPhone, iPad: Read Aloud plays it, phrase by phrase, with the sentence highlight, play/pause, Speaking Rate and back/next phrase; docs/READ_ALOUD.md); read (Apple TV). The book's own active class is not applied: the reader's highlight is used | `MediaOverlay`, `BookSection.narration`, `ReadAloudText.narration` |
| Embedded fonts: which files, which are obfuscated | Shown (iPhone, iPad: plain font files); read (Apple TV) | `EPUBDetails.fonts`, `.encrypted`. WebKit can't read obfuscated font files; the text falls back to the reader's font |
| Accessibility metadata (`schema:*`, `conformsTo`) | Read | `EPUBDetails.accessibility` |
| Scripted, MathML and SVG page flags | Read | `EPUBDetails.SpineItem` |
| SVG inside pages | Shown (iPhone, iPad) | WebKit draws it |
| Furigana (ruby) | Shown (iPhone, iPad); first form (Apple TV) | WebKit draws ruby above the word (beside it in vertical text). Apple TV: `TextRun.ruby`, drawn small and raised right after its word |
| Tables | Shown (iPhone, iPad); first form (Apple TV) | WebKit draws the table. Apple TV: `BookBlock.table`, one line per row, cells set apart |
| Links: inside the page, across the book, to the web; footnote references and note text | Shown (iPhone, iPad: a tap follows a link, a note opens in a pop-up, web addresses ask first); read (Apple TV) | `TextRun.link`, `BookSection.notes`, `HTMLBookParser.popUpNotes` |
| Where every `id` sits (block, offset, length) | Read | `BookSection.anchors`: link targets, print pages, narration clips |
| Audio and video with posters and caption tracks | Shown (iPhone, iPad: a tap, or VoiceOver's "Play audio"/"Play video", opens the system player; it plays through the silent switch while open, as a video app does); read (Apple TV) | `BookBlock.media`, `BookWebMedia`. The page shows the poster or player frame; WebKit can't stream from the book's own scheme, so the file plays in `AVPlayerViewController` (a server's file is downloaded first). The first `<source>` in a format Apple plays is used (not WebM or Ogg). Caption tracks: read, not shown. Apple TV shows a label |
| Language per passage (`xml:lang`), right-to-left sections (`dir`) | Read; right-to-left sections shown (iPhone, iPad) | `TextRun.language`, `BookSection.language`, `.isRightToLeft`; `BookWebSection` sets the page |
| MathML | Shown (iPhone, iPad); read (Apple TV) | WebKit draws the formula. Apple TV: its spoken text (`alttext`) or its symbols as text |
| The book's stylesheets | Shown (iPhone, iPad: WebKit applies them, the reader's text size, line spacing, colours and margins win, writing is vertical for a Japanese book whose style says `vertical-rl`, else horizontal, per Book Writing); first form (Apple TV) | `BookStylesheet` reads linked and `<style>` CSS (selectors, specificity, `@import`, shorthands). Applied: bold, italic, small caps, underline, raised and lowered text (on and off), alignment, hidden parts, list markers, first-line indents, margins, block sizes (`BookSection.blockStyles`), page direction and writing mode. Read but not drawn: colours, line heights, inline sizes, page breaks, `text-transform` |
| JavaScript | Not supported | Never run: security, and Apple TV can't. On iPhone and iPad the book's scripts are off; only the app's own script (its own content world) sets the page style and measures pages |
| Web addresses inside a book (pictures, fonts, styles) | Not supported | Never loaded: a book can't call out (`BookWebRules`) |
| DRM (Adobe, LCP) | Not supported | Detected (`EPUBDetails.hasDRM`): the book doesn't open and the app says it's copy-protected |
| Multiple renditions, bindings, `epub:switch` | Not supported | Deprecated in EPUB 3.3 |

## Notes

- `EPUBDetails.spine` runs parallel to `EPUBPackage.sections`. Section
  numbers still count every spine item (they match Kavita's page numbers);
  page turning should walk `readingOrder`, and links may open the rest.
- **Kavita** serves EPUBs one page at a time as HTML, without the package
  file, so the package-level "Read" rows (fixed layout, narration,
  direction, landmarks, print pages) don't reach Kavita books; the parser
  rows do.
- Narration clips point at element ids; `BookSection.anchors[id]` gives
  the block and the UTF-16 range in its `plainText` (furigana readings are
  not counted). 170 of the 176 clips in the W3C books resolve; the other 6
  sit in inline SVG.
- A narration clip with no audio is the book asking for text-to-speech for
  that piece. `Clip.isSkippable` marks page numbers, notes and sidebars.
- Obfuscated fonts (`EPUBDetails.fontObfuscations`: the IDPF's algorithm and
  Adobe's older one) are not DRM; anything else in `encrypted` is.
- Book styles are clamped in `BookLayoutEngine`: indents -3 to 4 em,
  side margins up to 8 em and a quarter of the column, spacing up to 4 em,
  sizes 0.75 to 2.5 times the reader's. Margins and indents in `%` are
  ignored (they mean a share of the page). The page's own `html` and
  `body` margins are ignored too: the reader sets page margins. Headings
  keep the reader's sizes. Kavita pages have no stylesheet; their
  `style` attributes still apply, and class-name guesses (`center`,
  `italic`) are used only there.
