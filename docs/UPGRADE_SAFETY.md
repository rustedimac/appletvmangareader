# Upgrade safety

An app update must never wipe what people saved: servers, logins, profiles,
settings, reading progress, bookmarks or favorites. This page lists what the
app saves, the rules for changing it, and the tests that enforce them.

## What is saved

| Data | Where | Type | Fixture (`Tests/MangaCoreTests/Fixtures/SavedData`) |
| --- | --- | --- | --- |
| Profiles, servers, favorites, progress, bookmarks, reader/book/browse settings, reading log, History choices, reading goals and Search's recent searches and options, lists of series, Not Tracked and Adult libraries, content levels, the Home layout, Show Favorite Mark, Group by Volume, Chapter Layout, Chapter Progress Bar, Shelf Direction, Chapter Order, book Character and Word Spacing, Show Stats and Pause Stats, the server's reading direction on saved series, Word by Word speed and timing, Book Writing, book highlight sync, Webtoon Distance on sittings, Picture Presets, Move to Next Series on lists, a favorite's new chapters, Look Up's Page Language, reverse orders of library sorts, book text settings and a series' own, the PDF default, Dim in Dark Mode, a Stump server, text read in books, when marks were made while sync is on, the status and year of series read, Mark as Unread waiting for a server, a queued book place's paragraph, series with Hide Activity on, when a favorite's recent chapters arrived, how often it gets one, rest days, a Japanese goal, the stars given to series (newest: `appstate-v1-2026-12-24-ratings.json`) | UserDefaults `mangareader.appstate.v1` | `AppState` | `appstate-v1-*.json` (older shapes inline in `AppStateUpgradeTests`) |
| Servers shared by every Apple TV user, with the first login for each | user-independent keychain | `SharedServerDirectory` | `shared-servers-v1.json`, `shared-servers-v2.json`, `shared-servers-v3.json`, `shared-servers-v4.json`, `shared-servers-v5.json`, `shared-servers-v6.json` |
| Logins, per profile and server | keychain | `ServerCredential` | `credentials-v1.json` |
| Place inside a book chapter | UserDefaults `mangareader.bookpositions.v1` | `[String: BookPosition]` | `book-positions-v1.json`, `book-positions-v2.json` (the paragraph sent to the server) |
| Annotation layers of a book (docs/ANNOTATIONS.md) | file `Application Support/Annotations/<profile>/<book>/book.json` | `AnnotationBook` | `annotation-book-v1.json` |
| Annotation ink, one file per layer and page | file beside it, `<layer>/<page>.ink` | PencilKit drawing data, read only by PencilKit | none (Apple's format) |
| Tracker accounts, series links, queued tracker pushes (docs/TRACKERS.md) | UserDefaults `mangareader.trackers.v1` | `[String: TrackerProfileData]` | `trackers-v1.json`, `trackers-v2.json` (books queued for Hardcover), `trackers-v3.json` (a rating waiting to be sent) |
| Tracker sign-ins, per profile and service | keychain (`com.rustedimac.MangaReader.trackers`, this device only) | `TrackerToken` | none (rebuilt by signing in again) |
| This device's Google Drive sign-in (docs/ICLOUD.md) | keychain (`com.rustedimac.MangaReader.googleDrive`, this device only) | `GoogleAccount` | none (rebuilt by signing in again) |
| iCloud offline queue | UserDefaults `mangareader.sync.journal.v1` | `SyncJournal` | `sync-journal-v1.json` |
| The list of downloads on iPhone and iPad (docs/DOWNLOADS.md §3) | file `Application Support/Downloads/index.json` | `DownloadIndex` | none (chapters it loses are found again on disk, `DownloadTests`) |
| This device's Google Drive sync file (its ID, account and whether it was deleted) and the files it read before it had one | UserDefaults `mangareader.sync.drive.v1` | `GoogleDriveSyncStore.Saved` | `sync-drive-file-v1.json` |
| Backup files people export | a file | `MangaBackup` | `backup-v1.json`, `backup-v2.json` (adds Home's Continue Reading style), `backup-v3.json` (adds a sparse series override) |

Reader settings that only some devices use (Apple Pencil Draws on iPad,
Tap Zones, Orientation, Look Up and Chapter Progress Bar on iPhone and
iPad, Half Page Zoom and Timer Border on Apple TV) are saved and synced with the rest of `ReaderSettings`. Devices
that ignore a field still decode and save it unchanged, so an iPad's Apple
Pencil Draws survives a round trip through an iPhone or an Apple TV. The
newest such field, `showsProgressStrip`, is in
`appstate-v1-2026-12-13-progress-strip.json`.

A series' own reader settings (`readerOverrides`) hold only the settings
changed for that series (`ReaderSettingsOverride`, since 2026-12-06). Older
builds saved a full copy there; it still loads as is, and the app trims it
once at launch (`AppState.adoptSparseReaderOverrides()`) to the settings that
differ from the profile default, keeping mode and direction, so the series
reads the same and later default changes reach it. The sparse shape is in
`appstate-v1-2026-12-06-sparse-overrides.json`.

A reading-log sitting is saved as a short array, `[series, start, end,
seconds, pages, chapters]`, with a 7th element, centimetres scrolled in the
vertical reader, and an 8th and 9th, words and characters read in a book,
each only when there is some (the 7th is then 0 without any). Older builds
read the elements they know and ignore the rest, so a newer log loads there without loss of the other
numbers. A Not Tracked entry for a whole server is saved as the id `*` in
that server's `untrackedCategories`; older builds read it as a library id
that matches nothing, so they track that server as before.

Kavita cover addresses are saved without `apiKey`. `StateStore.load()`,
`OnDeckStore`, `SavedCoverKeys` and `SyncEngine` take one out of what is
already saved, kept unreadable copies included, without decoding it, so
nothing else changes. The fixture `appstate-v1-2026-12-21-cover-keys` checks
it. Only that address shape is matched: never widen it, because ids must stay
exactly as saved.

Not covered on purpose, because they are rebuilt: the iCloud sync ledger
(Application Support on iPhone and iPad, Caches on Apple TV), the copies of
Google Drive sync files (Caches), the Top Shelf snapshot (rewritten on every launch), image caches,
the ComicInfo kept for folder servers (`FolderMetadataStore`).
Small flags (`mangareader.sync.service`, reader hint counts) are plain
texts, booleans and numbers.

## Rules

1. **Decode tolerantly.** Every saved type has an `init(from:)` built on the
   helpers in `Storage/TolerantDecoding.swift`: `tolerant(_:default:)`,
   `tolerant(_:)`, `tolerantArray`, `tolerantDictionary`. A field that is
   missing (saved before it existed) or holds a value this build doesn't know
   (an enum case from a newer build, or one you removed) falls back to its
   default. Only identity is required: ids, a series' `ref`, a server's kind
   and address, a position's chapter and page.
2. **One bad entry costs that entry, never the list.** Lists and
   dictionaries of entries use `tolerantArray` / `tolerantDictionary`, or in
   `AppState` the salvage pass in `AppStateUpgrade` (which also keeps the
   original bytes under `StateStore.backupKey`). The salvage pass reads the
   other top-level fields with the same code as a normal load
   (`AppState.readTolerantFields`), so put a new one there. Where the
   default would show or unlock something, ask `isUnreadable` and take the
   strict value: content levels that can't be read become the strictest age
   limit (one library's level: Hidden), never none, and a profile's "Ask
   for PIN to Open" becomes on. The original bytes are kept then too.
3. **Add a snapshot whenever you change what is saved.** Copy the newest
   fixture to a new file named for today (`appstate-v1-YYYY-MM-DD.json`),
   add your field as the app writes it, and append the name to
   `SavedFormats.appStateFixtures`. Never edit an existing fixture: it is what
   people's Apple TVs hold. Other formats: add `<name>-v2.json` beside the
   old one and point the test at both.
4. **Classify the field for sync** in `SyncCoverageTests` (synced, local, or a
   known gap).
5. **Renames and moves** bump `AppState.currentVersion` and add an
   `AppStateUpgrade.step` that rewrites the old shape. Never drop data in a
   step.
6. **Fixtures are fictional.** Made-up titles, generic hosts
   (`kavita.local`), fake keys. Never real servers, keys or manga titles.
7. **Never save over data that couldn't be read.** iOS can start the app
   before the first unlock after a restart (a Live Activity does), when
   UserDefaults, files and the Keychain all read as empty. `AppLaunch` makes
   the model only once `UserDefaultsStore.canRead` says that nil really means
   nothing is saved, so no store is read or written before then: a new store
   made at launch goes behind it too. `StateStore` also refuses to save after
   a load that couldn't read.

## The tests

`SavedDataUpgradeTests` runs these checks on every fixture:

- **Loads without salvage**, and re-saving keeps it.
- **Every field may be missing**: each field is removed in turn (everywhere
  it appears) and the rest of the data must come back unchanged. Fields that
  are allowed to be required are listed in
  `SavedFormats.requiredAppStateFields`.
- **Unknown values don't lose entries**: each string value is replaced with
  one no build knows, and no profile, server, favorite, bookmark, progress
  entry or list item may be lost. Exceptions, with reasons, are in
  `SavedFormats.unknownValueLosses`.
- **One unreadable server costs only that server**: every other field of the
  newest snapshot comes back (`testDamagedStateKeepsEveryOtherField`).
- **The newest fixture covers every field**: every field of every saved
  MangaCore type must be set somewhere in it, and the app may not write a
  key the fixture lacks. This is the check that fails when you add a field
  without a snapshot.

`AppStateUpgradeTests` covers migration, salvage, garbage data and
downgrades (state from a newer build). `SyncCoverageTests` covers the sync
classification. `MangaBackupTests` and `testBackupRestoresIntoAFreshInstall`
cover backup files. `AppStateTests` covers rule 7: telling a locked phone from
a new install, and never saving over what couldn't be read.
