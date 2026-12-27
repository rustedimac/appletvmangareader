# Servers: what's supported and what to add next

The app reads from self-hosted servers through `MangaServer`
(`Packages/MangaCore/Sources/MangaCore/Networking/MangaServer.swift`). This page
lists the server types the app supports today and ranks other services
worth supporting, with a rough effort and value for each.

## Supported

| Type | How | Progress | Notes |
| --- | --- | --- | --- |
| **Kavita** | Native REST client | Synced per Kavita user | Page sizes up front, so spreads pair before loading. Kavita builds its own reading history (sessions, time, pages) from the progress saves; every request names the device in `X-Kavita-Client`, in the shape Kavita parses (`web-app/1.0 (AtoReader/1.0; Ios; TV; 1920x1080; landscape)`: Kavita records it as its web app on an Ios TV, Tablet or Mobile) and `X-Device-Id` (one id per install, `KavitaClientIdentity`), so that history shows where the reading happened. Sync Progress off sends nothing. |
| **Suwayomi** (Tachiyomi/Mihon server) | Native GraphQL client | One progress per server, synced with one profile picked in its editor (Sync Progress With); the others keep their own (per-user only in previews) | Library only, no source browsing. |
| **Komga** | Native REST client (`KomgaClient`, Komga 1.19+) | Synced per Komga user | API key or email + password. Libraries, series, books, page sizes, new/updated rows, Continue Reading from books in progress. |
| **Stump** | Native GraphQL client (`StumpClient`, checked on Stump 0.1.14 and 0.1.16) | Synced per Stump user | API key or username + password (signs in for a token kept in memory only). Libraries, series, books, covers, search by title, writer or artist, new/updated rows, Continue Reading. Genres, tags, credits and age ratings are gathered from a series' books, since Stump rarely has them on the series; they need Process Metadata on in the Stump library. A library set to right to left or vertical scrolling starts its series that way. See "Stump notes" below. A Stump server added as OPDS keeps working as OPDS. |
| **Calibre** (content server) | Native JSON client (`CalibreClient`, `ajax/…`) | Kept on the device | Libraries are categories; books in a Calibre series group into one series in series order. CBZ, EPUB, PDF and TXT open (downloaded and read on device, `docs/BOOKS-AND-PDF.md`). Optional login, Basic or Digest. Tags work as genres for content filters. A library is read whole up to its newest 20,000 books; past that, Library says how many older books are left out. |
| **OPDS 1.2 / 2.0** | Generic client (`OPDSClient`) | Kept on the Apple TV | Covers every server below that has an OPDS feed. Page streaming via OPDS-PSE or OPDS 2 DiViNa manifests; otherwise the file is downloaded: CBZ and PDF read as pages, EPUB and TXT in the book reader. |

### Stump notes

- A sign-in reply sets a session cookie, and Stump prefers that cookie over
  the request's token. The client never sends or stores cookies, or two
  profiles on one server would read as the same user.
- Library sorts are title, date added and date updated; Last Read lists by
  title. Library filters are status (from `series.json`) and read progress. Stump
  can't filter series by genre or by its books' publisher.
- EPUBs open from the original file, which needs the Stump user's Download
  Files permission. Comics and PDFs read as page images and don't.
- A place in an EPUB is saved as the section's file, a percentage and a
  `section=N` fragment, which is what the app reads back. A place saved by
  another Stump reader has no fragment, so the app starts that book at its
  first section.
- Stump finishes a book as soon as it's sent the last page, so a book left
  unfinished there is saved one page earlier.
- Books whose files are gone (`MISSING`) are left out of the chapter list.

### Reading lists, collections and smart filters

`MangaServer.collectionSupport` says which of these a server can list; the
Library bar shows a button for each (`ServerCollectionsView`). Read-only:
the app never creates, edits or reorders them.

| Server | Reading lists | Collections | Smart filters |
| --- | --- | --- | --- |
| Kavita | `POST api/ReadingList/lists`, items from `GET api/ReadingList/items` | `GET api/Collection`, series from `GET api/Series/series-by-collection` | `GET api/filter` (series filters only), `POST api/filter/decode`, then `POST api/Series/all-v2` |
| Others | none yet | none yet (Komga has collections, a possible follow-up) | none |

