# Test samples

Where to find real content for tests, demos and manual checks, and which test
fixtures are still made up. Read this before adding a fixture or a demo page.

John (2026-12-06): tests may use made-up text only when they need to. Prefer
real content from the free samples the project has gathered.

The master list of every gathered sample, including local-only ones that must
never be named here, is the maintainer's samples catalogue (project files
`samples/CATALOGUE.md`, with licence texts in `samples/LICENSES.md`). This page
is the public part of it.

## Rules

- Real, human-made works with a clear public-domain or Creative Commons
  licence only. Nothing AI-generated, no scanlations, no commercial manga
  titles or covers.
- Only works whose licence allows commercial use and redistribution are
  named here or added to the repo. Anything else stays in the maintainer's
  catalogue in project files.
- Anything third-party added to the repo or the app gets a row in
  [CREDITS.md](CREDITS.md) in the same PR.
- Code-drawn test patterns are fine inside tests (they are not "content").
- The bundled tutorial pages (Pepper&Carrot) will be replaced once John
  picks other samples.
- Which samples appear on the website, App Store or demo videos is decided
  in project files, not here.

## Public samples you can fetch

| Sample | Type | Lang | Source | Licence | Good for testing | In repo / app? |
|---|---|---|---|---|---|---|
| IDPF EPUB 3 Samples (Haruko, Kusamakura, ガリ版の話, Israel Sailing, Moby-Dick + Media Overlays, Page Blanche, Sous le vent, SVG in Spine, The Voyage of Life, Hefty Water, Arabic Régime) | EPUB 3 | ja, en, fr, he, ar | `https://github.com/IDPF/epub3-samples/releases/download/20230704/<name>.epub` (curl works from the cloud container) | CC BY-SA 3.0 (Israel Sailing 2.5), credit line per book | Fixed-layout manga and comics, vertical text, furigana, narration, RTL | Not yet; downloaded by `tools/book-bench/fetch_books.py` |
| W3C epub-tests (209 small books) | EPUB 3 | various | `git clone https://github.com/w3c/epub-tests` | W3C Software and Document License | One EPUB feature per book; `mol-*` narration, `pub-cmt-mp4` audio on a page | `mol-timing-synchronization` text and timing, shortened, in `EPUBDetailsTests`; others not in repo, clone when needed |
| Standard Ebooks | EPUB 3 | en | <https://standardebooks.org> | Public domain text, CC0 production | Clean classic EPUB 3 | Not yet |
| Project Gutenberg texts (e.g. #11 Alice, #1342, #84, Moby-Dick, Ulysses) | EPUB, text | en | gutenberg.org (or `gutenberg.pglaf.org` mirror) | Public domain in the US; drop the PG header and name when reusing | Test servers' book library, long-chapter benchmark | Alice text in `DemoBook.swift`, `SampleBookFile.swift` |
| Tenniel's Alice illustrations (PG #114) | GIF 320–644 px | — | <https://www.gutenberg.org/ebooks/114> | Public domain | Small real pictures for EPUB fixtures | `Fixtures/book-text.epub`, `book-pictures.epub` |
| Free Library catalog (Internet Archive comics, illustrated books, Weird Tales, Amazing Stories) | IIIF page scans | en | `Packages/MangaCore/Sources/MangaCore/FreeLibrary/catalog.json`, rules in [FREE_LIBRARY.md](FREE_LIBRARY.md) | Public domain (US) | Old scans, big series, IIIF paging | Catalog only; images stream |
| National Diet Library items marked インターネット公開（保護期間満了）, e.g. 岡本一平 1918/1927 | Page scans | ja | `https://dl.ndl.go.jp/pid/<id>` | Public domain | Pre-war RTL manga, two-page spreads | Not in repo (packaged on the maintainer's PC) |
| 공유마당 기증저작물 webtoons (자유이용 or CC BY) | Long strip | ko | `https://gongu.copyright.or.kr` | Free use with credit, or CC BY | Real long-strip webtoon, very tall slices | Not in repo (packaged on the maintainer's PC) |
| Pepper&Carrot | Comic pages | en, ja, ko, + | <https://www.peppercarrot.com/0_sources/> | CC BY 4.0 | Mac test servers' manga library; tutorial | Tutorial pages `App/Resources/Tutorial/` (to be replaced) |

Local test servers on the Mac (`tools/test-servers/`) serve Pepper&Carrot
Ep 1–6, a Pepper&Carrot PDF and three Gutenberg EPUBs. The Folder test
library (`tools/test-servers/folders/make_library.py`) is code-drawn.

## Fixtures

Status of every fixture and demo source (inventory 2026-12-06).

### Real content

| Fixture | What it is | Licence |
|---|---|---|
| `Fixtures/FreeLibrary/ia_littlenemo_manifest.json` | Internet Archive IIIF manifest for Little Nemo (no images) | Public Domain Mark |
| `Fixtures/FreeLibrary/peppercarrot_episodes.json` | Pepper&Carrot episode list (ep 1–2) | CC BY 4.0 |
| `Fixtures/LookupDictionary/fixture.json`, `tools/learner-dict/testdata/*` | JMdict, KANJIDIC2, Kanjium, JLPT extracts | CC BY-SA 4.0 (see their NOTICE.md) |
| `tools/learner-dict/testdata/krdict.json` | 7 entries of the Basic Korean Dictionary (KRDict, National Institute of Korean Language), only their English and Japanese equivalents kept | CC BY-SA 2.0 KR (see `testdata/NOTICE.md`) |
| `Fixtures/lookup-pack-index.json` | The index of the Look Up packs published 2026-12-15: names, sizes, checksums and credit lines, no dictionary data | Our own |
| `Fixtures/libarchive/rar4.rar`, `rar5.rar`, `rar-overflow.rar` | libarchive's own test archives | BSD 2-clause |
| `MangaCore/Demo/SampleBookFile.swift`, `App/Sources/Reader/Demo/DemoBook.swift` | Alice's Adventures in Wonderland text (1865) | Public domain |
| `App/Resources/Tutorial/*.jpg` | Pepper&Carrot Ep 1 pages 1–3 | CC BY 4.0 (to be replaced, John) |
| `Fixtures/book-text.epub` | Alice, opening of chapters I and II, with Tenniel's White Rabbit; EPUB 3 nav with a nested anchor, landmarks, a space in a file name, CSS | Public domain. Rebuild with `tools/fixtures/make_book_epubs.py` |
| `Fixtures/book-pictures.epub` | Two Tenniel illustrations as picture pages, EPUB 2 NCX | Public domain. Same script |

### Made up, and what to do with each

| Fixture | Made-up content | Plan |
|---|---|---|
| Kavita, Suwayomi, Komga, OPDS 1/2, Stump, Calibre-Web, Codex JSON/XML (`kavita-*.json`, `suwayomi-*.json`, `komga-*.json`, `opds1-*.xml`, `opds2-*.json`) | Invented series ("Lantern Courier", "Paper Moon Post", "Harbor Lights") in real server response shapes | **Keep for now.** These test response parsing; titles are labels. Renaming them to public-domain titles touches about 50 files and 80 assertions that many open PRs also edit, so it waits until the PR queue is short. |
| `Fixtures/Calibre/*.json` | Calibre library metadata ("Test_Library", "The Lamp Keeper") | Keep with the server fixtures above. |
| `Fixtures/pages-deflated.cbz`, `pages-stored.cbz` | Text bytes named `.jpg`/`.png` | **Keep.** They test ZIP ordering, junk folders and storage modes, not pictures. |
| `Fixtures/libarchive/cb7-*.cb7`, `two-pages.pdf` | Flat-colour PNGs, a hand-written two-page PDF | **Keep.** Code-made test patterns for archive and PDF structure. |
| `Fixtures/SavedData/*.json` | Fictional titles, generic hosts, fake keys | **Keep.** Saved-data upgrade tests; must stay fictional (no real servers or keys). |
| `MangaCore/Demo/MockKomgaTransport.swift`, `MockOPDSTransport.swift`, `SampleLibraryServer*.swift` | Generated neutral titles in en/ja/ko | Keep (UI tests need hundreds of predictable items). |
| `App/Sources/Reader/Demo/ReaderDemo.swift` | Code-drawn coloured pages; Japanese demo pages with invented sentences for Look Up | Coloured pages: keep. Japanese pages: **proposed** to replace with real public-domain Japanese pages (NDL) once one with clear printed text is picked; the Look Up UI tests depend on exact words, so this needs its own PR. |
| Tests that write EPUB/PDF/CBZ in code (`BookCoverTests`, `FolderLibraryTests`, `LibArchiveTests`, `PDFOutlineTests`) | Code-drawn pages and stand-in bytes | Keep (they test structure and errors). |
