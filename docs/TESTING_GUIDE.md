# Testing guide

One repeatable test pass for the app, with a pass/fail rule for every check.
Run it before a release, after a large merge, or whenever someone asks "does
it all still work?". Every feature PR keeps it current (see
[Keeping this guide current](#keeping-this-guide-current)).

Related pages: [CI.md](CI.md) (where automated tests run),
[DESIGN_GUIDE.md](DESIGN_GUIDE.md) (layout rules the design checks enforce),
[READER_CONTROLS.md](READER_CONTROLS.md) (what each button should do),
[UPGRADE_SAFETY.md](UPGRADE_SAFETY.md) (saved data rules),
[APPLE_TV_TESTING.md](APPLE_TV_TESTING.md) (installing on a real Apple TV).

## 1. Levels

A test pass runs the levels in order and stops to fix (or file) anything at
severity S1 before going on.

| Level | What | Where | Time | Command or how |
| --- | --- | --- | --- | --- |
| L0 | Lint | Linux or Mac | seconds | every `tools/check_*.py` (the `ui-lint` CI job), including `check_testing_guide.py` |
| L1 | MangaCore unit tests | Mac or CI | ~1 min | `cd Packages/MangaCore && swift test` |
| L2 | UI smoke set | CI on every PR | ~20 min | `tools/ui_smoke_tests.txt` |
| L3 | Full UI suite | CI on main/nightly, or the maintainer's Mac | ~20 min Mac, ~55 min CI | see [Running L3 on the Mac](#running-l3-on-the-mac) |
| L4 | Live servers in the simulator | maintainer's Mac, home network | ~30 min | the rows marked **S** below, by hand with the app the maintainer already set up |
| L5 | Real Apple TV | living room | ~45 min | the rows marked **D** below |

L0 to L3 use only fictional demo data (`-uiTesting`, `-readerDemo`, mock
transports, the fixtures). L4 and L5 use real servers, so their notes stay
out of the repository (see section 5).

### Running L3 on the Mac

Use the separate UI-test simulator, never the one that holds the maintainer's
servers and profiles. UI tests reset app data on launch.

```
xcodegen generate
xcodebuild test -project MangaReader.xcodeproj -scheme MangaReader \
  -destination 'platform=tvOS Simulator,id=<UI-test simulator id>' \
  -resultBundlePath build/l3.xcresult CODE_SIGNING_ALLOWED=NO
```

Report only failing tests with their assertion lines
(`xcrun xcresulttool get test-results tests --path build/l3.xcresult`).

## 2. Pass, fail and severity

Every check below has a **Pass when** column. A check:

- **Passes** when everything in that column is true, on the first try.
- **Fails** when any part is false, or it passes only on a retry (note
  "flaky" and treat it as a fail at one severity lower).
- Is **Blocked** when it can't be run (no server, no device, a failure
  earlier in the same flow). Say what blocked it.
- Is **N/A** only when the build doesn't have the feature yet.

| Severity | Meaning | Release |
| --- | --- | --- |
| S1 | Crash, hang, data loss (progress, servers, favorites, bookmarks, settings), can't open or read a chapter, a secret shown or logged, a hidden/PIN-locked item reachable | Blocks |
| S2 | A feature doesn't work, or works only one way (e.g. RTL but not LTR), wrong page shown, focus stuck, progress not synced | Blocks unless John waives it |
| S3 | Cosmetic, a wording issue, a design-guide rule broken, slow but usable | Doesn't block; file it |

**Release ready** means: L0 to L3 all green on the release commit, no S1 or
S2 open from L4 and L5, and every L5 row run on the device at least once
since the last change to the area it covers.

## 3. Checks

Columns: **ID** is stable (never reuse a removed ID). **Lvl**: **A** =
automated (the test named in *Covered by* runs it), **S** = by hand in the
simulator against live servers, **D** = only on a real Apple TV. An **A** row
may also say *also S* when the automated test uses demo data and the live
server behaviour is worth a look.

### 3.1 Launch, first run, profiles

| ID | Lvl | Check | Pass when | Covered by |
| --- | --- | --- | --- | --- |
| LCH-01 | A | Launch the app | Tab bar shows Home, Library, Collection, Search, Settings (five, all fit); no crash | `SmokeUITests`, `TabBarVisibilityUITests` |
| LCH-02 | A | Empty install | Welcome offers Free Library collections, Add a server, Restore a backup; picking collections lands on Home with them; removing every source brings Welcome back; the intro at the top is plain text (no platter, never focused) | `WelcomeUITests`, `WelcomeTests` |
| LCH-03 | A | Install with servers | Welcome never shows | `WelcomeUITests` |
| LCH-04 | A | Welcome, Add a server instead of Start Reading | Only that server is added; the Free Library is left out (also when it was installed at launch), stays out after relaunch, and Settings offers Add the Free Library | `WelcomeUITests`, `WelcomeTests` |
| LCH-05 | A | Version line | The bottom of Settings (Apple TV, iPhone, iPad) reads "Version 0.1.0 (build) · commit": the real bundle version and build, and the short git commit stamped by the "Stamp git commit" build phase ("+" when built with uncommitted changes); plain text, selectable on iPhone/iPad | `AppVersionLabelTests`, then a look on each device |
| PRF-01 | A | One profile | Opens straight to Home, no picker | `ProfilesUITests` |
| PRF-02 | A | Two or more profiles | "Who's reading?" picker shows, centered; add, switch and delete work | `ProfilesUITests`, `AppStateTests` |
| PRF-03 | A | Apple TV users | Each Apple TV user opens straight into their own profile; servers added by one user show for another with that user's login | `AppleTVUserUITests`, `AppleTVUserTests` |
| PRF-04 | A | Guest session | Starts empty, saves and syncs nothing; ending it brings back the owner's favorites and progress unchanged | `GuestUITests`, `GuestSessionTests` |
| PRF-05 | A | Profile PIN and content filters | PIN asked before a locked profile opens and on every visit to content settings (even after opening the profile with it or just setting it); Hidden Genres sits last and lists only ticked libraries' genres; a hidden genre disappears from Home, Library, Search and Top Shelf links | `ContentFilterUITests`, `ContentFilterTests`, `ProfilePINTests`, `TopShelfLinkUITests` |
| PRF-07 | A | One parental PIN, no admin | One parental PIN covers every profile: Add Profile, servers and iCloud Sync and Backup ask for it on any profile, a wrong PIN doesn't open them; an old per-profile PIN becomes the parental PIN on upgrade; collections and reading lists stay available on a filtered profile, without hidden series (docs/PIN_AND_AGE_GATING.md) | `ContentFilterUITests`, `ContentFilterTests`, `ProfilePINTests` |
| PRF-09 | A | Button PIN (blind entry) | Setting a PIN offers Number Pad (default) or Remote Buttons with a length of 6 to 10; the button PIN screen has no keypad, each press fills one dot and never moves focus, Play/Pause starts over, Menu leaves; a wrong sequence is rejected and counts toward the lockout; the right one opens a profile and every settings gate; old saved PINs stay number PINs (docs/PIN_AND_AGE_GATING.md) | `BlindPINUITests`, `ButtonPINTests`, `ContentFilterUITests` |
| PRF-12 | A | Forgotten parental PIN | Settings shows Forgot Parental PIN? only while a PIN is set; a reader login is refused ("isn't an administrator"); a Kavita/Komga administrator login leads to choosing a new PIN, which then opens settings; limits stay | `ContentFilterUITests`, `ParentalPINResetTests` |
| PRF-10 | A | Visible / Blurred / Hidden genres, tags and age limit | Each genre and tag row is a value row with Visible, Blurred and Hidden; Blurred without a parental PIN asks to set one first; a Blurred series stays in Library, Search, Favorites and collections with a blurred cover and asks for the PIN on every open; it never shows on Home, Top Shelf, Bookmarks or reading lists; the strictest level of a series' genres and tags wins; saved hidden genres stay Hidden, and older builds hide Blurred ones | `ContentLevelTests`, `ContentFilterUITests` |
| PRF-11 | A | One set of levels for every profile, and library levels | Genres, tags, age limit and each library or category on every shared server have one Visible / Blurred / Hidden level for every profile; a server added for one profile only uses that profile's own genres, tags and age limit ("Applies To" in Content & PIN); a Hidden library's genres leave the lists; new genres, tags, libraries and categories start Visible; per-profile levels saved before this become the strictest of them; with anything Blurred or Hidden, collection and reading-list covers show the placeholder | `ContentRulesTests`, `CollectionCoverTests`, `ContentFilterUITests` |
| PRF-06 | S | Second profile against Kavita | Kavita's Library and Settings rows read "Sign-in needed" (and Library has a "!" badge) until that profile has a login; Suwayomi works without one; Favorites and Continue Reading differ between profiles | manual |
| PRF-08 | A | All users or just you | Add Server asks Available To (All Users first); an "Only <name>" server shows its badge, is hidden from other profiles, Apple TV users and guests, and goes with its profile; "Show for <name>" turns a server off for that profile only (still listed in Settings, marked) | `ServersUITests`, `ServerScopeTests` |

### 3.2 Servers and sources

