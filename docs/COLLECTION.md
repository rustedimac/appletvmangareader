# Collection: the reader's own things in one place

The Collection tab holds everything that belongs to the reader rather than to
a server: **Favorites**, **Bookmarks**, **History** and **Stats**, as sections
across the top of one screen (`SectionTabBar`, the reader menu's tabs). It
replaces the separate Favorites and Bookmarks tabs on Apple TV, and the
Favorites tab (with its Bookmarks button) on iPhone and iPad.

Status: the reading log (below) is recorded since #151; the tab with its
Favorites and Bookmarks sections came next. History and Stats follow.

## Layout

- One tab named Collection: Apple TV Home, Library, Collection, Search,
  Settings; iPhone and iPad Home, Library, Collection, Settings, Search.
- Section tabs (`SectionTabBar`) at the top of the content, their track on
  the screen margin line that the posters and row cards below start on.
  Favorites keeps its sort bar under them; Bookmarks its grouped row cards
  (iPhone/iPad: grouped background while Bookmarks is open).
- The open section is remembered per profile on this device (UserDefaults
  `mangareader.collection.section.<profile>`; not for a guest, not in UI
  tests). Tests open a section with `-uiTestingTab favorites|bookmarks`.

## Where the data lives

Nothing moves. Favorites (`ProfileData.favorites`) and bookmarks
(`ProfileData.bookmarks`) stay where they are and keep their rules: favorites
are app-only, bookmarks sync to Kavita (pages) and Suwayomi (chapters).

| Section | Built from | New saved data |
| --- | --- | --- |
| Favorites | `ProfileData.favorites` | none |
| Bookmarks | `ProfileData.bookmarks` | none |
| History | `ProfileData.progress` (each series' position and `updatedAt`) | `activity.hiddenFromHistory`, `activity.historyClearedAt` |
| Stats | progress (chapters read, series started and finished), favorites, bookmarks | `activity.days` (the reading log) |

`ProfileData.activity` (`ReadingActivity`, MangaCore/Storage) is nil until the
profile first reads after the update.

## The reading log

- `ReadingClock` turns the page reader's page changes into time and pages: the
  time between two page changes counts, up to `idleLimit` (2 minutes) per
  page, so a reader left open doesn't pile up hours. A page counts as read
  when you move past it, and the last page counts when the reader closes on it
  after `lastPageMinimum` (3 s). The clock stops when the reader closes and
  when the app goes to the background.
- A chapter counts once, when a progress save first marks it read (page reader
  and book reader). Marking chapters read from the series page doesn't count:
  that's bookkeeping, not reading.
- Days are the local calendar day (`ReadingActivity.dayKey`), split by device:
  `days[day][deviceID]`. Each device only writes its own entry, so iCloud sync
  (`readingDay` records, one per profile, day and device) and backups add
  devices up instead of overwriting each other. `deviceID` itself never syncs.
- Book reader (EPUB/text) time isn't timed yet; its chapters count.

## Profiles and guests

Everything is in the profile's own `ProfileData`, so each Apple TV user (and
each in-app profile) has their own Collection. A guest session's state is
never saved, so guests leave no history or stats behind.

## History rules

- Removing a series from History hides it there only (`hiddenFromHistory`
  keeps when). Reading it again afterwards brings it back. Progress, read state
  and the server are never touched.
- Clear History & Stats (Settings) empties the reading log and sets
  `historyClearedAt`; History then shows only series read after it.
- Removing a server drops its History hides; time already read stays in the
  stats.