Kavita applies the user's library access and age rating. The profile's
library pick is applied on top: a scoped collection, or a smart filter whose
statements are combined with Or, loads in one request and is narrowed in the
app; an And filter gets a library statement added. A reading list opens each
chapter in its own series; reading on past the chapter follows the series,
not the list (follow-up). Wrapper servers must forward
`collectionSupport`, `collections(_:)`, `series(in:page:pageSize:)` (the
`ServerCollection` one) and `readingListEntries(_:)`.

### What the OPDS type covers

Enter the catalog URL, or just the host: the client tries
`/opds/v1.2/catalog`, `/opds`, `/opds-comics`, `/opds/v1.2`, `/opds/v2/catalog`,
`/opds/v2.0/catalog` and `/opds/v2.0` (`OPDSClient.catalogPaths`).

| Server | OPDS path | Streams pages? | Tested |
| --- | --- | --- | --- |
| Komga | `/opds/v1.2/catalog`, `/opds/v2/catalog` | Yes (PSE, DiViNa) | Live against Komga 1.30.2 (v1.2 and v2), 2026-11-28 |
| Stump | `/opds/v1.2/catalog`, `/opds/v2.0/catalog` | v1.2: PSE (EPUBs too, as pictures). v2: downloads the file | Live against Stump 0.1.14, 2026-11-28; the native Stump type is better (progress sync) |
| Kavita | `/api/opds/<api key>` | Yes (PSE) | Live against Kavita 0.9.1.4; use the native Kavita type instead |
| Codex | `/opds/v1.2/`, `/opds/v2.0/` | Yes (PSE) | Live against Codex 1.9.24 (v1.2), 2026-11-28. Its Keep Reading / Recently Updated sections list navigation links, not books (follow-up) |
| Ubooquity | `/opds-comics/`, `/opds-books/` | Comics: PSE | From Ubooquity docs; Ubooquity 3.1 wouldn't start headless, not run live |
| Calibre-Web | `/opds` | No: downloads the file | Live against Calibre-Web 0.6.27 (CBZ, EPUB, PDF), 2026-11-28 |
| Calibre content server | `/opds` | No: downloads the file | Live against calibre 9.19 with Digest login; the native Calibre type is better (series grouping) |

Limits today: CBR/RAR opens (RAR 4 and 5, through the bundled libarchive)
but LZMA-compressed CB7 and password-protected archives don't, MOBI/AZW3 aren't read,
and OPDS has no standard way to write progress back.

An OPDS server keeps no reading place: for that, add Kavita, Komga, Stump or Suwayomi as its
own type. Kavita's and Suwayomi's OPDS would save every page they send as the place, so the
app asks them not to. Kavita before 0.9.2 saves it anyway, near the end of a chapter as soon
as it's opened, because the app loads all of its pages then.

### Test servers

Every type above was run live on 2026-11-28 against local servers with
public-domain and CC content (Pepper&Carrot, Project Gutenberg EPUBs). How
to set them up: `tools/test-servers/README.md`. The live tests
(`KavitaLiveTests`, `SuwayomiLiveTests`, `KomgaLiveTests`, `StumpLiveTests`,
`OPDSLiveTests`, `CalibreLiveTests`) take the server from environment variables.

## Several addresses per server

A server can have more than one address, e.g. `http://192.168.1.10:5000` at
home and `https://manga.example.com` through a reverse proxy or tunnel when
the Apple TV is elsewhere. Add them in the server editor under **Other
Addresses**; clear a field to remove it.

- The app uses the **first address in the list that answers**. On the first
  request of a launch (and again every 10 minutes, or as soon as the address
  in use stops answering) it checks every address at once with a plain GET
  of the address, 5 seconds each. Any HTTP answer counts, even a 401: the
  check only asks "is this the way in?".