| ID | Lvl | Check | Pass when | Covered by |
| --- | --- | --- | --- | --- |
| SRV-01 | A | Add server types | Add Server offers Kavita, Komga, Suwayomi, Calibre, OPDS, Folder; never Free Library | `ServersUITests`, `KomgaUITests`, `OPDSUITests`, `FreeLibraryUITests` |
| SRV-02 | A | Pasted Kavita OPDS URL | Field keeps the paste while typing; on Return/Test/Save it splits into address and key (dots) | `ServersUITests`, `ServerDraftTests`, `CredentialSaveTests` |
| SRV-03 | A | Edit and remove a server | Changes apply; removing it removes its rows from Home without a relaunch | `ServersUITests`, `ContentRefreshUITests` |
| SRV-04 | A | Several addresses per server | Editor shows every address; Add Another Address adds a field; a dead first address falls back to the next | `ServerAddressesUITests`, `ServerAddressTests`, `HTTPClientTests` |
| SRV-05 | A | Phone setup by QR | QR and address show; a phone form submission fills the editor | `ServerAddressesUITests`, `PhoneSetupTests` |
| SRV-06 | A | Pick libraries/categories | Editor lists them; ticks save without Save; nothing ticked can't be saved; unticked ones leave Home and Library | `CategorySelectionUITests`, `CategorySelectionTests`, `CategoryScopeClientTests` |
| SRV-07 | A | Kavita username/password sign-in | Right password signs in; wrong one says so | `ProgressSyncUITests`, `KavitaClientTests` |
| SRV-08 | A | Komga and OPDS | Komga signs in and shows rows; OPDS editor finds the catalog from a bare host; series open | `KomgaUITests`, `KomgaClientTests`, `OPDSUITests`, `OPDSTests`; live: `KomgaLiveTests`, `OPDSLiveTests` (skip without `KOMGA_LIVE_URL` / `OPDS_LIVE_URL`) |
| SRV-09 | A | Free Library | Home shows it with no setup; series show the credit and open the reader; Settings can remove and restore it; in its Settings page About and the title count are plain text (no platter, never focused), Choose Collections is the only row, and Credits sit at the very bottom, reachable with Down | `FreeLibraryUITests`, `FreeLibraryTests` |
| SRV-10 | S | Live Kavita and Suwayomi | Test Connection shows a green check; a wrong host says "Couldn't reach", a wrong key says "rejected the API key"; both servers' rows load on Home within a few seconds | manual |
| SRV-11 | A | Client parsing | Kavita, Suwayomi, Komga, OPDS responses (fixtures) map to series, chapters and pages; natural sort for "Ch 2" before "Ch 10", brackets and CJK names | `KavitaClientTests`, `KavitaBookTests`, `SuwayomiClientTests`, `KomgaClientTests`, `OPDSTests`, `NaturalSortTests`, `SortingClientTests`, `SeriesPlacementClientTests` |
| SRV-12 | A | Calibre and downloaded books | Calibre lists its libraries, groups books by Calibre series, sorts and searches; CBZ, EPUB, PDF and TXT books from Calibre, OPDS (Calibre-Web) and Komga open (EPUB/TXT in the book reader even when the server also offers a page stream, as Stump does; picture-only EPUBs and PDFs as pages, including PDF pages a server sends as one-page PDFs, as Codex does); Digest logins work | `CalibreClientTests`, `ImageDecoderTests`, `DownloadedBookTests`, `PasswordAuthTests`, `OPDSTests`, `OPDSUITests`; live: `CalibreLiveTests` (skips without `CALIBRE_LIVE_URL`) |
| SRV-13 | S | Every server type live | `KavitaLiveTests`, `SuwayomiLiveTests`, `KomgaLiveTests`, `OPDSLiveTests` (Komga, Stump, Codex, Calibre-Web, Calibre OPDS) and `CalibreLiveTests` pass against the test servers in `tools/test-servers/`; each server added in the simulator shows its rows and opens a book of each format it has | live tests + manual |
| SRV-14 | A | Sign-in choices per server type | Kavita and Komga show a "Sign In With" row (Kavita: Username & Password or API Key; Komga: API Key or Email & Password) that opens its list of choices, never a blank page, and shows only the chosen method's fields; Suwayomi, OPDS and Calibre show an optional username and password | `ServersUITests`, `KomgaUITests`, `KomgaClientTests` |
| SRV-15 | A | Changing the server type | Picking another type in Add Server empties the form; a prefill, phone setup or editing a saved server keeps its fields | `ServersUITests`, `ServerDraftTests` |
| SRV-16 | A | Folder sources (local folders, WebDAV, SMB) and CBR/RAR | CBR/RAR (RAR 4 and 5) archives unpack to pages in natural order through libarchive, from folders, OPDS and Calibre; Top-level folders become libraries (or the root is one library named after the server); series folders list their CBZ/PDF/EPUB files and picture folders as chapters in natural order; NAS system and hidden folders are skipped; covers come from cover.jpg or the first page, read from the CBZ without fetching all of it; ComicInfo.xml genres, tags and age ratings drive content filters (untagged = unrated); WebDAV PROPFIND listings, ranged reads and login errors; SMB 2 shares sign in with NTLMv2 (matches the MS-NLMP example), parse smb:// and Windows-path addresses and list folders; the Folder form takes an smb:// or WebDAV address on every device and, on iPhone/iPad, a folder picked in Files (kept with a bookmark) or the app's own Manga Reader folder in Files, hiding the address, login and other-address rows for a folder | `FolderLibraryTests`, `WebDAVSourceTests`, `FolderDraftTests`, `FolderUITests`, `LibArchiveTests`, `SMBTests` |

### 3.3 Home, Library, Search, Favorites

