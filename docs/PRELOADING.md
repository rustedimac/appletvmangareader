# Chapter preloading

What John asked for (2026-11-29): load a chapter's thumbnails and all of its pages when it opens, keep them until three more different chapters have been opened, and load the next chapter (more than its first few pages when resources allow) once the open one is 70% read.

## What happens

1. **A chapter opens** (paged or vertical reader). `ChapterPreloader` (app, one per `ReaderSession`) registers it with `ChapterPageCache` and queues every page in `PreloadOrder`: the page on screen, then outward in reading order, three ahead for each one behind. Each page is downloaded into the chapter cache and a thumbnail is decoded into memory.
2. **The reader moves.** A jump of more than two pages (scrubber, bookmark, slider) puts the pages around the new position first.
3. **70% read** (`PreloadPlan.nextChapterThreshold`; page 7 of 10, page 5 of 6). The next chapter's page list is fetched and its pages are queued behind the open chapter's. How many depends on `PreloadPlan.nextChapterPages`:
   - everything, when nothing is limited and the chapter fits in the free cache room (estimated from the open chapter's average page size);
   - as many as fit, but at least the first 4, when room is short;
   - the first 4 on cellular, in Low Power Mode, when the device is hot, or within 5 minutes of a memory warning;
   - nothing in Low Data Mode (the open chapter isn't preloaded either; the reader's usual ±2 spreads still load).
4. **Moving into the next chapter** uses the page list already fetched (no loading card) and pages already on disk. Only now does it count as opened.
5. **Closing the reader** cancels whatever is still queued. Pages already loaded stay.

The webtoon strip also takes the preloaded page list when it scrolls into the next chapter.

## What is kept, and where

| | Where | Kept |
|---|---|---|
| Pages | Disk, `Library/Caches/ChapterPages/<hash of chapter>/<hash of URL>` | Until 3 other chapters are opened (`ChapterRetention`), or the size limit needs the room |
| Thumbnails | Memory, inside `ChapterPageCache` | Same chapters, within a 64 MB budget; older chapters' thumbnails go first, and all but the open and next chapter's on a memory warning |
| Page list of the next chapter | Memory, in the preloader | While the reader is open |

**Why pages go to disk, not memory.** A decoded full-screen page is about 8 MB at 1080p and four times that on a 4K TV. A 40-page chapter decoded would take hundreds of MB, more than tvOS lets an app keep. Encoded pages are a few hundred KB each and decode (downsampled to the screen, as before) in a few milliseconds when they come on screen. The reader's ±2 spread preload still keeps the neighboring pages decoded, so page turns don't wait for that decode either.

**Thumbnails** are decoded at the size the UI draws: 240 pt tall × screen scale for the tvOS scrubber, 300 × 450 px for the iPhone/iPad slider preview. `ImagePipeline.cachedImage` and `load` return a preloaded thumbnail whenever it is big enough for the request (`thumbnailCovers`), never for a full page.

**Retention rule** (`ChapterRetention`): a least-recently-opened list of 3 chapters. Open A, B, C: A is kept. Open D: A goes. Reopening a kept chapter makes it newest. The next chapter is held separately as `upcoming` and never pushes another chapter out; opening any other chapter instead drops it. The list is saved in `state.json` next to the folders, so it survives relaunches. tvOS may still purge Caches at any time; every read tolerates a miss.

**Size limit** (Settings > Default Reader Settings > All Readers > Preloading > Preload Cache: 250 MB, 500 MB (default), 1 GB, 2 GB). Only the open chapter may push older chapters out to make room (oldest first, then the upcoming one). The upcoming chapter only fills free room. When the open chapter alone doesn't fit, the rest of its pages go to the general image cache as before.

Pages of chapters the cache doesn't know (covers, other readers) still use `DiskImageCache` (512 MB, oldest first; [ARCHITECTURE.md](ARCHITECTURE.md), Images, says how it stays current). A page of a preloaded chapter is stored once, in the chapter cache.

## Server load

Preload downloads use the shared pipeline's low-priority slots, at most `PreloadPlan.concurrentDownloads` (2) at a time. Pages on screen are promoted ahead of them, and requests for the same URL share one download. A failed preload isn't retried by the preloader; the page view loads it with its own retries when it comes on screen. The same rules apply to Kavita, Suwayomi, Komga, Calibre, OPDS and the Free Library.

## Guests, filters and settings

- **Guest sessions:** `AppModel.setGuestSession` switches the cache to a temporary folder (`tmp/ChapterPagesGuest`) that is emptied when the guest starts, when the session ends and at every launch. The owner's kept chapters and their order are untouched. Guests don't see the Preloading settings.
- **Content filters:** the preloader only loads chapters the reader was given, through the filtered client, and the next chapter comes from the same filtered chapter list.
- **Settings** are this device's (UserDefaults key `chapterPreload`, `ChapterPreloadSettings`), not a profile's and not synced: the cache belongs to the device. Turning Preload Chapters off empties the cache. The controls tutorial never preloads.

## Testing

- `ChapterPreloadTests` (Linux and macOS): retention (kept until the third other chapter, reopening, upcoming), order, the 70% rule, adaptive depth, settings decoding.
- `ChapterPageCacheTests` (macOS): pages served without a second download, thumbnails served only to small requests, folders removed on eviction, relaunch, size limit, guest folder.
- `ReaderPreloadUITests` (tvOS, demo series with `-readerPreload`): whole chapter, next chapter at 70% (whole, or 4 pages with `-preloadConditions limited`, none with `constrained`), moving into it. The hidden `reader.preloadStatus` element (UI tests only) reads `open <loaded>/<pages> · next <loaded>/<planned>`.
- Demo reader: preloading is off unless `-readerPreload` is passed, so page-fault tests keep their exact request counts.
