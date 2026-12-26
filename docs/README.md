# Docs index

Every page in `docs/` with what it is for. One topic, one page: before you
add a page, look here for the page that already covers the topic and add a
section to it instead. A new page gets a row here in the same PR
(`tools/check_docs.py` fails otherwise).

## Building, testing and CI

| Page | What it is for |
|---|---|
| [ARCHITECTURE.md](ARCHITECTURE.md) | Where the code lives and how the parts fit together |
| [CI.md](CI.md) | Which jobs run where, the Mac queue and runners, what to do with a red run |
| [TESTING_GUIDE.md](TESTING_GUIDE.md) | The full test pass: check IDs and pass/fail rules |
| [APPLE_TV_TESTING.md](APPLE_TV_TESTING.md) | Installing on a real Apple TV and a quick walk-through |
| [IOS_DEVICE.md](IOS_DEVICE.md) | Installing on a real iPhone or iPad with the free Personal Team, and running the UI tests there |
| [PAID_BUILD.md](PAID_BUILD.md) | Building with the paid Apple Developer team |
| [MEASURING.md](MEASURING.md) | Timing the app's heavy work before and after a change |
| [PERFORMANCE.md](PERFORMANCE.md) | Keeping the vertical reader at full refresh rate |
| [UPGRADE_SAFETY.md](UPGRADE_SAFETY.md) | Rules and fixtures so an update never resets saved data |
| [TEST_SAMPLES.md](TEST_SAMPLES.md) | Real, credited content for tests and demos, and which fixtures are still made up |
| [TUTORIAL_SAMPLE.md](TUTORIAL_SAMPLE.md) | The three bundled pages the controls tutorial reads |
| [CREDITS.md](CREDITS.md) | Every third-party piece, its licence and where its credit appears |

## Design

| Page | What it is for |
|---|---|
| [DESIGN_GUIDE.md](DESIGN_GUIDE.md) | How every screen looks and behaves; the rules the UI lints enforce |
| [IOS.md](IOS.md) | iPhone and iPad layout rules on top of the design guide |
| [MAC.md](MAC.md) | The Mac app: how it's built from the iPhone and iPad target, and what differs |
| [CONSISTENCY_AUDIT.md](CONSISTENCY_AUDIT.md) | Findings the design-token lint is built on (audit of 2026-11-25) |
| [HIG_AUDIT.md](HIG_AUDIT.md) | Apple HIG and App Review findings the app follows |

## Features, one page each

| Page | What it is for |
|---|---|
| [ANNOTATIONS.md](ANNOTATIONS.md) | Pencil ink layers over pages |
| [BOOKS-AND-PDF.md](BOOKS-AND-PDF.md) | PDF, EPUB and text books: what each server serves and how the app reads it |
| [EPUB3.md](EPUB3.md) | What the app does with each part of EPUB 3 |
| [BOOK_ENGINE_BENCH.md](BOOK_ENGINE_BENCH.md) | The EPUB engine benchmark behind WebKit on iOS and TextKit 2 on Apple TV |
| [READ_ALOUD.md](READ_ALOUD.md) | Read Aloud for books and PDFs |
| [WORD_BY_WORD.md](WORD_BY_WORD.md) | Word by Word speed reading for books |
| [LOOKUP.md](LOOKUP.md) | Japanese Look Up (also published from the downloads repo, the app links to it) |
| [WORD_LIST.md](WORD_LIST.md) | Words and phrases saved from Look Up |
| [COLLECTION.md](COLLECTION.md) | The Collection tab: Favorites, Lists, Bookmarks, Word List, History, Downloads, Stats |
| [ON_DECK.md](ON_DECK.md) | The On Deck bar above the tabs |
| [DOWNLOADS.md](DOWNLOADS.md) | Offline downloads on iPhone and iPad |
| [PRELOADING.md](PRELOADING.md) | Chapter preloading and the page cache |
| [CONTROLS.md](CONTROLS.md) | The current remote and controller button map |
| [READER_CONTROLS.md](READER_CONTROLS.md) | Why the controls are the way they are (design record; current map is CONTROLS.md) |
| [PIN_AND_AGE_GATING.md](PIN_AND_AGE_GATING.md) | Parental PIN and content levels |
| [ICLOUD.md](ICLOUD.md) | Sync through iCloud or Google Drive, and backup |
| [PROGRESS_SYNC.md](PROGRESS_SYNC.md) | Reading progress sync with Kavita and Suwayomi |
| [TRACKERS.md](TRACKERS.md) | AniList, MyAnimeList, MangaUpdates, Kitsu and Hardcover |
| [RELEASE_GROUPS.md](RELEASE_GROUPS.md) | Picking a scanlation team per series |
| [SERVERS.md](SERVERS.md) | Supported servers and how a new one plugs in |
| [FOLDERS.md](FOLDERS.md) | The Folder server type: local files, WebDAV, SMB |
| [FREE_LIBRARY.md](FREE_LIBRARY.md) | The built-in Free Library source |
| [SHORTCUTS.md](SHORTCUTS.md) | Siri, Shortcuts and Spotlight commands |