| ID | Lvl | Check | Pass when | Covered by |
| --- | --- | --- | --- | --- |
| HOM-01 | A | Home rows | Favorites, Continue Reading, Recently Updated, Newly Added; merged into one row per feed by default, a row per server as an option; server name on covers toggles | `BrowseUITests`, `HomeServerRowsUITests`, `HomeMergeTests` |
| HOM-02 | A | Customize Home | Rows hide and reorder; Remove from Continue Reading works; Customize Home is reachable with Down from any poster in the last row | `LibraryBrowsingUITests` |
| HOM-03 | A | Changes show without a relaunch | New server, unticked library, poster size change update Home at once | `ContentRefreshUITests` |
| HOM-04 | A | Caught Up shelf | Finished series show there | `LibraryBrowsingUITests` |
| HOM-05 | A | Rebuilt Home keeps its rows | When Home is rebuilt, every server's rows show at once from `AppModel.home`, not only Free Library while the servers load again | `HomeSnapshotTests` |
| HOM-06 | A | Home keeps up with reading | A series being read goes to the front of Continue Reading without a relaunch, from any tab or the Top Shelf; Home reloads after the reader closes, when the app comes back to the foreground, and every 90 seconds while it is on screen (reading on another device shows up; slower while a server is unreachable) | `HomeSnapshotTests` |
| HOM-07 | A | Splash and whole Home | At launch (and after picking a profile) a splash in the launch screen color covers Home; the name and a spinner fade in after 0.5 s, "Loading your servers…" after 3 s. Home appears whole: no row (Favorites included) shows until every server has answered or hit its 8 s limit. A server that misses it is left out, the Library tab gets a red "!" badge (iPhone, iPad sidebar, and a real tab badge on Apple TV that clears the title and hides while the tab is focused) and its Library row says "Can't connect". Background reloads keep the old rows until the new ones are all in. The splash itself is checked by screenshot (`simctl launch` with `-splash -demoLatency 4000`, shot at about 1.5 s and 3.5 s): XCUITest's launch() can return after it is gone | `LaunchSplashUITests` (tvOS and iOS), `HomeTimeoutTests` |
| LIB-01 | A | Library grid | Categories as tabs, pages load as you scroll; jump bar loads later pages and focuses the letter; titles a server sorts outside A–Z (Korean after Z on Kavita) don't throw off the letters | `BrowseUITests`, `LibraryBrowsingUITests`, `BrowseTests` |
| LIB-02 | A | Sort, filter, defaults | Title A-Z/Z-A, recently added; status/read/genre filters; Library Defaults apply to every library | `LibraryBrowsingUITests`, `LibraryFilterTests`, `LibraryBrowsingTests` |
| LIB-03 | A | Posters | Title moves clear of the focused cover; long titles wrap to two lines; only the title under each poster (no count, pages or progress line, no Under Each Poster choice), titles line up across a row; progress is the bar on the cover, with "40%" in its bottom right corner when Show Percentage Read is on (off by default); progress updates after reading | `PosterLayoutUITests`, `LibraryBrowsingUITests`, `ProgressPercentTests` |
| LIB-04 | A | Right-to-left library | RTL grid order and reading direction come from the library default | `LibraryBrowsingUITests` |
| LIB-05 | A | Kavita reading lists, collections, smart filters | Each lists its items; a reading list opens chapters in order | `ServerCollectionsUITests`, `KavitaCollectionsTests` |
| LIB-06 | S | Big live category | A 700+ series Suwayomi category keeps loading while scrolling, no stall over 2 s | manual |
| LIB-07 | A | Series counts | Server rows read "Kavita · 90 series · 2 libraries", the server page shows "90 series · 2 libraries", each category button shows its count; a content filter's hidden series never add to a count; servers that can't count show no number; the screen never waits for counts | `LibraryStatsUITests`, `LibraryStatsTests` |
| LIB-08 | A | Server that can't load | Home shows no error block for it, only the working servers' rows; the Library tab shows a "!" badge; the server's Library and Settings rows read "Can't connect", "Sign-in needed" or "Hidden by Content Filters" (filters on and the server type can't apply them); its Library page explains and offers Try Again for connection problems | `TabBarVisibilityUITests`, `BrowseTests` |
| LIB-09 | A | Character limits | Server alias stops at 32 characters and profile name at 20, with a "24/32" counter beside the field near the end; search 100, username/email 254, password 256, addresses and API key 2048; typing below a limit is never rewritten; a longer name saved before limits still loads, shows on one truncated line and can be shortened | `CharacterLimitUITests`, `ReportedIssuesUITests`, `TextLimitTests` |
| LIB-10 | A | Sort & View drawer (Apple TV) | Sort & View slides in from the right over the library with Filter, Sort and Display tabs, and the grid beside it changes as options are picked; the top says whether the library uses Library Defaults or its own settings, with Reset to Default and Library Defaults; the Filter tab says on its own line where the filters come from (Use Defaults beside it), statuses and genres are circles that fill (any-of-many, the list stays open until Menu), single choices close their list; Menu closes the list, then the drawer, and focus returns to Sort & View | `LibraryBrowsingUITests` |
| LIB-11 | A | Library page rows (Apple TV) | The server name and stats with Random, Sort & View, the lists and Choose Libraries as icons at the trailing end of its row (the focused one named beside them); the libraries alone on the row below, left-aligned; the grid with equal left and right margins; the A–Z bar in the trailing margin, not over or beside the grid | `LibraryBrowsingUITests` |
| LIB-12 | A | Shuffle button and List (Apple TV) | The shuffle icon comes first among the option icons, same size and spacing; a click sorts the library in Random order (the A–Z bar hides, the name beside the icons reads Shuffle Again), another click reshuffles, focus stays on the button. Layout → List shows two equal columns of rows (small cover, title, detail line, unread count or check) 40 pt apart from margin to margin, on the server name's leading line and the option icons' trailing line, every row the same height, 24 pt between rows, read across then down (from the right with right-to-left grid order); a row opens its series; the A–Z bar stays in the margin | `LibraryBrowsingUITests`, `RandomOrderTests` |
| SRC-01 | A | Search | The field says "Title, author or genre"; results group by server; a title, an author's name (Kavita writer or penciller, Suwayomi author or artist) or a whole genre or tag name (or its first 3+ letters) finds series; each server lists the exact title first, then titles starting with the text, then a word starting with it, then the text inside a word, then the author's series, then the genre's; dictation hint shows; hidden genres excluded | `BrowseUITests`, `LibraryBrowsingUITests`, `ContentFilterUITests`, `SearchMatchTests` |
| FAV-01 | A | Favorites | Favorite from the series page shows on Home and in Collection > Favorites; sorts (newest first by default) and direction survive a tab switch | `BrowseUITests`, `FavoritesSortUITests`, `FavoritesSortTests` |
| FAV-02 | A | Collection tab | One Collection tab (no Favorites or Bookmarks tab) on Apple TV, iPhone and iPad; Favorites and Bookmarks section tabs at the content's leading edge, on the posters' line; switching sections works and the open section is marked; Go to Series from a bookmark pushes the series; the last section is remembered per profile (not for a guest) | `SmokeUITests`, `ScreenMarginsUITests`, `TabBarVisibilityUITests`, `BookmarksUITests` |
| FAV-03 | A | History and Stats | History lists series read, newest first, under Today / Yesterday / Last 7 Days / Earlier, opens the series, and Remove from History hides one until it's read again (progress stays); Stats shows today, last 7 days, streak, pages, chapters, series, Caught Up, favorites, bookmarks and a 30-day chart, and on Apple TV fits the screen without scrolling; Settings > Clear History & Stats asks first and keeps progress | `ReadingHistoryTests`, `BookmarksUITests` |
| FAV-04 | S | History and Stats after reading | Read a few pages of two series, close the reader: both are at the top of History with the right chapter counts, Today in Stats shows the minutes and pages; leave the app open on a page for 10 min: at most 2 min more counts | manual |
| NAV-01 | A | Coming back after a while | Home and Settings return to the top level after being away; a quick back keeps the sub-screen | `NavigationResetUITests` |

### 3.4 Series page

| ID | Lvl | Check | Pass when | Covered by |
| --- | --- | --- | --- | --- |
| SER-01 | A | Series detail | Synopsis, genres, server and libraries, chapter list with read state; Start/Continue opens the reader | `BrowseUITests`, `HomeServerRowsUITests` |
| SER-02 | A | Mark read/unread | Chapter and series, from long press, the "…" button and More; marking previous chapters read works | `MarkUnreadUITests`, `MarkReadTests`, `MarkUnreadTests` |
| SER-03 | A | Bookmarks | Series page lists bookmarks; one in another chapter opens that chapter at the page | `BookmarksUITests`, `BookmarkTests` |
| SER-04 | A | Lookups, cover and description (Apple TV) | The cover takes focus and a click enlarges it over the dimmed page (shared `CoverViewer`, whole cover, not a new page, no zoom), Back or Select closes it; the title takes focus (plain text until focused) and opens a panel from the right with Search in App (the title's results open on top of the series page, headed "Results for “…”" with a shelf per server; Back returns to the series page with focus on the title, and Back again goes to Home, never out of the app) and Search the Web on Phone (a QR code); Menu closes the panel and focus returns; authors and tags are chips under the title, an author opens the same panel (Search in App finds the author's series, and Back returns focus to the author chip) and a tag shows every series with it on that server (Back returns to the series page); a description longer than two lines shows two with More, a click opens the rest and Less closes it; "17 of 1242 read (1%)" stays whole and the server line wraps instead of cutting off | `SeriesLookupUITests`, `GenreSearchTests`, `MetaLineTests` |

### 3.5 Paged reader

| ID | Lvl | Check | Pass when | Covered by |
| --- | --- | --- | --- | --- |
| PGR-01 | A | Right-to-left | Forward goes left; pairs read right then left; turns through the chapter into the next via a card that can be backed out of | `PagedReaderUITests`, `ReaderNavigatorTests` |
| PGR-20 | A | Hold to flip fast | Apple TV page reader: a press of left or right turns one page; held past 0.5 s pages flip (about 3 a second, then 5, then 10) until the arrow comes up, following the reading direction; the page number shows while flipping and about 1.5 s after; flipping stops on the chapter's last (or first) page without showing the chapter card; one more press shows the card; nothing flips with the options or thumbnails open, while zoomed, or from a swipe | `ReaderHoldFlipUITests`, `HoldFlipTests` |
| PGR-02 | A | Previous chapter | Going back from page 1 opens the previous chapter on its **last** spread | `PagedReaderUITests`, `ResumePositionTests` |
| PGR-21 | A | Keep Zoom | Apple TV: on by default (2026-11-30); the next page opens at the same zoom at its reading start (top right for manga, top left for left to right) and turning back opens the previous page at its end; Menu or a click zooms out; the row sits under Click to Zoom in the reader options (saved per series) and in Default Reader Settings, with the same edges and height as its neighbours; off, a page turn zooms out; not offered on iPhone and iPad or in the vertical reader; settings saved before the row existed load with it on | `ReaderFitZoomUITests`, `PagedViewportTests`, `ReaderMenuOptionsTests`, `SavedDataUpgradeTests` |
| PGR-03 | A | Left-to-right and single page | LTR turns the right way; single layout hides pairing options | `PagedReaderUITests`, `ReaderMenuUITests` |
| PGR-04 | A | Spreads | Two halves of a spread join with no gap; a wide page shows alone; sizes learned while reading fix pairing; First Page Alone repairs pairs both ways and stays on the same page | `PagedReaderUITests`, `ReaderMenuUITests`, `SpreadLayoutTests`, `PagePairingTests` |
| PGR-05 | A | Fit, zoom, crop | Fit width fills the width and scrolls a tall page before turning; click zooms, Menu zooms out; a zoomed page turns at the edge without skipping a row; crop trims margins and keeps spreads seamless; crop turns off | `ReaderFitZoomUITests`, `PagedViewportTests`, `BorderCropTests` |
| PGR-06 | A | Split wide pages | In single layout a wide page splits into halves in reading order (RTL aware) | `ReaderPictureScrubberUITests`, `PictureAndSplitTests` |
| PGR-07 | A | Page load failures | One failed request retries by itself; a hanging one times out and retries; Select retries in place; a failed half of a spread doesn't stop the other or page turns | `PagedPageRetryUITests`, `RetryPolicyTests`, `ImagePipelineTests` |
| PGR-08 | S | Live spread chapter | A Kavita chapter with a two-page color spread lines up with no line at the spine; pairs right after a cover | manual |
| PGR-09 | D | Feel and sharpness | Page turns instant after preload; text sharp on a 4K TV | manual |
| PGR-10 | A/D | Zoom on hold, bounded pan, swipe vs press | Holding Select zooms in once 0.5 s pass, before letting go (D: watch on a real remote), and letting go keeps the zoom; a click zooms out at once; a zoomed page stays centered where it's narrower than the screen and never pans into the black bars; a swipe moves the view the way the finger goes (swipe right shows more of the right side), and with Natural Scrolling on (row under Keep Zoom, off by default, also in Default Reader Settings) the page follows the finger instead (D); Up/Down presses bookmark / open thumbnails, swipes never do (D) | `ReaderFitZoomUITests`, `PagedViewportTests`, `RemoteMoveSourceTests`, manual |
| PGR-11 | A/D | Chapter preload and cache | Opening a chapter loads all its pages and thumbnails; at 70% the next chapter loads (all of it, or its first 4 pages on a limited connection, none in Low Data Mode) and opens with no wait; pages stay until 3 other chapters are opened; a guest's pages are gone when the session ends (D: scrubber thumbnails and page turns instant on a real Apple TV, iPhone, iPad and iPad mini) | `ReaderPreloadUITests`, `ChapterPreloadTests`, `ChapterPageCacheTests`, manual |
| PGR-22 | A/D | Page decode speed and memory | Pages and posters decode off the main thread straight into the GPU's format (a grayscale scan never gets converted on the main thread when it first shows: D, Simulator > Debug > Color Copied Images shows no tinted page); the memory cache keeps the most recently used pages and drops the oldest first; Instruments shows Image download, Image decode, Disk cache read, Border crop and Picture clean-up intervals (docs/MEASURING.md) | `ImageSpeedTests`, `ImagePipelineTests`, manual |
| PDF-01 | A | PDFs | Open in the paged reader with page count and progress | `KavitaBookTests`, `PagedReaderUITests` |