- Clients always build URLs from the main address (`ServerConfig.baseURL`).
  `FailoverTransport` (added by `MangaServerFactory.make` when a server has
  more than one address) rewrites each request to the chosen address and,
  when a request can't connect, checks again and retries once on the next
  one. `MangaServer.imageRequest` rewrites covers and pages the same way.
  URLs a server hands out with one of its other addresses (OPDS links) are
  rewritten too. A Kavita cover saved before the server's address was edited
  loads from the address in use.
- An OPDS server's sections, series and books are the same whichever address
  answers, so favorites, progress and section levels hold (`OPDSClient`, "Ids").
  Every address has to lead to the same place: if one ends in `/opds`, all do.
- A book's file is downloaded in the background from the address in use
  (`BookFileSource`).
- The chosen address per server is remembered in UserDefaults
  (`mangareader.serverAddresses.lastGood`), so images go to the right place
  right after launch. That memory is per device and isn't synced.
- When none answers, the error says so in plain words
  (`MangaError.unreachable`); other network errors go through
  `ConnectionErrorText` instead of raw `NSURLErrorDomain` codes.
- The addresses are part of the server record, so they sync through iCloud
  and Wi‑Fi backups with the server (no new `SyncMapper` domain: same
  `server/<id>` record, one more field, written only when there are extra
  addresses so older builds read the same JSON). An older build that edits
  the server would drop the extra addresses.

## All users or just you

Adding a server asks **Available To**: **All Users** (the default) or
**Only <profile>**. The row sits in the server editor between progress sync
and the library checklist, and can be changed later from the same editor.

| | All Users | Only <profile> |
| --- | --- | --- |
| Who sees it | Every in-app profile, and every Apple TV user (it goes into the shared keychain directory, `SharedServerDirectory`) | Only that profile. It never joins the shared directory and its login is never offered to anyone else |
| Badge | none | "Only <name>" next to the name in Settings and the Library's server cards (`ServerScopeBadge`) |
| Who can edit or remove it | Anyone who can open Settings → Servers (behind the parental PIN if one is set) | Only that profile (nobody else can see it) |
| Guests | See it (if the host has it turned on) | Don't see it |
| Removing the profile | Stays | Removed, with its logins |

