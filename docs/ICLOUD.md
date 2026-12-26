# Cloud sync and backup

Settings → Cloud Sync and Backup → **Sync With** is Off, iCloud or Google Drive,
one at a time, and Off until the person picks. A build offers only what it can
use: iCloud needs a paid Apple Developer Program team with iCloud turned on,
Google Drive needs a Google client ID. With neither (CI, sideloaded builds) the
row is greyed out, everything else works as usual, and people can move their
data with **Back Up and Restore over Wi‑Fi**.

## What syncs

| Synced | Not synced |
| --- | --- |
| Profiles (name, symbol, color) | Kavita API keys, Suwayomi usernames and passwords (Keychain only) |
| | Anything from a guest session (never saved) |
| Servers (name, kind, every address, all users or one profile only) | Profile PINs, once that feature lands (#19) |
| | The Books library: books opened from Files or another app stay on the iPhone or iPad they were opened on (`SyncMapper` leaves its server out) |
| Per profile and server: library/category choice, "sync progress to server", turned off | Image caches |
| Favorites | Which profile is active on this device |
| Reading progress: position and every read/unread chapter | |
| Default reader settings (the PDF reader's defaults too) and per-series reader settings (picture controls and split pages included) | Saved Picture Presets (they stay on the device they were saved on; a series' picture settings still sync) |
| Home rows (order, hidden, merged or per-server rows, where posters name their server), poster size, poster caption, per-library sort, filters, reading direction and grid order; Library Defaults; Continue Reading removals; Up to Date | |
| Whether the profile finished the first-run welcome (its Free Library picks travel as the library choice above) | Content filters (a parental control behind each device's PIN) |
| Ratings (the stars given to a series) | Reading goals (daily and weekly goals, Japanese pages, rest days), Pause Stats, Show Stats and Hide Activity on a series: they stay on the device they were set on |
| | Download choices (Remove After Reading, Keep Next Chapters Downloaded), each series' release group and Fill Gaps: they stay on this device for now |
| | Search's recent searches, like a browser's |
| Bookmarks (each page, or each place in a book's text, with its note; whether this device's server has confirmed it stays local) | Where you are inside an EPUB/text chapter (the chapter itself syncs) |
| Book (EPUB/text) settings, Favorites sort, webtoon auto-scroll speed | Book highlights and their notes, through iCloud (highlights in a Kavita book sync with the Kavita server instead, see docs/BOOKS-AND-PDF.md; other books keep them on the device they were made on) |
| Removing the built-in Free Library (so another device doesn't add it back) | A server with a login in its address, or an OPDS server with a key in it, with everything saved from it (see below) |
| Lists (Collection > Lists): each list with its name, series, order and sort, plus the default sort. A list changed on two devices at once keeps the later version whole | |
| Reading log (time, pages and chapters per day, and the sittings that say which series; one record per day and device, so devices add up), series removed from History, when History & Stats were cleared | This device's id in the reading log |

Logins stay on each device on purpose: the Keychain is the only safe place
for them, and iCloud Keychain sync would need its own opt-in. On a new
device, enter each server's key or password once.

An OPDS address can be a login by itself (`/api/opds/<key>`, `?apiKey=…`,
`user:password@`, or a long random part), and the ids and covers of
everything in that feed repeat it. Such a server stays on the device it was
added on: neither it nor its favorites, progress, places in lists or saved
words are in a synced record or a backup
(`AppState.serversKeptOnThisDevice`). It also stays while something saved from
it names an old address with a key or a login. A long random part doesn't count
there, because ids look the same. A login in the address of a saved cover is
taken out of what is sent. Lists, layout
and book settings and sittings that already synced keep their entries of such a
server in iCloud, so they don't vanish on other devices; an entry that names a
key itself is not sent again. Once it no longer has to stay, what other
devices changed meanwhile arrives like any new change. When another device changes a list, the
series kept here stay in it. Copies that builds from before 2026-12-22
uploaded stay in iCloud until the server is removed from a device that synced
them; they never replace what is kept here.

Each Apple TV user has their own iCloud account, so with Apple TV users as
profiles (#18) every person syncs their own data with their own iPhone, iPad
or Mac version of the app later.

## How it works

Code: `Packages/MangaCore/Sources/MangaCore/Sync`, app side in
`App/Sources/Sync`.

- `SyncMapper` turns `AppState` into `SyncRecord`s, one per favorite, per
  series' progress, per profile, and so on, keyed `"<kind>/<id>"`. New
  features add a domain there with a new kind. Records of kinds a build
  doesn't know are left untouched in the cloud, so an older Apple TV build
  can't delete a newer iPhone app's data.
- `SyncMerge` has the rules. It takes every version of a record at once, so
  their order never changes the result: the newest change wins (ties go to
  the larger device id); progress keeps the newest position (ties: the later
  chapter id, then page) and merges read marks chapter by chapter, including
  "marked unread". Deletions are tombstone records. For progress they also
  clear: no place or read mark from then or before counts, and the value that
  follows remembers when it was (`clearedAt`), because with Google Drive no
  file may hold the deletion anymore. Fields a build doesn't know stay in a
  record it changes. The rules in full, with their test cases, are in
  `Packages/MangaCore/Tests/MangaCoreTests/Fixtures/AtoSync/README.md`.
- A change is dated in whole milliseconds, always after the version it
  replaces. When the store says its server's time (`SyncChangeBatch.serverTime`)
  and this device's clock is more than two minutes off, the server's counts.
  A sync that takes longer than that doesn't make a right clock wrong.
  CloudKit doesn't say; Google Drive does.
- A read or unread mark counts from when it was made, so a read made offline
  loses to an unread made later on another device. While sync is on,
  `SeriesProgress.markTimes` keeps the time of each mark until the upload that
  carries it has succeeded; signing out or turning sync off empties it. A mark
  made while sync was off gets the time its series last changed here.
- A place (`positionAt`) counts from when the reader was last there. A mark
  made by hand changes `SeriesProgress.updatedAt`, which Last Read, History
  and Pick Up Again go by, and `placeAt` then keeps the time of the place.
- Before a device's first sync changes anything, it saves a backup
  (`BeforeFirstSync.json` in Application Support; in Caches on Apple TV,
  which may empty it). If that fails, nothing syncs. Settings → Cloud Sync
  and Backup → Restore from Before the First Sync merges it back in, like any
  backup. A lost ledger doesn't replace it; signing in to another account
  does.
- A sync that would delete more than 20 records and more than a quarter of
  what this device last synced stops and changes nothing (`SyncStopped`).
  Settings shows Stopped, and asks: Put Back on This Device brings them back
  from the ledger, with a removed server's series in lists and settings (its
  login has to be entered again), Delete on
  All Devices goes ahead. Changes don't sync until
  one is picked.
- Server settings: `selectedCategoryIDs: null` means every library, and a
  missing field says nothing, so it leaves the device's own choice alone. A
  list with no `order` goes last.
- `SyncEngine` runs a sync: fetch changes since the last change token,
  compare local state with the ledger of what was last synced, merge, apply,
  upload. Saves that race another device come back as conflicts, get merged
  with the cloud's copy, are applied here and are saved again. If a guest
  session starts meanwhile, the sync stops at the first thing it would change
  here, and the next one brings it. Changes that can't upload wait
  in an offline queue (kept in UserDefaults with their original time); the
  ledger is a file (Application Support, Caches on Apple TV) and can be lost
  safely (the next sync acts like a first sync).
- The first sync on a device adopts the cloud's ids for a profile with the
  same name and a server with the same kind and address, and moves its
  Keychain logins, saved series and its libraries' content levels to match,
  so a fresh install's "Me" doesn't show up twice.
- `SyncStore` is the cloud side. It also sets the batch size for uploads and
  the service's name in messages. `GoogleDriveSyncStore` is
  described below. `CloudKitSyncStore` uses the private
  database, one custom zone `MangaReaderSync`, one record type
  `SyncRecord`, `.ifServerRecordUnchanged` saves and a zone subscription for
  silent pushes. `LocalOnlySyncStore` is used when the build has no iCloud;
  `InMemoryCloudStore` is a fake iCloud for tests.
- `CloudSyncController` (app) syncs on launch, when the app becomes active,
  after local changes (5 seconds with iCloud, a minute with Google Drive, which
  gets the whole file each time), when the app is left with changes waiting, and
  on a silent push (iCloud only).
- The service picked is `mangareader.sync.service` in UserDefaults. Both use the
  one ledger and journal: the account ID in the ledger isn't the other service's,
  so changing the service makes the next sync a first sync, with a new backup.
  What is in the service left behind stays there.
- `CloudSyncAvailability` decides whether CloudKit may be touched at all
  (CloudKit stops an app that uses it without the entitlement): the
  Info.plist key `MRCloudKitContainer` must hold an `iCloud.` container id,
  and a development build's provisioning profile must list it.

### Google Drive

`GoogleDriveSyncStore` is a `SyncStore` on the hidden app folder
(`appDataFolder`) of the person's own Google Drive. It calls the Drive API over
HTTPS, without Google's SDK, with the access token that `GoogleDriveAccount`
gives it.

- **Signing in:** on the Cloud Sync and Backup page, once Google Drive is picked.
  Google's own page opens in the system's sign-in sheet, on Apple TV on an
  iPhone nearby, and asks for the `drive.appdata` permission only (OAuth
  for iOS apps with S256 PKCE; there is no secret). A sign-in without that
  permission is refused.
- **The sign-in is one per device**, for all its profiles. It is in the Keychain,
  this device only, so never in iCloud Keychain, a backup or `AppState`. The
  access token is renewed when it has run out. When Google answers
  `invalid_grant`, the page says Signed out by Google and offers Sign In Again,
  and nothing is deleted. No connection ends nothing. When Drive refuses a token
  that hasn't run out, the app renews it to find out which of the two it is.
- **The client ID** isn't in this repo; it is the ID of an iOS client in Google
  Cloud with this app's bundle ID. Put `GOOGLE_CLIENT_ID = <id>` in
  `~/.config/ato-reader/Local.xcconfig` once and run `xcodegen generate`: every
  build on that Mac has it from then on, from Xcode or a script, in every clone
  (`App/Build.xcconfig`), except in CI, whose builds are public.
  `xcodebuild ... GOOGLE_CLIENT_ID=<id>` sets it for one build. Without one,
  Google Drive isn't among the choices.
- **One file per device**, `ato-sync-<device id>.json.gz`: gzipped JSON in the
  format of `Fixtures/AtoSync/README.md`. A device writes only its own file and
  reads everyone's. Its file holds everything it has merged, so there are no
  conflicts: what two devices save at once is merged by the next sync.
- **Reading:** a sync lists the folder and downloads only files whose version
  changed. For each record that changed it hands the engine the versions from
  all files. The change token is the version of each file. Downloaded files are
  kept in Caches and downloaded again if they are gone. A list that is out of
  date (a file missing, or an older version) changes nothing.
- **Writing:** at most one upload per sync, and none when a sync only received
  changes. The file's ID comes from Drive and is saved in UserDefaults before
  the file is created with it; `409 fileIdInUse` means an earlier try got
  through, so that file is updated.
- **Deleted data:** when Drive answers 404 for this device's own file, asked for
  by its ID, sync turns off on this device (`SyncStoreError.syncedDataDeleted`)
  and nothing is uploaded. The page says Data deleted and offers Upload from This
  Device (`SyncEngine.resetLedger()`); the next sign-in uploads too.
  A device that never uploaded has no file. It remembers the IDs of the files it
  read (UserDefaults): all of them gone means the data was deleted, none ever
  read means the folder was always empty. With iCloud, a missing zone is made
  again and everything is uploaded again.
- **Every sign-in is a new device:** it starts with
  `SyncEngine.startAsNewDevice(host:)`, which takes a new device ID (for the
  reading log too), forgets the file ID and makes the next sync a first sync. A backup or a phone-to-phone copy
  brings both IDs to the new phone, and two phones writing one file would lose
  changes. The old file stays, because the old phone may still use it. Changes
  waiting to upload are kept.
- **Errors:** a 401, or `invalid_grant` when the caller renews the token, is
  `notSignedIn`. A file with a higher format version, or one that can't be read,
  stops sync with a message and changes nothing.
- **Account:** `accountStatus` gives Drive's own ID for the person
  (`permissionId`), so another Google account starts over.
- **Never revoke access** to sign one device out: Google then signs out all of
  the person's devices.
- Google's clock (the `Date` header) corrects a device's wrong one, as above.

### Backup over Wi‑Fi

tvOS has no Files app or AirDrop, so Settings → Cloud Sync and Backup →
Back Up and Restore over Wi‑Fi starts a small web page on the Apple TV while
the screen is open. It shows an address like `http://192.168.1.20:8790/482913/`
and a QR code. From a phone or computer on the same network you can download
`manga-reader-backup-<date>.json` or upload one to restore. The six-digit
code changes every time the screen opens.

The backup is versioned JSON (`MangaBackup`, format `mangareader-backup`,
version 1) with the same records as iCloud. Restoring merges: favorites and
servers are added, the furthest reading position and every read chapter are
kept, settings take the backup's values, and nothing is deleted. An iPhone
or Mac version can read the same file. A backup made on iPhone or iPad also
holds each profile's Word List (`wordListEntry` and `wordPlaylist`
records, docs/WORD_LIST.md),
which iCloud doesn't sync; the Apple TV has none to add.
Kavita cover addresses are saved and restored without a key.

An upload is applied only after the Apple TV asks "Restore from This
Backup?" with what it would change, and someone picks Restore. Leaving the
screen turns it down. A restore never moves a server that's already here
to another address (its login would go there) and never changes who it's
available to (All Users or one profile). A server (same kind, address and
audience) or profile (same name) that is already here keeps this device's
id, and the backup's records are rewritten to it, so content levels,
downloads, ink, trackers and logins stay with it. The same address for
another audience is added as a server of its own. On a new install (one
profile, nothing added or read) the profile takes the backup's id instead,
so logins still in the Keychain work again. A restore drops records for
profiles that neither exist here nor come in the backup. The page accepts
8 connections at a time and drops a request not fully sent within 30
seconds. The iOS Import Backup is picked by the person holding the phone,
so it applies without asking.

## Turning on iCloud (John, once the membership is active)

1. **Join the Apple Developer Program** and wait for the membership to show
   as active at <https://developer.apple.com/account>.
2. **Create the container.** In Certificates, Identifiers & Profiles →
   Identifiers, pick the App ID `com.rustedimac.MangaReader` (Xcode creates it
   the first time you build with your team), tick **iCloud**, choose
   **CloudKit**, and create the container
   `iCloud.com.rustedimac.MangaReader`. Also tick **Push Notifications** so
   other devices' changes arrive right away (sync still works without it, on
   launch and wake).
3. **Generate the paid build**: `tools/paid_project.sh <TEAM_ID>`. It builds
   the project from `project-paid.yml`, which adds the iCloud container,
   CloudKit, push (`aps-environment`), the `remote-notification` background
   mode and `MR_ICLOUD_CONTAINER` to both apps, plus User Management on the
   Apple TV app (docs/PAID_BUILD.md). In Xcode, Signing & Capabilities
   should now list iCloud (CloudKit, with the container ticked) and Push
   Notifications without errors. Plain `xcodegen generate` goes back to the
   free build.
4. **Test on two devices** signed in to the same iCloud account (Apple TV
   plus the tvOS simulator works: sign the simulator in to iCloud in its
   Settings app). Settings → Cloud Sync and Backup → Sync With → iCloud should
   say "Up to date".
   Add a favorite on one, wait a few seconds (or press Sync Now on the other)
   and it appears on the other.
5. **Deploy the schema before release.** The first sync from a development
   build creates the `SyncRecord` type in the development environment. In
   the [CloudKit Console](https://icloud.developer.apple.com) → the
   container → Schema, check `SyncRecord` has `key`, `kind` (String),
   `payload` (Bytes), `modifiedAt` (Date/Time), `deviceID` (String) and
   `deleted` (Int64), add a **Queryable** index on `recordName` (lets the
   console browse records), then **Deploy Schema Changes** to Production.
   TestFlight and App Store builds use Production and fail to save until
   this is done.
6. TestFlight and App Store builds use `aps-environment: production`:
   `tools/testflight_upload.sh` generates them with
   `tools/paid_project.sh <TEAM_ID> production`.

To turn sync back off, build from `project.yml` (`xcodegen generate`).

### Activation checklist

- [ ] Membership active; Team ID noted; Xcode > Settings > Accounts shows
      the paid team.
- [ ] App ID `com.rustedimac.MangaReader` has iCloud (container
      `iCloud.com.rustedimac.MangaReader`) and Push Notifications.
- [ ] Before the paid build goes on, clear the sync data on every test
      device, so nothing from older builds carries over: save a backup with
      the current build, delete the app from all of them, and if the
      container already has a `MangaReaderSync` zone, delete it in the
      CloudKit Console (Development, private database).
- [ ] `tools/paid_project.sh <TEAM_ID>`; install on the Apple TV
      (`PAID=1 tools/tvos_device_install.sh <TEAM_ID>`) and the iPhone
      (`PAID=1 tools/ios_device_install.sh <TEAM_ID>`).
- [ ] Both signed in to the same iCloud account. Settings → Cloud Sync and
      Backup → Sync With → iCloud; both say "Up to date".
- [ ] Add a favorite and a bookmark on the Apple TV; within a few seconds
      (or after Sync Now) both appear on the iPhone. Remove them on the
      iPhone; they go away on the Apple TV.
- [ ] Read a few pages on one, open the series on the other: it resumes on
      the same page.
- [ ] Apple TV users: with two Apple TV users, each gets their own profile
      and the servers show up for both.
- [ ] Before TestFlight: CloudKit schema deployed to Production.

## Follow-ups

- The in-chapter position of EPUB/text books (`BookPositionStore`) is kept
  outside `AppState` and doesn't sync yet; the chapter does. On this device
  it and the On Deck entry follow a profile or server that adopts the
  cloud's id.
- Tracker accounts and series links (`TrackerStore`, docs/TRACKERS.md)
  are device-local; tracker tokens never sync (Keychain, this device only).
- Servers shared between Apple TV users (#18) come from the user-independent
  Keychain; sync keeps each user's copy in their own iCloud.
- Optional: offer iCloud Keychain for logins (synchronizable Keychain items)
  as a separate opt-in.