### 3.6 Vertical (webtoon) reader

| ID | Lvl | Check | Pass when | Covered by |
| --- | --- | --- | --- | --- |
| WTN-01 | A | Seamless column | Pages join with no gap in a centered column; a wide page joins its neighbours; full width setting works | `WebtoonReaderUITests`, `WebtoonLayoutTests` |
| WTN-02 | A | Scrolling | Click scrolls one step, hold scrolls continuously; click right snaps to the next page | `WebtoonReaderUITests`, `ReaderInputTests` |
| WTN-03 | A | Chapter end | Scrolling past the end joins the next chapter seamlessly; end-of-series footer shows | `WebtoonReaderUITests` |
| WTN-04 | A | Resume and memory | Resume stays put while unknown page sizes arrive; far pages are recycled | `WebtoonReaderUITests`, `ImageCachingTests` |
| WTN-05 | A | Auto-scroll | Play/Pause starts it; up/down change the speed while it runs; the menu shows and changes the speed | `WebtoonAutoScrollUITests` |
| WTN-06 | A | Page load failures | Same as PGR-07; a page that never loads doesn't block reading past it | `WebtoonPageRetryUITests` |
| WTN-07 | S | Live webtoon | A Suwayomi webtoon chapter: no seams while pages load, divider into the next chapter | manual |
| WTN-08 | D | Long chapter | 100+ pages stays smooth, no memory warning or crash after 5 minutes; swipe scrolling feels smooth | manual |

### 3.7 Book reader (EPUB, text)

| ID | Lvl | Check | Pass when | Covered by |
| --- | --- | --- | --- | --- |
| BOK-01 | A | Turning pages | Forward and back; crosses sections and chapters | `BookReaderUITests`, `BookCursorTests`, `HTMLBookParserTests` |
| BOK-02 | A | Settings and contents | Settings apply live; Contents jumps to an entry; place in the book is kept | `BookReaderUITests`, `BookSettingsTests` |

### 3.8 Reader options, controls, picture

| ID | Lvl | Check | Pass when | Covered by |
| --- | --- | --- | --- | --- |
| MNU-01 | A | Opening the options | Opens on the current mode's rows with the page visible; the route named in READER_CONTROLS.md opens it in each reader (also while auto-scrolling); Menu and Play/Pause close it and pages still turn | `ReaderMenuUITests`, `ReaderControlsUITests`, `PagedReaderUITests` |
| MNU-02 | A | Rows and scopes | A row slides its choices in on the panel from the right, the rows behind stay put and focus comes back to the row, Menu goes back; every setting applies live; per series, Set as Default and Reset work | `ReaderMenuUITests`, `ReaderMenuOptionsTests`, `tools/check_setting_scopes.py` |
| MNU-03 | A | Chapters and bookmarks tabs | Chapter list jumps to a chapter and back to the exact page; bookmark from Up and from the menu; Collection > Bookmarks lists and opens them | `ReaderMenuUITests`, `BookmarksUITests` |
| MNU-04 | A | Picture controls | Brightness, contrast, invert, background apply and reset; old-scan clean-up (Page Tone: Whiten Paper turns yellowed paper white, Restore Faded Scan also darkens faded ink; Noise Reduction) applies in the paged reader and resets; plain white pages and dark pages are left alone; vertical offers color but not sharpen, tone or noise reduction | `ReaderPictureScrubberUITests`, `PictureAndSplitTests`, `PageToneTests` |
| MNU-20 | A | Going back after a jump | Opening a page 3 or more pages away from the thumbnails (slider or grid on touch) remembers the page left: Apple TV shows "Click to go back to page N" in the row above the page number for 8 s and again on a tap, a click while it shows goes back and offers the way forward again, a click without it keeps its job (zoom out, retry), the thumbnails mark that page "Before"; iPhone and iPad show a 44 pt ↩ N button above the page bar, its leading edge on the bar's; a jump next door offers nothing; 5 page turns or a new chapter forget it; works in the page and vertical readers | `ReaderPageReturnUITests`, `PageReturnTests`, `ReaderControlsTests` |
| MNU-05 | A | Page scrubber | Jumps to a page; runs right to left for manga; works in the vertical reader | `ReaderPictureScrubberUITests` |
| CTL-01 | A | First-use hint and legend | Hint names the route on first opens, goes away with the options; Settings lists the button map | `ReaderControlsUITests`, `ReaderControlsTests` |
| CTL-02 | A | Game controller mapping | Each button does what READER_CONTROLS.md section 10 says | `ReaderInputTests`, `ReaderControlsTests` |
| CTL-04 | A | Controls tutorial | Offered once on the first reader open (Not Now keeps reading, Show Me runs it); each step waits for its input and other buttons don't break it; Menu leaves it; Settings > Remote and Controller replays it and shows the CC BY credit; nothing is saved | `ReaderTutorialUITests`, `ReaderTutorialTests` |
| CTL-05 | A | Back with the options open | In a full-screen cover (as the app presents the reader) and from series detail, Menu closes open choices, then the scrubber or options, and the reader stays open: Settings, Chapters and Bookmarks tabs, after Set as Default / Reset, scrolled to the Controls legend, after switching paged to vertical, while zoomed (the next Menu zooms out), with the page timer or auto-scroll running, and in the book reader. Only the Menu after that closes the reader | `ReaderBackUITests`, `ReaderControlsUITests` |
| CTL-06 | A | Page timer ring | Play/Pause in the page reader shows the "Page timer · Slow" badge with a ring (no numbers) that fills until the page turns; a page turn restarts it; zooming in pauses it and hides the badge, zooming out resumes; the options stop it and have no Start button (speed only) | `ReaderControlsUITests`, `WebtoonAutoScrollUITests`, `PageTurnCountdownTests` |
| CTL-07 | A | Reading direction arrow | When a book opens, a see-through arrow shows for about 1.5 s pointing the way it reads (left for right to left, right for left to right, down for vertical scroll) and fades; any press, touch or controller input takes it away at once and still does its job (the page turns); it never takes focus; Direction Arrow (Default Reader Settings, saved per series from the reader options, on by default) turns it off; Reduce Motion fades it without the nudge | `ReaderDirectionCueUITests`, `ReaderTouchUITests`, `ReadingDirectionCueTests` |
| CTL-20 | A | Time left and clock | With a pace (at least 5 timed pages in the series, or 10 in that reading mode for this profile) the page number is followed by "· 6 min left" in the page and vertical readers, and on iPhone and iPad after the chapter name in the top bar where a long chapter name truncates and the time stays; it counts down as pages turn and is gone on the last page; nothing shows without a pace, for the tutorial, or from a guest's reading after the guest leaves; skimmed pages (under 1 s) and pauses (over 3 min, or with the options open) don't count; Apple TV: a tap also shows the time of day bottom left, level with and the same height as "Hold for options" bottom right, each 60 pt from its edge | `ReaderTimeLeftUITests`, `ReadingPaceTests` |
| CTL-21 | A | Annotation model | Ink keeps its page units at any frame size, with Crop Borders and on split pages; a book has at most 3 layers with names, visibility and an active layer; ink round-trips per profile, layer and page in the file store and a guest's store never touches disk; sync records merge page by page (docs/ANNOTATIONS.md) | `AnnotationTests` |
| CTL-22 | A | Ink in the page reader | iPhone and iPad, paged mode: the top bar has Annotate (not in webtoon, the tutorial or the book reader); with it on the tool palette shows and the page bar steps aside; a stroke makes Layer 1 and inks the page without turning it, a tap doesn't hide the controls; with it off taps and swipes turn again and the ink is still there on the way back; the ink sits on the same spot of the artwork at any zoom, pan, fit, crop or split, isn't recolored by picture controls, and follows the spread while swiping; iPad (real Pencil, manual): the Pencil draws the moment it touches, fingers never draw, palm resting doesn't draw, double-tap or squeeze opens the palette | `ReaderAnnotationsUITests`, manual (Pencil) |
| CTL-23 | A | Layers page and Apple Pencil Draws | iPhone and iPad page reader only (not webtoon, the tutorial or Apple TV): the reader options have an Annotations group between the reading rows and Picture with Show Annotations, Layers and, on iPad only, Apple Pencil Draws; Show Annotations off takes every stroke off the page and on brings it back; the layers page lists the top layer first with an eye and a checkmark on the active layer, a tap makes a layer active; Add Layer stops at 3 ("Up to 3 layers."); Rename (swipe or touch and hold) stops the name at 32 characters with a counter; hiding a layer keeps the active one; Delete and Clear This Page ask first and say it can't be undone; Clear This Page erases only the active layer on the page on screen; Apple Pencil Draws is Always by default and saved per series with a default in Default Reader Settings (iPad), and While Annotating lets the Pencil draw only while Annotate is on; options and layers page keep the form margins in both orientations; real Pencil (manual): with While Annotating the Pencil turns pages and taps like a finger until Annotate is on | `ReaderAnnotationsUITests`, `ReaderOptionsLayoutUITests`, `ReaderMenuOptionsTests`, `SavedDataUpgradeTests`, `SyncCoverageTests`, `TextLimitTests`, manual (Pencil) |
| CTL-24 | A | Tap overlay stays up | Apple TV: what a tap shows (page number, series and chapter, "Hold for options", the clock) has no timer: it stays up through page turns by click or swipe, while zoomed and across zoomed turns, and while scrolling the vertical reader, until the next tap or Menu; opening the options hides it | `ReaderControlsUITests` |
| CTL-03 | D | Real remote and controller | Siri Remote click, hold, swipe and Back behave as documented; a paired controller does too | manual |

