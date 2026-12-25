# Collection: the reader's own things in one place

The Collection tab holds everything that belongs to the reader rather than to
a server: **Favorites**, **Updates** (not for guests), **Lists**, **Bookmarks**, **Word List** (iPhone and iPad), **History**, then **Downloads** on
iPhone and iPad (not for guests, docs/DOWNLOADS.md) or **Stats** on Apple TV, as sections
of one screen: tabs across the top on Apple TV (`SectionTabBar`, the reader
menu's tabs), segments in the bar on iPad, the bar's section button on
iPhone. On iPhone and iPad Stats is a page of its own (John, 2026-12-20),
from the section menu on iPhone and the Stats button in the bar on iPad. It
replaces the separate Favorites and Bookmarks tabs on Apple TV, and the
Favorites tab (with its Bookmarks button) on iPhone and iPad.

Status: the reading log (below) is recorded since #151; the tab with its
Favorites and Bookmarks sections came next, then History, Stats and
Settings > History and Stats > Clear History & Stats.

## Layout

- One tab named Collection: Apple TV Home, Library, Collection, Search,
  Settings; iPhone and iPad Home, Library, Collection, Settings, Search.
- Apple TV: section tabs (`SectionTabBar`) at the top of the content, their
  track on the screen margin line that the posters and row cards below start on.
- iPhone and compact iPad windows (John, 2026-12-21: the row of pills ran off
  the screen): a section button at the trailing end of the bar
  (`CollectionSectionMenu`), the open section's icon and name with an arrow
  down. It opens the system menu: every section with its icon and a check on
  the open one, then Stats after a line (not with Show Stats off). On
  Favorites, where Sort is left of it, the button shows its icon and name
  from 430 pt, its name from 390 pt and its icon on narrower iPhones (SE,
  mini); without the room the bar would fold the button into a "…" menu.
  The title and the button stay at the default text size at most. Under the bar a row of dots
  (`CollectionPageDots`), one per section, marks the open one.
- Favorites sorts from an icon in the bar on iPhone and iPad (left of the section button or Stats, only on Favorites) and from a row under the pills on Apple TV (Sort, the order button, Shuffle; `FavoritesSortControl`, docs/DESIGN_GUIDE.md "Sort menus"); Random keeps its order until the next shuffle, as on a list's page (the seed syncs with the sort, so the profile's other devices show the same new order); Bookmarks its grouped row cards
  (iPhone/iPad: grouped background while Bookmarks is open).
- iPhone and iPad: the sections are pages side by side. A swipe left or
  right on the content follows the finger to the next or previous section,
  and the open section switches as the page passes halfway; picking a section
  turns the pages too. On iPhone the names in the section button and the dots
  slide with the finger (`CollectionPagerPosition`, the pager's offset; with
  Reduce Motion the name just changes at halfway); each page scrolls on its own, on its own
  background. No row or poster in a section reacts to a sideways drag, so
  the swipe takes nothing away, except on Downloads: its rows swipe to
  delete, so that page doesn't swipe and the section button (iPad: the
  segments) leaves it. A rotation (or
  a launch in landscape) keeps the open section's page in view. Apple TV
  keeps one page and the tabs.
- Tapping Collection's tab again (iPhone tab bar, iPad menu) goes back to
  Favorites from any section.
- iPad: the bar's button is Stats (Panel stats glyph); it and the iPhone
  menu's Stats push the Stats page (`StatsPageView` with no `StatsPage`;
  hidden with Show Stats off). On Word List, Look Up a Photo is a floating
  56 pt violet button at the bottom trailing corner (`CameraButtonMetrics`):
  16 pt from the screen edge and 16 pt above the tab bar (or the On Deck
  bar) on iPhone; on iPad on the menu's trailing line, 16 pt above its
  Search circle. The Word List gets room at its end so its last row stops
  16 pt above the button, never under it.
- Favorites sort by Last Updated, newest first, until the profile picks
  another sort; Home's Favorites row follows the same sort.
- The open section is remembered per profile on this device (UserDefaults
  `mangareader.collection.section.<profile>`; not for a guest, not in UI
  tests). Tests open a section with `-uiTestingTab favorites|lists|bookmarks`.

## New chapters of favorites

`Favorite.updates` (`FavoriteUpdates`, MangaCore) holds each favorite's new
chapters, worked out from its chapter list every time that loads
(`AppState.updateFavorite(from:)`), so it needs no extra requests.
`AppState.favoriteUpdates(profile:)` lists the favorites that have some,
the newest arrival first; `AppModel.newChapters` applies the content levels.

- **New** means it arrived on the server after the series was favorited,
  in the last 30 days, and isn't read. The arrival date is
  `Chapter.addedAt` (Suwayomi `fetchedAt`; Kavita, Komga and Stump created date);
  OPDS, Calibre and folders use the file's date, so an old file added today
  doesn't count.
- Two teams' releases of one chapter count once, and a series set to one
  release counts only that release (docs/RELEASE_GROUPS.md).
- When every chapter is newer than the last start date, the server rebuilt
  its library: nothing is new, and counting starts again from there.
- Reading or marking a chapter read takes it out at once.
- `FavoriteUpdates.arrivals` keeps when each chapter arrived over the last
  8 weeks, read or not, for New Chapters in Favorites on Stats.
- UI tests: `-demoServers -demoFavorites -demoUpdates` gives the four demo
  favorites 2, 3, 1 and 2 new chapters; with `-demoLongSeries 12
  -demoUpcoming` they get one a week.

**Likely next** (`ReleaseRhythm`, saved as `Favorite.rhythm` at each refresh)
is how often a favorite gets a chapter: the median gap between its last nine
release days, from five on, when it is 3 to 45 days and three gaps in four
are within a quarter of it (or a day and a half). A chapter's day is the
earlier of its upload and arrival dates, and two teams' releases of it count
once. Finished, paused and cancelled series have none. It is a guess, so no
notification uses it.

**Collection > Updates** (`UpdatesSection`, all platforms) shows them, one
row per series, under Today, Yesterday, Last 7 Days and Earlier, then Likely
Next (also under "You're up to date"):

- A row has the cover, the title, "2 new · Ch. 74–75", then one line: what
  its downloads need or do, "Next for you: Ch. 12" for someone further
  behind, or when the newest chapter arrived. It leaves when its new chapters
  are read.
