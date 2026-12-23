# Offline downloads (iPhone and iPad)

What John asked for (2026-11-30): rival readers lead on offline downloads on iPhone and iPad, so build them there. Never on Apple TV (John confirmed 2026-11-30). This page is the design and, as the PRs land, the reference.

## 1. What the person can do

- **Download** one chapter (chapter row: download button, or long-press menu), several (Select mode on the chapter list), or a whole series (series page: the round download button beside Continue; a tap opens **Next 5 Unread**, **Next 10 Unread**, **Unread** and **All**, and nothing downloads until one is picked; John, 2026-12-14). Kavita volumes and books download like chapters.
- **See progress**: each chapter row shows queued / a progress ring / downloaded. The series page shows "12 chapters downloaded · 840 MB".
- **Read offline**: a downloaded chapter opens with no network at all, in the paged, vertical and webtoon readers, with the same thumbnails and page slider. Series pages of downloaded series, and of Favorites and list series with nothing downloaded, open offline from the saved copy, with only the downloaded chapters enabled.
- **Manage storage**: a **Downloads** section of the Collection tab (docs/COLLECTION.md) lists downloaded series with size, newest first, plus the queue (pause, resume, cancel, retry). Swipe to delete a chapter or series; Edit to delete several. A storage bar shows downloads, other app data and free space.
- **Offline mode**: when the device has no route to a server, Home shows a **Downloaded** row first and the server rows say "Offline". Nothing else hides.

## 2. Settings (Settings > Downloads, its own group)

| Setting | Values | Scope |
| --- | --- | --- |
| Download over Cellular | Off (default) / On | Device |
| Storage Limit | 1 GB, 2 GB (default), 5 GB, 10 GB, 20 GB, No Limit | Device |
| Remove After Reading | Off (default), After Finishing, 1 Day After, 1 Week After | Profile default, per-series override with Reset |
| Keep Next Chapters Downloaded | Off (default), 1, 3, 5, 10 | Profile default, per-series override with Reset (later PR) |
| Look-Ahead Cache | Off (default), Next 3, Next 5, Next 10 | Device (§6f) |
| Storage | used / free, Delete All Downloads | Device |

Per-series values show on the series page's Download menu ("Remove After Reading: Default (Off)") and reset to the default, the same pattern as reader settings. Device settings live in UserDefaults like `ChapterPreloadSettings`; the profile ones live in `ProfileData` (synced with the rest of the profile once iCloud is on, tolerant decoding).

Limits: a download that would go over the limit or leave less than 500 MB free on the device waits in the queue as "Waiting for space" instead of starting. Downloads never evict other downloads by themselves; only Remove After Reading and the person delete them.

## 3. Storage

```
Library/Application Support/Downloads/
  index.json                         # every download: key, owners, state, bytes, dates
  <serverID>/<hash seriesID>/series.json      # SeriesDetail snapshot + cover + content level snapshot
  <serverID>/<hash seriesID>/<hash chapterID>/chapter.json   # Chapter + PageDescriptor list (index, size, file name)
  <serverID>/<hash seriesID>/<hash chapterID>/0001.jpg ...    # encoded page bytes as the server sent them
```

- Application Support, not Caches: iOS may purge Caches; downloads must stay. The folder is excluded from iCloud/iTunes backups (`isExcludedFromBackup`), since it can be gigabytes and can be downloaded again.
- At launch, folders the index doesn't name are deleted, but only against an index read whole. One that can't be read whole is kept as `index.json.unreadable`, and the chapters on disk it doesn't name go back in the list from their `chapter.json` (also when the list is empty), as downloads of the profile active at that launch: who asked for them, and what was only cached, was only in the index. A chapter with all its pages, or a book that opens, is downloaded; any other is queued and only what's missing is fetched. A chapter whose page count the server never gave is queued too, and checked against the page list.
- Pages are keyed by chapter and page index, not by URL, because a server's address can change. `chapter.json` maps each `PageDescriptor` to its file.
- A chapter is **complete** only when every page is on disk and decodes (`ImageDecoder.pixelSize`); a partial chapter is resumed, never opened as offline.
- `ChapterPageCache` (preloading) stays separate. `ImagePipeline` asks downloads first, then the chapter cache, then `DiskImageCache`. Reading a downloaded chapter never copies it into the preload cache.

## 4. Engine