Model: `ServerConfig.onlyForProfileID` (nil = all users; saved only when
set, so older builds and backups read the same JSON and treat everything
as everyone's). `AppState.servers(availableTo:)` is what Settings lists;
`AppState.servers(shownTo:)` (`AppModel.servers`) is what every browse
screen, search, Home and the Top Shelf read. A server whose profile no
longer exists counts as everyone's, so it can't get stuck where nobody can
see or remove it.

There is no admin user: no profile owns a shared server, and any profile
that can open Settings can change or remove it, as before. Making a shared
server "Only me" removes it for every other profile and Apple TV user (the
same way a removal reaches them); making it All Users again brings it back
for everyone.

### Turning a server off for yourself

Each profile picks its own servers and libraries. **Show for <name>** in a
saved server's editor turns the whole server off for the active profile
only: it stays in Settings (marked "Turned off") so it can be turned back
on, but nothing from it shows anywhere else for that profile (favorites,
bookmarks, Continue Reading and the Top Shelf included). Libraries and
categories inside a server are picked per profile as before (the checklist
in the editor, or the picker on the Library tab). Stored as
`ProfileServerSettings.turnedOff`, synced with the other per-server
settings.

Sync: the scope travels in the `server/<id>` iCloud record (profile ids
are remapped with the profile, `SyncRemap`), `turnedOff` in the
`serverSettings` record. Tests: `ServerScopeTests`, upgrade fixture
`appstate-v1-2026-11-28-scope.json`, UI `ServersUITests`.

## Removing a server

Remove Server, Remove Free Library and Remove Books take everything saved from
the server, for every profile: favorites, bookmarks, highlights, drawings,
progress and places in books, settings per series, its series in lists and in
Search's recent list, tracker links and updates waiting to go out, the On Deck
entry, waiting notifications, downloads and logins. There is no Undo, and the
dialog says what goes. An open book is saved and closed first, and Read Aloud
stops. The same happens to a server that goes with its only profile, or that
another Apple TV user removed.

- Saved words stay, without the page and picture they were saved from.
- Reading time stays in Stats, without the series' names.
- Covers, pages, unpacked books and page text kept to load faster go for every
  server, since their files are named by hashes. They load again when they're
  needed. A book that is still arriving stays until the cache is full.
- Nothing changes on the server or on a tracker.

Anything new that is kept per server or series is cleared in
`AppState.removeServer`, or in `AppModel.forgetDeviceData(server:)` when it
lives outside the saved state. `ServerRemovalTests` removes each server of the
newest saved-data fixture and looks for its id in what is left.

## Set up from your phone

**Set Up from Your Phone**, under the login in the server editor, opens a screen
with a QR code. While it's open, the Apple TV serves a small form at
`http://<tv-address>:8791/<six-digit code>/` (code new on every visit, any
other path is a 404). The phone fills in type, name, addresses and the
login, and **Send** fills the Apple TV's form and starts a connection test.
Nothing is saved until the user presses Add Server or Save on the TV, and
nothing leaves the local network. The page never shows a saved key or
password. Code: `MangaCore/Pairing/PhoneSetup.swift` (shares
`LocalHTTPServer` with the Wi‑Fi backup), `App/Sources/Settings/PhoneSetupView.swift`.

## Worth adding next, ranked

Value weighs how many people run the server and whether the OPDS type
already serves them. Effort is for a native client at the level of the
Kavita and Komga ones, with fixtures and UI tests.

| # | Service | Value | Effort | Why |
| --- | --- | --- | --- | --- |
| 1 | ~~PDF/EPUB from OPDS~~ | Done | | EPUB, PDF and TXT files from OPDS, Calibre and Komga open on device (2026-11-28). |
| 2 | **Codex** native | Medium | Medium | Popular with comic readers and has a REST API with per-user progress and filters. OPDS already works, so a native client mainly adds progress sync. |
| 3 | ~~Stump native~~ | Done | | `StumpClient` (2026-12-21). |
| 4 | **Plain folders over WebDAV or SMB** (NAS shares of CBZ/PDF/EPUB); see `docs/FOLDERS.md` | High | Large | Many people have no server at all, just a NAS. WebDAV is plain HTTP (`URLSession`); SMB 2 is our own client (the common libraries are LGPL). Folder names become series; files become chapters; CBZ pages unpack through `LocalArchiveCache`. Progress stays local. |
| 5 | ~~Calibre content server native~~ | Done | | `CalibreClient` (2026-11-28). |
| 6 | **Audiobookshelf** (ebooks only) | Low to medium | Medium | Mainly audiobooks and podcasts; its ebook support (EPUB/PDF/CBZ) is secondary. Only worth it after the book reader, and only for its ebook libraries. |
| 7 | **Ubooquity** | Low | Small | Older and little maintained. OPDS covers it fully. |
| 8 | **Komga OPDS-only users** | None | None | Covered by the native Komga type. |

Recommendation: 1, 3 and 5 are done; next 4
(the biggest group not served at all), then native Codex only if users ask
for progress sync on it.

## Testing without the real servers

Komga and Stump run in Docker in the cloud container (`mirror.gcr.io/gotson/komga`,
`mirror.gcr.io/aaronleopold/stump`), loaded with code-drawn test pages.
`KomgaLiveTests`, `StumpLiveTests` and `OPDSLiveTests` run the clients end to end against any
server when these are set:

```sh
KOMGA_LIVE_URL=http://localhost:25600 KOMGA_LIVE_API_KEY=… swift test --filter KomgaLiveTests
STUMP_LIVE_URL=http://localhost:10801 STUMP_LIVE_API_KEY=… swift test --filter StumpLiveTests
OPDS_LIVE_URL=http://localhost:10801 OPDS_LIVE_USER=… OPDS_LIVE_PASSWORD=… swift test --filter OPDSLiveTests
```

UI tests use in-memory servers instead: `-uiTesting -mockKomga`
(`MockKomgaTransport`) and `-uiTesting -mockOPDS` (`MockOPDSTransport`).
