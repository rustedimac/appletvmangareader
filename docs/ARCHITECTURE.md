# Architecture

## Layout

| Path | What lives there |
| --- | --- |
| `Packages/MangaCore` | Swift package with all non-UI logic. No SwiftUI. Tested with `swift test`. |
| `MangaCore/Models` | Shared value types: `ServerConfig`, `Profile`, `SeriesSummary`, `SeriesDetail`, `Chapter`, `PageDescriptor`, `HomeFeed`. |
| `MangaCore/Networking` | `HTTPClient`, `HTTPTransport` (mockable), the `MangaServer` protocol every backend implements, and `ServerAddressRouter` / `FailoverTransport` for servers with several addresses (see [SERVERS.md](SERVERS.md#several-addresses-per-server)). |
| `MangaCore/Pairing` | `PhoneSetupHTTP` / `PhoneSetupServer`: the "Set Up from Your Phone" form the Apple TV serves on the local network. |
| `MangaCore/Kavita` | `KavitaClient` (REST, auth key in `x-api-key`, username/password sign-in via `KavitaClient.signIn`) and `KavitaOPDS` URL parsing. |
| `MangaCore/Suwayomi` | `SuwayomiClient` (GraphQL at `/api/graphql`; no auth, basic auth, or `login` + Bearer tokens). |
| `MangaCore/Kavita` | `KavitaClient` (REST, API key → JWT via `api/Plugin/authenticate`) and `KavitaOPDS` URL parsing. |
| `MangaCore/Komga` | `KomgaClient` (REST `api/v1`/`api/v2`, API key or basic auth). |
| `MangaCore/OPDS` | `OPDSClient` (OPDS 1.2 Atom and 2.0 JSON), `OPDSParser`, `ZipArchive` and `LocalArchiveCache` for CBZ files. See `docs/SERVERS.md`. |
| `MangaCore/FreeLibrary` | `FreeLibraryClient`, the built-in source of public-domain Internet Archive items (IIIF) and Pepper&Carrot, read from the curated `catalog.json`. See [FREE_LIBRARY.md](FREE_LIBRARY.md). |
| `MangaCore/Storage` | `AppState` (profiles, servers, per-profile favorites / progress / reader settings / bookmarks), `StateStore` (UserDefaults JSON), `SecretStore` (Keychain), `ProgressSync` (queued pushes, furthest-read merge). `Bookmarks.swift`: `Bookmark`, the `BookmarkSyncing` server capability and `BookmarkSync` merge rules. |
| `MangaCore/ContentFilter` | `ContentFilter` (genre/tag levels, Visible / Not on Home / Blurred / Blurred and Locked / Hidden, and age limit), `ContentRules` (the one set every profile shares, with library and category levels per server), `ContentFilteredServer` (wraps a client so every list leaves Hidden series out, marks Blurred ones `isBlurred` and keeps them off Home feeds), `SeriesGate` (a server's Hidden and Blurred ids), `ContentVisibility` (the same rules for local lists). |
| `MangaCore/Images` | `ImagePipeline` (`ImageLoading`): authorized image fetch, ImageIO downsampling, memory + disk cache, shared downloads, prefetch with original pixel sizes. Views use `RemoteImage` in `App/Sources/Shared/Images`. |
| `MangaCore/Sync` | Cloud sync and backup: `SyncMapper` (AppState ↔ `SyncRecord`), `SyncMerge`, `SyncEngine`, `SyncStore` (`CloudKitSyncStore`, `GoogleDriveSyncStore`, `LocalOnlySyncStore`, `InMemoryCloudStore`), `MangaBackup`, `BackupWebServer`. See [ICLOUD.md](ICLOUD.md). |
| `MangaCore/Trackers` | AniList, MyAnimeList, MangaUpdates, Kitsu and Hardcover: `TrackerSignIn` (sign-in URLs, state nonce, callbacks), `AniListClient`, `MyAnimeListClient` + `MyAnimeListAuth`, `MangaUpdatesClient`, `KitsuClient` + `KitsuAuth`, `HardcoverClient` + `HardcoverAuth`, `TrackerTokenStore` (Keychain only), `TrackerStore` (accounts, links, queued pushes), `TrackerProgress` (what to write, never lower), `TrackerSync`. See [TRACKERS.md](TRACKERS.md). |
| `MangaCore/Reader` | `ReaderSettings`, `SpreadLayout` (two-page pairing), `ReaderNavigator` (page turns, chapter edges, re-layout anchoring, preload order) and `SpreadGeometry` (seamless spread frames). |
| `App/Sources/Shared` | `AppModel`, the `@Observable` app model in the SwiftUI environment, plus shared views. |
| `App/Sources/Shared/Design` | Design tokens (`Space`, `Radius`, `Size`, `Grid`, `Layout`) and shared layout components (`SettingsPage`, `ActionRow`). Rules in `docs/DESIGN_GUIDE.md`. |
| `App/Sources/<Tab>` | One folder per tab: Home, Library, Favorites, Search, Settings. |
| `App/Sources/Reader` | `ReaderView` (entry point) and `ReaderSession` (shared reader state and progress saving). `Paged/`, `Webtoon/` and `Menu/` hold the paged reader, the vertical reader and the in-reader menu. |
| `App/UITests` | XCUITest UI tests. Launch with `-uiTesting` for in-memory state. |

## Rules of the road

- **UI never talks to Kavita or Suwayomi directly.** It calls `MangaServer`
  through `AppModel.client(for:)`. New backend capabilities go on the protocol
  first, with an implementation and tests for both clients.
- **All persisted changes go through `AppModel.update { }`**, which mutates
  `AppState` and saves it. Add new persisted fields to `AppState` /
  `ProfileData` with tests in `AppStateTests`.
- **An update must never reset saved state.** Every saved type decodes with
  the `tolerant` helpers: a missing field or an unknown value falls back to
  a default instead of failing its entry. Every saved shape is a fixture in
  `Tests/MangaCoreTests/Fixtures/SavedData` (older ones inline in
  `AppStateUpgradeTests`); when you change what the app saves, add a new
  snapshot. `SavedDataUpgradeTests` checks it field by field and fails until
  you do. Renames or moves bump `AppState.currentVersion` with an
  `AppStateUpgrade.step`. If the normal decode still fails, `StateStore`
  salvages what it can entry by entry and keeps the original bytes under
  `StateStore.backupKey`. `AppLaunch` (`MangaReaderApp.swift`) makes the
  model only once saved data can be read, so nothing loads or saves before
  the first unlock after a restart. Rules:
  [UPGRADE_SAFETY.md](UPGRADE_SAFETY.md).
- **Secrets never go in `AppState`.** Credentials are per profile, per server,
  in the Keychain.
- **tvOS storage is small.** Only UserDefaults (~1 MB) and the Keychain
  persist. Caches may be purged at any time. Keep `AppState` compact.
- **Profiles.** On a multi-user Apple TV the Apple TV user *is* the
  profile (see "Apple TV users" below); in-app profiles are the fallback.
  Favorites, local progress and reader settings belong to a
  profile. Kavita progress syncs to that profile's Kavita user. Suwayomi has
  one progress per server, so by default only the profile that added the
  server syncs there and others keep progress locally
  (`ProfileServerSettings.syncProgressToServer`).

## Choosing libraries to import

Each profile picks which Kavita libraries or Suwayomi categories it imports
from each server (`ProfileServerSettings.selectedCategoryIDs`, nil = all,
which is also what servers saved before this setting get). The server
editor shows the checklist once a connection test succeeds, and right away
when editing; the Library tab's "Choose Libraries/Categories" button opens
the same list (`CategorySelectionView`), whose first row links to the
server's content filters (`CategoryLevelsView`). `CategorySelection` holds the
rules: ticking everything is stored as nil so libraries added to the server
later show up too, a list opened without a change keeps what was saved, and
at least one must be ticked.

`AppModel.client(for:)` builds clients limited to the selection
(`MangaServerFactory.make(categoryScope:)`), so Home, Library, Search and
the server's categories all follow it. Favorites are filtered with
`AppState.visibleFavorites`, using the library/categories stored on each
`SeriesSummary` (favorites saved without them always show).

- Kavita: newly added sends a FilterV2 `Libraries contains 1,2` statement;
  On Deck passes `libraryId` when one library is picked and otherwise
  over-fetches and filters; recently updated and search have no library
  filter, so results are filtered by `libraryId`.
- Suwayomi: manga queries add `filter: {categoryId: {in: [...]}}`, and
  Default (id 0) is matched with `{categoryId: {isNull: true}}`. Chapter
  feeds first fetch the ids of manga in the picked categories and pass
  `mangaId: {in: $ids}`. Every manga query also fetches
  `categories { nodes { id } }`, and an empty list means Default.

Every client also drops anything outside the selection after the server
answers, as a safety net.

## Content filters and profile PINs

Content is Visible, Not on Home, Blurred, Blurred and Locked or Hidden by genre, tag, age rating, and by
whole library or category. The levels are **one set for every profile**
on the device: `AppState.contentRules` (`ContentRules`: a `ContentFilter`
for genres, tags and age limit, plus `categoryLevels` per server), edited
in Settings → Content & PIN (`ContentSettingsView`, and
`CategoryLevelsView` for one server's libraries). The one exception is a
server added for one profile only: its genres, tags and age limit come
from that profile's `ProfileData.contentFilter` ("Applies To" in Content &
PIN). `AppState.contentFilter(profile:server:)` joins the right filter with
the server's library levels (`ContentFilter.withCategories`); everything
not listed is Visible, so anything new on a server starts Visible. State
saved before the shared set existed migrates to the strictest of the
profiles' filters (`AppState.migratedRules`, `ContentFilter.strictest`).
With Apple TV users the set travels in `SharedServerDirectory.contentRules`.
Each profile's own import ticks (Library tab) still apply on top.

Libraries and categories can be marked **Adult**
(`ContentRules.adultCategories`, the second section in `CategoryLevelsView`),
for adult libraries whose books carry no age rating. `ContentRules.levels(server:under:)`
gives each Adult one the profile's age-limit level when the limit is below
X18+, so `AppState.contentFilter(profile:server:)` hides or blurs it like an
X18+ series. `AppState.topShelfFilter` hides every Adult library or category
whoever is active, even a profile with no limits.

Libraries and categories can also be **Not Tracked**
(`ContentRules.untrackedCategories`, a second section in
`CategoryLevelsView`), apart from their level. `AppState.isUntracked`
matches a series by `memberCategoryIDs`. The section's first switch sets a
whole server Not Tracked (`ContentRules.isServerUntracked`, kept as
`wholeServerID` in that server's set): every series there matches, one
whose library isn't known too. `AppModel.recordLocalProgress`
and `startRecordingProgress` then keep only the page: no reading log, no
read mark from finishing, no server push (so no tracker update either).
History (`AppState.history`), the local Continue Reading, the Top Shelf's
and the server's Continue Reading (`HomeSource.untrackedCategoryIDs`, the
server keeps its own list) leave those series out. Hide Activity on the
series page does the same for one series (docs/COLLECTION.md).

- **Where it applies.** `AppModel.client(for:)` wraps every client in
  `ContentFilteredServer` when the filter is on. The wrapper asks the
  backend once for the ids it hides (`MangaServer.hiddenSeriesIDs(for:)`,
  cached five minutes) and drops them from feeds, library pages, search,
  collections, smart filters, reading lists and series detail (which reads as not found). Lists built from saved
  data go through `AppModel.visibleSeries(_:)` / `ContentVisibility`:
  Favorites, Pick Up Again and the **Top Shelf**. All fail closed: if the
  hidden ids can't be loaded, nothing from that server shows; once they
  have been, saved lists and open pages go by the last answer while the
  server can't be reached.
- **Kavita**: one FilterV2 query, `combination` 0 (or): `Genres contains`
  and `Tags contains` with ids from `api/Metadata/genres` / `tags`,
  `AgeRating > limit`, and optionally `AgeRating <= 1` for unrated. Paged
  500 at a time. Genre and tag names match ignoring case and accents.
- **Komga** reads every series' metadata (`POST api/v1/series/list`, 500
  per page) and matches genres, series and book tags, and the age rating in
  years (`KomgaClient.ageRating(years:)` maps it onto the Kavita scale).
- **Suwayomi** has genres (`MangaType.genre`) and `source.isNsfw`, read for
  the whole library in one query. Any age limit hides NSFW-source manga (as
  X18+); "hide unrated" doesn't apply. Tags don't apply.
- **OPDS** has no filter support: with a genre, tag or age rule it shows
  nothing; with a Hidden or a Blurred and Locked section its search results
  are left out, as they don't say which section they're from.
- **The genre and tag checklist** (`contentFacets()`) lists only what the
  profile imports: Kavita passes `libraryIds` to `api/Metadata/genres` and
  `tags`, Suwayomi keeps manga in the ticked categories (no category =
  Default, id 0), Calibre and the Free Library read only ticked libraries or
  collections, and nothing ticked means nothing listed. Hiding itself still
  covers every series. `ContentFacets.merged(loaded:filter:)` drops hidden
  names no server lists any more, unless a server couldn't be reached. The
  screen order is PIN, Age Limit, Libraries and Categories, then Hidden
  Genres and Hidden Tags at the bottom, reloading when a tick changes.
- Backends that don't implement the two methods get defaults that offer
  no facets and fail closed when a filter is on.

Parental PIN: four digits, **one for the whole Apple TV** (`ParentalPIN`,
stored under `ParentalPIN.id` in `KeychainPINStore`, user-independent
keychain on tvOS so every Apple TV user shares it). Only a salted
PBKDF2-SHA256 hash is kept, this device only, never in `AppState`. There's
no admin profile. `ProfileLocks` tracks which profiles were opened with it
this session (all lock again when the app goes to the background) and
throttles wrong PINs: five tries, then 30 s doubling up to 15 min. Once set
it guards Content & PIN, profile editing and adding, server changes,
library picks and Sync and Backup on every profile.
`AppState.requiresPINToOpen` (per profile) also asks for it on the profile
picker, so a guardian can lock settings without locking a child out.
`ParentalPIN.adoptLegacyPINs` turns an old per-profile PIN into the
parental PIN at launch. Views use `PINGate(reason:)` around a destination
and `ParentalPINEntry` for every other prompt. Both go through
`PINEntryView`, which shows `PINPadView` (the keypad, `pin.key.<n>`) for a
number PIN or `BlindPINPadView` (remote presses, nothing on screen to
follow) for a button PIN, by the stored record's `PINKind`. See
docs/PIN_AND_AGE_GATING.md.

Every `PINGate` asks on **every visit** (`PINVisit`): the session unlock
from the profile picker, a deep link, another gate, or having just set the
PIN never opens a settings screen, so whoever picks up the remote next
can't change the age limit or other settings. A visit stays open while its
screen shows (including setting or removing the PIN there) and closes when
profiles lock again (`ProfileLocks.generation`, bumped by `lock`/`lockAll`,
e.g. when the app goes to the background). The session unlock still
decides whether a profile opens without asking again.

## Server API notes (verified against Kavita 0.9.1 and Suwayomi 2.4)

Kavita
- Auth: every call sends the profile's auth key as `x-api-key`. Older servers that refuse it get `POST api/Plugin/authenticate?apiKey=…&pluginName=…` → `{ token }` as `Authorization: Bearer`. Logging in replaces the user's only refresh token, so the app avoids it (see [PROGRESS_SYNC.md](PROGRESS_SYNC.md)).
- Username/password sign-in: `POST api/Account/login`, then reuse or `create-auth-key` "Apple TV Manga Reader". The password is never stored.
- Images take `?apiKey=` and need no Bearer header: `api/Reader/image`, `api/Image/series-cover`. `KavitaClient.authorize` adds it as the request is made, for the server's own addresses only; the addresses the app keeps hold no key.
- `api/Reader/file-dimensions?chapterId=` gives every page's width/height up front, so spreads are known before loading.
- List endpoints return a `Pagination` response header.

Suwayomi
- No auth by default. `orderBy`/`orderByType` work (deprecated in favor of `order: [{by, byType}]`).
- Timestamps are strings: `lastReadAt` / `fetchedAt` in seconds, `uploadDate` in milliseconds.
- `pageCount` is `-1` until `fetchChapterPages` runs. Page sizes are only known after an image downloads.
- `UpdateChapterPatchInput` fields: `isBookmarked`, `isRead`, `lastPageRead`.
- Mark unread: `updateChapters(input: {ids, patch: {isRead: false, lastPageRead: 0}})`. A whole series looks up its chapter ids first.

Kavita mark unread: `POST api/Reader/mark-multiple-unread` with `{seriesId, volumeIds: [], chapterIds}` for chapters, `POST api/Reader/mark-unread` with `{seriesId}` for a series.

Komga (verified against 1.30.2)
- Login: `X-API-Key` header, or basic auth with the email and password. Images need it too (`authorize`).
- `POST api/v1/series/list` and `api/v1/books/list` take `{"condition": …, "fullTextSearch": …}`; `GET api/v1/series` is deprecated since 1.19.
- Pages are one-based everywhere (`books/{id}/pages/{n}`, read progress `page`). `books/{id}/pages` gives every page's width/height.
- Text EPUBs (checked against 1.30.3): `read-progress` with a page answers 400, `completed` and DELETE work; `readProgress.page` is a share of the book's length, not a section. `books/{id}/positions` and `books/{id}/progression` answer 406 to `Accept: application/json`; a `progression` that isn't newer than the last answers 409.
- `series/new` and `series/updated` take `library_id` as a comma-separated list. Genres come back lower-case.

OPDS (verified against Komga 1.30.2 and Stump)
- OPDS-PSE `{pageNumber}` is zero-based. `pse:lastRead` is one-based in Komga. Stump links are relative and its templates already carry a query (`?zero_based=true`).
- `URL` percent-encodes `{}`, so templates are kept as strings (`OPDSLink.template`).
- Series and chapter ids carry what's needed to reopen a book (`OPDSBook`, base64 JSON), so favorites and progress survive catalog changes. What a listing shows takes the id it was saved under (`AppState.savedIDs`), matched by its link (`OPDSClient.stableKey`), so a new summary, cover or reading place, or another address, doesn't make it a new series. Saved ids are never rewritten. OPDS can't store progress; the editor hides the sync toggle and saves it off. Settings' pages for libraries and content levels move what was picked or set for a section to the id it's listed under when they open (`OPDSClient.asListed`, `ContentRules.renameCategories`).

## Double-page spreads

`SpreadLayout` pairs pages. Wide images are always alone; pairing restarts
after one. The first page is alone by default (cover). Cover on Its Own Page is
the only pairing control: flipping it per series is how a book whose pairs come
out wrong is fixed. The old "Shift by one" (`shiftPairing`) did exactly the
same thing, so it was folded in: `PagePairing.swift` reads and writes it as
`firstPageAlone != shiftPairing` with the shift cleared, and the field stays
only so older saves and iCloud peers decode. Unknown sizes
count as tall; the reader re-lays out when sizes arrive and keeps the current
page on screen. See `SpreadLayoutTests` for the exact rules.

## Reader contract

`ReaderView(series:chapters:start:)` creates a `ReaderSession` and shows
`PagedReaderView` or `WebtoonReaderView` by `settings.mode`, with
`ReaderMenu` overlaid while `session.isMenuPresented` is true.

- Paged reader: `session.turn(.left/.right)` for remote presses. The first
  press past a chapter edge shows a transition card (`session.edge`), the
  second opens the next or previous chapter.
- Webtoon reader: `session.reportVisiblePage(_:atEnd:)` as it scrolls;
  `atEnd` once the bottom of the chapter's last image is on screen.
- Both: `session.reportSize(_:forPage:)` when an image's pixel size is known.
- Menu: `session.updateSettings(_:)` applies live and saves for the series.
- Progress is saved locally on every page change
  (`AppModel.recordLocalProgress`), so a crash or force quit never loses
  the page. The server push (`AppModel.recordProgress`) waits two seconds
  after the last page turn, and also runs on chapter change, on close and
  when the app leaves the foreground.
- A chapter opened without a page resumes exactly where it was left
  (`ResumePosition`: this session's position, then local progress unless
  the server's is newer, then the server's). The previous chapter, reached
  from the start of the next one, opens on its last page. The next chapter
  opens where it was left if it's half-read, and on its first page if it's
  unread or finished (`ResumePosition.pageGoingOn`); so does a series' next
  book.

## Images

Every cover and page goes through `ImagePipeline.shared` (the SwiftUI
environment's `\.imagePipeline`). Pass `targetSize` in **pixels**; a side of
0 or infinity is unconstrained, so the webtoon reader can pass only a width.
Images are decoded at that size, never upscaled, and capped at 16,384 px.

- Memory: `NSCache`, 256 MB of decoded bitmaps, cleared on memory warnings.
  Target sizes are rounded up to 64 px so small layout changes reuse a decode.
- Disk: encoded bytes in `Caches/ImagePipeline`, 512 MB, oldest-first trim,
  SHA-256 file names. Only bytes ImageIO can read are stored. A URL ending
  in `#tile-<chapter id>` (Suwayomi's chapter grid, whose tiles are whole first pages)
  keeps a JPEG of about 384 px instead, under its own key.
- A cover replaced on its server keeps its address, so a picture kept on disk
  for over a day shows at once and is asked for again behind it
  (`ImagePipeline.checkAgain`): one at a time, once a day at most, and never
  tiles or a folder's files. The new one shows the next time it's drawn.
- Chapter cache: pages of the open chapter (and the two opened before it, and
  the next one once 70% is read) live in `Caches/ChapterPages`, one folder per
  chapter, with small decoded thumbnails in memory (`ChapterPageCache`, filled
  by the reader's `ChapterPreloader`). The pipeline reads it before the disk
  cache. See [PRELOADING.md](PRELOADING.md).
- Cache keys drop Kavita's `apiKey`, so keys never reach disk and profiles share entries.
- Server answers are kept in memory only, never in the system's web cache on disk (`URLSessionTransport.keepAnswersOffDisk`).
- Requests for the same URL share one download, which is cancelled only when
  every waiter is gone. At most 6 downloads run at once, and on-screen `load`s
  go ahead of prefetches.
- Downloads are resilient (`RetryPolicy.images`): each attempt has a
  20 s limit, counted from when it gets a download slot so queueing never
  times out, and timeouts, dropped connections, 408/429 and 5xx are retried
  twice more after 0.75 s and 1.5 s. 401/403/404, bad image bytes and
  cancellation fail at once. Nothing about a failure is cached, so a later
  `load` (a Retry button) starts fresh. `PageLoadFailure.message(for:)`
  turns the error into a short line for the reader.
- `prefetch(_:server:targetSize:onPixelSize:)` reports each image's original
  size, which is how readers learn Suwayomi page sizes. Without a
  `targetSize` it only downloads and reads the header.

## Paged reader

`Reader/Paged/PagedReaderView` shows one spread at a time. Frames come from
`SpreadGeometry` (both pages at one height, edge to edge, pixel-snapped) and
each image is drawn to exactly its frame, so a printed spread split across
two files reads as one picture. Pages load through the shared
`ImagePipeline` (`\.imagePipeline`), decoded to fit the screen in pixels;
the reader prefetches ±2 spreads nearest first at that same target, so
preloaded pages are memory-cache hits, and cancels prefetches that leave the
window. Sizes learned while preloading feed `reportSize`, so Suwayomi
chapters pair correctly before the reader reaches a wide page.

### Fit, zoom and crop

- **Fit** (`ReaderSettings.fit`): Fit Screen shows the whole spread; Fit
  Width fills the screen's width and Fit Height its height.
  `SpreadGeometry.canvas(for:in:_:fit:scale:)` lays the spread out on a
  canvas at least the size of the screen, with the same seamless,
  pixel-snapped frames.
- **Zoom and pan**: `PagedViewport` holds the zoom and the position as a
  0–1 fraction of what can be panned on each axis, so it survives the
  canvas changing size. Click zooms to `zoomScale` (1.5×, 2×, 3×) around
  the screen's center; click again or Menu zooms out; turning resets it.
  `PagedRemote.action(for:...)` decides what a press does: left/right pan
  while more of the spread lies that way and turn the page when pressed
  toward an edge the view is already at (no dropping to the next row);
  with no sideways room (Fit Width) forward scrolls down before turning;
  down opens the menu only when nothing is below. A spread reached going
  forward opens at its top, going backward at its bottom.
- **Touch-surface drag**: `TouchSurfacePan` puts a UIKit pan recognizer
  for indirect touches on the window while the spread is bigger than the
  screen, so a finger on the Siri Remote moves the page freely
  (`PagedViewport.dragged`). The swipe's own move command, arriving just
  after, is ignored so it doesn't pan or turn a second time.
- **Crop borders**: `BorderCropDetector` finds plain white or black
  margins on a 256 px grayscale thumbnail and returns `CropInsets`
  (fractions). Results are cached per image URL (`PageCropCache`) and per
  page in `ReaderSession.crops`, detected for preloaded pages too, and
  before a page first shows so it doesn't jump. `SpreadCrop` keeps a
  two-page spread seamless: both pages share the smaller top and bottom
  crop and the inner edges are never cropped.
  A split wide page's half (`SpreadCrop.half`) keeps the fold uncropped
  and crops its outer side by the page's own margin.

UI tests: `ReaderFitZoomUITests` (`-readerFit width`, `-readerCrop 1`,
`-readerZoom 3`, and `-readerDemoMargins 1` to draw pages with margins).
The page indicator's accessibility value reports the viewport.

## Failed pages

A page that still fails after the automatic retries never closes the
reader or blocks page turns. It shows a card ("Page 3 didn't load", the
reason from `PageLoadFailure`, a Retry pill drawn as the focused control).
The reader keeps focus, so left/right still turn pages and Select retries
the failed pages on screen.

- Paged: `ReaderSession.pageFailures` / `retryVisibleFailedPages()`
  (Select retries before anything else Select does). Each
  page view's load task is keyed by `pageRetryTokens[page]`, so a retry
  reloads only the failed pages. Revisiting a spread retries its failed
  pages once more on its own.
- Webtoon: `WebtoonStripController.failedPages`. Failed pages are not
  reloaded on every scroll; Select retries those on screen. Size
  prefetches that fail wait 15 s before trying again.
- A chapter's page list is fetched with `RetryPolicy.pageLists` before the
  chapter error card (with Try Again) shows. An empty list counts as a
  failure. Try Again loads it with the start page it was asked for
  (`ReaderSession.requestedPage`).

## Reader demo for UI tests

Launch with `-uiTesting -readerDemo` to open `ReaderView` on a local fake
series (`Reader/Demo/ReaderDemo.swift`): three chapters, one with sizes known
up front, one with sizes learned on load, pages drawn on device. Options:
`-readerDirection leftToRight`, `-readerLayout single`,
`-readerStartChapter 2`, `-readerStartPage 3`. The webtoon reader and menu
tests can reuse it. The demo injects an `ImagePipeline` whose transport
draws `demo://` pages, so it runs the real image path.
`-readerPageFaults "1.2=fail3,2.0=hang1"` makes chosen pages (chapter
1-based, page 0-based) return HTTP 503 or hang for their first N requests
(`DemoPageFaults`), and the demo uses a short retry policy (2 attempts,
`-readerAttemptTimeout`, default 1.5 s). `2.list=fail2` fails chapter 2's
page list, `2.list=empty1` answers it with no pages, and with `-readerBook`
`book.2=fail1` the text of the book's third section (Apple TV's pages; Read
Aloud and Word by Word on iPhone and iPad) and `book.2.page=fail1` its page
on iPhone and iPad. `fail2after1` serves the first request and fails the
next two.

## Live servers in the simulator

`-uiTesting -liveServers` adds real servers from environment variables, so
nothing has to be typed on the simulator keyboard and no key goes in the
repo: `MR_KAVITA_OPDS` (a Kavita OPDS URL) and `MR_SUWAYOMI_URL` (plus
optional `MR_SUWAYOMI_USER` / `MR_SUWAYOMI_PASS`). From a UI test, pass them
through `app.launchEnvironment`; from `xcodebuild test`, prefix them with
`TEST_RUNNER_`.

ATS: the servers are plain HTTP on home hostnames, so the app sets
`NSAllowsArbitraryLoads`. Don't add `NSAllowsLocalNetworking`: when it is
present ATS ignores `NSAllowsArbitraryLoads` and only exempts `.local`
names and IP addresses, which blocked hosts like `kavita.home`.

## Webtoon reader

`Reader/Webtoon/WebtoonReaderView` is a continuous vertical strip. The
layout math lives in MangaCore (`WebtoonLayout`, tested in
`WebtoonLayoutTests`) and works in whole device pixels: the column width
keeps the screen's parity so it centers exactly, and each page's height is
`round(column × height / width)`, so every page starts on the pixel where
the previous one ends. Unknown sizes use the chapter's median aspect until
the image arrives.

- **No jumps.** Every re-layout (a size arrives, a chapter joins or is
  dropped, the width changes) captures a `WebtoonAnchor` (the item at the top
  of the screen and the offset into it) and restores it afterwards.
  Sizes for pages a few screens ahead are fetched early so they are right
  before they come into view.
- **Big pages.** `WebtoonTilePlan` decodes at the column width (never above
  the source size) and splits strips taller than 4096 decoded rows into
  tiles that each map to whole display pixels, within a 48 MB budget per
  page.
- **Chapters.** `WebtoonStrip` holds up to three chapters. The next chapter
  joins below when the reader is two screens from the end, the previous one
  above when scrolling near the top, with a divider between them. Crossing
  into another chapter calls
  `ReaderSession.adopt(chapter:pages:sizes:page:atEnd:)`
  so the session switches without a loading state.
- **Remote.** `WebtoonScrollView` (UIKit, focusable; its own scrolling is off so tvOS does not add a half-screen jump per click) follows touch-surface
  swipes; click up/down glides `webtoonScrollStep` of a screen; holding
  scrolls continuously and speeds up; left/right snaps to the previous/next
  page; a click retries a failed page on screen; Play/Pause (caught for
  every reader by `ReaderRemoteCatcher`) toggles auto-scroll; Menu passes
  through to `ReaderView`. The full button map
  is `ReaderControls` (MangaCore), shown in Settings > Remote and
  Controller and in docs/CONTROLS.md.
- **Auto-scroll.** `WebtoonScrollDriver` moves the strip at
  `WebtoonAutoScroll.speed(level:viewport:)` (five named steps, Very Slow
  to Very Fast, on the old 1–10 level scale so saved levels still work),
  tracking the position below a pixel so slow speeds stay smooth. While it
  runs up/down (clicks or swipes) change the step; Play/Pause or Menu stops
  it. It stops when the menu opens, a chapter loads
  or the series ends, and waits at the bottom while the next chapter
  joins. The level is saved per profile (`ProfileData.autoScrollLevel`),
  not per series, and the menu has a speed row and a Start button.
- **Screen.** `ScreenAwake` turns the idle timer off on iPhone and iPad for
  Settings > Display > Keep Screen On's time (`ReaderScreenSleep`: Off, 5,
  10 (the default) or 30 minutes, or While Reading) after the last touch, key
  press or page turn in a reader, books too; then the screen dims and locks
  as usual. While auto-scroll, the page timer, Read Aloud or Word by Word
  plays it stays on, and on Apple TV only then. It goes back on when the last
  reader that needs it closes.
- Only views within a screen above and two below the top exist; the rest are
  recycled.

UI tests: `WebtoonReaderUITests`, launched with
`-uiTesting -readerDemo -readerMode webtoon` (optionally
`-readerWebtoonWidth 1.0`).

## Game controllers

`Shared/Controller/GameControllerHub` watches connected extended gamepads
and passes the buttons tvOS doesn't map to the open reader (`ReaderView`
registers its session). The d-pad, A and B already drive the focus engine
like the remote's arrows, select and Menu, so browsing needs nothing
extra. The mapping lives in MangaCore (`GamepadMapping`, `GamepadStick`,
tested in `ReaderInputTests`):

| Input | Paged | Vertical |
| --- | --- | --- |
| ☰ Menu (Options / Start) | Open / close options | Open / close options |
| D-pad | Turn pages (left / right) only | Scroll (up / down) only |
| Y | Bookmark | Bookmark |
| X | Page timer | Auto-scroll |
| L1 / R1 (LB / RB) | Previous / next chapter | Previous / next chapter |
| L2 / R2 (LT / RT) | (unused, so small controllers lose nothing) | (unused) |
| View / Share | Show the page number | Show the page number |
| Either stick | (focus) | Smooth scroll, quadratic past a 15% dead zone |
| B | Close options, then the reader | Close options, then the reader |

The d-pad's up/down extras on the remote (bookmark, thumbnails) are skipped
when the press came from a controller d-pad (`GameControllerHub.dpadRecentlyActive`),
and a Back that arrives within 0.35 s of ☰ is dropped in case tvOS also
turns ☰ into Menu.

The strip ignores arrow presses while a stick is pushed in case tvOS also
turns the stick into presses, and drops a second auto-scroll toggle within
0.3 s (`ReaderSession.togglePlay`) in case one press arrives as both X and
Play/Pause. XCUITest can't
press controller buttons, so only the mapping is unit tested; check on a
device with a controller.

## Reader menu

`Reader/Menu/ReaderMenu` is a drawer on the right, so the page stays in
view and changes show behind it as they're made. Holding Play/Pause
(every reader; `ReaderRemoteCatcher` adds window-level recognizers so it
works whatever has focus) or ☰ on a controller opens it; Menu or a
Play/Pause press closes it. Menu closes one layer at a time
(`ReaderSession.back()`: thumbnails opened from the options go back to the
options, then the options, the page number, zoom, auto-scroll or the page
timer) and only then closes the reader. A tap on the touch surface (an
indirect touch with no click) shows `ReaderHUD`: the page number, the
title, and a Play/Pause icon with "Hold for options", for 3 s. The bottom
of the Settings tab lists the button map (`ReaderControlsLegend`; on iPhone and iPad a
group, only for a connected controller or keyboard). The first few times
each mode opens, `ReaderControlsHint` names the route at the top of the
screen (`ReaderHintTracker`; off in UI tests unless `-readerHints`). While it's open the reader under it
is disabled so focus can't leave the drawer. Two tabs:

- Settings: one row per setting, options side by side. Which rows show
  comes from `ReaderMenuOptions.items(for:)` (paged: layout, direction,
  in two-page layout Cover on Its Own Page, then page fit, crop borders and
  click-to-zoom level; vertical: column width and auto-scroll speed).
  Every change goes through `session.updateSettings(_:)` and is
  saved for the series. "Set as Default" copies the settings to the
  profile default; "Reset to Default" brings the series back to it. A
  setting that comes to equal the default is let go, except the page layout,
  which only an edit of the layout or a reset lets go: the Mac starts manga
  with a layout of its own.
- Chapters: the series' chapters with the open one focused; picking one
  opens it.

Control identifiers are `reader.menu.<row>.<option>` (for example
`reader.menu.layout.single`), used by `ReaderMenuUITests`.

## Picture controls, split pages and the page scrubber

- **Picture controls** (`PictureSettings`, inside `ReaderSettings.picture`):
  brightness, contrast, color (normal, grayscale, night/invert), sharpen
  and upscaling. They sit in the Settings pane of the reader menu under
  "Picture" (rows from `ReaderMenuOptions.pictureItems(for:)`) and in
  Settings → Default Reader Settings. Brightness, contrast and color are
  SwiftUI view effects (`pictureAdjustments(_:)`), applied to the paged
  spread and to the webtoon strip, so they're instant in both readers.
  Sharpen (`CISharpenLuminance`) and Sharp (Lanczos) upscaling
  (`CILanczosScaleTransform`, for scans smaller than the screen) re-render
  page images in `Reader/Picture/PictureProcessor` (Core Image on Metal, off
  the main thread, cached), so they're paged-reader only.
- **Split wide pages** (`ReaderSettings.splitWidePages`, single-page paged
  layout): `SpreadLayout.singles(splitting:direction:)` turns a wide page
  into `.half(page, .right)` then `.half(page, .left)` for right-to-left
  (the other way for left-to-right). Both halves are the same page for
  progress and bookmarks; the indicator says "4 / 6 · Right half". The
  image decodes at twice the screen width and is clipped to the half. A
  re-layout keeps the half on screen (`spreadIndex(keeping:page:)`), and
  the chapter only completes on the last page's second half.
- **Page scrubber** (`Reader/Scrubber/PageScrubberView`, rules in
  `PageScrubber`): Pages in the menu header opens a thumbnail strip along
  the bottom with a progress bar, in either reader. Thumbnails run in
  screen order, so right-to-left series put page 1 on the right; left and
  right move a page, up/down jump 10 pages back/forward, click opens the
  page (`ReaderSession.jump(toPage:)`), Menu closes. It's shown through the
  menu's presentation flag (`ReaderSession.overlay == .scrubber`), so the
  reader is disabled and takes focus back the same way as for the menu.
- All of it is in `ReaderSettings`, so it saves per series and as the
  profile default, and syncs through the existing `readerDefaults` and
  `readerOverride` SyncMapper domains. `ReaderSettings` and
  `PictureSettings` decode missing or unknown fields to defaults, so
  settings from older or newer builds always load.
- UI tests: `ReaderPictureScrubberUITests` (`-readerSplitWide YES` turns on
  splitting in the demo reader).

## Sorting names

`NaturalSort` (MangaCore/Sorting) is the one place names are ordered:
series titles, chapter names, page and file names. Digit runs compare by
value ("Ch 2" < "Ch 10", "10.5" between 10 and 11, any length, full-width
and other Unicode digits), kanji numerals are read as numbers ("第二話" <
"第十話"), text uses the locale's collation ignoring case, accents and
width, and spaces/punctuation/brackets only separate runs. The
`.fileName` option also skips digit-free tags like `[Group]` or
`(Digital)` and the extension. Ties fall back to the exact characters, so
the order never depends on input order. Use `naturallySorted(by:)`; don't
sort names with `<` or `localizedStandardCompare`.

`ChapterOrdering.readingOrder` orders a server's chapters: by the server's
position when it has one (flipped if most neighbouring chapter numbers go
down, so one odd number can't flip a series), else by number, else by
natural name, with natural-name ties. Suwayomi uses it; Kavita keeps its
own sort numbers and breaks ties by natural name.

## Reading progress sync

Research and rules: [PROGRESS_SYNC.md](PROGRESS_SYNC.md). In code:

- `AppModel.recordProgress` writes local progress (with a secret-free
  `SeriesSummary` for the local Continue Reading row), queues a
  `PendingProgress` when the profile syncs, pushes, and clears the queue
  entry once the server accepts it.
- `AppModel.seriesDetail` merges the server's chapters with queued changes
  through `ProgressSync.reconcile` (the furthest read wins per chapter)
  and pushes the local winners (`ProgressSync.push`).
  `AppModel.syncPendingProgress` runs it for every series with a queue
  before Home loads (`ProgressSync.run`). Both pass over what the server
  refuses and end when it can't be reached.
- A failed push also schedules `AppModel.schedulePendingRetry`, which runs
  `syncPendingProgress` again after `RetryBackoff` (5 s doubling to every
  5 min, with jitter) until the server answers. Coming back to the
  foreground retries at once (`retryPendingProgressNow`).
- `SeriesDetail.continueChapter` follows Kavita's continue point: the most
  recently read unfinished chapter, else the first unread after the last
  read one.
- Profiles that don't sync to a server get `HomeSource.localContinueReading`.
- The server editor signs Kavita in with a username and password
  (`AppModel.resolveCredential`, faked in UI tests: reader / secret) and
  turns sync on for Suwayomi logins that map to a server user.
- Tests: `ProgressSyncTests`, sign-in tests in `KavitaClientTests` and
  `SuwayomiClientTests`, UI tests in `ProgressSyncUITests`.

## Library browsing and Home layout

Per-profile browsing preferences live in `ProfileData.browse`
(`BrowsePreferences`, nil until something changes, and only non-default
fields are encoded). `AppState+Browse.swift` and `AppModel+Browse.swift`
hold the accessors.

- **Sort, filter and display** (`SortControl` and `LibraryOptionsSheet` on
  iPhone and iPad, `LibraryOptionsDrawer` on Apple TV, one per library or category, keyed by
  `LibraryKey`): `LibrarySort` (a field and its order in one saved value;
  menus list `LibrarySort.fields` and switch the order with `reversed`),
  the library's `LibraryReadingStyle`, `GridOrder`,
  and the profile-wide `GridDensity` (poster size for library grids,
  Favorites and the Home and Search shelves; Medium is 230 pt).
- **Sorting.** `MangaServer.series(in:page:pageSize:sort:)` (the default
  implementation ignores `sort`). Kavita sends FilterV2 `sortOptions`
  (SortName 1, CreatedDate 2, LastChapterAdded 4, ReadProgress 7); Last
  Read, oldest first, is two queries, as Kavita would put never read series
  first. Suwayomi
  returns whole categories, so `SuwayomiClient+Sorting` asks for
  `inLibraryAt`, `chapters { totalCount }`, `latestFetchedChapter` and
  `lastReadChapter`, sorts on the client, and keeps page 1's answer for
  five minutes so later pages don't download the category again. If the
  server rejects those fields it falls back to the basic ones.
- **Filters.** `LibraryFilter` (Browse/LibraryFilter.swift): publication
  status (`PublicationStatus`: ongoing, completed, hiatus, cancelled; a set,
  any of them), read progress (`ReadProgressFilter`: any, not started, in
  progress, not finished, finished) and genres (names, any of them). Parts
  combine with And. Each backend says what it can filter with
  `MangaServer.libraryFilterSupport`; the filters offer only those and
  `series(in:page:pageSize:sort:filter:)` ignores the rest. Kavita sends
  FilterV2 statements (PublicationStatus 2 Contains, ReadProgress 20 as a
  percentage, Genres 18 Contains genre ids from `api/Metadata/genres`).
  Komga sends `seriesStatus` / `readStatus` / `genre` search conditions.
  Suwayomi filters its in-memory category (it also asks for `status genre`)
  and counts read progress in chapters. Free Library filters genres from
  its catalog. OPDS has nothing to filter on. Status mappings are in the
  `PublicationStatus` doc comment.
- **Library Defaults** (`Settings/LibraryDefaultsView`, from Settings,
  Customize Home and a library's options): `BrowsePreferences.libraryDefaults`
  (`LibraryDefaults`: sort, grid order, status and read-progress filter).
  `LibraryOptions` fields stay nil until a library sets its own;
  `BrowsePreferences.resolvedOptions(for:)` fills them from the defaults.
  Genres are per library only (each library has its own list).
- **A–Z jump.** `AlphabetIndex` maps titles to `#`/A–Z (accents and
  full-width letters folded, CJK under `#`) and finds the first title at or
  past a letter; `.needsMore` means the grid loads the next page and tries
  again. `AlphabetJumpBar` sits beside title-sorted grids; picking a letter
  scrolls to the poster and focuses it.
- **Full-length grids (Apple TV).** `CategoryGridView` asks
  `LibraryPager.reservedSlots(expected:)` for how many places are still
  missing up to the library's count (`LibraryStats.seriesCount(in:)`), and
  `SeriesGrid(reservedSlots:)` draws a blank `PosterSlot` for each, so the
  scroll content has its full height before the pages load. A slot's
  `onAppear` loads pages until `needsPages(toReach:)` is false. None with a
  filter or an unknown count. `hidesSystemScrollIndex(_:)` sets the
  enclosing `UIScrollView`'s `indexDisplayMode` to `.alwaysHidden` while
  the A–Z bar shows.
- **Reading direction by library.** `AppState.readerSettings(for: SeriesSummary)`:
  the series' own settings, else the profile default with the first of its
  libraries/categories' styles applied. The reader menu's "Reset to Default"
  goes back to that.
- **Right-to-left grids.** `SeriesGrid(rightToLeft:)` flips the grid's layout
  direction (posters keep left-to-right text). Shelf Direction defaults to
  Left to Right (`LibraryDefaults.gridOrder`); `GridOrder.automatic` (Match
  Reading) is right to left when the library reads right to left.
- **Poster badges.** `PosterBadges(series:)`: Kavita gets a page progress
  bar and "N pages" (its `unreadCount` is pages, too big for a badge);
  Suwayomi grids get unread chapters, a progress bar and "N chapters"; a
  check when finished. Unread chapters in series detail show their page count.
- **Home stays current** (`AppModel+HomeRefresh`). While reading, the
  series goes to the front of Continue Reading in `AppModel.home` from
  local state (`HomeSnapshot.noteReading`, no server call). Home reloads
  (`AppModel.reloadHome`) when it appears, once the saves land after the
  reader closes or chapters are marked (from any tab, Bookmarks or a Top
  Shelf link), when the app returns to the foreground with rows older than
  30 s, and every 90 s while Home is on screen at its root
  (`HomeRefreshPolicy`; doubles up to 10 min while a server is
  unreachable), which picks up reading on other devices or on the server.
  Nothing polls in the background, on other tabs or in the reader.
  `-homePollSeconds <n>` shortens the poll for tests.
- **Home.** `HomeLayout` orders `HomeRowKind`s and hides some (Settings →
  Customize Home, or the button at the bottom of Home). Server feeds
  (Continue Reading, Recently Updated, Newly Added) are merged into one row
  each across servers by default (`HomeLayout.serverRows == .merged`):
  `HomeMerge` interleaves each server's list without reordering it, newest
  `SeriesSummary.feedDate` first (last read / added / new chapter, set by
  the Kavita, Suwayomi, Komga and Free Library feeds), else by rank on its
  server. In Continue Reading a series' date is the later of the server's
  and this profile's own last read here (`HomeSource.localReadDates`,
  re-sorted in `HomeSource.tracked`), and the local list for a server the
  profile doesn't sync to is dated by its reads, so the row follows when
  you read whatever a server's clock says. Kavita's `latestReadDate` comes
  in the server's clock time with no zone; it is read in the server's
  own time zone, worked out from the `lastChapterAdded` /
  `lastChapterAddedUtc` pairs in the same response (each is the server's
  offset on its date; the first zone matching all of them, this device's
  tried first, `KavitaClient.serverZone`), so it is right wherever the
  device is, across daylight-saving changes too. "Row per Server" brings back "Recently Updated · Server" rows;
  Continue Reading stays one merged row whatever it says
  (`HomeLayout.mergesServers`, John 2026-12-08).
  Home appears whole (John 2026-12-01): `HomeLoader.each` loads every
  server in parallel, each with `HomeLoader.serverTimeout` (8 s; a server
  that misses it comes back with a connection `ServerIssue`, which puts the
  "!" on the Library tab and its Library row), and
  `AppModel.reloadHome` puts them all in at once (`HomeSnapshot.apply`).
  Queued progress and content-filter lists get at most 2 s first
  (`Deadline.waitAtMost`). While a key has no rows yet, Home shows only a
  spinner (Favorites, Pick Up Again and Up to Date wait too); a background reload keeps
  the old rows until the new set is in. A key's last rows are kept between
  launches (`HomeRowsStore`, `AppModel.homeRows`: `Caches/HomeRows/rows.json`,
  `HomeRowsCache`, a disposable cache, not `AppState`; up to 12 entries,
  unreadable parts dropped). `reloadHome` first puts them in as loaded
  (`HomeSnapshot.restore`, only when nothing shows for the key yet), so a
  cold launch has rows, no spinner and no splash wait, and the reload then
  replaces them in place when every server is in; a server that doesn't
  answer keeps its saved rows. They're keyed by `AppModel.homeRowsKey`
  (profile, and per server the client key and whether progress syncs; no
  hash values, unlike `contentKey`), saved after each finished reload, and
  forgotten for a server whose login changes or that is removed. A guest's
  rows are never kept, and UI tests start empty. On Apple TV
  `TVLaunchSplashOverlay` (RootView) covers the first load at launch and
  after a profile is picked: the launch screen's image (`TVLaunchFrame`)
  holds until Home is ready, then the logo motion (`LaunchSplashMark`,
  drawn from the logo masters in code) plays once per cold launch and the
  splash fades, naming any server that didn't answer. On
  iPhone and iPad `LaunchMotionSplash` (App/Sources-iOS/Launch) starts as
  the launch screen (`LaunchScreen.storyboard`: the logo motion's first
  frame, `LaunchMark` on `LaunchBackdrop`), holds while Home loads, plays
  the logo motion (`LaunchSplashMark`) once per cold launch and lets the
  app in; after a profile pick it shows the finished lockup, still.
  `SlowServersBanner` then names any server Home stopped waiting for
  (`SlowServersNotice`). Neither stays past the timeout plus 3.5 s. When
  "Who's reading?" comes first at launch, the splash covers it while
  `connectAllServers()` reaches every server saved on the device (all
  profiles', at most one server timeout), so the order is splash, picker,
  then the picked profile's Home. UI tests get it only with `-splash`;
  `-homeServerTimeout <s>` shortens the limit. A server whose feeds fail
  only in part (one row errors, the others load) gets no `ServerIssue`;
  the failed row is left out until the next reload. `HomeLoadLog` (MangaCore,
  in memory, newest 300 steps) times each step: every server's launch
  connect and the address it answered at, the preparation, each server's
  load or timeout, each feed's series count or error, and rechecks.
  `HomeLoader.each`, `check` and `load` record into the log they're given;
  the app passes `AppModel.homeLoadLog`, which also writes each step to the
  system log (category HomeLoad). Settings → Diagnostics → Home Loading
  (`HomeLoadLogView`) shows it on every platform. On Apple TV, `GridFocusLog` (MangaCore, in memory, newest 400 entries) records each focus move in a `SeriesGrid` with the rows its lazy grid had built at that moment (`GridBuiltItems`, from each poster's appear and disappear) and each time focus leaves its posters and each gap between frames of 50 ms or more (a display link), while Settings → Diagnostics → Grid Focus (`GridFocusLogView`) is set to Record or the app runs with `-gridFocusLog`; `GridFocusRecorder` writes each entry to the system log too (category GridFocus). Rows come from
  `model.client(for:)`, so library selection and content filters apply.
  Posters in rows that mix servers name their server
  (`HomeLayout.serverLabel`: on the caption's line or off; a saved
  "onCover" from before 2026-12-08 reads as the caption's line; the
  poster's VoiceOver label always says it). See All opens a row as a grid
  in the profile's poster size (Normal or Large) or as a list, picked with
  the switch in its top right corner and kept in
  `HomeLayout.seeAllLayout`; a profile whose saved poster size was List
  gets Normal and a List See All. UI-test flags: `-homePerServer`,
  `-posterServerLabel off`. Shelf ids: merged
  `shelf.<feed>`, per server `shelf.<server>.<feed>`.
- **Series location.** Series detail shows "server · library" under the meta
  line (`SeriesPlacement`): Kavita's `libraryName`, Komga's library, every
  Suwayomi category (Default when none) plus its source, the Free Library
  collection; otherwise (OPDS, demo) the summary's library/category ids
  looked up in `categories()` (`MangaServer.placement(for:detail:)`).
  Long-press a Continue Reading poster to remove it; it comes back once the
  profile reads it again (`dismissedContinueReading` vs local progress).
  Finished series leave Continue Reading too
  (`BrowsePreferences.filterContinueReading`): the listing says every
  chapter is read (`SeriesSummary.isFinished`: Kavita pages, Suwayomi
  unread and chapter counts; never Komga's, which leave out books in
  progress), counted only where the profile syncs progress to that server,
  or the series is in Up to Date and wasn't read after it got there. A new
  chapter brings it back. Suwayomi's Continue Reading feed skips them
  itself so they don't take the row's places, and asks only for chapters
  read or past their first page: marking chapters unread stamps them as
  just read.
- **Pick Up Again.** `AppState.pickUpAgain`: series and books with saved
  progress last read `PickUpAgain.days` (60) or more ago, most recently
  read first, at most 30. Finished ones (the listing saved with the
  progress, which gets this profile's own counts after reading, marking and
  on the series page, `AppState.noteOwnCounts`; or Up to Date),
  ones removed from it or from Continue Reading and not read since (one
  removal, `dismissedContinueReading`, covers both rows), and servers or
  libraries the profile doesn't show are left out; `AppModel.pickUpAgainSeries`
  keeps what is Visible on Home. Reading one again takes it out of the row.
- **At a Glance.** `AppState.homeGlance` (`HomeGlance`): today against the
  daily goal (only while `statsGoals` is unlocked), else today's whole
  minutes, the streak from two days, and the nudge (`HomeGlance.Nudge`:
  the time, chapters or pages ladder closest to its next Achievements step,
  once within 10%, only while `statsAchievements` is unlocked), from the
  reading log; nothing of its own is saved. `HomeGlanceRow` draws it as one chip (iPhone, iPad) or one focus
  button (Apple TV) under Continue Reading that opens Collection > Stats
  through `ShortcutRouter`; nothing for a guest, while Show Stats is off,
  or with no parts. Before it, a chip with the favorites' new chapters opens
  Collection > Updates (docs/COLLECTION.md). A Home row kind, so Customize Home hides or moves it.
  In a recap's season a second chip opens the recap page: Stats and Home
  both take the recaps on offer from `StatsYearRoute.offered` (season,
  gates, reading in those days); Home shows one (`homePick`) and sends
  `ShortcutCommand.Action.recap`, whose `CollectionRequest.recap` Collection
  pushes after it opens Stats.
- **Up to Date.** Series detail, and the reload after reading or marking,
  call `AppModel.noteSeriesDetail`: a series
  with every chapter read joins the row (newest first, at most 30), and
  leaves it when detail shows an unread chapter or a Home feed lists it with
  unread chapters. Where the profile doesn't sync, a feed's unread count is
  another reader's: the series leaves when the feed lists more chapters than
  before (Kavita's feeds don't say how many, so there its page has to load).
- **Search** strips the period, question mark and quotes Siri dictation adds.
- **Audio.** `AudioSessionSetup` sets the ambient category at launch so the
  user's music keeps playing.

UI tests: `LibraryBrowsingUITests` (`-uiTesting -demoServers`; add
`-demoFinished 1` to mark Demo Kavita's series 1 read).

### Series counts

The Library shows how many series each server and each library/category
holds: "Kavita · 128 series" under a server's name on its card in the
Library, "128 series · 3 libraries" under the server's name on its
tvOS page, and a count after each category button's name. iPhone and iPad
have no stats line on the server page since the browse bar (c379494): the
bar holds the name, and the chips carry the counts.

- **API.** `MangaServer.seriesCount(in:)`, `seriesIDs(in:)` and
  `categoriesShareSeries` (`Browse/LibraryStats.swift`). The defaults count
  by listing ids, page by page, and give up (nil, no number shown) past
  `SeriesListing.maxIDs` (5,000). Kavita reads `totalItems` from the
  `Pagination` header of a one-series `api/Series/v2` page; Komga reads
  `totalElements` from a one-item `api/v1/series/list` page; Suwayomi
  counts its cached category grid; OPDS, Calibre and Free Library list.
- **Totals.** `LibraryStats.load` counts every imported category, a few at a
  time. Separate libraries (Kavita, Komga, Calibre) add up; where one series
  can be in several categories (Suwayomi, the demo server) the total is
  the union of their ids. A category that fails shows no count, and then
  the server shows no total rather than a partial one. OPDS has no total
  at all (`countsServerTotal` false): its sections list folders (letters,
  authors) beside books and a book's entry differs between sections, so
  the union read "46 series" for a 10-book Calibre-Web (checked against
  the local test servers, 2026-12-03). An OPDS
  server's card shows no total; each section keeps its own entry count.
- **Content filters.** `ContentFilteredServer` forwards all four. With
  anything hidden it never uses the server's own total: it lists the
  category's ids and leaves the hidden ones out, so a count can't reveal how
  many series a filter hides. If the hidden ids can't load, the count
  fails (fails closed) and no number shows. Wrapper servers must forward
  these like the rest of the protocol.
- **App.** `LibraryStatsStore` (`AppModel.libraryStats`) shows the last
  counts the moment the server cards or a server page appear, then loads
  fresh ones in the background and swaps in only numbers that changed. The
  last counts are kept between launches in `Caches/LibraryStats/stats.json`
  (`LibraryStatsCache`: a disposable cache, not `AppState`; up to 60
  entries, unreadable ones dropped). Entries are keyed by the client key
  (`AppModel.clientKey`: profile, server, addresses, picked libraries and
  content filter), so a count made under one filter never shows under
  another; a server that was never counted under the current key shows no
  number until its first answer. Each launch loads every count again on
  first look; within a launch an answer is reused for 10 minutes unless the
  login changed. Saving a different login, or removing the server, forgets
  its counts. A guest's counts stay in memory, and UI tests start empty. A
  failed reload keeps the last counts.
- **Server cards.** The stats also hold the libraries themselves
  (`LibraryStats.libraries`), the buttons on a server's card
  (`ServerCardsView`). Home's reload asks for a server's stats, beside
  its rows, when none are kept yet (first launch, a new server), so the cards'
  buttons are there when the Library opens; after that only the Library
  refreshes them. The covers on a card are Home's rows for that server
  (`AppModel.home`), with no request of their own; a Library opened before
  Home calls `reloadHome()` itself.

UI tests: `LibraryStatsUITests` (row value, `library.stats`, category
button labels "All Series, 90 series"; `-uiTestingSeed filtered` for the
filtered counts).

## Books and PDFs

See [BOOKS-AND-PDF.md](BOOKS-AND-PDF.md) for what each backend serves.

- `ContentFormat` (`images`, `pdf`, `epub`, `text`) is on `SeriesSummary`
  and `Chapter` (nil means images). Kavita maps its `MangaFormat`. Posters
  and chapter rows show a `FormatBadge` for PDF/EPUB/TXT only.
- PDFs read in the image readers. Kavita PDFs are downloaded once
  (`api/Reader/pdf`) and drawn on the device like OPDS ones
  (`KavitaClient.pdfPages(for:)`, `LocalPDFRenderer`), with a progress bar
  (`DownloadProgress`); see BOOKS-AND-PDF.md for why not `extractPdf=true`.
- `ReaderView` hands chapters whose format `isText` to
  `Reader/Book/BookReaderView`. The backend must conform to `BookProviding`
  (`bookManifest(for:)`, `bookSection(_:of:)`); `KavitaClient` does, through
  `api/Book/{chapterId}/book-info`, `/chapters` and `/book-page`.
- `HTMLBookParser` / `PlainTextBookParser` (MangaCore/Book) turn a section
  into `BookBlock`s. `BookLayoutEngine` builds attributed text and
  paginates it with TextKit into one or two columns; `BookSectionLayout`
  draws a page with the engine that cut it (`BookColumnText`: TextKit 2 on
  Apple TV, TextKit 1 elsewhere). `BookCursor` (MangaCore, tested)
  moves across pages and sections.
- Settings (`BookSettings`) are per profile in `ProfileData.bookSettings`.
  Progress: the section index goes to the server as the page; the place
  inside the section is kept in `AppModel.bookPositions`.
- UI tests: `BookReaderUITests` with `-uiTesting -readerDemo -readerBook`
  (public-domain Alice in Wonderland, `Reader/Demo/DemoBook.swift`;
  `-readerStartChapter 2` opens Part Two).
  Identifiers: `book.page` (value `<section>.<page>`), `book.position`,
  `book.edge`, `book.menu.<row>.<option>`, `book.toc.<n>`.

## Apple TV users

The app has the `com.apple.developer.user-management` entitlement with
`runs-as-current-user-with-user-independent-keychain` (tvOS 16+). tvOS then
gives every Apple TV user their own copy of the app's data (UserDefaults,
the default keychain, containers), and the app is relaunched when the user
changes.

- **The Apple TV user is the profile.** Each user's `AppState` starts with
  one profile of their own, which opens at launch with no "Who's reading?"
  (`ProfileLaunch.decide`). Everything a profile owns (favorites, progress,
  reader settings, library selection, logins, and later filters and PIN)
  is therefore per Apple TV user with no extra keying: there is no user
  identifier to store, because the data itself is per user. Settings shows
  that profile for editing instead of Switch/Manage Profiles. State from
  before user management with several profiles keeps them, opening the one
  picked last (`AppState.rememberedProfileID`).
- **Servers are added once.** `SharedServerDirectory` (servers, removed
  server ids, and the login whoever added each server used) lives in the
  user-independent keychain (`KeychainSharedServerStore`,
  `kSecUseUserIndependentKeychain`). At launch `AppModel.adoptSharedServers`
  merges it into this user's state (`AppState.adopt`), and every server
  change is written back (`SharedServerDirectory.record`), so additions,
  edits and removals reach every user. Adopted servers don't sync progress
  for this user, because they'd be using someone else's login (and on
  Suwayomi, its one shared progress). `SharedFallbackSecretStore` gives a
  profile its own login when it has one, otherwise the shared one.
- **Fallback.** In the simulator, without the entitlement, or on an Apple TV
  with a single user, `TVUserManager.shouldStorePreferencesForCurrentUser`
  is false and in-app profiles work as before: one set of profiles with
  "Who's reading?" when there's more than one.
- **Other platforms.** The only platform-specific piece is
  `DeviceUserIdentity` (MangaCore). tvOS supplies `AppleTVUserIdentity`, the
  one place `TVUserManager` is used. The iPhone, iPad and Mac app passes
  `SingleUserDevice` and reuses `AppState`, `SecretStore` and the server
  clients unchanged. There each person normally has their own device, so
  in-app profiles are hidden unless Settings → Advanced → Shared Device is
  on (`SharedDevice`, `AppModel.showsProfiles`, `ProfileLaunch.decide(...,
  inAppProfiles:)`): the app runs as the active profile, with no picker,
  Switch/Manage Profiles, Guest or "Only <name>" servers. The profile data
  stays, so turning it on brings every profile back. The switch is a
  device setting (UserDefaults key `mangareader.sharedDevice`, outside
  `AppState`), so sync and backups never flip it on another device; an
  upgrade that already has several profiles starts with it on.
- **Profiles and iCloud.** iCloud sync (dormant until the paid membership)
  follows one Apple ID across that person's devices; it doesn't separate
  people on one device. So Apple TV users stay the profiles on a shared
  Apple TV, and Shared Device stays for a shared iPad, after iCloud ships.
  Profile data is plain Codable values, so syncing it means syncing
  `ProfileData`.
- UI tests: `-appleTVUserMode` (with `-uiTestingSharedServers` and
  `-uiTestingRememberProfile <name>`), in `AppleTVUserUITests`.

## Guest

A visitor can read without a profile: Settings → Guest → Read as Guest,
or the Guest tile on "Who's reading?". Nothing they do touches the
owner's data.

- `GuestSession` (MangaCore/Guest) builds the guest's `AppState`: the
  owner's servers and one profile, `GuestSession.profile` (a fixed id). It
  starts from the host profile's library/category choices and reader
  defaults, with no favorites, progress, bookmarks, recent series, Home
  layout or per-series settings, and `syncProgressToServer` off everywhere.
- `AppModel.startGuestSession` keeps the saved state in `ownerState` and
  swaps in the guest's. While `guestSession` is set, `update` changes
  `state` only: nothing is saved, synced to iCloud (`CloudSyncController`
  and `applySync` stand down), written to the shared server directory or
  published to the Top Shelf. Book positions go to an in-memory store.
- Anything that changes who's reading (a guest session starting or ending,
  `switchProfile`, `removeProfile`, `applySync`) calls
  `AppModel.finishReading` first: a note being typed (highlight, bookmark,
  saved word) is kept, Read Aloud stops, and the open readers save and
  close, for the profile still active; what the servers told that person
  (poster counts, library names) is dropped. A reader session saves only while the profile that opened it
  is the active one, and a cover that SwiftUI builds again as its tabs go
  opens no reader (`opened(from:)`, on every cover that can show one).
  A server's answer that comes after the change is dropped: `seriesDetail`
  throws `CancellationError`, and work on several series stops at the one
  it's on.
- Servers are read with the host profile's login (`loginProfileID`; with
  Apple TV users that falls back to the shared login). `syncsProgress` is
  false for every server, so progress, read marks and bookmarks stay
  local, and Home uses local Continue Reading. Series detail drops the
  server's read state first (`GuestSession.withoutServerProgress`), since
  that's the owner's reading, and posters hide its unread badges.
  Library read-state filters still use the server's state.
- Settings hides servers, logins, iCloud and backups, and profile
  switching; reader, Home and library settings work but last only for
  the session. "End Guest Session" restores the saved state (with in-app
  profiles, or when the profile asks for its PIN, back to "Who's
  reading?"). Quitting the app or opening a Top Shelf link ends it too.
- UI tests: `GuestUITests`.

## Bookmarks

A `Bookmark` is one page of one chapter, stored per profile in
`ProfileData.bookmarks` with the series summary so it can be listed without
the server. UI: in the reader, the menu's "Bookmark This Page" button (both
modes) or a press up in the paged reader toggles the page on screen, with a
ribbon in the corner while a bookmarked page shows; the menu's Bookmarks tab
jumps to one. Series detail lists the series' bookmarks above the chapters,
and the Bookmarks tab lists every bookmark grouped by series. Holding select
on a bookmark offers Remove.

Sync goes through `BookmarkSyncing`, a capability protocol beside
`MangaServer` (`AppModel.bookmarkClient(for:)` casts to it), and only for
profiles that sync progress to that server:

- Kavita (`.page`): `GET api/Reader/series-bookmarks`, `POST
  api/Reader/all-bookmarks` (FilterV2 body), `POST api/Reader/bookmark` and
  `unbookmark` with `{page, volumeId, seriesId, chapterId}`. The Kavita user
  needs the Bookmark role; failures leave the bookmark local.
- Suwayomi (`.chapter`): `isBookmarked` on chapters. A page bookmark
  bookmarks its chapter; the chapter is unbookmarked when its last page
  bookmark goes. A chapter bookmarked elsewhere (Mihon) shows as page 1.

New bookmarks start with `needsUpload` and are cleared once the server
confirms. `BookmarkSync.merge` treats the server as the truth for confirmed
bookmarks (gone from the server means removed elsewhere) and keeps pending
ones, which the next sync uploads. Series detail merges that series on load;
the Bookmarks tab merges whole servers. A removal that fails to reach the
server comes back on the next merge.

## Favorites sorting

`FavoritesSort` (key + direction) is saved per profile in
`ProfileData.favoritesSort`. Keys: date favorited, title, author, latest
chapter ("Last Updated"), added to the server ("Date Added"), last read
(local progress time), unread chapters, server.
The order button flips the order.
Missing values sort last either way; ties go by title.

Last Updated, Date Added and Unread need server data, kept on `Favorite`
(`latestChapterAt`, `unreadChapters`, `refreshedAt`) and its series
(`SeriesSummary.serverAddedAt` and `latestChapterAt`, which Kavita, Suwayomi,
Komga and Calibre listings fill in). They refresh whenever
series detail loads (`AppModel.didLoadSeriesDetail`) and, when the Favorites
tab opens, for favorites not refreshed in the last hour (four at a time).
`SeriesDetail.latestChapterDate` is Kavita's `lastChapterAdded` when present,
else the newest chapter date; `serverAddedDate` is Kavita's `created` or
Suwayomi's `inLibraryAt`. The same refresh updates the dates saved with a
listed series, so Lists sort by Last Updated and Date Added too; a list
sorted by either reloads its series that aren't favorites when its page
opens, at most once an hour each (`AppModel.refreshListDates`). The
Library sort menu uses the same two names for the server's own sorts.

UI tests: `-uiTesting -demoServers -demoFavorites` seeds four favorites with
distinct sort values and two bookmarks (`AppModel+DemoBookmarks.swift`), used
by `FavoritesSortUITests` and `BookmarksUITests`.

## Mark as read and unread

Each chapter row has a "…" button on its right (reached by moving right,
so no long press is needed) and the same items on a long press: "Mark as
Read", "Mark as Unread" and "Mark Previous as Read". Whole-series marks
are never on a chapter row (John, 2026-12-05): the series "…" menu offers
"Mark Series as Read" and "Mark Series as Unread", and a poster's
long-press "Mark Series as Unread".
`AppModel.markRead` uses `MangaServer.markRead(chapters:libraryID:)`:
Kavita's `mark-multiple-read`, Suwayomi's `updateChapters(isRead: true)`,
and for the rest the default, which saves each chapter's progress as
completed. Locally it adds to `readChapterIDs` and leaves the resume
position alone. `AppModel.markUnread` / `markSeriesUnread` always update
the profile's local progress and call the server only when the profile
syncs there. Locally, `SeriesProgress.unreadChapterIDs` hides the server's
read state for those chapters until they are opened again, and
`ignoresServerProgress` (set by a series reset) makes only local progress
count, so a profile that doesn't sync to Suwayomi can still reset a
series. Series detail updates immediately (`SeriesDetail.markingUnread`)
and reloads after the server answers; poster badges use
`AppModel.unreadCount(for:)`. UI tests: `MarkUnreadUITests`, launched with
`-demoProgress` so demo series start with progress.

## Screen titles and scrolling headers

tvOS keeps a `.navigationTitle` pinned while a Form or List scrolls, so the
title ends up drawn over the rows. Settings screens use `.settingsPage(...)`
(docs/DESIGN_GUIDE.md), which puts the title in a side column; any other
screen puts its title inside its scrolling content. Panels with their own
header (the in-reader menu) keep the header inside the same ScrollView as
the rows. `.scrollClipDisabled()` is for horizontal shelves and tab bars: on
a vertical scroll view it lets rows slide over whatever sits above it.
`tools/check_pinned_headers.py` enforces both rules in CI (a reviewed
exception ends its line with `// pinned-header-ok: <reason>`), and
`ReaderMenuUITests.testHeaderScrollsWithOptions` scrolls the menu down and
back up.

## Top Shelf

`MangaReaderTopShelf` (an `app-extension` target, never XcodeGen's `tv-app-extension`, whose old TVML entry point exits before loading the content provider; sources in `TopShelf/`)
shows two sections for the active profile: Continue Reading (the same series
as Home's Continue Reading row: local progress merged by date with the
syncing servers' Continue Reading feeds, minus finished series and series
removed from the row on Home) and Favorites (favorites with new chapters first, labelled
"· N new"; series already in Continue Reading aren't repeated).

- **Nothing behind a PIN.** A profile with "Ask for PIN to Open" publishes
  an empty Top Shelf (the Top Shelf is on screen for anyone), other
  profiles' reading never shows, the profile's content filter and library
  choices apply (failing closed while hidden ids aren't loaded), and a guest
  never publishes. `TopShelfTests` covers each rule.
- **Never adult or NSFW, whatever the settings** (John, 2026-12-04).
  `TopShelfSafety.filter` makes each server's filter stricter for the Top
  Shelf only: adult genre/tag names (`TopShelfSafety.adultTerms`: Adult,
  Hentai, Ecchi, Smut, Mature, 18+ and similar) hidden, age ratings above
  Teen hidden (Suwayomi NSFW sources count as X18+), Blurred treated as
  Hidden. The publisher asks every server for that gate, each with a 15 s
  limit, and keeps each server's answer 10 min (`TopShelfGateCache`, per
  server, so adding a server asks only that one). A server that can't
  answer (offline, slow, or no genre data such as plain OPDS) puts nothing
  on the Top Shelf, and the log says which kind of server was left out.
- **Storage (tvOS writes only to Caches).** tvOS lets an app write only to
  `Library/Caches` and UserDefaults, in the App Group container too. The
  snapshot is JSON in the App Group's UserDefaults (suite
  `group.com.rustedimac.MangaReader`, key `TopShelfSnapshot`); covers are in
  `<App Group>/Library/Caches/TopShelf/Covers`, which tvOS may purge (the
  app writes them again on its next run, and any over a day old). Until PR "Top Shelf on a real
  Apple TV" the snapshot went to `<App Group>/TopShelf/snapshot.json`: the
  simulator allowed it, a real Apple TV refused it silently, and the Top
  Shelf stayed empty. Save errors are now logged (subsystem
  `com.rustedimac.MangaReader`, category `TopShelf`).
- Home's server rows aren't in `state`, so `HomeView` calls
  `model.scheduleTopShelf()` after each reload.

- The app does all the work. `TopShelfPublisher` (App/Sources/TopShelf)
  watches `AppModel.stateObservers`, rebuilds `TopShelfSnapshot.make(from:)`
  a few seconds after a change (so after progress saves; a publish already
  running finishes and one more follows, it is never cancelled), writes the
  snapshot and JPEG covers (800×1200 px) to the App Group
  `group.com.rustedimac.MangaReader` (`TopShelfStore`, see Storage), and calls
  `TVTopShelfContentProvider.topShelfContentDidChange()`.
- The extension only decodes that file and points at the cover files, so it
  stays well inside its memory limit and never talks to a server. Cover file
  names are SHA-256 hashes of the URL without `apiKey`, so no keys reach disk.
- Titles and covers for local Continue Reading come from
  `ProfileData.recentSeries`, noted when the reader opens a series; server
  feed items bring their own. Play resumes the local place, or opens the
  series page when there is none or the server saw newer reading.
  Favorites' new-chapter counts are `Favorite.unreadChapters` (see Favorites
  sorting), refreshed by `refreshStaleFavorites()` when the app becomes
  active and when the Favorites tab opens.
- Items link back with `DeepLink` (`atoreader://series?…` for select,
  `atoreader://read?…&chapter=…&page=…` for Play). `RootView.onOpenURL`
  switches to the link's profile, closes "Who's reading?", and presents
  `DeepLinkView` over the tabs.
- Without the App Group (unsigned CI simulator builds) and in UI tests the
  publisher is off. Per Apple TV user, the App Group is per user too, so each
  user's Top Shelf shows their own profile.
- UI tests: `TopShelfLinkUITests` with
  `-uiTestingOpenLink series:<server>:<id>` or `read:<server>:<id>:<chapter>`.