- Picking a row opens the chapter Continue opens. Holding it is the shared
  series menu, whose Mark New Chapters as Read leaves older chapters unread.
- Likely Next has up to ten favorites, the soonest first: the day the next
  chapter is likely ("Today" while it is late) and "About every 7 days". One
  that missed a whole turn leaves. Picking a row opens the series.
- iPhone and iPad: one download mark at the end of the row stands for all its
  new chapters (`DownloadRowState.combined`): download, stop, retry, or a
  check once all are on the device. Pulling down checks the servers again.
- The line on top counts chapters and series and says when favorites were
  last checked and which server can't be reached. Its "…" (iPhone and iPad)
  has Download All New, Mark All as Read (Undo) and Check Now. Apple TV has
  the text only.
- Home's At a Glance line starts with a chip, "9 new chapters in 6 series",
  that opens Updates. It is there only while something is new, and never
  counts a series Home hides.

## Notifications

iPhone and iPad, Settings > Notifications (`NotificationSettingsPage`), off
at first. New chapters of favorites as one notification per series (**As They
Arrive**), or grouped (**At Set Times**: days and up to four times; **Every
Few Hours**: every 2, 3, 4 or 6 hours between two times on the days picked).
Nothing new, nothing sent. Settings and what was announced stay on the
device (UserDefaults), like iOS's own permission.

- `ChapterNotificationLedger` (MangaCore) decides what goes out. It keeps
  when this device first saw each new chapter: one found after a
  notification went out is in the next one, whatever its date on the
  server. The first check only records, so turning it on announces nothing
  old.
- iOS decides when a closed app may check (`NewChaptersRefresh`, asked for
  about hourly), so nothing is made at the set time. Every check replaces the
  one waiting notification, and iOS delivers it on time. Leaving the app
  does the same, so chapters read meanwhile drop out.
- Only Visible series are named or counted. A server that can't be asked
  which series it hides or blurs holds back only its own chapters, until it
  answers. A profile that opens with the
  PIN gets counts without names.
- Held, a notification lists every series in it (up to 20) with its cover
  and new chapters, and offers Download All New, which queues them without
  opening the app. The notification extension (App/Notification-iOS) draws
  it from what the notification carries (`ChapterNotificationList`, small
  covers as attachments), because the two share no storage.
- A tap opens the series, or Updates when there are several. With the app
  open, As They Arrive sends nothing: the chapters show in the app.
- Removing a server also removes the waiting notifications that may name its
  series, whichever profile they are for. The next check, or leaving the app,
  makes them again without it.
- UI tests never ask for permission or send anything, except with
  `-uiTestingNotify`: what is new then comes after 8 seconds.

### Daily goal reminder

iPhone and iPad, Settings > Reading Goals, under a daily goal
(`GoalReminderSection`), off at first: one notification at the time picked,
only on days the goal isn't reached. `AppState.goalReminders` makes the next
three and `GoalNotifier` hands them to iOS each time the app leaves the
screen, so it stops after three days without the app. None while Show Stats is
off, Pause Stats is on or the `statsGoals` gate is closed. The time is kept per
profile on the device; the active profile's reminders replace the last one's.
It names no series. A tap opens Home, and with the app open it doesn't show.

## Where the data lives

The Collection tab didn't move or reformat anything: favorites
(`ProfileData.favorites`) and bookmarks (`ProfileData.bookmarks`) stay where
they were. Favorites never go to a Kavita or Suwayomi server; bookmarks also
sync to Kavita (pages) and Suwayomi (chapters). With iCloud on, favorites,
bookmarks (notes included), the reading log and History's hides and clear
date all sync between the profile's devices (docs/ICLOUD.md); until then,
Wi-Fi backup and restore carry the same records.