### 3.9 Progress, sync, backup, saved data

| ID | Lvl | Check | Pass when | Covered by |
| --- | --- | --- | --- | --- |
| SYN-01 | A | Progress sync logic | Kavita page progress and Suwayomi chapter progress are sent, queued on failure and retried; a profile that doesn't sync keeps local Continue Reading | `ProgressSyncTests`, `ProgressSyncUITests`, `RetryPolicyTests` |
| SYN-02 | S | Live progress | Read a few pages of a Kavita chapter, leave: Kavita's web UI shows the same page. Finish it: Kavita marks it read and Home updates. Same in Suwayomi for the syncing profile | manual |
| SYN-03 | S | Quit mid-chapter | Quit from the app switcher, reopen: same page | manual |
| SYN-04 | A | iCloud and Wi-Fi backup | Sync is off with an explanation without iCloud; Wi-Fi backup shows an address; sync engine, mapper and merge rules hold; bookmarks, book settings, Favorites sort, auto-scroll and Free Library removal sync | `ICloudSyncUITests`, `CloudSyncAvailabilityTests`, `SyncEngineTests`, `SyncMapperTests`, `SyncMergeTests`, `SyncCoverageTests`, `SyncDomainsTests`, `BackupWebServerTests` |
| SYN-05 | A | Backup files | Export, then restore into a fresh install, brings everything back | `MangaBackupTests` |
| SYN-06 | A | Tracker logic | AniList and MyAnimeList sign-in URLs and callbacks check their own nonce and time; tokens go to the Keychain store only; pushes never lower a tracker's chapters, leave Paused/Dropped/Completed alone, queue on failure, stop on a refused token; a guest never signs in or links; server web links link signed-in trackers only and never replace a picked link; saving the last page again doesn't ask again; Settings → Trackers is hidden without client ids, lists both trackers signed out, and Apple TV sign-in shows a phone address | `TrackerTests`, `TrackersUITests` |
| SYN-07 | A | Reading log (Collection > Stats) | Page changes count time (at most 2 min a page) and pages read; the last page counts after 3 s when the reader closes; a chapter counts once when first finished; days follow the local calendar and add up across devices in sync and backups; a guest records nothing that's kept; removing a server keeps time read | `ReadingActivityTests` |
| SYN-08 | S | Live trackers | Sign in to AniList and MyAnimeList on iPhone, iPad and Apple TV (phone QR); link a series from More → Tracking; finish a chapter: the tracker shows that chapter and Reading; re-reading an earlier chapter doesn't lower it; sign out from Settings | manual |
| DAT-01 | A | Upgrade safety | Every saved-data fixture loads; missing or unknown fields lose nothing; the newest fixture covers every field | `SavedDataUpgradeTests`, `AppStateUpgradeTests`, `AppStateTests` |
| DAT-02 | S | Install over the old build | Installing the new build over the maintainer's app keeps servers, logins, profiles, progress, favorites, bookmarks | manual |

### 3.10 Top Shelf and system

