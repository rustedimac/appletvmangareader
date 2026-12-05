# EPUB 3 support

The goal (John, 2026-12-04) is full EPUB 3 support, checked against real
EPUB 3 test books. This page is the scoreboard: every part of EPUB 3, what
the app does with it today, and how it is tested. Background on the book
reader itself is in [BOOKS-AND-PDF.md](BOOKS-AND-PDF.md).

Apple TV has no WebKit, so the reader is a native one: `EPUBPackage` reads
the book file, `HTMLBookParser` turns each page into blocks, and TextKit
lays them out. Anything a browser does for free is built here, piece by
piece.

## Test books

- **W3C EPUB 3 test books** ([w3c/epub-tests](https://github.com/w3c/epub-tests),
  W3C licence): 209 small books, one feature each. Every one of them must
  open. Unit tests in `EPUBDetailsTests` write books shaped like them.
- **Standard Ebooks** (CC0 public-domain editions) for real, full-length
  EPUB 3 books.
- No commercial or AI-made books, in tests or screenshots.

## Scoreboard

Status: **Shown** = works in the reader. **Read** = the app understands it
(MangaCore, tested) but the reader doesn't use it yet. **Planned** = not
started. **Out** = not supported on purpose.

| EPUB 3 part | Status | Where |
|---|---|---|
| Package: manifest, spine, title, authors, cover | Shown | `EPUBPackage` |
| Contents: EPUB 3 nav, EPUB 2 NCX | Shown | `NavDocument`, `NCXDocument` |
| Reflowable text: headings, paragraphs, lists, quotes, pre, rules, images, inline styles | Shown | `HTMLBookParser` |
| Picture-only EPUBs open in the image readers | Shown | `EPUBPackage.imagePages` |
| Page direction (`page-progression-direction`, older `primary-writing-mode`) | Read | `EPUBDetails.pageProgression`, `.writingMode` |
| Fixed layout (`rendition:layout`, per-page overrides, `rendition:spread`, `rendition:orientation`, page sides, page size; older Apple and Kindle switches) | Read | `EPUBDetails.layout`, `SpineItem`, `EPUBPackage.pageSize(ofSection:)` |
| Pages outside the reading order (`linear="no"`) | Read | `EPUBDetails.readingOrder` |
| Foreign spine items with a manifest fallback | Shown | `OPFDetails.readableID` |
| Landmarks (start of text, cover), EPUB 2 guide | Read | `EPUBDetails.landmarks`, `.startOfText` |
| Print page numbers (`page-list`) | Read | `EPUBDetails.pageList`, `printPage(section:anchorsSoFar:)` |
| Recorded narration (media overlays, SMIL), durations, active class | Read | `MediaOverlay`, `EPUBPackage.mediaOverlay(forSection:)` |
| Embedded fonts: which files, which are obfuscated | Read | `EPUBDetails.fonts`, `.encrypted` |
| Accessibility metadata (`schema:*`, `conformsTo`) | Read | `EPUBDetails.accessibility` |
| Scripted, MathML and SVG page flags | Read | `EPUBDetails.SpineItem` |
| Furigana (ruby) | Shown, first form | `TextRun.ruby`. Drawn small and raised after its word; above the word (beside it in vertical text) with Show / Small / Hide is next |
| Tables | Shown, first form | `BookBlock.table`. Rows with cells set apart; a real grid is next |
| Links: inside the page, across the book, to the web; footnote references and note text | Read | `TextRun.link`, `BookSection.notes`. Tapping and pop-ups are next (`HTMLBookParser.popUpNotes`) |
| Where every `id` sits (block, offset, length) | Read | `BookSection.anchors`: link targets, print pages, narration clips |
| Audio and video with posters and caption tracks | Read | `BookBlock.media`. A label marks the spot; players are next |
| Language per passage (`xml:lang`), right-to-left sections (`dir`) | Read | `TextRun.language`, `BookSection.language`, `.isRightToLeft` |
| MathML | Read | The formula's spoken text (`alttext`) or its symbols as text; drawn formulas are planned |
| The book's stylesheets | Shown, first form | `BookStylesheet` reads linked and `<style>` CSS (selectors, specificity, `@import`, shorthands). Applied: bold, italic, small caps, underline, raised and lowered text (on and off), alignment, hidden parts, list markers, first-line indents, margins, block sizes (`BookSection.blockStyles`), page direction and writing mode. Not yet: colours, line heights, inline sizes, page breaks in the layout, `text-transform` |
| Embedded fonts applied | Planned | |
| Vertical writing | Planned | |
| Inline SVG drawings (and narration over SVG text) | Planned | |
| Narration driving Read Aloud | Planned | |
| Fixed-layout pages drawn (WebKit on iPhone and iPad, pictures on Apple TV) | Planned | |
| JavaScript | Out | Never run: security, and Apple TV can't |
| DRM (Adobe, LCP) | Out | Detected (`EPUBDetails.hasDRM`) so the app can say why a book won't open |
| Multiple renditions, bindings, `epub:switch` | Out | Deprecated or unused; revisited if a test book needs it |

## Notes for whoever builds on this

- `EPUBDetails.spine` runs parallel to `EPUBPackage.sections`. Section
  numbers still count every spine item (they match Kavita's page numbers);
  page turning should walk `readingOrder`, and links may open the rest.
- Reading direction: the app default stays left to right, and the person
  can always change it. "Automatic" follows `pageProgression` and vertical
  writing only when the book is detected as Japanese (John, 2026-12-04).
- **Kavita** serves EPUBs one page at a time as HTML, without the package
  file, so none of the "Read" rows reach a Kavita book yet. Fixed layout,
  narration and direction on Kavita need the whole file downloaded (as
  PDFs already are), or Kavita's own book-info to carry them.
- Narration clips point at element ids; `BookSection.anchors[id]` gives
  the block and the UTF-16 range in its `plainText` (furigana readings are
  not counted). 170 of the 176 clips in the W3C books resolve; the other 6
  sit in inline SVG.
- A narration clip with no audio is the book asking for text-to-speech for
  that piece. `Clip.isSkippable` marks page numbers, notes and sidebars.
- Obfuscated fonts (`EPUBDetails.fontObfuscation`) are not DRM; anything
  else in `encrypted` is.
- Book styles are clamped in `BookLayoutEngine`: indents -3 to 4 em,
  side margins up to 8 em and a quarter of the column, spacing up to 4 em,
  sizes 0.75 to 2.5 times the reader's. Margins and indents in `%` are
  ignored (they mean a share of the page). The page's own `html` and
  `body` margins are ignored too: the reader sets page margins. Headings
  keep the reader's sizes. Kavita pages have no stylesheet; their
  `style` attributes still apply, and class-name guesses (`center`,
  `italic`) are used only there.