| Section | Built from | New saved data |
| --- | --- | --- |
| Favorites | `ProfileData.favorites` | none |
| Lists | `ProfileData.readingLists` (MangaCore `ReadingLists`) | lists, their series and sorts (#282) |
| Bookmarks | `ProfileData.bookmarks`, `ProfileData.bookHighlights` (book highlights, after the series' bookmarks; a row opens the book on its words, the menu offers Copy and Remove) | none |
| Word List (iPhone, iPad) | `WordList` files, one per profile (docs/WORD_LIST.md) | `Application Support/WordList/<profile>.json` |
| History | `ProfileData.progress` (each series' position and `updatedAt`) | `activity.hiddenFromHistory`, `activity.historyClearedAt` |
| Stats | progress (chapters read, series read and caught up), favorites, bookmarks | `activity.days` (the reading log), `activity.sessions` and `activity.seriesKeys` (the sittings); `AppState.seriesFacets` (genres and tags of series read) |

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
- The book reader (EPUB and text) is timed the same way, a
  screen of the book counting as a page (`BookReaderSession.noteScreenShown`):
  every change of screen, a jump or Read Aloud moving the page included.
  The screen's text is counted too (`BookText`): words, or characters in
  Japanese and Chinese, without furigana. It counts once the screen is left,
  unless it went by faster than 1,200 words or 2,400 characters a minute
  (leafing through). A screen with a lot of text may count for longer than
  `idleLimit`: as long as 60 words or 100 characters a minute take, so a slow
  reader's speed comes out right. It's kept on the sitting only (`ReadingSession.text`).

### Sittings: what was read, and when

The day log has no series in it, so next to it the log keeps **sittings**
(`ReadingSession`): one stretch of reading one series. They are what per-series
stats are built from. The Stats calendar's day page lists them by series.

- `AppState.recordReading(_:series:…)` adds the same reading to the day and to
  a sitting. Reading the same series again within `sessionGap` (10 minutes)
  extends the last sitting; anything else starts a new one. Reading recorded
  without a series only counts toward the day.
- A chapter is logged each time it is finished in a new visit to the reader
  (`ReadingVisit`: the reader opened until it closes), rereads included, and
  once a visit. So the log's chapter counts (goals, days, recaps, the CSV)
  grow with rereads, while the Chapters Read tile counts each chapter once,
  because it comes from read state.
- Saved compactly, because the whole `AppState` sits in UserDefaults (about
  1 MB on Apple TV): `seriesKeys` lists each series once and never reorders,
  and a sitting is a short list, `[series index, start minute, end minute,
  seconds, pages, chapters]`, under `sessions[day][deviceID]`. A year of heavy
  reading stays under 120 KB (`testAHeavyYearStaysSmall`).
- **Finished years are saved compressed.** Every year before the newest one
  in the log is saved as one LZFSE-compressed block (base64) under
  `activity.archive["2025"]`, holding that year's `days` and `sessions`;
  the newest year stays plain. Loading unpacks them back, so History, Stats,
  merging and sync see the whole log, and nothing is dropped or rolled up.
  A heavy year goes from about 108 KB to about 22 KB, so three such years
  save in about 150 KB instead of 320 KB
  (`testFinishedYearsSaveCompressedAndKeepEverything`). The same log saves
  the same bytes. A block that doesn't unpack costs only its own year.
  **Writing is off for now** (`ReadingActivity.writesArchive`): a build
  from before this reads no `archive`, and its sync would delete the packed
  years on every device. Builds read `archive` already; writing is turned
  on in its own change once every device runs one of them, with a
  saved-data fixture holding an archived year.
- A sitting stays inside its local day; one that runs past midnight continues
  as a new sitting on the next day.
- **Content levels.** Totals count everything. Anything that *names* a series
  goes through `AppState.nameableSeries`, the same rule as History (the
  profile's servers and libraries, then `ContentVisibility` up to Blurred,
  whose covers show blurred; it fails closed until a server's hidden list
  loads). `readingBreakdown` and
  `daySessions` return the rest as an unnamed remainder: a Hidden or locked
  series adds to the time and is named nowhere. New stats must use these two
  and never read `sessions` directly.
- A sitting this build can't read is dropped on load. One that points past
  the end of `seriesKeys` (the list was lost) keeps its time as a forgotten
  series.
- Removing a server blanks its entries in `seriesKeys`: the time stays, the
  series is forgotten. Clear History & Stats with Reading Time picked
  removes sittings with the days they are in.
- Sync and backups: `readingSessions` records, one per profile, day and
  device, like `readingDay`. A record names series by their keys, not by
  index, so each device keeps its own `seriesKeys`.

## Profiles and guests

Everything is in the profile's own `ProfileData`, so each Apple TV user (and
each in-app profile) has their own Collection. A guest session's state is
never saved, so guests leave no history or stats behind.

## History rules

- Removing a series from History hides it there only (`hiddenFromHistory`
  keeps when). Reading it again afterwards brings it back. Progress, read state
  and the server are never touched.
- Clear History & Stats (Settings > History and Stats, `ClearHistoryView`)
  is a page with choices (`ClearChoices`, `AppState.clearHistoryAndStats`).
  It opens each time with Time Range on All Time, History List on and
  Reading Time off; Clear asks first and goes back to Settings.
  - Time Range: Last Hour, Today, Last 7 Days, Last 30 Days, All Time. The
    day ranges start at local midnight and count today.
  - History List: over All Time it sets `historyClearedAt`, so History
    shows only series read after it; over a shorter range each series read
    since the range began gets a `hiddenFromHistory` date, like Remove from
    History, and comes back when read again.
  - Reading Time: over All Time it empties the reading log and the
    sittings; over a day range it drops those days; over Last Hour it
    drops the sittings that began in the hour, cuts one that was under
    way back to its share from before the hour (time, pages and chapters
    in proportion), and takes what went off the days. Chapters counted
    with no sitting (books) stay in that case.
  - Progress, read chapters, favorites and bookmarks are never touched,
    so Chapters Read, Series Read and Up to Date keep their counts.
  - Tests: `HistoryClearTests`, `BookmarksUITests.testClearHistoryAsksFirst`
    (Apple TV), `LargeScreenLayoutUITests.testClearHistoryKeepsReadingTimeByDefault`
    (iPhone, iPad).
- Removing a server drops its History hides; time already read stays in the
  stats.

## History and Stats screens

- History: rows with a small cover, title, chapters read (and the server
  when there are several), and when: the time for today and yesterday, the
  weekday within the week, the date before. Grouped under Today, Yesterday,
  Last 7 Days and Earlier. The search box over them finds a series by title,
  author or server name (`HistoryEntry.matches`).
  A Home-style list: Blurred and Hidden series stay
  out, like Continue Reading.
- Stats, from the top (`StatsSection`): Today and Streak, the goal cards, the
  range tabs and the range's tiles, Hide Titles (Apple TV; on iPhone and
  iPad Share and Hide Titles are in the page's ⋯ menu), the range's days
  (calendar and bars), Most Read, Year in Review and Monthly Recap, More
  Stats, then the footnote (Hidden Stats sits above it only while the
  Achievements gate is closed).
  - More Stats (`StatsPage`, `StatsPageView`): one row each for Reading
    Patterns (only while its gate is open), What You Read, Goals (only
    while `statsGoals` is open), Achievements
    (only while `statsAchievements` is open, with the steps earned),
    Words (iPhone and iPad, only while `statsWords` is open and a word
    was looked up or saved, with the number saved) and
    Totals (with the chapters read), on the page's leading line; a row opens its
    page. Reading Patterns, What You Read and Words have their own range tabs,
    which start on the range picked last and change it for Stats too;
    Totals and Achievements have no range.
  - Goals (`StatsGoalCharts`, `AppState.yearlyGoalPath`,
    `dailyGoalWeeks`): the goal cards again, then Chapters This Year, a
    line of the chapters finished so far this calendar year against a
    dashed even pace from nothing on the first day to the goal on the
    last, then how many days of each of the last eight calendar weeks
    reached the daily goal (bars out of 7). Each chart shows only with its
    goal; with none, one line says so. A Set Goals / Change Goals row
    pushes Reading Goals (the same page as in Settings). Plain: the charts
    take no focus on Apple TV; the row does.
  - Words (`SavedWords.swift`): tiles over a bar per day (per month for
    Year, and for All past two months), first for the words looked up in
    the range, then for the words and phrases saved to the Word List, each
    with its best day. A lookup counts when Recently Looked Up takes the
    word (WORD_LIST.md), the same word again counts again, and the counts
    start with the first version that keeps them; none is counted while
    Pause Stats is on or in a Not Tracked library. A saved entry counts
    once, on the day it was first saved, and only while it is still in the
    list. Sent to Anki counts the entries last sent in the range. Under the lookups, bars by JLPT level (`WordList.jlptLevels`),
    counted with each lookup of a Japanese word that has one: "Estimated",
    because the levels come from word lists the JLPT didn't publish. Hidden
    when no word in the range has a level. Then Most Looked Up and Most
    Looked Up Kanji (`WordList.mostLookedUp`): the five words and the five
    kanji that came up most in the range, more than once, counted by the
    word as it is written; each hidden when nothing came up twice. Last,
    the same tiles and bars for the pages read in series whose server says
    they are in Japanese (`AppState.japanesePages`), only series the profile
    can see by name; hidden when the range has none.
  - Achievements (`StatsAchievements`, `ReadingActivity.achievements`): a
    card per ladder, worked out from the whole log each time (nothing is
    saved): Time Read (1, 10, 50, 100, 500 h), Chapters Finished (10, 100,
    500, 1,000), Pages Read (1,000, 10,000, 100,000), all from the day
    totals, so they count every series like Stats' own totals; Days in a
    Row (7, 30, 100, the longest run); Series Finished (1, 10, 50, from
    `seriesStates`, so only series the profile can see by name, and with
    no dates, as read state keeps none). A card shows the number, a bar
    toward the next step and each step reached with the day the running
    total first reached it. After the ladders, Firsts (`AppState.firsts`)
    lists the first day the log has each format and each language (the
    languages What You Read knows), newest first, only from series the
    profile can see by name; no card without any. Under the cards, the hidden stats reached, as
    Secret. On Apple TV each card and Secret tile takes focus and lifts
    a little (`TVFocusLift`), because the page scrolls only by focus.
  - Tiles for now: Today, Streak (from the log, with this week as dots
    under it, `WeekDots`) on Stats; Chapters Read,
    Series Read, Up to Date (from read state, so complete from the start),
    Favorites and Bookmarks on More Stats > Totals. The footnote at the
    end of Stats says since when time is counted and, only while progress
    has waited over ten minutes for a server the profile syncs to, in how
    many chapters and for which server (`AppState.unsentProgressLine`).
  - Range tabs (`SectionTabBar`): Week, Month (the default), Year, All.
    The range picked last opens again next time, on this device only
    (UserDefaults `mangareader.statsRange`; UI tests always start on Month).
  - Hide Titles / Show Titles (`StatsSection.hidesTitles`), a button under
    the range's tiles on Apple TV, in the Stats page's ⋯ menu on iPhone and iPad: Most Read and the
    day pages keep their rows and numbers but show no cover and "Title
    hidden" instead of the title, for a screen other people can see. Kept
    per device (UserDefaults `mangareader.statsHidesTitles`); UI tests start
    with it off.
    Week, Month and Year are calendar periods: a week from the region's
    first weekday, a month, a year; the current one runs to today ("Dec 1 –
    21, so far"). All starts at the first logged day. Everything below,
    the share card and the More Stats pages follow the range and period
    (`ReadingRange`, `AppState.readingSummary(at:)`); Today, Streak and the
    goals stay on today.
  - The period bar under the range tabs (`StatsPeriodBar`; not on All):
    ‹ title › steps one week, month or year; › stops at the current
    period, ‹ at the first period with reading. Off the current period the
    line under the title is a This Week / This Month / This Year button.
    Changing the range tab keeps the date: a past December, then Year,
    shows that year. The period is kept while the app runs (More Stats
    pages and the way back show the same one), not across launches.
    iPhone and iPad: a tap on a month's title opens the year's months four
    across (`StatsMonthGrid`), with an orange dot under each month read,
    the month on screen filled, ‹ › for the year, and This Month; months
    before the first reading or after this one can't be picked. Apple TV:
    one capsule (`stats.period`) between the range tabs and the tiles;
    Left and Right step it while it has focus, Select comes back to the
    current period, and the text beside it says how far the current one
    has run.
  - The range's tiles: Time Read, Pages Read, Days Read ("12 of 30"), and Best
    Day (with its date); the share card adds the range's longest streak. Pages Read
    counts a screen of an EPUB or text book as a page, so a book's count
    changes with its text size.
  - Minutes read per day (Swift Charts); per month for Year, and for All
    once the log is longer than two months. A range with nothing read has
    one line in place of its days.
  - Most Read: up to five series read longest in the range, most time
    first, with cover, pages and time; a row opens the series. Only series
    the profile can see by name (`AppState.readingBreakdown`); with none
    there is no section.
  - Genres and Tags (`StatsFacets`, on More Stats > What You Read): up to five of each, most time first,
    each with its time and a bar against the longest; side by side on
    Apple TV and iPad, Genres over Tags on iPhone. A series counts in full
    toward each of its names, which the line under the lists says. What is
    a genre and what is a tag follows `GenreVocabulary`. The names come
    from `AppState.seriesFacets`: a series' genres and tags as its server
    listed them, kept (at most 24) whenever its detail loads and someone
    has read it, on this device only (not synced, not in the sittings).
    For series read before that, opening Stats asks their servers, the
    most read first, at most 20 a visit and each series once per launch
    (`AppModel.fillReadingFacets`). The tally (`AppState.readingFacets`)
    adds up only series the profile can see by name, so a Hidden or
    locked series adds to no genre or tag. Plain rows: they take no
    focus on Apple TV.
  - Reading goals (`StatsGoals`, `ReadingGoals`): under the first tiles,
    today's minutes against the daily goal as an orange ring
    (`ProgressRing`) that gets the 。 dot in the middle once the goal is
    met, and this calendar
    year's chapters against the yearly goal as a bar with a mark where an
    even pace would be today and how many chapters a week reach it. Each
    card shows only when its goal is set in Settings > History and Stats >
    Reading Goals (`ReadingGoalsView`); all are Off until the profile
    picks one. The goals are saved per profile (`ProfileData.goals`) and
    stay on the device they were set on. Drawn only when the `statsGoals`
    gate is open, which it is in every build. Plain: nothing takes focus
    on Apple TV.
  - Daily Japanese, on the same page (Off, or 5 to 200 pages,
    `ReadingGoals.japanesePages`): a second ring, today's pages in series
    their server says are in Japanese, counted as Japanese Pages on Words is
    (`AppState.japanesePages`). A series without a language on its server
    doesn't count. The reminder, At a Glance and the widget stay on minutes.
  - Rest Days, on the same page (Off, 1 or 2 a week, `ReadingGoals.restDays`):
    that many days without reading in a calendar week don't end a streak.
    They don't count either: a streak is always days read. Streak and Longest
    Streak follow it everywhere; the Achievements ladder Days in a Row
    doesn't, so a change here never takes a step away.
  - Show Stats and Pause Stats (`StatsPreferences`, Settings > History
    and Stats, saved per profile in `ProfileData.stats`, on the device they
    were set on): with Show Stats off, Collection has no Stats section
    (iPhone: no Stats in the section menu; iPad: no Stats button) and a profile that was on it lands on Favorites; nothing is deleted and
    reading is still logged. While Pause Stats is on,
    `AppState.recordReading` adds nothing to the reading log (no time,
    pages, sittings or chapters per day), so those days count as not read
    in streaks and goals; progress is saved as always, History still
    lists what was read, and Stats' footnote says it is paused. On iPhone
    and iPad the section is on Settings > History and Privacy.
  - Hide Activity, a switch in the series page's "…" menu, off until
    turned on (`StatsPreferences.activityHiddenSeries`): Not Tracked
    (docs/ARCHITECTURE.md) for one series. Turning it on asks first, in a
    popup that says what stops. While it's on, reading the series isn't
    logged, marked read or sent to the server, only its page is kept on
    the device (what already waited for the server still goes); it is out of History, Continue Reading, Pick Up Again, Up
    to Date and the Top Shelf; what was read before doesn't count in
    Stats, streaks, goals, achievements, At a Glance, the widget or the
    exported reading log either (`AppState.statsActivity`); and its
    Tracking item goes and nothing more is sent to a tracker
    (docs/TRACKERS.md). Turning it off brings back what was read before
    it, not what was read meanwhile. Reading from before sittings were kept names no series and stays in the day
    totals. Removing its server takes the series' reading out of the log
    for good. Not offered to a guest or in a Not Tracked library.
  - Tiles (`StatTile`): the label on top, the number under it, so a
    longer translated label still reads first. No info mark or note.
  - Share (iPhone and iPad; `StatsShareCard`, `statsShareSheet`): the
    Stats page's ⋯ menu item makes a picture of the open range (its
    days, Time Read, and the range's other tiles) with the ato。 mark and
    opens the system share sheet. Numbers only: no series, covers or
    servers are on it. No item while the range has no reading. Drawn
    only when the `statsShareCard` gate is open, which it is in every
    build. UI tests pass `-statsShareCardPreview` to show the card on
    screen in place of the share sheet.
  - Year in Review (`StatsYearView`, `AppState.yearInReview`): in
    December (the running year) and January (the year just ended), a
    "2026 in Review" button on its own line under Share and Hide Titles,
    when that year has reading. It opens a page with the year's Time
    Read, Chapters Read, Pages Read, Days Read, Longest Streak, Busiest
    Month and Series Read, then Most Read (top five, only series the
    profile can see by name; Hide Titles applies). While the year runs,
    it ends today. On iPhone and iPad its Share makes the same numbers-only
    picture as the range's Share, headed "2026 in Review". Behind the
    `statsYearInReview` gate, open in every build. UI tests see the button
    only with `-yearInReview`, for the running year. Derived from the
    log; nothing extra is saved.
  - Monthly Recap (`StatsYearView`, `YearInReview.recapMonth`): in the
    first seven days of a month, a "November Recap" button for the month
    just ended, above "2026 in Review", when that month has reading. It
    opens the same page as Year in Review for that month, with Best Day
    (its time and date) in place of Busiest Month. Behind the
    `statsMonthlyRecap` gate, open in every build. UI tests see it only
    with `-monthlyRecap`, for the running month.
  - Export Reading Log (iPhone and iPad, the same section;
    `CSVExportRow`, `AppState.readingLogCSV`): saves a CSV file
    through the system's export sheet, one line per sitting, oldest
    first: `Date,Start,End,Minutes,Pages,Chapters,Series,Server`. Only
    sittings of series the profile can see by name are written
    (`nameableSeries`), so a Hidden or locked series leaves no line at
    all. Days kept only as totals have none. A title that starts with
    `=`, `+`, `-` or `@` gets an apostrophe first, so a spreadsheet reads
    it as text.
  - Export Finished Books (iPhone and iPad, the same section;
    `AppState.finishedBooksCSV`): a CSV file in the Goodreads export's
    columns, which StoryGraph imports. One line per finished EPUB, PDF or
    text book the profile can see by name, last read first, with its
    author ("Unknown" without one), stars (0 without) and the day it was
    last read. Only a book alone in its series: the app keeps the series'
    title, not its volumes'. No manga or comics. A Kavita book gets its
    author and volume count when its series next loads.
  - Hidden Stats (`HiddenStat`, `AppState.hiddenStats`): Secret on the
    Achievements page (under More Stats on Stats while that gate is closed), up to ten tiles, each absent (no tile,
    lock or hint) until the whole reading log reaches its milestone,
    whatever range is open, and no section at all until the first one:
    Night Owl (5 hours in sittings begun from 10 PM to 5 AM), Early Bird (3 hours in sittings begun from
    5 to 7 AM), Marathon (one sitting of 2 hours), Binge Day (20
    chapters in one day), Webtoon Distance (1 km scrolled in the vertical
    reader), Comeback (reading again after a break of 60 days), Polyglot
    (an hour or more in each of 3 languages, as the servers give them),
    on iPhone and iPad Kanji Hunter (100 different kanji in the words on
    the Word List, `WordList.kanjiSaved`; it follows the list, not the log),
    Time Traveler (a chapter finished of a series that came out 50 years
    before or more, by the year Kavita or Komga gives, `seriesReleases`)
    and, on Apple TV only, Couch Time (10 hours read
    on this Apple TV, from the sittings it logged itself). Reached, a tile shows its number: the time, the
    longest sitting, the most chapters in a day, the distance, the longest
    break in days, the languages, the kanji, the age of the oldest series. The
    distance is the strip's movement on screen (a point counts as about
    0.17 mm on iPhone and iPad, 0.6 mm on Apple TV; jumps and relayouts
    don't count), kept on each sitting (`ReadingSession.metres`, saved as
    a 7th element in centimetres that older builds ignore). Nothing else is saved:
    the tiles follow the log, so clearing reading time takes them away
    again.
    Only sittings of series the profile can see by name count
    (`nameableSeries`), so a tile never appears from a Hidden or locked
    series. A tile goes away again if the series that brought it is later
    hidden or locked. Reading logged before sittings were kept (day
    totals only) counts toward none. Comeback is the exception to both: it
    measures the gap between any two days read, so reading a Hidden series
    isn't taken for a break. Drawn only when the `statsHidden` gate is open, which it is
    in every build. Plain: nothing takes focus on Apple TV.
  - Reading Patterns (`StatsPatterns`, `ReadingActivity.patterns`, its
    own page behind More Stats): the range's time by day of the week (from the day totals, in the
    calendar's week order) and by part of the day (Morning from 5,
    Afternoon from 12, Evening from 17, Night from 22; a sitting counts
    where it began), as bars against the longest; side by side on Apple TV
    and iPad, one over the other on iPhone. Under them Weekday by Hour
    (`StatsHourGrid`, `ReadingPatterns.hours`): a row per weekday, a cell
    per hour, shaded in the calendar's steps against the busiest hour, a
    sitting's time spread over the hours it spanned. Above them are tiles for the
    sittings: how many, the average, the longest with its date, and pages
    a minute, and under those Books, when a book was read in the range:
    words read and words a minute (characters in Japanese and Chinese), the
    speed over the sittings that have any. It names no series, so it counts
    all of the range's reading.
    Drawn only when the `statsPatterns` gate (`GatedFeature`) is open,
    which it is in every build. On Apple TV the tiles, the lists and the grid
    take focus (`TVFocusLift`), so Down from the range tabs scrolls them
    into view.
  - What You Read (`StatsSplits`, `AppState.readingSplits` and
    `seriesStates`, its own page behind More Stats): Reading, Paused (not
    read for 90 days) and Finished (every chapter read, so a caught-up
    series that still publishes counts until a new chapter arrives) tiles
    at the end under All Your Series, as they don't follow the range, each only when it counts a series and each opening its
    series last read first (`StatsStateView`, `AppState.seriesByState`;
    they take focus on Apple TV), and under them Finished by Library
    (`AppState.finishedByLibrary`): "3 of 84" for each library or category
    with a finished series, the largest part first, out of the series counts
    the Library keeps (`AppModel.libraryStats`, loaded again when the page
    opens; not for OPDS), then Your Ratings (`AppState.ratingSpread`): how
    many series got each number of stars, five first, once one has any,
    with the same series left out as in the next card. Stars are given
    under Rate in the series page's "…" menu (`SeriesRating`,
    `ProfileData.ratings`, one a series, in backups and iCloud sync; not
    for a guest). Then New Chapters in Favorites
    (`AppState.newChaptersByWeek`): how many chapters arrived in each of the
    last 8 calendar weeks, this one first, back to the first week with any,
    counted from the day each series was favorited, read or not, without
    series the profile can't see, Not Tracked ones and those with Hide
    Activity on; Reading and Paused show how much of each
    series is read as a bar and a percentage (`HistoryEntry.readFraction`,
    the poster's share, or the profile's own read chapters when the saved
    listing is behind; none when the length isn't known) and have Last Read
    and % Read tabs for the order; Reading says over its list how many
    chapters are left (`HistoryEntry.chaptersLeft`; "At least" when a
    series' length isn't known) and how long they take at the usual pace
    of the last 12 whole weeks, and at the fastest and slowest four weeks
    in a row among them (`BacklogPace`; from four weeks of reading log);
    under the range tabs,
    only while the range is this week, This Week vs
    Last Week (`AppState.weekOverWeek`): up to five series whose time
    changed most between this calendar week so far and the same days of
    last week (a change
    under a minute isn't listed), as Most Read rows with both weeks' time
    and the change; over Genres and Tags, Series Read, Time on Top 1
    (the part of the range's time that went to the series read longest,
    with more than one read) and Time on Top 3 (with more than three;
    `ReadingBreakdown.share(ofTop:)`); under Genres and Tags
    the range's time by format (with more than one read), paged or
    vertical (manga and comics, when both were read: a sitting that
    scrolled the vertical reader, `ReadingSession.metres`, counts as
    Vertical whole, the rest as Paged; it starts from 2026-12-20,
    `ReadingSession.metresSince`, the first day sittings kept metres, and
    earlier reading is in neither bar),
    by server (with more than one), by library or category (with more
    than one: Kavita libraries and Suwayomi categories, named from the
    server's list, `AppModel.libraryNames`, which Stats asks for once a
    session; a series in several categories counts in full for each, a
    library whose name hasn't loaded is in no bar, and with libraries from
    more than one server each bar ends with its server's name), by
    language (with more than one: the
    language the series' server gives, Kavita and Komga, kept from its
    series page in `AppState.seriesLanguages` on this device, so it fills
    in as series pages open; a series whose language isn't known is in no
    bar), by publication status and by decade of release (each with more
    than one; kept the same way in `AppState.seriesReleases`; the year
    comes from Kavita and Komga) and by author (five at most; a series counts in full for each of
    its authors), as bars against the longest.
    Built from the series the profile can be shown by name, so a Hidden or
    locked series is in no bar, and neither is a removed server's reading.
    Drawn only when the `statsBreakdowns` gate is open, which it is in
    every build. On Apple TV each list takes focus (`TVFocusLift`), so the
    page scrolls to it.
  - The calendar (`StatsCalendar`, `ReadingCalendar`), for Week (one row)
    and Month (calendar weeks) only: Year and All have just the bars, and
    an earlier month is a step back away. On Apple TV and iPad it leads and
    the bars stand beside it; on iPhone Week has it over the bars and Month
    has it alone. A day with reading is shaded in four steps, the strongest
    from the time the longest quarter of the days start at
    (`ReadingCalendar.fullShade`), so one very long day doesn't fade the
    others, and is a button; a day without reading is a plain number and
    takes no focus on Apple TV. The calendar and the bars always cover the
    whole week, month or year (`ReadingRangeSummary.wholePeriod`): days to
    come are fainter numbers and empty bars. Each week is its own focus area there, so
    Down reaches a next week that has no day straight below.
  - A day opens `StatsDayView`: the day's time, pages and chapters
    finished, then each series read that day with its cover, time, pages
    and when it was first opened, in that order; a row opens the series.
    Only series the profile can see by name are listed
    (`AppState.dayReading`, History's rule); the totals count everything.
  - Each part below the chart asks `StatsPart.isOpen` before it draws.
  - `BookmarksUITests.testStatsRangeAndDayOpen` (Apple TV) and
    `LargeScreenLayoutUITests.testStatsCalendarOpensADay` and
    `testStatsAllInDark` (iPhone, iPad).
- Up to Date counts the same series as Finished in What You Read
  (`AppState.seriesStates`).

### Reading Today widget

iPhone and iPad: Reading Today, a small widget (`ReadingTodayWidget` in
App/Widgets-iOS) with today's minutes inside the 。 ring against the daily
goal, or on their own without a goal, and the streak from two days. Numbers
only: no series, no covers. A tap opens Stats (`atoreader://stats`). It comes
small for the Home Screen and StandBy, and for the Lock Screen as a circle
(the ring and the minutes), a rectangle ("18 of 30 min today" over the
streak) and a line over the clock.

- The app writes the numbers (`StatsWidgetSnapshot`) to the App Group when it
  leaves the screen, after the reading clock stops, and reloads the widget
  only when they changed (`AppModel.publishStatsWidget`). The snapshot also
  holds tomorrow and the days after until the streak is gone, so the widget turns over at midnight and
  drops a broken streak without the app.
- It shows the profile that was active last. During a guest session, or while
  Show Stats is off, it says "No reading to show". The ring needs
  `statsGoals`, as on Stats.
- It uses the Live Activity's midnight, ivory and ring in Light and Dark; a
  tinted Home Screen tints the ring, and the Lock Screen draws it all in
  its own colour.

## Bookmark notes and search

- `Bookmark.note` (MangaCore/Storage/Bookmarks.swift): the reader's own note,
  empty when there is none, at most `TextLimit.bookmarkNote` (500)
  characters. App-only: Kavita and Suwayomi only store the page or chapter,
  and `BookmarkSync.merge` keeps the local copy (note included). The note is
  part of the bookmark's iCloud record and backup entry.
- On iPhone and iPad, added or edited from the note button on each row
  (Collection > Bookmarks and the reader's Bookmarks tab) and the long-press
  menu. The editor is a sheet that applies as you type, and is kept for who
  typed it when the profile changes (`BookmarkNoteEditor`);
  no Save button.
- Apple TV shows notes read-only (`BookmarkNotes.canEdit` is false): no note
  button, editor or menu item, so Down from the search box lands on the
  bookmark itself. A row shows two lines of its note; the focused row shows
  the whole note, growing downward (`BookmarkNoteLine`).
- The search box above both lists filters with `Bookmark.matches`: every word
  must appear in the note, chapter name, series title or page label, ignoring
  case and accents.

## Lists

Lists are the profile's own playlists of series: Favorites is the whole
library of things you like, a list is a handful you want to find fast. Any
series from any server can be in any number of lists, and adding one never
makes it a favorite. Lists are app-only (nothing is written to a server) and
are named "Lists" so they aren't taken for a Kavita server's Reading Lists in
Library.

- **Collection > Lists** (`ListsSection`): New List above the rows; each row
  has a cover from the list (the first series that is neither Blurred nor
  Hidden), the name and the count, and pushes the list's page. Holding a row
  offers Rename, Duplicate and Delete List (which asks first).
- **A list's page** (`ListPage`). iPhone and iPad, laid out like a
  library: the name in the bar with Shuffle, Sort (a menu with the fields, the
  order button and Use Default) and More (Rename, Duplicate, Delete List and the
  rest) as icons (`ListBarActions`); under the bar the count (and a smart
  list's rules) with Read, the Home Continue card's play capsule
  (`ActionCapsule`), which is Start Reading. Apple TV: name, count and More,
  Start Reading, then the sort row (`ListSortControl`: Sort, order,
  Shuffle). Then the series as posters or rows. Shuffle switches the list to Random with a new seed; the order
  stays until the next Shuffle. A list uses the profile's default sort until
  it is given its own (Use Default goes back). Start Reading, above the sort
  row, opens the first series in the list's sort at the chapter its Continue
  button would (`PlayReaderView`, asking for the parental PIN first on a
  Blurred series), passing over finished series (every chapter read) unless
  the list says otherwise; when every series is finished it opens the first
  (`AppState.readingListStart`). A series counts as finished as its poster
  shows it, so reading done since the list saved its counts decides
  (`AppModel.listSeriesIsFinished`). Reading then moves through the list in
  the order Start Reading saw (`ListPlayQueue`): after a series' last
  chapter, the end card names the list's next series ("Next Series", with
  the same Skip or Include choice) and turning past it, or Select on Apple
  TV, opens that series at its Continue chapter (`ReaderUpNext`,
  `AppState.readingListNext`); the webtoon strip's footer offers it as a
  button. After the list's last series the card says "No more chapters".
  More > Start Reading picks Skip or Include Finished Series for one list,
  or Use Default.
- **Move to Next Series** (`ReadingList.moveOnAfter`, `ListMoveOn`): After
  Last Chapter (the default) or after 1, 2, 3, 4, 5, 10 or 20 chapters,
  counted from the chapter Start Reading opened the series at. At each such
  chapter's end the card names the next series as above and adds Keep
  Reading <next chapter> (Select on Apple TV), which stays in the series;
  the card offers the next series again after as many more chapters, and
  always after the last. The page timer stops there. The webtoon strip's
  break after such a chapter shows a Next Series button, and scrolling on
  keeps reading (`ReaderSession.movesOnToNextSeries(after:)`). More > Move
  to Next Series picks it for one list, or Use Default.
- A smart list's name carries the smart filter symbol (as on New Smart
  List) after it on its row and on its Apple TV page (`SmartListName`); on
  iPhone and iPad its page says "Smart List" with the symbol above the
  count.
- **Settings > Lists** (`ListsSettingsSection`, per profile): the default
  Sort and Order of lists that don't pick their own, and Start Reading Skips
  Finished Series (on unless turned off), and Move to Next Series (After
  Last Chapter unless changed). All sync (`readingListSort`,
  `readingListSkipsFinished`, `readingListMoveOnAfter`).
- **Also Add to Favorites?** Adding a series to a list never favorites it.
  When the series (or any picked one) isn't a favorite, an alert asks "Also
  Add to Favorites?" with Add to Favorites, Don't Ask Again and Not Now, on
  iPhone, iPad and Apple TV (`listFavoriteOffer`, one presenter on
  `RootView`; guests are never asked). Don't Ask Again turns off Settings >
  Lists > Ask to Add to Favorites, which turns it back on (per profile,
  synced as `readingListOffersFavorites`).
- **Moving series by hand**: while the list is in List Order, holding a
  poster on its page offers Move (Move to Top, Move Up, Move Down, Move to
  Bottom, as the page shows the list, so Up is toward the top in either
  direction). On iPhone and iPad, More > Reorder (`ListReorderPage`) lists
  the series to drag; a drag on a list in another sort switches it to List
  Order. Series the profile can't see keep their places
  (`ReadingListMove`, `ReadingListMoveTarget`).
- **Add to List** (`AddToListMenu`): in the series page's More menu and in
  the menu from holding any poster or series row, with a tick on the lists
  that hold the series and New List. That menu also has Favorite / Unfavorite
  and, on a list's page, Remove from List (`CollectionMenuItems`).
- **Smart lists** (`ReadingList.rules`, `SmartListRules`): a list with rules
  holds no series of its own. With Only Favorites on (the default) it shows
  the profile's Favorites that match, judged on the details saved with each favorite when its series page loads
  (`Favorite.facts`: authors, genres, tags, language, status, rating, age
  rating and chapter count, synced with the favorite; a favorite not loaded
  yet matches only rules its listing answers). The page shows
  the rules in one line under the count. Its sort menu has no List Order and
  calls the date added "Date Favorited"; it has no Move, Reorder or Remove from
  List, and Add to List doesn't offer it. A limit keeps the first series in
  the list's sort. Rules sync and back up with the list.
- **What rules ask** (`SmartListField`): Author, Genre, Tag, Language,
  Status, Age Rating, Rating, Unread Chapters, and the same things as
  Search's operators: Progress (percent read, as on the poster), Chapters,
  Last Read (by this profile, in the app), Last Updated (newest chapter),
  Date Added (to the server), Format (Browse's names) and Server (by name).
  Dates are In the Last or Not in the Last a number of days; a series with
  no known date is not in the last. A series with no known number passes
  neither At Least nor At Most. Genre and Tag rules look at a series' genres
  and tags alike, since some servers have only genres.
- **Smart lists from the whole library** (Only Favorites off,
  `SmartListRules.onlyFavorites`): the list holds every matching series in
  the libraries the profile uses, up to its limit after the sort.
  `SmartListLibrary` asks each server which series each rule names (through
  `LibraryFilter`, or by reading its listing; chapter counts it leaves out
  are fetched for 150 series a server each time) and combines the answers.
  A server that a Server rule leaves out isn't asked. Rating and Age
  Rating need a favorite's saved details, so they aren't offered. A server
  that can't answer a rule, doesn't answer, or can't list its library (OPDS)
  is left out and named on the list's page and the Rules page; a list keeps
  the series it last had from a server that doesn't answer. It has no Date
  Favorited sort: lists on that or List Order use Date Added. What matched is
  never part of the saved state: `SmartListStore` keeps one file per list in
  Caches, and the list's page and Collection > Lists ask again when it is
  over five minutes old, something was read, or the rules, sort, servers or
  content filter changed (the list's own page also asks again for an
  "About" count). A changed login, or a removed server or profile, forgets
  the list's file. Hidden series are neither listed nor counted.
- **Making and editing smart lists**: New Smart List (beside New List) asks
  for a name, then opens the rules page (`SmartListEditor`) over the new
  list's page; a smart list's More menu has Edit Rules. The rules page has
  Only Favorites, Limit (10 to 1,000; No Limit only for Favorites, and
  turning Only Favorites off starts at 100), Matches (how many series match,
  counted again after each change here and on a rule's page: "43 series",
  "100 of 312 series" when the limit cuts it, "About" when a server couldn't
  say for every series), Match (All Rules or Any Rule), a row per rule
  (field, comparison and value; hold or swipe to delete) and Add Rule (pick
  a field). A rule's page (`SmartRuleEditor`)
  picks its field and comparison, a number (percent for Progress, days for dates),
  or names from the value picker: every name the profile's favorites have,
  most used first with how many have it (with Only Favorites off, every name
  its servers list, A to Z, 200 at a time), narrowed by a search field
  (status, age rating, format and server are short lists without one); picked names stay
  at the top. Favorites with a Hidden genre or tag give the picker nothing
  (`AppState.smartListSuggestions`).
- **Save as Smart List** (`SaveSmartListPrompt`): on a genre or tag page's
  Filter menu (`SmartListRules.browsePage`), and over the results of a
  search with filters on iPhone and iPad (`SearchQuery.smartListRules`).
  Both start with Only Favorites off, except a search with `is:favorite`.
  Typed filters become rules: filters side by side are All Rules, `OR`
  between them is Any Rule, and `-` turns a rule round. Part of an author's
  or server's name becomes the whole names it matches; nobody, or
  more than 50 authors, can't be a rule. When that leaves no rule, or the
  authors don't load, a line under the button says so. Words, `title:`,
  `artist:`, `pages:`, `volumes:`, `list:`, `collection:`, `has:`, `no:` and
  `is:downloaded` can't be rules; the alert says when they are left out.
- Gated: `GatedFeature.smartLists`, unlocked in every build. With
  `-featureGate locked`, New Smart List and Edit Rules aren't shown; smart
  lists already made still open with their rules line and series. Plain
  lists aren't gated.
- Hidden series are never shown or counted; Blurred ones show blurred on the
  list's page and never stand as a list's cover.
- UI tests seed lists with `-demoLists` (after `-demoFavorites`).