| ID | Lvl | Check | Pass when | Covered by |
| --- | --- | --- | --- | --- |
| TOP-01 | A | Top Shelf links | Series link opens the series; Read link opens the reader and Menu returns; skips Who's reading; asks a PIN where set; hidden series don't open | `TopShelfLinkUITests`, `TopShelfTests` |
| TOP-02 | D | Top Shelf and icon | Top Shelf shows Continue Reading (same series as Home's row, covers) with the app in the top row; nothing for a profile that asks for its PIN to open; icon parallax | manual, `TopShelfTests` |

### 3.11 Design and accessibility

| ID | Lvl | Check | Pass when | Covered by |
| --- | --- | --- | --- | --- |
| DES-01 | A | Layout rules | Every reachable screen: targets at least 60 pt, inside the safe area, form width, no overlaps, uniform row heights, value next to chevron | `DesignLayoutUITests`, `tools/check_design_tokens.py`, `tools/check_pinned_headers.py`, `tools/check_option_chips.py`, `tools/check_save_buttons.py`, `tools/check_secure_fields.py` |
| DES-04 | A | Remote and Controller fits | Every tab: section tabs below the tab bar; legend, footnote, Learn the Controls and its caption inside the bottom safe area (tutorial tabs once the button has focus) | `DesignLayoutUITests.testControlsPageNeverClips` |
| DES-05 | A | Two leading lines | Reader options (Settings tab): rows, buttons and headings start on the edge; captions, "Same as your default" and the Controls legend start 30 pt in, on the rows' text line. Customize Home: Home Rows start and end on the same lines as the value rows | `ReaderMenuUITests.testSettingsTabLeadingLines`, `LibraryBrowsingUITests.testHomeRowsSpanTheRowLines` |
| DES-20 | A | Reader options legend can be reached | Apple TV reader options: the Controls legend is cut into focus stops of at most six rows, so moving down brings every row, the last one included, fully on screen; rows keep one even spacing across stops | `ReaderControlsUITests.testTheWholeLegendCanBeReached` |
| DES-06 | A | Text readable from the couch | Settings and its pages, PIN pad, profile picker, welcome: every one-line text at least 29 pt; every other audited screen at least 23 pt; no raw caption/footnote styles or footer `Text` in Apple TV code | `DesignLayoutUITests` (`assertReadableText`, `testPINEntry`), `tools/check_tv_text_size.py` |
| DES-02 | A | Section tabs | Reader and book tabs look like the top bar | `ReaderMenuUITests`, `BookReaderUITests` |
| A11Y-01 | S | Large text and Bold Text | Largest Dynamic Type and Bold Text: no clipped labels, nothing off screen | manual |
| A11Y-02 | S | VoiceOver | Tabs, posters, rows and reader pages read a sensible label; reader page says "Page N of M" | manual |

### 3.12 iPhone and iPad

Run on an iPhone and an iPad simulator (`MangaReaderiOS` scheme), and on a
real device before a release. iOS UI tests live in `App/UITests-iOS`.

| ID | Lvl | Check | Pass when | Covered by |
| --- | --- | --- | --- | --- |
| IOS-01 | A | Launch and tabs | Home, Library, Collection, Settings and a separate Search button on every iPhone and iPad width, no More and no overflow arrow (iPad Pro 13" portrait, iPad mini landscape); iPad sidebar toggle with Bookmarks and the servers; every tab opens | iOS `SmokeUITests` |
| IOS-02 | A | Reader chrome | Opens with the top bar (Close, title, bookmark, options) and the page bar (Play, Pages, slider, counter; a 1,234-page chapter keeps the counter on one line and the slider at least 100 pt, `testPageBarFitsFourDigitChapters` with `-readerDemoLongChapter`); a centre tap hides both with the status bar, again shows them; Close closes the reader | iOS `ReaderTouchUITests` |
| IOS-03 | A | Tap zones | Right and Left: side thirds turn following the reading direction; Disabled: taps only toggle; vertical reader zones scroll a step; Default is Right and Left (paged) and L-Shape (vertical) | `ReaderTouchTests`, iOS `ReaderTouchUITests` |
| IOS-04 | A | Swipe and zoom | A swipe turns (page follows the finger); pinch zooms up to 4x and pans; double-tap zooms to 2x and back; zoomed, side taps don't turn | `ReaderTouchTests`, iOS `ReaderTouchUITests` |
| IOS-05 | A | Orientation | Page Layout: Single Page (the iPhone/iPad default) shows one page and Two Pages two side by side, upright or sideways; Automatic shows one page upright and two when turned; rotating keeps the page | `ReaderTouchTests`, iOS `ReaderTouchUITests` |
| IOS-07 | S | Layouts | iPhone: three poster columns in a library, posters inset from the edges, series page with cover beside title and full-width Continue; iPad: more columns, regular series layout; Split View switches to the iPhone layout; Bookmarks opens from Favorites on iPhone; the iPad sidebar lists the servers and opens their libraries | iOS `SmokeUITests`, manual look |
| IOS-08 | A | System pieces | Settings > iCloud Sync and Backup > Back Up and Restore exports a backup to Files and restores one (an Apple TV backup too); no "Set Up from Your Phone" in the server editor; no Remote and Controller page; light and dark follow the system | iOS `SystemUITests`, manual look |
| IOS-09 | S | Page menu and orientation | Long-press a page: the menu opens while the finger is down with Bookmark This Page / Remove Bookmark and Look Up, and the release turns nothing; Share Page is the reader options header's share button (share sheet with the page image); iPhone: Orientation (Follow Device / Portrait / Landscape) turns and holds the reader (not offered on iPad, where Split View apps can't lock), per series, with a default in Default Reader Settings; a portrait vertical reader fills the width | `ReaderTouchTests`, iOS `ReaderTouchUITests` |
| IOS-50 | A | Bars and swipe down | Tap, swipe and key turns leave the top and bottom bars as they are (up stays up, hidden stays hidden) until a centre tap; in the page reader a straight swipe down closes the reader, a short pull springs back, a slanted swipe turns the page, no close while zoomed or panning (`ReaderTouch.swipeDownCloses`); in the vertical reader a swipe right closes it and a slanted scroll doesn't (`ReaderTouch.swipeRightCloses`) | iOS `ReaderTouchUITests`, `ReaderTouchTests` |
| IOS-45 | A | Closing and going back | Every screen and overlay closes the way docs/CONTROLS.md "Closing and going back" lists: a swipe from the left edge goes back from a series page, a server's library and a Settings page; a swipe down closes the enlarged cover (and the book reader); a `mangareader://` link's series page and its parental PIN screen have a ✕ that returns to the app (Menu on Apple TV); Escape closes the same things on a keyboard or the Mac, Look Up first in a reader | iOS `CloseGesturesUITests`, `SeriesLookupUITests`, `TopShelfLinkUITests` |
| IOS-06 | S | Options | The options open as a half-height sheet on an upright iPhone that scrolls in place and never grows over the page (last row clear of the bottom edge), a popover on a sideways iPhone and on iPad that leaves most of the page in view, readable over any page, with Tap Zones; picking a Tap Zones layout or Invert closes them so the zones show on the page, other picks keep them open; every choice row shows its value with an up/down chevron and opens the system pop-up menu (checkmark on the current value, the panel stays open); rows at least 16 pt from the panel's edges and no blank gap over 44 pt (no remote legend); dragging the sheet down or tapping outside closes them (no Done button); a picked value shows at full width at once; Auto-Scroll / Page Timer speed is a − value + stepper like Column Width, with no Start button (▶ is in the reader controls) | iOS `ReaderTouchUITests`, `ReaderOptionsLayoutUITests` |
| IOS-10 | S | Welcome | Empty install: the title "Welcome to Manga Reader" sits on the page under the emblem, whole (wraps, never "…"), at least 16 pt from both edges; no navigation bar before or after scrolling; collection names read as normal text with only the check mark colored; Add Server: text fields and the server type picker sit in normal rows inside the form inset, field text lined up with the help text under it | iOS `WelcomeLayoutUITests` |
| IOS-11 | A | Search field | Opening Search shows the search field under the title right away, with nothing tapped or pulled | iOS `ReportedIssuesUITests` |
| IOS-12 | S | Customize Home | An inset-grouped form that fits the screen: each Home row is a switch (show/hide) and Edit reorders them by dragging; Reset Home Rows, Server Rows, poster pickers, Show Percentage Read switch and Library Defaults follow, with footers | iOS `ReportedIssuesUITests` |
| IOS-13 | S | A–Z index | In a title-sorted library the letters hug the trailing screen edge inside the margin, like the system section index; the grid has equal margins on both sides with no poster under the letters; no scroll indicator over the category tabs | iOS `ReportedIssuesUITests` |
| IOS-14 | A | Browse bar | Home, Library, Collection and Search: the title at the leading edge of the bar row right under the status bar, the same height and place on every tab, no empty band (Home's first poster within 100 pt of the status bar); actions as icons on that row (Home: Customize Home; Favorites: Bookmarks); Search's field visible at once | iOS `BrowseBarUITests` |
| IOS-15 | A | Server library bar | The server name in the bar next to Back with Random, Sort & View and "…" on the same row; only the category chips below; "Demo Kavita", "Kavita-EN" and "Suwayomi" show in full (never "D…"), with the category chips wholly below the bar on open, back at the top and back from a series on iPhone, iPad Pro 13-inch and iPad mini in portrait and landscape; a medium name keeps 8 pt clear of the icons and isn't cut short when it fits, on open, after a push and back, and after rotating; the A–Z index jumps by touch in the Grid and List layouts (a tap beside a letter, a letter with no titles, a slide); a long name ("My Very Long Kavita Server Name At Home") truncates with "…" on an iPhone SE and the icons stay whole | iOS `BrowseBarUITests` |
| IOS-16 | A | Sort & View sheet | Opens at half height with the grid visible above; Filter, Sort, Display tabs; each tab's first line says Library Defaults or the library's own, with Reset to Default; checkboxes for statuses, radio marks for sort and read progress, labels not tinted; changes apply live (Layout → List switches the library behind the sheet) | iOS `BrowseBarUITests` |
| IOS-17 | A | Random and List | The shuffle button sorts the library randomly (A–Z index hides), again reshuffles, scrolling keeps the order; List shows rows with a small cover, title, detail line and unread count | iOS `BrowseBarUITests`, `RandomOrderTests` |
| IOS-18 | A | Reader taps | Paged reader: a tap in a side third turns at once (two quick side taps turn twice, never zoom); double-tap zooms in the centre third, and anywhere while zoomed (Double Tap to Zoom at Center Only, IOS-34) | `ReaderTouchTests`, iOS `ReaderTouchUITests` |
| IOS-19 | D | Reader swipe | Dragging a page shows the next one beside it; letting go past the threshold slides it fully in with no snap-back or reload; a short drag slides back; the last page slides in the chapter card | `ReaderNavigatorTests` (neighbor), then by hand on an iPhone |
| IOS-20 | A | Series header | Series page on iPhone: the meta line wraps only after a "·" ("17 of 1242 read" stays whole) and the server line wraps up to three lines beside the cover instead of cutting off | `MetaLineTests`, then a look on an iPhone |
| IOS-21 | A | Series lookups | Series page on iPhone: tags are small wrapping capsules, and a tag opens every series with it on that server; tapping the title or an author name offers Search in App or Search the Web; Search in App switches to the Search tab with the text in its field and the author's series in the results, and the tab the series page is on still shows it; the synopsis shows 2 lines with the second fading and a chevron that expands it; "(42%)" follows "17 of 40 read" | `GenreSearchTests`, `MetaLineTests`, iOS `SeriesLookupUITests` |
| IOS-22 | A | Reader Pages panel | The Pages button on the page bar slides a glass panel up above the page bar (which stays usable) with one horizontal row of thumbnails in reading order (page 1 on the right for right-to-left), centered on the current page (outlined, "· Now"), bookmarked pages marked; when the chapter has bookmarks a "Bookmarked (n)" chip in the header shows them only (no chip otherwise); a thumbnail opens its page; the Pages button again, a drag down, or a tap on the page outside it slides it away, and that tap neither turns the page nor hides the bars; Sort & View closes on a tap on the grid without opening a series (`BrowseBarUITests`); iPhone, iPad and iPad mini | iOS `ReaderTouchUITests` |
| IOS-23 | A | Reader title popover | Tapping the reader's top-bar title shows the full series title and chapter in a popover under it; tap outside closes it; long titles and large text wrap | iOS `ReaderTouchUITests` |
| IOS-24 | A | Cover popup | Tapping the series cover shows it enlarged over the dimmed page (not a new page, not full screen); pinch zooms and pans, double-tap toggles 2x; a tap outside closes it and resets the zoom; Reduce Motion fades only | iOS `SeriesLookupUITests` |
| IOS-25 | A | Tap zone layouts | Every layout (Default, Edge, Kindle, L-Shape, Right and Left, Disabled) gives the Mihon zones; a right-to-left book mirrors them in the paged reader, the vertical reader never does; Invert Horizontal / Vertical / Both mirror on top; L-Shape: top band and left middle back, right middle and bottom band forward (mirrored for right to left), centre toggles; Invert Tap Zones row hidden when Disabled; older saved values map (edges → Default, leftHanded → Edge, off → Disabled) | `ReaderTouchTests`, `SavedDataUpgradeTests`, iOS `TapZonesUITests` |
| IOS-26 | S | Tap zone overlay | First reader open on the device and every change of layout, Invert, direction or mode: red Previous, green Next and gray Menu areas with a label in each, over the page for about 2.5 s, then gone; a tap on the page while they show only puts them away at once (no page turn, bars unchanged), and the bars' buttons still work; the areas line up with where taps actually turn, on iPhone, iPad and iPad mini in both orientations | iOS `TapZonesUITests`, then a look on each device |
| IOS-27 | A | Settings rows | In a settings form every toggle row, value row and segmented picker row has the same height, and switches, up/down chevrons and link chevrons end on the same vertical line (Default Reader Settings, Customize Home, Add Server, the Settings page; iPad in landscape too); toggle labels stay on one line on iPhone | iOS `SettingsRowLayoutUITests` |
| IOS-28 | A | Shared Device | iPhone, iPad and Mac start with no Switch Profile, Manage Profiles, Read as Guest, "Who's reading?" or "Only <name>" server scope; Settings → Advanced → Shared Device brings them back at once and turning it off hides them again without losing a profile; an upgrade with two profiles starts with it on and shows "Who's reading?" | iOS `SharedDeviceUITests`, `ProfileLaunchTests` |
| IOS-30 | A | Keyboards and page turners | Page reader, right to left and left to right: ← / → turn the page on that side; ↓, Page Down, Space and Enter go forward and ↑, Page Up, Shift-Space and Shift-Enter go back in both directions; a key turn leaves the controls as they are; with the options open no key turns and Esc closes only the options. Vertical reader: the forward keys scroll down a step, the back keys scroll up, → / ← jump to the next / previous page. By hand with a real keyboard or pedal: holding a key keeps turning and stops at the chapter end card | iOS `ReaderKeyboardUITests`, `ReaderKeyMappingTests` |
| IOS-31 | A | Large-screen sizes and targets | iPhone, iPad Pro 13-inch and iPad mini, portrait and landscape: the Welcome column is centered (equal space both sides, at most 700 pt; windows just wider than that keep the plain insets) with a larger emblem on iPad; the series page's "…" button is exactly as tall as Favorite and on its line; a chapter's "…" opens its menu from anywhere in the row's trailing 64 pt (88 pt on iPad), full row height, while the rest of the row opens the chapter; a reading-list entry's "…" takes the same trailing target, out to the card's edge, on a row that fills its card; the Sort & View sheet's tabs and Done sit below the grabber with at least 12 pt of headroom, tabs centered, the Sort options right under them (the scope line is a footnote above Library Defaults); a library's poster grid (Grid and Large Grid) fills each row with posters 12 pt apart (Large 16 pt), never a wide gap, the last column ending at the side margin | iOS `LargeScreenLayoutUITests` (CI runs it on an iPhone, an iPad Pro 13-inch and an iPad mini), then a look on each device |
| IOS-34 | A/D | Brightness slide | Paged reader: sliding up on the left or right quarter of the page brightens and sliding down dims the screen, with the level pill centered; it never turns the page or closes the reader, the same slide in the middle half does no brightness (a swipe down there closes the reader), and a sideways swipe never changes the brightness; zoomed or Fit Width pages pan instead; with Slide for Brightness off (reader options, default in Default Reader Settings > Touch) sliding up or down does nothing; the options and Default Reader Settings have no Brightness row; closing the reader puts the earlier brightness back (D: real screen) | `ReaderTouchTests`, `PictureAndSplitTests`, iOS `ReaderTouchUITests`, then by hand on an iPhone |
| IOS-32 | A | Title and content line | On Home, Library and Favorites the title starts on the same line as the first poster or server card (within 1 pt), in portrait and in landscape; on an iPhone in landscape that line is also where Settings' form cards start (78 pt on an iPhone 17 Pro, 20 pt on an iPhone SE), never the bar's own 38 pt; under the iPad top tab bar content starts at the margin; forms on wide iPads stay in the readable column | iOS `ScreenMarginsUITests` (`testBrowseScreensLineUpWithTheTitle`, `testBrowseScreensLineUpWithTheTitleInLandscape`) |
| IOS-33 | A | No scroll bar over the page | iPhone, iPad Pro 13-inch and iPad mini, portrait and landscape, while scrolling: Home, a series page, Library's server list and grid, Collection and Search show no vertical scroll indicator (it used to run down the page inside the margin, over the posters); no indicator crosses a poster, row or button (the iPad sidebar's own is ignored); Settings forms keep theirs, beside the cards | iOS `ScrollIndicatorUITests` (CI runs it on an iPhone, an iPad Pro 13-inch and an iPad mini) |
| IOS-34 | A | Double Tap to Zoom | Center Only (default): two quick side taps turn twice and never zoom, a double tap in the middle zooms in and out. Off: no double tap zooms anywhere (zoomed or not), pinch still zooms in and out, and Zoom Level leaves the options. Everywhere: a side double tap zooms and doesn't turn; a single side tap still turns. Side taps in Center Only and Off are quicker than in Everywhere (times in the test log) | `ReaderTouchTests`, `SavedDataUpgradeTests`, iOS `DoubleTapZoomUITests` |
| IOS-35 | A | Grouped reader options | Reader options on iPhone and iPad: Reading, Pages, Display, Taps and Zoom, Picture, in that order, every title on the same leading line with its rows under it; vertical reader has no Pages group; Default Reader Settings uses the same groups in the same order. Check on iPhone, iPad 13-inch and iPad mini | `ReaderTouchTests`, iOS `DoubleTapZoomUITests`, `ReaderOptionsLayoutUITests`, then a look |
| IOS-40 | A/D | Offline downloads | Queued chapters download in order (two at a time), a chapter shared by two profiles is stored once and deleted only when the last one removes it, only complete chapters open offline, a relaunch resumes interrupted downloads, settings and saved index survive unknown values; a chapter completes only when every page on disk decodes and a dropped connection resumes without refetching; a downloaded chapter's pages come from the device even online (no page-list request, never copied into the image caches); the saved series page stands in only when the server can't be reached (not for "not found", a sign-out or a hidden series). Series page on iPhone: the row's download button shows the progress ring and then the check with "1 chapter downloaded · 285 KB" under Chapters; swipe left downloads without opening the chapter; long-press Delete Download; toolbar Download > Next 5 Unread and Delete Downloads; with the server unreachable the page shows "Offline", undownloaded chapters are greyed out and the downloaded one opens (D: read a downloaded chapter in airplane mode on iPhone, iPad and iPad mini; see docs/DOWNLOADS.md) | `DownloadTests`, `OfflineReadingTests`, iOS `OfflineDownloadsUITests`, manual |
| IOS-41 | A | Downloads screen and settings | Collection bar: Downloads is an icon button on the bar row, trailing, above the section tabs (not for guests); the sheet shows a storage bar (downloads, other app data, free), the queue in order with each state (progress ring, Queued, Failed in orange) and Pause All / Resume All, the ring pauses, resumes or retries, swipe Cancel; downloaded series newest first with cover, title and "N chapters · size", a tap opens the series page, swipe Delete, Edit selects several and Delete (n) removes them; hidden series never show, blurred ones are blurred and ask for the PIN; empty state with a hint. Settings > Downloads right after the profile group: Download over Cellular, Storage Limit, Remove After Reading, "250 MB used · 38 GB free", Delete All Downloads (asks first). Series page Download menu: Remove After Reading with "Default (Off)" under it and Reset to Default; finished chapters are removed by the rule when the reader closes and when the app opens or comes back (marked read counts, marked unread stops the clock); iPhone, iPad 13" and iPad mini in both orientations | `DownloadRemovalTests`, iOS `DownloadsScreenUITests`, then a look on each device |
| IOS-42 | A | Offline Home, back online, Keep Next Unread | A server that can't be reached: Home leads with one line "Demo Kavita and Demo Suwayomi are offline. Downloaded chapters still open." lined up with the row titles, then a Downloaded row (the profile's downloaded series newest first, filtered like the Downloads screen, each captioned with its complete downloads: "3 downloaded"); no network: "You're offline…" and the same row; the other rows stay; a downloaded series opens from there and its chapter reads. Back online or back in the foreground (debounced, never for a guest): queued progress and bookmarks are pushed once and waiting downloads start again. Keep Next Unread Downloaded (Off, 1, 3, 5, 10; profile default in Settings > Downloads next to Remove After Reading, per series in the Download menu with "Default (Off)" under it and Reset): the next N unread chapters download when a series loads from its server, after reading and at foreground, only for series with a download or their own setting; iPhone, iPad 13" and iPad mini in both orientations | `KeepNextUnreadTests`, iOS `OfflineHomeUITests`, then a look on each device |
| IOS-43 | A/D | Book downloads and background | EPUB and text chapters download as one file from servers that hand them out (OPDS, Calibre, Komga; not Kavita): book.epub (unpacked beside it) or book.txt with chapter.json, complete only when it opens as a book, a picture-book EPUB reads as pages; while one downloads its ring spins (no percentage to show; still and dashed under Reduce Motion) and its value is "downloading"; offline the book reader opens it from the device. Pages download in a background URLSession, a chapter's pages as one batch, two chapters at a time (D: queue 20 chapters, send the app to the background, the server keeps getting requests and coming back counts them without fetching again) | `BookDownloadTests`, iOS `BookDownloadsUITests`, manual |
| IOS-44 | A | Tab bar buttons | No empty glass circle top right on any tab (Home, Library, Collection, Settings, Search; Collection for a guest, Downloads with nothing downloaded). A lone top-right icon (Collection's Downloads, Library, Search, Home without profiles) is the same round glass button, same size, as the series page's Download, not a wider pill. Library with 0 or 2+ servers: a server icon top right ("Add or Remove Servers") opens Servers: every server (tap to edit or remove, parental PIN first), Add Server, Add the Free Library. Search: a microphone top right; one tap asks for Microphone and Speech Recognition the first time, then listens (icon turns into a moving waveform, hint reads "Listening…"), the words fill the field as they're heard and results follow; a pause, a second tap or leaving Search stops it, and other apps' music comes back; with permission off, an alert offers Open Settings; iPhone, iPad 13" and iPad mini in both orientations | iOS `TopBarButtonsUITests`, then a look and a spoken search on a device |

### 3.13 Japanese Look Up (iPhone and iPad)

How it works: [LOOKUP.md](LOOKUP.md). Tests use a small fixture dictionary
(`Fixtures/LookupDictionary`, CC BY-SA 4.0), never the downloaded one.

| ID | Lvl | Check | Pass when | Covered by |
| --- | --- | --- | --- | --- |
| LKP-01 | A | Conjugated forms resolve to the dictionary form | Every rule family (godan endings and rows, ichidan, する and する nouns, 来る, polite, て-form auxiliaries, colloquial contractions, slurred adjectives, い-adjectives) gives the right dictionary form and build-up steps; 必要な never becomes 必要ない; a bare 未然形 is not a word; 分かって keeps 分かる first and 分かつ second; nouns and adjectives are not conjugated as verbs; sound effects are not words | `DeinflectorTests` |
| LKP-02 | A | Words, furigana and the card | Pepper&Carrot and textbook sentences split into the right words with no gap or overlap; a particle never swallows the next word; counters and context readings follow the tokenizer hint; furigana and readings are hiragana only (no romaji) and kana words get none; the card shows the dictionary form, how the printed form is built ("集めてる = 集める + て-form + progressive (てる)"), readable part-of-speech names (never tag codes), the unofficial JLPT level, pitch pattern and kanji | `WordFinderTests` |
| LKP-03 | A | Dictionary file | Forms, entries, kanji, pitch and levels read back; a file from another schema version or a file that isn't a database is refused; lookups are safe from many threads | `LookupDictionaryTests` |
| LKP-04 | A | Page text | Recognised lines group into bubbles (vertical columns read right to left, horizontal lines top to bottom, separate bubbles stay separate, lines without Japanese are left out); a tap maps to the character under it and a word over a column break highlights both parts; a tap on the artwork is not a lookup; a long strip is read in tiles 1.5 screens tall with 20% overlap and a line two tiles both read is kept once; a page's text is cached in memory and on disk under a hashed key, an older cache version is redone, and a guest keeps nothing on disk | `PageTextTests` |
| LKP-05 | A | Dictionary download and builder | The manifest must match this build's schema and name a plain file (never a path or address); the download is unpacked as a stream, its SHA-256 checked and it must open as a dictionary before it replaces the installed one; a bad download leaves the working dictionary alone; a missing release reads "Dictionary isn't available yet. Try again later."; a check for a newer dictionary is due after 30 days; `tools/learner-dict/build.py` output installs and reads back with the app's reader | `LookupDictionaryReleaseTests`, `LookupDictionaryBuilderTests` |
| LKP-06 | S | Turning it on and the card | Look Up is the last row of the reader options and off by default; off, a hold on text only bookmarks (no page read, no panel, no cue); once on, a Look Up cue shows at the top, a tap on text doesn't look up, a hold on a bubble opens the panel and neither turns nor bookmarks the page, and a tap on the cue asks to turn it off; on iOS 26 and later (iOS 18's text recognition doesn't read vertical columns, docs/LOOKUP.md) the vertical bubble's 集めてる chip shows 集める with "集めてる = 集める + …", a hiragana reading, numbered meanings and the kanji; a sound effect gets no chip; closing the panel leaves the page where it was | iOS `LookupUITests` |
| LKP-07 | S | Panel placement | iPhone upright: sheet at 45 % that pulls up to full height, page live above it; iPad upright: the same panel along the bottom (700 pt column on a wide iPad); any window on its side ≥ 700 pt wide (iPad, sideways iPhone): 380 pt side panel with X; a covered bubble moves up just clear of the panel; a hold on a bubble in the middle column (a Menu zone) opens it, double-tap still zooms there; Speak, Translate Sentence and the language button are one height and wrap cleanly on iPhone and iPad mini. Check on iPhone, iPad and iPad mini in both orientations: margins match the cards, the X sits on the sentence's kanji line with its glyph on the card edge, furigana leaves no gaps in the sentence | iOS `LookupUITests`, then a look on each device |
| LKP-08 | S | Vertical reader | With Look Up on, a hold on a bubble in the vertical strip opens the panel with the held bubble highlighted; scrolling keeps it open | iOS `LookupUITests` |
| LKP-09 | S | Dictionary states and credits | Without a dictionary the panel asks for it, and an unpublished release reads "Dictionary isn't available yet. Try again later."; Settings > Default Reader Settings > Japanese Look Up > Dictionary shows the installed file and Dictionary Sources credits EDRDG (JMdict, KANJIDIC2), Kanjium, the JLPT lists (unofficial) and the CC BY-SA 4.0 database. By hand on a real device: Translate Sentence shows and translates into the chosen language (the system offers the language download once; offline before that, the panel says so), a translation's speaker reads it, Speak uses the voice chosen under Voice | iOS `LookupUITests` |
| LKP-10 | A | Target language | The setting follows the device (never Japanese, English when nothing else fits) and keeps Chinese script; every panel word and part-of-speech name has a row in every panel language, others fall back to English; a card uses a language's own JMdict meanings when downloaded and says why it shows English otherwise (no such language, not downloaded, none for this word); meanings files install under their own names and schema; old saved settings decode | `LookupLanguageTests` |
| LKP-11 | S | Target language in the panel | With Translate Into set to German the language button reads Deutsch, the panel's labels are German, and a card says its meanings are English until German meanings are downloaded | iOS `LookupUITests` |

## 4. A test pass, step by step

1. Note the commit (`git rev-parse --short HEAD`), the date, the Xcode and
   tvOS simulator versions.
2. L0: run every `tools/check_*.py`. L1: `swift test`.
3. L3 on the Mac (or use the last green full CI run on that commit). Write
   down the failing tests only.
4. L4: install over the maintainer's app on their simulator (`simctl
   install`, never erase), then walk the **S** rows. Don't add or change
   their servers or logins.
5. L5 when a device run is due.
6. Fill in the record (section 5). For each fail: ID, severity, what you
   saw, how to reproduce. File S1/S2 as issues or backlog items.

## 5. Recording a run

Keep run records out of the repository: they name home servers and real
series. Store them with the project's files (`test-runs/YYYY-MM-DD.md`).
Use this shape:

```
# Test pass YYYY-MM-DD, commit abc1234
Xcode x.y, tvOS simulator x.y (UI-test sim), servers: Kavita x, Suwayomi y

| Level | Result | Notes |
| L0 | pass | |
| L1 | 811/811 | |
| L3 | 205/207 | 2 fails below |
| L4 | 12 pass, 1 fail, 3 blocked | |

## Fails
- PGR-04 (S2): ... steps, expected, seen
## Blocked / not run
- PRF-06: needs a second Kavita login
```

Screenshots from real servers are for the maintainer only and are never
committed (no commercial covers, no adult entries).

## Keeping this guide current

Every PR that adds or changes user-visible behaviour updates this page in
the same PR:

- **New feature:** add rows with a new ID in the right section (or a new
  section), a *Pass when* a stranger could judge, and the tests that cover it.
  Behaviour no test can check gets an **S** or **D** row instead.
- **Changed behaviour:** edit the row's *Pass when*. Don't renumber; a
  removed row's ID is retired.
- **New test class or file:** name it in a row's *Covered by*.
  `tools/check_testing_guide.py` (CI `ui-lint`) fails when a UI test class
  in `App/UITests` or a test file in `Packages/MangaCore/Tests` isn't named
  here, or when an ID is used twice.
- The PR template's testing checklist asks for this.