- MangaCore (`Downloads/`, Linux-testable): `DownloadIndex` (keys, owners, states, sizes, Codable, tolerant), `DownloadQueue` (order, pause/resume, retry with `RetryPolicy`, the space rule), `DownloadPlan` (which chapters "Unread", "Next 5" mean, using `SeriesDetail.continueChapter` order), `RemoveAfterReading` rule. `DownloadStore` does the disk work.
- App (`App/Sources-iOS/Downloads/`): `DownloadManager` (one per app, `@Observable`) runs the queue through the shared `ImagePipeline` download slots at low priority (2 at a time, the same server-load rule as preloading), so the reader's on-screen pages still go first.
- Background: the app asks for background time (`beginBackgroundTask`) to finish the page in flight when it goes to the background; a later PR moves page downloads to a background `URLSession` so a long queue continues while the app is suspended. Neither needs an entitlement, so it works with the free Personal Team.
- Cellular / Low Data Mode / Low Power: downloads pause on cellular unless Download over Cellular is on, and always in Low Data Mode (`PreloadConditionsMonitor` already watches these).

## 5. Offline reading and sync

- `OfflineServer` wraps a server's client (like `ContentFilteredServer`): `seriesDetail` and `pages(for:)` return the saved copy when the server can't be reached (or straight away for a downloaded chapter's pages), with the profile's local progress applied (`ProgressSync.reconcile`).
- Progress read offline already queues as `PendingProgress` (latest wins per chapter); bookmarks added offline already wait as pending uploads. New: a network monitor calls `syncPendingProgress()` and `syncAllBookmarks()` when a server becomes reachable again, and when the app comes to the foreground.
- Kavita/Suwayomi deleting a chapter: the download stays readable and its row says "Removed from server"; the person can delete it.

## 6. Profiles, content filters, PIN, guests

- Files are stored once per device; each download records the profiles that asked for it (`owners`). A profile sees only its own downloads, and only on servers it can use. Deleting removes that profile from the owners; the files go when no owner is left. Removing a profile or a server removes its downloads. A download runs with the login, libraries and content filter of a profile that asked for it (the active one when it did), whoever is reading, a guest included (`DownloadEntry.requester`, `AppModel.downloadClient`).
- Content filters still apply offline: the series snapshot keeps the series' genres, tags, age rating and library, and the Downloads list and the Downloaded row go through `AppModel.contentLevel(of:)` with the server's last known gate saved next to the index. Hidden series don't show; Blurred ones are blurred and ask for the parental PIN. With no saved gate and an active filter, a series is treated as hidden (fail closed, as `MangaServer.hiddenSeriesIDs` does).
- Profile PINs: switching to a PIN profile still asks; downloads never bypass a lock.
- Guests can't download and don't see downloads.

## 6a. How PR 2 does it

- `ChapterDownloader` (MangaCore) fetches the page list, writes each page and the manifest before the next page, and marks the entry complete only after every saved file decodes. `DownloadManager` (App/Sources-iOS/Downloads) runs two chapters at once, one page at a time each, through `ImagePipeline.downloadPage` (low-priority slot; reuses a page a reader already cached, never stores into the caches).
- `ImagePipeline` reads file URLs straight from disk; `ChapterPreloader` skips them.
- The reader's client is wrapped in `OfflineServer` (iOS, `ReaderView`), so the paged and webtoon readers and the next-chapter preload all get local pages for a complete download of the active profile. `AppModel.seriesDetail` falls back to the saved `series.json` only when `OfflineFallback.allowsSavedCopy` says the server couldn't be reached, with the profile's pending or local progress on top, and never for a series the content filter hides (no gate loaded counts as hidden). A favorite or listed series with no download falls back to `SeriesPages/<serverID>/<hash seriesID>.json` (beside `Downloads`, excluded from backup), written by `AppModel.noteServerSeriesDetail` whenever its page loads from the server (on opening, when it is favorited or listed, and the hourly favorites refresh). The page then says "Offline" and only downloaded chapters (and Continue, if downloaded) open.
- Series page (iOS): the round download button beside Continue (`SeriesDownloadGlyph`, a 44 pt circle like Apple Music's; John, 2026-12-04). `SeriesDownloadState` (MangaCore) decides what it shows: a download arrow while some of the next unread chapters (`nextChoice`, Next 5 Unread) aren't on the device, a spinner while chapters come in, a check once those are on the device. A tap always opens the menu (John, 2026-12-14): `DownloadChoice.menu`, **Download Settings** (a submenu with the series' Remove After Reading, Keep Next Chapters Downloaded and Auto-Download New Chapters, so the menu fits on a phone without scrolling) and Delete Downloads with a confirmation. A ring at each row's trailing edge (download arrow, dashed ring while queued, progress ring with stop, check, red retry; a one-file book has no pages to count, so its ring spins, still and dashed under Reduce Motion, value "downloading"), and Download / Delete Download in the long-press and "…" menus. A row's full swipe right marks it read or unread (docs/CONTROLS.md); it doesn't download. A chapter whose download failed shows "Download failed" and the reason in red where its details were, next to the red retry arrow. The line under Chapters reads "12 chapters downloaded · 840 MB".
- UI tests: `-downloadsDemo` draws the demo servers' pages on the device, `-downloadsDemoOfflineAfter <n>` makes the demo servers unreachable after n downloads, `-downloadsDemoStates` seeds one chapter in each state for screenshots.

## 6b. How PR 3 does it

- **Downloads section** (`App/Sources-iOS/Downloads/DownloadsSection.swift`): Collection's last section on iPhone and iPad (not for guests). An inset-grouped `List`: the storage bar (downloads, other app data from the image and preload caches, free space), the queue (`DownloadManager.queue`: running, queued, waiting, paused, failed; the ring pauses, resumes or retries; swipe Cancel or Pause / Resume; Pause All / Resume All in the header), then the downloaded series newest first (`AppModel.downloadedSeriesItems`). Swipe Delete; Edit, on the Downloaded header, picks several and Delete (n) beside it deletes them. Hidden series and servers the profile can't use never show (`showsDownload`, failing closed with no gate); Blurred series show a blurred cover and the series page asks for the PIN. Not shown to guests.
- **Settings > Downloads** (`DownloadSettingsPage`, opened from the Downloads row in the profile group; its own page since 2026-12-04 so the Settings root stays short. Groups: This Device, For New Downloads): Download over Cellular and Storage Limit (`DownloadSettings`, UserDefaults), Remove After Reading (the profile default), storage used and free, Delete All Downloads (every profile's, after a confirmation).
- **Remove After Reading**: `ProfileData.downloads` (`DownloadPreferences`: the default and per-series overrides, tolerant, fixture `appstate-v1-2026-11-30-downloads`; a sync gap in `SyncCoverageTests` until downloads sync). The series page's Download menu shows "Remove After Reading / Default (Off)" under Download Settings, with the choices and Reset to Default. Finishing a chapter (or Mark as Read) stamps `DownloadEntry.finishedBy[profile]`; `DownloadRemoval.due` picks what each profile's rule removes, which only drops that profile as an owner. Removal runs when the reader closes, on Mark as Read, when the rule changes and when the app opens or comes back, never under an open reader. Marking a chapter unread clears its time.

## 6c. How PR 4 does it

- **Offline Home** (`OfflineHomeSection`, iOS): when Home's last load couldn't reach a server (`ServerIssue.Kind.connection`) or the device has no network (`DownloadManager.network`), Home leads with one footnote line naming what's offline (above everything, so it's in view on iPhone landscape), then a **Downloaded** shelf (`AppModel.downloadedSeriesItems`: Hidden never, Blurred blurred, fail closed), each poster captioned with the profile's complete downloads of it ("3 downloaded", `SeriesPoster.captionOverride`) instead of the chapter count. The other rows stay as they are (an unreachable server has none; Library keeps its "!"). With no network at all every server shows "Can't connect" and the Library "!" at once, with the note (`AppModel.serverIssue(for:)`), not after the two failed checks a reachable network needs. Posters open the series page from its saved copy.
- **Back online** (`SyncTrigger`, MangaCore): the network coming back (an offline-to-online path change) or the app coming to the foreground runs, once and at most every 15 s and never for a guest, `syncPendingProgress()`, `syncAllBookmarks()`, `requeueWaiting()` and a Keep Next Chapters Downloaded top-up.
- **Keep Next Chapters Downloaded**: `DownloadPreferences.keepNextUnread` and per-series counts (Off, 1, 3, 5, 10; other counts snap to the nearest; fixture `appstate-v1-2026-11-30-keep-next`; same sync gap as Remove After Reading). Settings > Downloads has the default next to Remove After Reading; the series Download menu's Download Settings has "Keep Next Chapters Downloaded / Default (Off)" beside the Remove After Reading submenu, with a reset. `KeepNextUnread.chaptersToQueue` picks the next N unread from the continue point, minus what the profile already has (a paused or failed one stays as it is). It runs after every series detail loaded from its server (so after reading, when the reader closes), at foreground and back online (`keepNextUnreadForAll`, up to 20 series one by one), and only for series with a download or their own setting. A series Remove After Reading empties while Keep Next is on for it stays in (`DownloadIndex.keptForKeepNext`, per profile, saved with the index), so reading every downloaded chapter in one sitting still tops it up; deleting its downloads by hand takes it out. The queue's network and space rules decide when they download.
- UI tests: `-downloadsDemoUnreachable` and `-downloadsDemoNoNetwork` start Home offline after `-downloadsDemoStates` seeds downloads.

## 6d. How PR 5 does it

- **Background downloads**: `BackgroundFetcher` (App/Sources-iOS/Downloads/DownloadFetcher.swift), a background `URLSession` (`isDiscretionary` false, `sessionSendsLaunchEvents` true, 2 connections per host), handled through `SyncAppDelegate.application(_:handleEventsForBackgroundURLSession:)`. `ChapterDownloader` hands it the rest of a chapter (at most 100 pages) as one batch while the app is in front, because iOS treats tasks made in the background as discretionary; two chapters at a time. Requests use `imageRequest` (server auth; Kavita URLs carry the key). Finished files are moved out of the system temp folder, read and checked with ImageIO before the page counts. No entitlement or background mode is needed. A background session takes only http(s), so pages the app reads itself (`file://` pages of a CBZ, CBR or PDF from a Folder, OPDS or Calibre server, `mangafolder://` pictures on a share) are read in the app process through `ForegroundFetcher`; those stop while the app is suspended and go on when it's back.
- **UI tests** use `ForegroundFetcher` (the pipeline in the app process, where the demo servers live) under `-uiTesting`; `-downloadsBackgroundSession` with `-downloadsDemoPageHost http://127.0.0.1:8765` and `-downloadsDemoQueue 20` checks the real session against a server on the Mac. Checked 2026-11-30: in the background the server kept getting requests while the app was suspended (90 to 120 over two minutes, throttled by iOS), and coming back the app counted them at once (90 to 156 pages in 3 s for 14 new requests).
- **Books**: `BookFileSource` (OPDS, Calibre, Komga; Kavita serves EPUBs section by section, so its books don't download yet). `ChapterDownloader.runBook` saves `book.epub` (unpacked to `book/`) or `book.txt` with `chapter.json` (`DownloadedChapter.book`) and marks it complete once it opens (`EPUBPackage`, non-empty text). The book reader uses `OfflineBookServer` for downloaded books; picture-book EPUBs read as pages. `-downloadsDemoBooks` makes demo chapters EPUBs (`SampleBookFile`, Alice in Wonderland, public domain, built in code).

## 6e. Auto-Download New Chapters (favorites)

John (2026-12-01): favorited series can download new chapters by themselves, set for all favorites or per series.

- **Settings**: Settings > Downloads > Favorites > **Auto-Download New Chapters** (On/Off, the profile default, Off by default), with a one-line footer. A favorite's Download menu shows **Auto-Download New Chapters / Default (Off)** in its own section (On, Off and Reset), not inside Download Settings, so it's in view (John, 2026-12-21); on a series that isn't a favorite it stays under Download Settings, dimmed, reading "Favorites Only". Saved in `DownloadPreferences.autoDownloadNew` / `autoDownloadNewOverrides` (fixture `appstate-v1-2026-12-03-auto-download-new`; same sync gap as the other download settings).
- **First-favorite offer** (John, 2026-12-21): the first time a profile favorites a series (the heart, a poster's menu or Select) while the switch is off, a small sheet asks "Download new chapters of your favorites automatically?" with **Turn On** (sets the profile's switch) and **Not Now**. Asked once per profile: either answer, or swiping it away, sets `DownloadPreferences.autoDownloadOffered` (fixture `appstate-v1-2026-12-21-auto-download-offer`), and a profile that already has the switch on is never asked. Guests aren't asked. `AutoDownloadOfferSheet`, hosted by `IOSMainTabs`; UI tests see it only with `-uiTestingAutoDownloadOffer`.
- **What counts as new**: chapters that weren't there at this device's last check of the series (`AutoDownloadLedger`, `Downloads/auto-new.json`, per profile, device-local because downloads are). The first check only records the chapters, so turning it on never downloads the back catalogue. Read chapters and ones the profile already has in the index (any state) are recorded and skipped, so nothing downloads twice; a series whose chapter IDs all changed (server rebuilt its library) is recorded afresh; at most 10 per series per check (the rest go next time). Turning it off for a series or unfavoriting forgets its record, so turning it back on starts from that day.
- **When it runs**: every series detail loaded from its server (opening the page, the hourly favorites refresh), at foreground and back online (`checkFavoritesForNewChapters`: favorites not checked in 30 minutes, never-checked first, up to 30, one at a time), and in a background app refresh (`NewChaptersRefresh`, `BGAppRefreshTask` about hourly while some favorite has it on; iOS decides when). Queued chapters follow the queue's rules: Download over Cellular, Low Data Mode, the storage limit and free space; the background URLSession downloads them while the app is suspended. `UIBackgroundModes: fetch` and the task identifier are Info.plist keys: no entitlement, fine for a free Personal Team.
- **Where they show**: the Downloads screen's queue and downloaded list, and each chapter row's ring, like any other download. Guests never auto-download; content filters apply (`showsDownload`).

## 6f. Look-Ahead Cache

John (2026-12-13): for rides where the network only comes at stops (a subway with signal at stations), keep the next chapters of whatever is being read, separate from downloads and from Remove After Reading, and empty it afterwards.

- **Setting**: Settings > Downloads > **Look-Ahead Cache** (Off by default, Next 3, Next 5, Next 10), this device's (`DownloadSettings.lookAheadCache`, UserDefaults; other counts snap to the nearest). While it's on, **Cached Now** (its size) and **Clear Look-Ahead Cache** sit under the picker.
- **What it holds** (`LookAheadCache`, MangaCore): for each series it follows, the window from the continue point (the chapter Continue opens), the next N chapters in reading order, read or not; chapters read past are let go as the window moves. At most 3 series (`maxSeries`), the oldest cached goes. It follows the series last opened in the reader and the series already in the cache; any series, favorite, downloaded or not. Content filters and guests as for downloads.
- **When it fills**: a reader opening (`noteReadingForLookAhead` loads the series once), every series detail loaded from its server for a followed series (`lookAheadCache(in:)` beside Keep Next), a chapter finished while online (`lookAheadCacheAfterFinishing`), and back online or at foreground (`topUpLookAheadCache`, first in `syncAfterReconnect`, after queued progress is pushed so the window starts where the person is).
- **Kept apart from downloads**: the same index, files and queue, but a claim of its own, `DownloadEntry.cachedFor` (profiles), beside `owners`. The Downloads screen, its queue, the row's ring, "12 chapters downloaded", the storage line, Search's `is:downloaded`, Offline Home and Remove After Reading look only at `owners`. Remove After Reading drops the download and leaves the cache's claim (`remove(_:owner:keepingLookAheadCache:)`); the person deleting a download drops both. Files go when neither holds them. A cached chapter downloaded later only gains the owner: no second download. Offline reading goes by `DownloadIndex.isReadable` (a download or the profile's cache), so the reader, its next-chapter preload, the book reader and the saved series page (`keepsSavedCopy`) open cached chapters with no network.
- **Queue**: cached chapters start ahead of downloads (a stop is short) and download on cellular even with Download over Cellular off (`DownloadNetwork.allows(_:settings:)`), never in Low Data Mode. They don't count against the storage limit (bounded by 3 windows) but still leave 500 MB free.
- **When it empties**: turning it Off, Clear Look-Ahead Cache, Delete All Downloads, and when the app comes back or starts after being out of the foreground for 2 hours or more (`clearAfterAway`; the time is saved when the app goes to the background or is ended). iOS doesn't tell an app it was quit, and ends apps in the background by itself, so clearing at every launch could empty the cache mid-ride when the person switches apps underground; two hours away stands in for "the trip is over". Downloads stay, even of chapters that were cached first.
- Tests: `LookAheadCacheTests`; testing guide IOS-70.

## 7. What is not included

- Apple TV (never; John 2026-11-30). EPUB and text books download in a later PR (the book reader loads whole files, so it's a different store); PDFs that Kavita renders to pages download like images.
- No browsing of online sources (Suwayomi extensions) offline; only downloaded series.

## 8. PRs

1. MangaCore: `Downloads/` model (index, queue, plan, removal rule, store) with tests. This doc.
2. iOS: `DownloadManager`, pipeline lookup, offline reading (`OfflineServer`), download buttons and progress on the series page.
3. iOS: Downloads screen, Settings > Downloads, storage bar, delete.
4. iOS: offline mode on Home, sync when back online, Remove After Reading, Keep Next Chapters Downloaded, UI tests and screenshots on iPhone, iPad 13" and iPad mini in both orientations.
5. Background `URLSession`, EPUB/text downloads.
