import XCTest
@testable import MangaCore

/// Upgrade safety for everything the app saves on the Apple TV: an app
/// update must never wipe servers, profiles, logins, settings, progress,
/// bookmarks or favorites.
///
/// `Fixtures/SavedData/` holds each saved format exactly as a past build
/// wrote it (fictional titles, generic hosts, fake keys). The tests decode
/// them with today's code and also check, field by field, that:
/// - a field missing from older data falls back to a default instead of
///   failing the whole profile or entry (`testEveryFieldMayBeMissing`),
/// - a value this build doesn't know (an enum case from a newer build, or
///   one that was removed) costs at most that setting, never an entry
///   (`testUnknownValuesDontLoseEntries`),
/// - the newest fixture covers every field the current code saves
///   (`testNewestFixtureCoversEveryField`), so a new field can't ship
///   without a snapshot of the shape before it.
///
/// When you add or change a saved field: copy the newest fixture to a new
/// file named for today, add your field to the copy (as the app would
/// write it), add the file to `SavedFormats.appStateFixtures`, and
/// classify the field in `SyncCoverageTests`. Never edit an existing
/// fixture: it is what users' Apple TVs hold. See docs/UPGRADE_SAFETY.md.
enum SavedFormats {
    /// `AppState` snapshots in files, oldest first. The older, smaller
    /// shapes are inline in `AppStateFixtures`.
    static let appStateFixtures = [
        "appstate-v1-2026-11-26",
        // Adds `showsProgressPercent` to browse (#55).
        "appstate-v1-2026-11-26-percent",
        // Adds `unreadChapters` to series summaries (#74).
        "appstate-v1-2026-11-26-unread-chapters",
        // Adds a server's `alternateURLs` (#34).
        "appstate-v1-2026-11-26-addresses",
        // Adds `welcomeCompleted` to profile data (first-run welcome, #43),
        // on top of every field above.
        "appstate-v1-2026-11-26-welcome",
        // Adds a profile's `contentFilter` and `requiresPINToOpen` (#19), on
        // top of every field above.
        "appstate-v1-2026-11-26-filters",
        // Adds `tapZones` to reader settings (iPhone/iPad touch reader), on
        // top of every field above.
        "appstate-v1-2026-11-27-tapzones",
        // Adds `orientationLock` to reader settings (touch reader).
        "appstate-v1-2026-11-27-orientation",
        // Adds a server's `onlyForProfileID` (a server for one profile
        // only) and a profile's `turnedOff` per-server setting.
        "appstate-v1-2026-11-28-scope",
        // Adds `showsDirectionCue` to reader settings (opening arrow).
        "appstate-v1-2026-11-29-direction-cue",
        // Adds Blurred genres and tags and the age limit's level to a
        // profile's `contentFilter` (Visible / Blurred / Hidden; Blurred
        // names are also in the Hidden lists, as the app writes them), and
        // the shared `contentRules` with library levels.
        "appstate-v1-2026-11-29-levels",
        // Adds a library's `display` (list or grid size, per library); the
        // old "compact" poster size reads as the list (2026-11-29). Built on
        // the levels fixture, so the newest covers both.
        "appstate-v1-2026-11-29-display",
        // A series set to the Automatic page layout (iPhone/iPad: one page
        // upright, two when wide), a new value of `layout`. Built on the
        // display fixture.
        "appstate-v1-2026-11-29-layout-automatic",
        // Adds `keepZoom` to reader settings (zoom kept across page turns). Built
        // on the layout fixture.
        "appstate-v1-2026-11-29-keep-zoom",
        // Mihon-style tap zone layouts (`tapZones` gets new values) and
        // adds `tapZoneInvert` to reader settings.
        "appstate-v1-2026-11-29-tapzone-layouts",
        // Adds `lookUp` to reader settings (Japanese Look Up on iPhone and iPad).
        // Built on the tap zone layouts fixture.
        "appstate-v1-2026-11-29-look-up",
        // Adds old-scan clean-up to reader picture settings (`tone`,
        // `denoise`). Built on the Look Up fixture.
        "appstate-v1-2026-11-30-old-scans",
        // Adds a profile's `activity` (Collection tab: reading log per day
        // and device, History hides and clear date). Built on the old-scans
        // fixture.
        "appstate-v1-2026-11-30-activity",
        // Adds a profile's `downloads` (Remove After Reading default and a
        // per-series override, iPhone/iPad downloads). Built on the
        // activity fixture.
        "appstate-v1-2026-11-30-downloads",
        // Adds Keep Next Chapters Downloaded (`keepNextUnread`, and a
        // per-series count) to a profile's `downloads`. Built on the
        // downloads fixture.
        "appstate-v1-2026-11-30-keep-next",
        // Adds `pencilDraws` to reader settings (iPad: the Apple Pencil
        // draws always or only while annotating). Built on the
        // keep-next fixture.
        "appstate-v1-2026-12-01-pencil-draws",
        // Adds `lookUpLanguage` to reader settings (Look Up's target
        // language; empty follows the device). Built on the pencil-draws fixture.
        "appstate-v1-2026-11-30-look-up-language",
        // Adds `brightnessSlide` to reader settings (slide up or down for
        // the screen's brightness on iPhone and iPad).
        // Built on the look-up-language fixture.
        "appstate-v1-2026-11-29-brightness-slide",
        // Adds `naturalScrolling` to reader settings (Apple TV swipe
        // direction on a zoomed page). Built on the brightness-slide fixture.
        "appstate-v1-2026-11-30-natural-scrolling",
        // Adds `doubleTapZoom` to reader settings (where a double tap
        // zooms on iPhone/iPad: off, center, everywhere). Built on the
        // natural-scrolling fixture.
        "appstate-v1-2026-11-30-double-tap-zoom",
        // Saves the profile's library layout as `posterLayout` (Grid became
        // every library's default, 2026-12-01; an older `gridDensity` reads
        // as Grid unless Large Grid). Built on the double-tap-zoom fixture.
        "appstate-v1-2026-12-01-poster-layout",
        // Look Up opens on a hold at any time (John, 2026-12-01): reader
        // settings save `holdLookUp` (on by default) and no longer read the
        // old off-by-default `lookUp` switch. Built on the poster-layout
        // fixture.
        "appstate-v1-2026-12-01-hold-look-up",
        // Adds a bookmark's `note`. Built on the poster-layout fixture.
        "appstate-v1-2026-12-02-bookmark-notes",
        // Hold Text to Look Up saved as `holdLookUp` on the newest data
        // (bookmark notes included).
        "appstate-v1-2026-12-02-hold-look-up",
        // Adds `releases` to profile data (release group per series, Fill
        // Gaps). Built on the hold-look-up fixture.
        "appstate-v1-2026-12-02-releases",
        // Adds Auto-Download New Chapters (`autoDownloadNew`, and a
        // per-series On/Off) to a profile's `downloads`. Built on the
        // releases fixture, so the newest covers everything.
        "appstate-v1-2026-12-03-auto-download-new",
        // Adds `halfPageZoom` to reader settings (Apple TV: zoom to half a
        // page at a time, Down for the next half). Built on the
        // auto-download-new fixture, so the newest covers everything.
        "appstate-v1-2026-12-03-half-page-zoom",
        // Adds the series page Bookmarks section's default and per-series
        // choices to browse. Built on the half-page-zoom fixture, so the
        // newest covers everything.
        "appstate-v1-2026-12-04-bookmarks-section",
        // Adds `authors` to series summaries (author line under poster
        // titles, Author sort) and `showsAuthor` to browse. Built on the
        // bookmarks-section fixture.
        "appstate-v1-2026-12-02-authors",
        // Adds `tint` to reader settings' picture (Page Tone: warm or
        // sepia over every page). Built on the authors fixture, so the
        // newest covers everything.
        "appstate-v1-2026-12-05-page-tint",
        // Adds `continueReadingStyle` to the Home layout (Continue Reading as
        // posters or cards). Built on the page-tint fixture.
        "appstate-v1-2026-12-06-continue-style",
        // Adds the reading log's per-series sittings (`seriesKeys`,
        // `sessions`) to a profile's `activity`. Built on the
        // continue-style fixture.
        "appstate-v1-2026-12-06-reading-sessions",
        // Adds book reader fonts per language, text colors per theme and
        // per-series language to bookSettings. Built on the reading-sessions
        // fixture.
        "appstate-v1-2026-12-04-book-fonts",
        // A series' reader settings saved sparse: only the settings changed
        // for it (2026-12-06), here Background and the picture's Page Tone,
        // next to an older full copy. Built on the book-fonts fixture.
        "appstate-v1-2026-12-06-sparse-overrides",
        // Adds `search` to profile data (Search's recent list, its off
        // switch, By Server or Merged results). Built on the
        // sparse-overrides fixture.
        "appstate-v1-2026-12-06-search",
        // Adds `seriesFacets`: the genres and tags of series that were
        // read, for the Stats tally. Built on the search fixture.
        "appstate-v1-2026-12-07-series-facets",
        // Adds `pageTimerBorder` to reader settings (Apple TV: the border
        // that fades in as the page timer runs out, and its colour). Built
        // on the series-facets fixture.
        "appstate-v1-2026-12-08-timer-border",
        // Adds a profile's `readingLists` (Collection > Lists: two lists,
        // one shuffled, the saved titles of their series and a default
        // sort). Built on the timer-border fixture.
        "appstate-v1-2026-12-04-reading-lists",
        // Adds the shared `contentRules`' `untrackedCategories` (a library
        // set to Not Tracked in Content & PIN). Built on the reading-lists
        // fixture.
        "appstate-v1-2026-12-09-untracked",
        // Adds `genreLevels` and `tagLevels` to a content filter (Not on Home
        // and Blurred names, by genre and tag) and `offHome` / `coverBlurred`
        // to `categoryLevels`. Built on the untracked fixture, so the newest
        // covers everything.
        "appstate-v1-2026-12-09-content-levels",
        // Adds the Home layout's `seeAllLayout` (See All as a list, John
        // 2026-12-08), and Server Name Off where "On Cover" was (removed
        // that day). Built on the content-levels fixture.
        "appstate-v1-2026-12-12-see-all-list",
        // Adds the shared `contentRules`' `adultCategories` (a library
        // marked Adult in Content & PIN). Built on the see-all-list
        // fixture.
        "appstate-v1-2026-12-12-adult",
        // Adds browse's `showsFavoriteMark` (Show Favorite Mark: a heart on
        // favorites' posters, saved only when off). Built on the adult
        // fixture.
        "appstate-v1-2026-12-13-favorite-mark",
        // Adds `serverAddedAt` and `latestChapterAt` to series summaries
        // (the Newly Added and Newly Updated sorts of Favorites and Lists)
        // on a favorite and a listed series. Built on the favorite-mark
        // fixture.
        "appstate-v1-2026-12-12-server-dates",
        // Adds a favorite's saved `facts` and a smart list (`rules`).
        // Built on the server-dates fixture.
        "appstate-v1-2026-12-13-smart-lists",
        // Adds Start Reading's skipsFinished, the profile's default (Settings >
        // Lists) and one list's own. Built on the smart-lists fixture.
        "appstate-v1-2026-12-13-start-reading",
        // Adds `direction` and `seriesDirections` to book settings (Book
        // Direction default and each series' own). Built on the
        // start-reading fixture, so the newest covers everything.
        "appstate-v1-2026-12-13-book-direction",
        // Adds `dimsPictures` to book settings (Dim Pictures on Dark). Built
        // on the book-direction fixture.
        "appstate-v1-2026-12-13-book-dim-pictures",
        // Adds Random to the Favorites sort, with its shuffle `seed`. Built
        // on the book-dim-pictures fixture.
        "appstate-v1-2026-12-13-favorites-random",
        // Adds the reader background `automatic` (white or black with the
        // app's look) as the Kid profile's default. Built on the
        // favorites-random fixture.
        "appstate-v1-2026-12-14-background-automatic",
        // Adds the book theme's `automaticTheme` and its `lightTheme` (Sepia)
        // to bookSettings. Built on the background-automatic fixture, so the
        // newest covers everything.
        "appstate-v1-2026-12-14-book-theme-automatic",
        // Adds `groupsByVolume` and `seriesGroupsByVolume` to browse (Group
        // by Volume on series pages). Built on the book-theme-automatic
        // fixture, so the newest covers everything.
        "appstate-v1-2026-12-13-group-by-volume",
        // Adds `chapterLayout` and `seriesChapterLayout` to browse (Chapter
        // Layout: chapters as a grid of covers). Built on the group-by-volume
        // fixture, so the newest covers everything.
        "appstate-v1-2026-12-13-chapter-layout",
        // Adds `showsProgressStrip` to reader settings (iPhone/iPad: the
        // always-on chapter progress bar). Built on the chapter-layout
        // fixture, so the newest covers everything.
        "appstate-v1-2026-12-13-progress-strip",
        // Shelf Direction defaults to Left to Right (John 2026-12-13); Match
        // Reading is now written out ("automatic"). Built on the
        // progress-strip fixture, so the newest covers everything.
        "appstate-v1-2026-12-13-shelf-direction",
        // Adds a profile's `goals` (reading goals: minutes a day, chapters
        // a year). Built on the shelf-direction fixture, so the newest
        // covers everything.
        "appstate-v1-2026-12-14-goals",
        // Adds `chaptersOldestFirst` to browse (Chapter Order: series pages
        // open newest first unless set to oldest first). Built on the
        // goals fixture, so the newest covers everything.
        "appstate-v1-2026-12-14-chapter-order",
        // Adds `characterSpacing` and `wordSpacing` to book settings
        // (Character and Word Spacing). Built on the chapter-order fixture, so the
        // newest covers everything.
        "appstate-v1-2026-12-14-book-text-spacing",
        // Adds a profile's `stats` (Pause Stats and Show Stats). Built on
        // the book-text-spacing fixture, so the newest covers everything.
        "appstate-v1-2026-12-15-stats-preferences",
        // Adds `serverReadingStyle` to saved series summaries (the direction
        // the server says a series reads in). Built on the stats-preferences
        // fixture, so the newest covers everything.
        "appstate-v1-2026-12-15-server-reading-style",
        // Adds `wordsPerMinute`, `seriesWordsPerMinute` and
        // `timesWordLength` to book settings (Word by Word). Built on the
        // server-reading-style fixture, so the newest covers everything.
        "appstate-v1-2026-12-15-word-by-word",
        // Dim Pictures on Dark is off by default and saved as
        // `dimsPicturesOnDark` (the old `dimsPictures` is ignored). Built on
        // the word-by-word fixture, so the newest covers everything.
        "appstate-v1-2026-12-15-book-dim-off",
        // Adds a book bookmark (`bookOffset`, `excerpt`: a place in a book's
        // text). Built on the book-dim-off fixture, so the newest covers
        // everything.
        "appstate-v1-2026-12-15-book-bookmarks",
        // Adds a profile's `bookHighlights` (a passage marked in a book, with
        // its colour and note). Built on the book-bookmarks fixture, so the
        // newest covers everything.
        "appstate-v1-2026-12-15-book-highlights",
        // Adds `writing` and `seriesWritings` to book settings (Book Writing:
        // vertical Japanese on iPhone and iPad). Built on the
        // book-highlights fixture, so the newest covers everything.
        "appstate-v1-2026-12-15-book-writing",
        // A book highlight's Kavita annotation (`serverID`, `path`,
        // `endPath`). Built on the book-writing fixture, so the newest
        // covers everything.
        "appstate-v1-2026-12-15-book-highlight-sync",
        // A sitting keeps metres scrolled in the vertical reader as a 7th
        // element, in centimetres (Webtoon Distance). Built on the
        // book-highlight-sync fixture, so the newest covers everything.
        "appstate-v1-2026-12-19-webtoon-distance",
        // Adds `fourKoma` to reader settings (4-Koma Panels). Built on the
        // webtoon-distance fixture, so the newest covers everything.
        "appstate-v1-2026-12-20-four-koma",
        // Adds `komaView` to reader settings (4-Koma View, iPad). Built on
        // the four-koma fixture, so the newest covers everything.
        "appstate-v1-2026-12-20-koma-view",
        // A series with 4-Koma View Side by Side (Apple TV, experimental).
        "appstate-v1-2026-12-20-koma-side-by-side",
        // The profile's own Picture Presets. Built on the webtoon-distance
        // fixture, so the newest covers everything.
        "appstate-v1-2026-12-21-picture-presets",
        // Adds `seriesLanguages`: the languages of series that were read,
        // for Stats' Languages split. Built on the picture-presets fixture,
        // so the newest covers everything.
        "appstate-v1-2026-12-21-series-languages",
        // Main's newest plus 4-Koma Panels and View (a series on Side by
        // Side), from the two branches meeting, so the newest covers everything.
        "appstate-v1-2026-12-21-four-koma-merged",
        // Adds `autoDownloadOffered` to download settings (the first-favorite
        // Auto-Download offer). Built on the four-koma-merged fixture.
        "appstate-v1-2026-12-21-auto-download-offer",
        // Adds `moveOnAfter` to reading lists and the profile's lists
        // default (move on to the next series after a number of chapters).
        // Built on the auto-download-offer fixture.
        "appstate-v1-2026-12-21-list-move-on",
        // Adds `offersFavorites` to lists (Don't Ask Again on "Also Add to
        // Favorites?"). Built on the list-move-on fixture.
        "appstate-v1-2026-12-21-list-favorite-offer",
        // Adds `updates` to favorites (their new chapters). Built on the
        // list-favorite-offer fixture.
        "appstate-v1-2026-12-21-favorite-updates",
        // Adds `lookUpPageLanguage` to reader settings (Look Up reads a page
        // as Japanese, Korean, or Japanese then Korean). Built on the
        // favorite-updates fixture.
        "appstate-v1-2026-12-22-page-language",
        // A library on Last Updated, oldest first (sorts got a reverse
        // order). Built on the page-language fixture.
        "appstate-v1-2026-12-21-sort-order",
        // Adds the book text settings (Bold Text, Publisher Styles, Margins,
        // First-line Indent, Hyphenation, Dark Theme) and a series' own
        // (`seriesStyles`). Built on the sort-order fixture.
        "appstate-v1-2026-12-21-book-style",
        // Adds the PDF default (`pdfReaderSettings`), changed from the
        // profile default it started as, and Dim in Dark Mode
        // (`dimsInDarkMode`). Built on the book-style fixture.
        "appstate-v1-2026-12-21-pdf-defaults",
        // Adds a Stump server, a new `kind`, beside the OPDS one. Built on
        // the pdf-defaults fixture.
        "appstate-v1-2026-12-21-stump",
        // Sittings with text read in a book (an 8th and a 9th element,
        // words and characters). Built on the stump fixture.
        "appstate-v1-2026-12-23-book-text",
        // Adds `onlyFavorites` to smart lists (a list from the whole
        // library). Built on the book-text fixture.
        "appstate-v1-2026-12-23-smart-list-library",
        // Adds when read marks were made (`markTimes`, `keepsMarkTimes`) and
        // when the reader was last at the place (`placeAt`). Built on the
        // smart-list-library fixture.
        "appstate-v1-2026-12-23-mark-times",
        // Adds `chapterCount` to a favorite's facts. Built on the
        // mark-times fixture.
        "appstate-v1-2026-12-23-smart-list-rules",
        // Adds `seriesReleases`: the status and year of series that were
        // read, for Stats. Built on the smart-list-rules fixture.
        "appstate-v1-2026-12-23-series-releases",
        // Adds `markedUnread` to queued progress: a series marked unread
        // offline, then read on. Built on the series-releases fixture.
        "appstate-v1-2026-12-24-unread-queue",
        // Adds the paragraph of a queued book place (`PendingProgress.path`).
        // Built on the unread-queue fixture.
        "appstate-v1-2026-12-24-place-path",
        // Adds `stats.activityHiddenSeries`: series with Hide Activity on.
        // Built on the place-path fixture.
        "appstate-v1-2026-12-24-hide-activity",
        // Adds `updates.arrivals` to favorites: when recent chapters arrived.
        // Built on the hide-activity fixture.
        "appstate-v1-2026-12-24-favorite-arrivals",
        // Adds `rhythm` to favorites: how often they get a chapter. Built on
        // the favorite-arrivals fixture.
        "appstate-v1-2026-12-24-release-rhythm",
        // Adds `restDays` to the goals: days a week that don't end a streak.
        // Built on the release-rhythm fixture.
        "appstate-v1-2026-12-24-rest-days",
        // Adds `japanesePages` to the goals: Japanese pages a day. Built on
        // the rest-days fixture.
        "appstate-v1-2026-12-24-japanese-goal",
        // Adds a profile's `ratings`: the stars it gave series. Built on the
        // japanese-goal fixture.
        "appstate-v1-2026-12-24-ratings",
    ]
    static var newestAppState: String { appStateFixtures.last! }

    /// Fields every build has always written. Losing one of these loses
    /// the entry that holds it, which salvage then drops on its own (see
    /// `AppStateUpgradeTests`); everything else must be optional.
    static let requiredAppStateFields: Set<String> = [
        // Without the list, salvage rebuilds profiles from their data.
        "profiles", "profiles[].id",
        "servers[].id", "servers[].kind", "servers[].baseURL",
        // A series is identified by its ref.
        "profileData.*.favorites[].series", "profileData.*.favorites[].series.ref",
        "profileData.*.favorites[].series.ref.serverID", "profileData.*.favorites[].series.ref.seriesID",
        // A new chapter is its id; without it the entry is skipped.
        "profileData.*.favorites[].updates.chapters[].id", "profileData.*.favorites[].updates.next.id",
        "profileData.*.bookmarks[].series", "profileData.*.bookmarks[].series.ref",
        "profileData.*.bookmarks[].series.ref.serverID", "profileData.*.bookmarks[].series.ref.seriesID",
        "profileData.*.bookmarks[].chapterID", "profileData.*.bookmarks[].page",
        "profileData.*.bookHighlights[].id", "profileData.*.bookHighlights[].series",
        "profileData.*.bookHighlights[].series.ref", "profileData.*.bookHighlights[].series.ref.serverID",
        "profileData.*.bookHighlights[].series.ref.seriesID", "profileData.*.bookHighlights[].chapterID",
        "profileData.*.bookHighlights[].section", "profileData.*.bookHighlights[].start",
        "profileData.*.bookHighlights[].end",
        // A Picture Preset is its id; without it the preset is skipped.
        "profileData.*.picturePresets[].id",
        // A rating is its series and stars; without them it is skipped.
        "profileData.*.ratings[].series", "profileData.*.ratings[].series.ref",
        "profileData.*.ratings[].series.ref.serverID", "profileData.*.ratings[].series.ref.seriesID",
        "profileData.*.ratings[].stars",
        "profileData.*.browse.caughtUp[].series", "profileData.*.browse.caughtUp[].series.ref",
        "profileData.*.browse.caughtUp[].series.ref.serverID", "profileData.*.browse.caughtUp[].series.ref.seriesID",
        "profileData.*.progress.*.series.ref", "profileData.*.progress.*.series.ref.serverID",
        "profileData.*.progress.*.series.ref.seriesID",
        "profileData.*.recentSeries.*.ref", "profileData.*.recentSeries.*.ref.serverID",
        "profileData.*.recentSeries.*.ref.seriesID",
        // A recent search is its kind and text (and a series by its ref);
        // without them the entry is skipped (`SearchPreferences`).
        "profileData.*.search.recents[].kind", "profileData.*.search.recents[].text",
        "profileData.*.search.recents[].series.ref", "profileData.*.search.recents[].series.ref.serverID",
        "profileData.*.search.recents[].series.ref.seriesID",
        // A list is known by its id, and what is in it by the series' refs.
        "profileData.*.readingLists.lists[].id",
        "profileData.*.readingLists.lists[].items[].ref",
        "profileData.*.readingLists.lists[].items[].ref.serverID",
        "profileData.*.readingLists.lists[].items[].ref.seriesID",
        // A smart list rule is known by the field it looks at.
        "profileData.*.readingLists.lists[].rules.rules[].field",
        "profileData.*.readingLists.series.*.ref", "profileData.*.readingLists.series.*.ref.serverID",
        "profileData.*.readingLists.series.*.ref.seriesID",
        // Where the profile is: without these there is no position.
        "profileData.*.progress.*.chapterID", "profileData.*.progress.*.page",
        "profileData.*.progress.*.pending[].chapterID", "profileData.*.progress.*.pending[].page",
    ]

    /// Values that may be unknown to this build and still lose their entry,
    /// with why.
    static let unknownValueLosses: Set<String> = [
        // A server of a kind this build can't talk to can't be shown. It is
        // only possible after going back to an older build.
        "servers[].kind",
        // Lists of choices: a choice this build doesn't offer is dropped
        // from the list (Home rows come back in their default place).
        "profileData.*.browse.home.order[]", "profileData.*.browse.home.hidden[]",
        "profileData.*.browse.libraries.*.filter.statuses[]",
        "profileData.*.browse.libraryDefaults.filter.statuses[]",
        // A Remove After Reading choice this build doesn't offer: the series
        // follows the profile default instead (never deletes more than Off
        // would, and the person can set it again).
        "profileData.*.downloads.removeAfterReadingOverrides.*",
        // A series' Bookmarks section choice this build doesn't know is
        // dropped: the series follows the default again (a view choice,
        // not data).
        "profileData.*.browse.seriesBookmarksSection.*",
        // Likewise a series' chapter layout (Grid or List) this build doesn't
        // know: the series shows the default layout again.
        "profileData.*.browse.seriesChapterLayout.*",
        // A recent search of a kind this build doesn't know is skipped: the
        // list is a convenience, and the rest of it stays.
        "profileData.*.search.recents[].kind",
    ]

    /// A different unknown value for each string, so sets keep their size.
    static func unknownValues() -> (Any) -> Any {
        var n = 0
        return { _ in
            n += 1
            return "fromANewerBuild\(n)"
        }
    }
}

final class SavedDataUpgradeTests: XCTestCase {
    typealias F = AppStateFixtures

    // MARK: AppState

    private func decodeState(_ data: Data) throws -> (AppState, AppStateUpgrade.Outcome) {
        try AppStateUpgrade.decode(data)
    }

    private func reencoded(_ state: AppState) throws -> Any {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try SavedJSON.parse(encoder.encode(state))
    }

    func testEveryAppStateFixtureLoadsWithoutSalvage() throws {
        for name in SavedFormats.appStateFixtures {
            let data = try SavedJSON.load(name)
            let backing = InMemoryKeyValueStore()
            backing.set(data, forKey: StateStore.key)
            let store = StateStore(backing: backing)
            let state = store.load()
            XCTAssertEqual(store.lastLoad, .decoded, name)
            XCTAssertNil(backing.data(forKey: StateStore.backupKey), name)
            // Nothing in the file is dropped on the way in.
            XCTAssertEqual(SavedJSON.losses(before: try SavedJSON.parse(data), after: try reencoded(state)), [], name)
            // And saving it again keeps it.
            store.save(state)
            XCTAssertEqual(StateStore(backing: backing).load(), state, name)
        }
    }

    /// A profile that fails to load is read field by field. One broken
    /// field must cost only that field: every other field of the newest
    /// snapshot comes back (reading lists, release and search choices too).
    func testDamagedProfileKeepsEveryOtherField() throws {
        let json = try XCTUnwrap(SavedJSON.parse(SavedJSON.load(SavedFormats.newestAppState)) as? [String: Any])
        let profiles = try XCTUnwrap(json["profileData"] as? [String: Any])
        var profile = try XCTUnwrap(profiles.values.compactMap { $0 as? [String: Any] }.max { $0.count < $1.count })
        profile["favorites"] = "not a list"
        let salvaged = try JSONDecoder().decode(SalvagedProfileData.self, from: SavedJSON.data(profile)).data
        let back = try XCTUnwrap(SavedJSON.parse(JSONEncoder().encode(salvaged)) as? [String: Any])
        for key in profile.keys where key != "favorites" {
            XCTAssertFalse(back[key] == nil || back[key] is NSNull, "\(key) is dropped when another field is damaged")
        }
    }

    /// One server this build can't read makes the whole state load piece by
    /// piece. Everything else must come back. The newest snapshot sets every
    /// field, so a new field is checked here without editing this test.
    func testDamagedStateKeepsEveryOtherField() throws {
        let data = try SavedJSON.load(SavedFormats.newestAppState)
        let (whole, _) = try decodeState(data)
        var json = try XCTUnwrap(SavedJSON.parse(data) as? [String: Any])
        var servers = try XCTUnwrap(json["servers"] as? [Any])
        servers.append(["id": UUID().uuidString, "kind": "fromANewerBuild", "name": "New", "baseURL": "http://new.local"])
        json["servers"] = servers
        let (state, outcome) = try decodeState(SavedJSON.data(json))
        XCTAssertEqual(outcome, .salvaged)
        XCTAssertEqual(state, whole)
    }

    /// The newest snapshot names everything stored today, field by field.
    func testNewestAppStateKeepsEverything() throws {
        let (s, outcome) = try decodeState(SavedJSON.load(SavedFormats.newestAppState))
        XCTAssertEqual(outcome, .decoded)
        let me = UUID(uuidString: F.meID)!, kid = UUID(uuidString: F.kidID)!
        let kavita = UUID(uuidString: F.kavitaID)!
        let komga = UUID(uuidString: "5A1D2C3B-CCCC-4E5F-8A9B-00000000000C")!
        let lantern = SeriesRef(serverID: kavita, seriesID: "12")
        let tide = SeriesRef(serverID: komga, seriesID: "k-55")

        XCTAssertEqual(s.profiles.map(\.name), ["Me", "Kid"])
        XCTAssertEqual(s.activeProfileID, kid)
        XCTAssertEqual(s.rememberedProfileID, kid)
        XCTAssertEqual(s.freeLibraryRemoved, true)
        XCTAssertEqual(s.servers.map(\.kind), [.kavita, .suwayomi, .komga, .opds, .stump])
        XCTAssertEqual(s.selectedCategories(profile: me, server: komga), ["k1"])

        let favorite = try XCTUnwrap(s.favorites(profile: me).first { $0.series.ref == tide })
        XCTAssertEqual(favorite.unreadChapters, 2)
        let search = s.searchPreferences(profile: me)
        XCTAssertEqual(search.recents.map(\.kind), [.query, .series, .person, .tag])
        XCTAssertEqual(search.recents.map(\.text), ["lantern", "Tidewater Notes", "Aiko Example", "Time Travel"])
        XCTAssertEqual(search.recents[1].series?.ref, tide)
        XCTAssertTrue(search.keepsRecents)
        XCTAssertTrue(search.mergesServers)
        XCTAssertNil(s.profileData[F.kidID]?.search, "Kid never searched: defaults, nothing saved")
        XCTAssertEqual(favorite.latestChapterAt, Date(timeIntervalSinceReferenceDate: 785000450))
        XCTAssertEqual(favorite.series.format, .epub)
        XCTAssertEqual(favorite.series.countUnit, .volume)
        XCTAssertEqual(favorite.series.pagesRead, 60)

        let progress = try XCTUnwrap(s.progress(tide, profile: me))
        XCTAssertEqual(progress.chapterID, "v3")
        XCTAssertEqual(progress.page, 11)
        XCTAssertEqual(progress.readChapterIDs, ["v1", "v2"])

        let data = try XCTUnwrap(s.profileData[me.uuidString])
        let pageMarks = data.bookmarks.filter { $0.bookOffset == nil }
        XCTAssertEqual(pageMarks.map(\.page), [11])
        XCTAssertEqual(pageMarks.first?.volumeID, "vol-3")
        XCTAssertEqual(pageMarks.first?.needsUpload, true)
        XCTAssertEqual(pageMarks.first?.note, "Reread the harbor chase\nbefore the next volume")
        let bookMark = try XCTUnwrap(data.bookmarks.first { $0.bookOffset != nil })
        XCTAssertEqual(bookMark.page, 4)
        XCTAssertEqual(bookMark.bookOffset, 1834)
        XCTAssertFalse(bookMark.excerpt.isEmpty)
        XCTAssertEqual(data.bookSettings?.theme, .sepia)
        XCTAssertEqual(data.bookSettings?.columns, 1)
        XCTAssertEqual(data.favoritesSort, FavoritesSort(key: .random, ascending: true, seed: 8675310))
        XCTAssertEqual(data.webtoonAutoScrollLevel, 7)
        XCTAssertEqual(s.removeAfterReadingDefault(profile: me), .oneDay)
        XCTAssertEqual(s.removeAfterReading(for: lantern, profile: me).value, .afterFinishing)
        XCTAssertEqual(s.removeAfterReading(for: tide, profile: me).value, .oneDay)
        XCTAssertEqual(s.keepNextUnreadDefault(profile: me), 3)
        XCTAssertEqual(s.keepNextUnread(for: lantern, profile: me).value, 5)
        XCTAssertEqual(s.keepNextUnread(for: tide, profile: me), KeepNextUnreadChoice(value: 3, isOverride: false, profileDefault: 3))
        XCTAssertEqual(data.recentSeries?[tide.storageKey]?.title, "Tidewater Notes")
        let activity = try XCTUnwrap(data.activity)
        XCTAssertEqual(activity.deviceID, "7D2C1E4F-0000-4A7B-9C3D-0000000000D1")
        XCTAssertEqual(activity.day("2026-11-30"), ReadingDay(seconds: 850, pages: 43, chapters: 1))
        XCTAssertEqual(activity.total.pages, 127)
        XCTAssertEqual(activity.total.chapters, 4)
        XCTAssertEqual(activity.hiddenFromHistory[lantern.storageKey], Date(timeIntervalSinceReferenceDate: 786100000))
        XCTAssertEqual(activity.historyClearedAt, Date(timeIntervalSinceReferenceDate: 786000000))
        XCTAssertEqual(activity.seriesKeys.count, 2)
        XCTAssertEqual(activity.sessions(on: "2026-11-30").map(\.start), [480, 1210, 1325])
        XCTAssertEqual(activity.readingBySeries()[activity.seriesKeys[0]], ReadingDay(seconds: 670, pages: 34, chapters: 1))

        let browse = try XCTUnwrap(data.browse)
        XCTAssertEqual(browse.home.serverRows, .perServer)
        XCTAssertEqual(browse.home.hidden, [.newlyAdded])
        XCTAssertEqual(browse.home.order.first, .favorites)
        XCTAssertEqual(browse.home.seeAllLayout, .list)
        XCTAssertEqual(browse.home.serverLabel, .off)
        XCTAssertEqual(browse.gridDensity, .large)
        XCTAssertEqual(browse.posterCaption, .progress)
        XCTAssertFalse(browse.showsProgressPercent)
        let library = browse.options(for: LibraryKey(serverID: kavita, categoryID: "1"))
        XCTAssertEqual(library.sort, .oldestUpdated)
        XCTAssertEqual(library.filter?.genres, ["Comedy"])
        XCTAssertEqual(library.filter?.statuses, [.ongoing, .hiatus])
        XCTAssertEqual(browse.libraryDefaults.sort, .titleDescending)
        XCTAssertEqual(browse.libraryDefaults.filter.readProgress, .unread)
        XCTAssertEqual(browse.caughtUp.map(\.chapterCount), [9])
        XCTAssertNotNil(browse.dismissedContinueReading[lantern.storageKey])

        let reader = s.readerSettings(for: lantern, profile: me)
        XCTAssertEqual(reader.mode, .webtoon)
        XCTAssertTrue(reader.cropBorders)
        XCTAssertEqual(reader.fit, .width)
        XCTAssertEqual(reader.zoomScale, 3)
        XCTAssertTrue(reader.splitWidePages)
        XCTAssertEqual(reader.picture.color, .grayscale)
        XCTAssertEqual(reader.picture.upscaling, .lanczos)
        XCTAssertEqual(reader.picture.tone, .restoreFaded)
        XCTAssertEqual(reader.picture.tint, .sepia)
        XCTAssertEqual(reader.picture.denoise, .low)
        XCTAssertEqual(reader.pencilDraws, .whileAnnotating)
        XCTAssertEqual(s.profileData[me.uuidString]?.defaultReaderSettings.pencilDraws, .always)
        XCTAssertTrue(reader.halfPageZoom)
        XCTAssertEqual(s.profileData[me.uuidString]?.defaultReaderSettings.halfPageZoom, true)
        XCTAssertEqual(reader.pageTimerBorder, .off)
        XCTAssertEqual(s.profileData[me.uuidString]?.defaultReaderSettings.pageTimerBorder, .blue)
        // A sparse override: its two settings, the rest from the default.
        let tideReader = s.readerSettings(for: tide, profile: me)
        XCTAssertEqual(tideReader.background, .white)
        XCTAssertEqual(tideReader.picture.tint, .warm)
        XCTAssertEqual(tideReader.picture.tone, s.profileData[me.uuidString]?.defaultReaderSettings.picture.tone)
        XCTAssertEqual(tideReader.mode, s.profileData[me.uuidString]?.defaultReaderSettings.mode)

        let preset = try XCTUnwrap(data.picturePresets.first)
        XCTAssertEqual(preset.name, "Faded Paperback")
        XCTAssertEqual(preset.picture, PictureSettings(brightness: 0.1, contrast: 1.2, color: .grayscale, tone: .restoreFaded,
                                                       denoise: .high, sharpen: .low, upscaling: .lanczos))
        XCTAssertEqual(s.picturePresets(profile: me).map(\.name), ["Old Scan", "Night", "Faded Paperback"])
    }

    /// State saved before lists existed has none; saved lists load with
    /// their order, series, sorts and titles.
    func testReadingListsLoad() throws {
        let me = UUID(uuidString: F.meID)!
        let kavita = UUID(uuidString: F.kavitaID)!
        let (old, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-04-bookmarks-section"))
        XCTAssertEqual(old.readingLists(profile: me), [])
        XCTAssertEqual(old.readingListDefaultSort(profile: me), .default)
        let (new, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-04-reading-lists"))
        let lists = new.readingLists(profile: me)
        XCTAssertEqual(lists.map(\.name), ["Rainy Day Rereads", "Try Next"])
        XCTAssertEqual(lists.map(\.items.count), [3, 1])
        XCTAssertEqual(lists[0].sort, .shuffled(seed: 8675309))
        XCTAssertNil(lists[1].sort)
        XCTAssertEqual(new.readingListSort(lists[1].id, profile: me), ReadingListSort(key: .title, ascending: true))
        XCTAssertEqual(lists[0].modifiedAt, Date(timeIntervalSinceReferenceDate: 786200300))
        // Favorites draw from the favorite; the rest from the saved titles.
        XCTAssertEqual(new.readingListEntries(lists[0].id, profile: me).map(\.series.title),
                       ["Lantern Harbor", "Quiet Orchard", "Paper Comet"])
        let orchard = SeriesRef(serverID: kavita, seriesID: "31")
        XCTAssertFalse(new.isFavorite(orchard, profile: me))
        XCTAssertEqual(new.readingListIDs(containing: orchard, profile: me), Set(lists.map(\.id)))
    }

    /// A profile that never picked a Shelf Direction (saved before
    /// 2026-12-13 with nothing, which was Match Reading) loads as Left to
    /// Right; a Match Reading the new build writes out stays.
    func testShelfDirectionLoads() throws {
        let me = UUID(uuidString: F.meID)!.uuidString, kid = UUID(uuidString: F.kidID)!.uuidString
        let (old, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-12-see-all-list"))
        XCTAssertNil(old.profileData[kid]?.browse, "the kid profile saved no browse settings")
        XCTAssertEqual(old.profileData[me]?.browse?.libraryDefaults.gridOrder, .leftToRight)
        let kidBrowse = old.profileData[kid]?.browse ?? BrowsePreferences()
        let anyLibrary = LibraryKey(serverID: UUID(uuidString: F.kavitaID)!, categoryID: "1")
        XCTAssertFalse(kidBrowse.options(for: anyLibrary).resolved(with: kidBrowse.libraryDefaults)
            .gridIsRightToLeft(defaultDirection: .rightToLeft), "a right-to-left reader's grid starts at the left")
        let (new, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-13-shelf-direction"))
        let browse = try XCTUnwrap(new.profileData[me]?.browse)
        XCTAssertEqual(browse.libraryDefaults.gridOrder, .automatic)
        // A library's own Right to Left stays.
        let own = browse.options(for: anyLibrary)
        XCTAssertEqual(own.gridOrder, .rightToLeft)
        XCTAssertTrue(own.resolved(with: browse.libraryDefaults).gridIsRightToLeft(defaultDirection: .leftToRight))
    }

    /// Tap zones saved before the Mihon-style layouts keep what they did.
    func testOldTapZonesMapToLayouts() throws {
        let (s, _) = try decodeState(SavedJSON.load("appstate-v1-2026-11-27-orientation"))
        let me = UUID(uuidString: F.meID)!
        let lantern = SeriesRef(serverID: UUID(uuidString: F.kavitaID)!, seriesID: "12")
        // "leftHanded" (both sides forward) is closest to Edge, "edges"
        // (left and right) is what Default does in the paged reader.
        XCTAssertEqual(s.profileData[me.uuidString]?.defaultReaderSettings.tapZones, .edge)
        XCTAssertEqual(s.readerSettings(for: lantern, profile: me).tapZones, .default)
        let (new, _) = try decodeState(SavedJSON.load("appstate-v1-2026-11-29-tapzone-layouts"))
        XCTAssertEqual(new.profileData[me.uuidString]?.defaultReaderSettings.tapZones, .lShape)
        XCTAssertEqual(new.profileData[me.uuidString]?.defaultReaderSettings.tapZoneInvert, .vertical)
        XCTAssertEqual(new.readerSettings(for: lantern, profile: me).tapZones, .default)
    }

    /// Settings saved before Double Tap to Zoom keep the behaviour they had
    /// (Center Only); saved choices load.
    func testDoubleTapZoomLoads() throws {
        let me = UUID(uuidString: F.meID)!
        let lantern = SeriesRef(serverID: UUID(uuidString: F.kavitaID)!, seriesID: "12")
        let (old, _) = try decodeState(SavedJSON.load("appstate-v1-2026-11-29-tapzone-layouts"))
        XCTAssertEqual(old.profileData[me.uuidString]?.defaultReaderSettings.doubleTapZoom, .center)
        XCTAssertEqual(old.readerSettings(for: lantern, profile: me).doubleTapZoom, .center)
        let (new, _) = try decodeState(SavedJSON.load("appstate-v1-2026-11-30-double-tap-zoom"))
        XCTAssertEqual(new.profileData[me.uuidString]?.defaultReaderSettings.doubleTapZoom, .everywhere)
        XCTAssertEqual(new.readerSettings(for: lantern, profile: me).doubleTapZoom, .off)
    }

    /// Auto-Download New Chapters is off for state saved before it
    /// existed; the saved default and a series' own choice load.
    func testAutoDownloadNewLoads() throws {
        let me = UUID(uuidString: F.meID)!
        let lantern = SeriesRef(serverID: UUID(uuidString: F.kavitaID)!, seriesID: "12")
        let (old, _) = try decodeState(SavedJSON.load("appstate-v1-2026-11-30-double-tap-zoom"))
        XCTAssertFalse(old.autoDownloadNewDefault(profile: me))
        XCTAssertEqual(old.autoDownloadNew(for: lantern, profile: me),
                       AutoDownloadChoice(value: false, isOverride: false, profileDefault: false))
        let (new, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-03-auto-download-new"))
        XCTAssertTrue(new.autoDownloadNewDefault(profile: me))
        XCTAssertEqual(new.autoDownloadNew(for: lantern, profile: me),
                       AutoDownloadChoice(value: false, isOverride: true, profileDefault: true))
        // The rest of the downloads settings are still there.
        XCTAssertEqual(new.keepNextUnread(for: lantern, profile: me).value, 5)
    }

    /// Slide for Brightness reads as off (its default since 2026-12-06)
    /// for state saved before it existed, and keeps what was saved after:
    /// a saved on stays on.
    func testBrightnessSlideDefaultsOff() throws {
        let me = UUID(uuidString: F.meID)!
        let (old, _) = try decodeState(SavedJSON.load("appstate-v1-2026-11-29-tapzone-layouts"))
        XCTAssertEqual(old.profileData[me.uuidString]?.defaultReaderSettings.brightnessSlide, false)
        let (new, _) = try decodeState(SavedJSON.load("appstate-v1-2026-11-29-brightness-slide"))
        XCTAssertEqual(new.profileData[me.uuidString]?.defaultReaderSettings.brightnessSlide, false)
        // Saved on (a second profile's default, a series override) stays on.
        let (later, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-04-bookmarks-section"))
        XCTAssertEqual(later.profileData["0E5B8C3A-2222-4A7B-9C3D-000000000002"]?.defaultReaderSettings.brightnessSlide, true)
        XCTAssertEqual(later.profileData[me.uuidString]?.readerOverrides["5A1D2C3B-AAAA-4E5F-8A9B-00000000000A|12"]?["brightnessSlide"], .bool(true))
    }

    /// The chapter progress bar is on for state saved before it existed
    /// (its default); a saved off, as a profile default, stays off, and a
    /// series' own on loads.
    func testProgressStripLoads() throws {
        let me = UUID(uuidString: F.meID)!
        let lantern = SeriesRef(serverID: UUID(uuidString: F.kavitaID)!, seriesID: "12")
        let (old, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-09-content-levels"))
        XCTAssertEqual(old.profileData[me.uuidString]?.defaultReaderSettings.showsProgressStrip, true)
        let (new, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-13-progress-strip"))
        XCTAssertEqual(new.profileData[me.uuidString]?.defaultReaderSettings.showsProgressStrip, false)
        XCTAssertTrue(new.readerSettings(for: lantern, profile: me).showsProgressStrip)
    }

    /// Series pages open newest first for state saved before Chapter Order
    /// existed (its default); a saved Oldest First stays.
    func testChapterOrderLoads() throws {
        let me = UUID(uuidString: F.meID)!
        let (old, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-14-goals"))
        XCTAssertEqual(old.profileData[me.uuidString]?.browse?.chaptersOldestFirst, false)
        let (new, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-14-chapter-order"))
        XCTAssertEqual(new.profileData[me.uuidString]?.browse?.chaptersOldestFirst, true)
    }

    /// Stats are counted and shown for state saved before Pause Stats and
    /// Show Stats existed; saved choices stay.
    func testStatsPreferencesLoad() throws {
        let me = UUID(uuidString: F.meID)!
        let (old, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-14-book-text-spacing"))
        XCTAssertEqual(old.statsPreferences(profile: me), StatsPreferences())
        let (new, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-15-stats-preferences"))
        XCTAssertEqual(new.statsPreferences(profile: me), StatsPreferences(hidesSection: true))
        let (hidden, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-24-hide-activity"))
        XCTAssertEqual(hidden.statsPreferences(profile: me),
                       StatsPreferences(hidesSection: true, activityHiddenSeries: ["5A1D2C3B-AAAA-4E5F-8A9B-00000000000A|7"]))
    }

    /// A saved Favorites sort stays after the default became Newly Updated
    /// (2026-12-15); state that never saved one gets the new default.
    func testSavedFavoritesSortSurvivesTheNewDefault() throws {
        let me = UUID(uuidString: F.meID)!
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-11-26"))
        XCTAssertEqual(state.favoritesSort(profile: me), FavoritesSort(key: .latestChapter, ascending: true))
        XCTAssertEqual(state.favoritesSort(profile: UUID(uuidString: F.kidID)!),
                       FavoritesSort(key: .latestChapter, ascending: false))
    }

    /// A field added after this build saved its state is simply absent. Each
    /// field, dropped on its own, must fall back to its default without
    /// changing anything else.
    func testEveryFieldMayBeMissing() throws {
        for name in SavedFormats.appStateFixtures {
            let original = try SavedJSON.parse(SavedJSON.load(name))
            var baseline = try reencoded(decodeState(SavedJSON.data(original)).0)
            // Saved before the shared levels: they're made from the
            // profiles' filters on load, so they follow any field dropped
            // from those. Compared apart from the rest.
            let derived = !((original as? [String: Any])?.keys.contains("contentRules") ?? false)
            if derived { baseline = SavedJSON.removing("contentRules", from: baseline) }
            for path in SavedJSON.fieldPaths(original).sorted() where !SavedFormats.requiredAppStateFields.contains(path) {
                let dropped = SavedJSON.removing(path, from: original)
                let (state, outcome) = try decodeState(SavedJSON.data(dropped))
                XCTAssertEqual(outcome, .decoded, "\(name): without \(path) the state needs salvage")
                var after = try reencoded(state)
                if derived { after = SavedJSON.removing("contentRules", from: after) }
                // A Favorites sort without its direction takes the key's own
                // (newest first), which can make it the default sort, and the
                // default isn't saved: the whole sort is compared apart.
                let compared = path == "profileData.*.favoritesSort.ascending" ? "profileData.*.favoritesSort" : path
                XCTAssertEqual(try SavedJSON.canonical(SavedJSON.removing(compared, from: after)),
                               try SavedJSON.canonical(SavedJSON.removing(compared, from: baseline)),
                               "\(name): dropping \(path) changed other saved data")
            }
        }
    }

    /// Builds from 2026-11-26 to 2026-11-28 saved Settings > Theme as
    /// `browse.theme`. The setting is gone: a stored theme must load like
    /// the same state without it, with nothing else changed or salvaged.
    func testStoredAppThemeFromRemovedSettingStillLoads() throws {
        let original = try SavedJSON.parse(SavedJSON.load(SavedFormats.newestAppState))
        let baseline = try reencoded(decodeState(SavedJSON.data(original)).0)
        guard var root = original as? [String: Any], var profiles = root["profileData"] as? [String: Any] else {
            return XCTFail("fixture has no profileData")
        }
        for (id, value) in profiles {
            // Only profiles that saved browse preferences could hold a theme.
            guard var data = value as? [String: Any], var browse = data["browse"] as? [String: Any] else { continue }
            browse["theme"] = "celadon"
            data["browse"] = browse
            profiles[id] = data
        }
        root["profileData"] = profiles
        XCTAssertNotEqual(try SavedJSON.canonical(root), try SavedJSON.canonical(original), "no theme was injected")
        let (state, outcome) = try decodeState(SavedJSON.data(root))
        XCTAssertEqual(outcome, .decoded)
        XCTAssertEqual(try SavedJSON.canonical(reencoded(state)), try SavedJSON.canonical(baseline))
    }

    /// Enum values (and any other string) this build doesn't recognize may
    /// reset that setting, but never lose a profile, server, favorite,
    /// bookmark or progress entry.
    func testUnknownValuesDontLoseEntries() throws {
        for name in SavedFormats.appStateFixtures {
            let original = try SavedJSON.parse(SavedJSON.load(name))
            for (path, values) in SavedJSON.stringLeaves(original).sorted(by: { $0.key < $1.key }) {
                // Ids are never rewritten by a build.
                guard !values.allSatisfy({ UUID(uuidString: $0) != nil }),
                      !SavedFormats.unknownValueLosses.contains(path) else { continue }
                let changed = SavedJSON.replacing(path, in: original, with: SavedFormats.unknownValues())
                let (state, _) = try decodeState(SavedJSON.data(changed))
                XCTAssertEqual(SavedJSON.losses(before: original, after: try reencoded(state)), [],
                               "\(name): an unknown value at \(path) lost entries")
            }
        }
    }

    /// The server dates on a saved series (Newly Added, Newly Updated)
    /// come back after a restart: the summary's own decoder reads them.
    func testSeriesServerDatesSurviveARestart() throws {
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-12-server-dates"))
        let data = try XCTUnwrap(state.profileData["0E5B8C3A-1111-4A7B-9C3D-000000000001"])
        let favorite = try XCTUnwrap(data.favorites.first { $0.series.ref.seriesID == "12" })
        XCTAssertEqual(favorite.series.serverAddedAt, Date(timeIntervalSinceReferenceDate: 780_000_000))
        XCTAssertEqual(favorite.series.latestChapterAt, Date(timeIntervalSinceReferenceDate: 786_000_000))
        let listed = try XCTUnwrap(data.readingLists?.series["5A1D2C3B-AAAA-4E5F-8A9B-00000000000A|31"])
        XCTAssertEqual(listed.serverAddedAt, Date(timeIntervalSinceReferenceDate: 781_000_000))
        XCTAssertEqual(listed.latestChapterAt, Date(timeIntervalSinceReferenceDate: 786_500_000))
    }

    /// A smart list's rules and the details saved with a favorite come
    /// back after a restart.
    func testSmartListsSurviveARestart() throws {
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-13-smart-lists"))
        let data = try XCTUnwrap(state.profileData["0E5B8C3A-1111-4A7B-9C3D-000000000001"])
        let list = try XCTUnwrap(data.readingLists?.lists.first { $0.name == "Mysteries" })
        XCTAssertTrue(list.isSmart)
        XCTAssertEqual(list.rules?.limit, 25)
        XCTAssertEqual(list.rules?.rules.map(\.summary), ["Genre is Mystery", "Rating at least 4"])
        let facts = try XCTUnwrap(data.favorites.compactMap(\.facts).first)
        XCTAssertEqual(facts, SeriesFacts(authors: ["Mira Tolland"], genres: ["Mystery", "Drama"], tags: ["Slow Burn"],
                                          language: "English", status: "Ongoing", rating: 4.5, ageRating: "Teen"))
    }

    /// Automatic, the reader background new installs start on, comes back
    /// after a restart, and the Black and White saved before it stay as
    /// saved (only a missing value starts on Automatic).
    func testReaderBackgroundAutomaticSurvivesARestart() throws {
        let me = "0E5B8C3A-1111-4A7B-9C3D-000000000001", kid = "0E5B8C3A-2222-4A7B-9C3D-000000000002"
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-14-background-automatic"))
        XCTAssertEqual(state.profileData[kid]?.defaultReaderSettings.background, .automatic)
        XCTAssertEqual(state.profileData[me]?.defaultReaderSettings.background, .black)
        let (before, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-13-smart-lists"))
        XCTAssertEqual(before.profileData[kid]?.defaultReaderSettings.background, .white)
        XCTAssertEqual(before.profileData[me]?.defaultReaderSettings.background, .black)
    }

    /// A book theme set to Automatic (Sepia while light) comes back after a
    /// restart; book settings saved before it keep their fixed theme.
    func testBookThemeAutomaticSurvivesARestart() throws {
        let me = "0E5B8C3A-1111-4A7B-9C3D-000000000001"
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-14-book-theme-automatic"))
        let book = try XCTUnwrap(state.profileData[me]?.bookSettings)
        XCTAssertTrue(book.automaticTheme)
        XCTAssertEqual(book.lightTheme, .sepia)
        XCTAssertEqual(book.theme(appIsDark: true), .dark)
        XCTAssertEqual(book.theme(appIsDark: false), .sepia)
        let (before, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-14-background-automatic"))
        let saved = try XCTUnwrap(before.profileData[me]?.bookSettings)
        XCTAssertFalse(saved.automaticTheme)
        XCTAssertEqual(saved.theme(appIsDark: true), .sepia)
    }

    /// Character and Word Spacing come back after a restart; book
    /// settings saved before them read as Normal.
    func testBookTextSpacingSurvivesARestart() throws {
        let me = "0E5B8C3A-1111-4A7B-9C3D-000000000001"
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-14-book-text-spacing"))
        let book = try XCTUnwrap(state.profileData[me]?.bookSettings)
        XCTAssertEqual(book.characterSpacing, .wide)
        XCTAssertEqual(book.wordSpacing, .wider)
        let (before, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-13-shelf-direction"))
        let saved = try XCTUnwrap(before.profileData[me]?.bookSettings)
        XCTAssertEqual(saved.characterSpacing, .normal)
        XCTAssertEqual(saved.wordSpacing, .normal)
        XCTAssertEqual(saved.lineSpacing, .relaxed)
    }

    /// The book text settings and a series' own come back after a
    /// restart; book settings saved before them read as they did.
    func testBookStyleSurvivesARestart() throws {
        let me = "0E5B8C3A-1111-4A7B-9C3D-000000000001"
        let series = SeriesRef(serverID: try XCTUnwrap(UUID(uuidString: "5A1D2C3B-AAAA-4E5F-8A9B-00000000000A")), seriesID: "12")
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-21-book-style"))
        let book = try XCTUnwrap(state.profileData[me]?.bookSettings)
        XCTAssertEqual(book.theme(appIsDark: true), .gray)
        XCTAssertEqual(book.margins, .wide)
        let own = book.resolved(for: series, appIsDark: true)
        XCTAssertEqual(own.theme, .black)
        XCTAssertEqual(own.margins, .narrow)
        XCTAssertFalse(own.boldText)
        let (before, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-21-list-favorite-offer"))
        let old = try XCTUnwrap(before.profileData[me]?.bookSettings)
        XCTAssertEqual(old.darkTheme, .dark)
        XCTAssertTrue(old.publisherStyles)
        XCTAssertTrue(old.hyphenation)
        XCTAssertFalse(old.boldText)
        XCTAssertEqual(old.margins, .normal)
        XCTAssertEqual(old.firstLineIndent, .automatic)
    }

    /// The PDF default comes back after a restart; a profile saved before it
    /// (or that never changed it) opens PDFs as it did.
    func testPDFDefaultsSurviveARestart() throws {
        let me = try XCTUnwrap(UUID(uuidString: "0E5B8C3A-1111-4A7B-9C3D-000000000001"))
        var pdf = SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "atlas"), title: "Atlas", coverURL: nil)
        pdf.format = .pdf
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-21-pdf-defaults"))
        let new = state.readerSettings(for: pdf, profile: me)
        XCTAssertEqual(new.background, .white)
        XCTAssertEqual(new.fit, .width)
        XCTAssertTrue(new.dimsInDarkMode)
        XCTAssertEqual(new.direction, .leftToRight)
        XCTAssertEqual(state.profileData[me.uuidString]?.defaultReaderSettings.background, .black)
        let (before, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-21-book-style"))
        XCTAssertNil(before.profileData[me.uuidString]?.pdfReaderSettings)
        XCTAssertEqual(before.readerSettings(for: pdf, profile: me),
                       before.profileData[me.uuidString]?.defaultReaderSettings.with(\.direction, .leftToRight))
    }

    /// Favorites in Random order keep their shuffle after a restart.
    func testFavoritesRandomSurvivesARestart() throws {
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-13-favorites-random"))
        let me = try XCTUnwrap(UUID(uuidString: "0E5B8C3A-1111-4A7B-9C3D-000000000001"))
        XCTAssertEqual(state.favoritesSort(profile: me), FavoritesSort(key: .random, ascending: true, seed: 8675310))
    }

    /// Start Reading's choices (Settings > Lists and a list's own) come back
    /// after a restart.
    func testStartReadingChoicesSurviveARestart() throws {
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-13-start-reading"))
        let me = try XCTUnwrap(UUID(uuidString: "0E5B8C3A-1111-4A7B-9C3D-000000000001"))
        XCTAssertFalse(state.readingListDefaultSkipsFinished(profile: me))
        let lists = state.readingLists(profile: me)
        let rainy = try XCTUnwrap(lists.first { $0.name == "Rainy Day Rereads" })
        XCTAssertEqual(rainy.skipsFinished, true)
        XCTAssertTrue(state.readingListSkipsFinished(rainy.id, profile: me))
        let other = try XCTUnwrap(lists.first { $0.name != "Rainy Day Rereads" })
        XCTAssertFalse(state.readingListSkipsFinished(other.id, profile: me), "follows the profile's default")
    }

    /// When a list moves on to its next series (Settings > Lists and a
    /// list's own) comes back after a restart; older data moves on after
    /// the last chapter.
    func testListMoveOnSurvivesARestart() throws {
        let me = try XCTUnwrap(UUID(uuidString: "0E5B8C3A-1111-4A7B-9C3D-000000000001"))
        let (old, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-21-auto-download-offer"))
        XCTAssertEqual(old.readingListDefaultMoveOnAfter(profile: me), ListMoveOn.afterLastChapter)
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-21-list-move-on"))
        XCTAssertEqual(state.readingListDefaultMoveOnAfter(profile: me), 5)
        let lists = state.readingLists(profile: me)
        let rainy = try XCTUnwrap(lists.first { $0.name == "Rainy Day Rereads" })
        XCTAssertEqual(state.readingListMoveOnAfter(rainy.id, profile: me), 2)
        let other = try XCTUnwrap(lists.first { $0.name != "Rainy Day Rereads" })
        XCTAssertEqual(state.readingListMoveOnAfter(other.id, profile: me), 5, "follows the profile's default")
    }

    /// Don't Ask Again on "Also Add to Favorites?" stays after a restart.
    func testListFavoriteOfferChoiceSurvivesARestart() throws {
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-21-list-favorite-offer"))
        let me = try XCTUnwrap(UUID(uuidString: "0E5B8C3A-1111-4A7B-9C3D-000000000001"))
        XCTAssertFalse(state.readingListOffersFavorites(profile: me))
    }

    /// A favorite's new chapters show at once after a restart.
    func testFavoriteUpdatesSurviveARestart() throws {
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-21-favorite-updates"))
        let me = try XCTUnwrap(UUID(uuidString: "0E5B8C3A-1111-4A7B-9C3D-000000000001"))
        let update = try XCTUnwrap(state.favoriteUpdates(profile: me, now: Date(timeIntervalSinceReferenceDate: 785_000_600)).first)
        XCTAssertEqual(update.series.title, "Tidewater Notes")
        XCTAssertEqual(update.summaryLine, "2 new · Vol. 8–9")
        XCTAssertFalse(update.nextIsNew)
        let (arrivals, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-24-favorite-arrivals"))
        XCTAssertEqual(arrivals.newChaptersByWeek(arrivals.favorites(profile: me), now: Date(timeIntervalSinceReferenceDate: 785_000_600))
            .map(\.seconds), [3])
        let (steady, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-24-release-rhythm"))
        XCTAssertEqual(steady.upcomingChapters(steady.favorites(profile: me), now: Date(timeIntervalSinceReferenceDate: 785_000_600))
            .map(\.every), [7])
        let (rested, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-24-rest-days"))
        XCTAssertEqual(rested.goals(profile: me).restDays, 2)
        let (learner, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-24-japanese-goal"))
        XCTAssertEqual(learner.goals(profile: me).japanesePages, 20)
    }

    /// A Stump server on its own API loads beside a catalog added as OPDS,
    /// which stays OPDS.
    func testStumpServerLoadsBesideOPDS() throws {
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-21-stump"))
        XCTAssertEqual(state.servers.suffix(2).map(\.kind), [.opds, .stump])
        XCTAssertEqual(state.servers.suffix(2).map(\.baseURL.absoluteString),
                       ["http://opds.local/opds", "http://stump.local:10801"])
    }

    /// A smart list saved before Only Favorites keeps to Favorites; one
    /// with it off stays off.
    func testSmartListScopeSurvivesARestart() throws {
        let me = try XCTUnwrap(UUID(uuidString: "0E5B8C3A-1111-4A7B-9C3D-000000000001"))
        let (old, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-21-sort-order"))
        XCTAssertEqual(old.readingLists(profile: me).compactMap(\.rules?.onlyFavorites), [true])
        let (state, _) = try decodeState(SavedJSON.load("appstate-v1-2026-12-23-smart-list-library"))
        XCTAssertEqual(state.readingLists(profile: me).compactMap(\.rules?.onlyFavorites), [false])
    }

    /// Fails when the code saves a field the newest fixture doesn't have:
    /// add a new fixture with it (see the top of this file).
    func testNewestFixtureCoversEveryField() throws {
        let data = try SavedJSON.load(SavedFormats.newestAppState)
        let (state, _) = try decodeState(data)
        // A library's level reaches a filter from `ContentRules` for one
        // server at a time; it's never saved in the filter itself.
        // `SeriesSummary.chaptersRead` is fresh progress for posters, kept
        // only in memory (not in its `CodingKeys`); the check below shows
        // nothing new is written. So are `.writers` and `.artists`, roles
        // for Search. `LibraryFilter.publishers`, `.formats`, `.missing`,
        // `.years` and `.languages` belong to
        // Browse pages, `.authors` to smart lists; never encoded.
        let unset = FieldPresence.unsetFields(in: state)
            .subtracting(["ContentFilter.hiddenCategoryIDs", "ContentFilter.blurredCategoryIDs",
                          "ContentFilter.mildCategoryLevels", "SeriesSummary.chaptersRead",
                          "SeriesSummary.writers", "SeriesSummary.artists",
                          "LibraryFilter.publishers", "LibraryFilter.formats", "LibraryFilter.missing",
                          "LibraryFilter.years", "LibraryFilter.languages", "LibraryFilter.authors"])
        XCTAssertEqual(unset, [], "Fields \(unset.sorted()) aren't set anywhere in \(SavedFormats.newestAppState). "
                       + "Add a fixture of today's saved state that sets them (see SavedDataUpgradeTests).")
        let written = SavedJSON.fieldPaths(try reencoded(state))
        let missing = written.subtracting(SavedJSON.fieldPaths(try SavedJSON.parse(data)))
        XCTAssertEqual(missing, [], "The app now saves \(missing.sorted()), which no fixture has. "
                       + "Add a fixture of today's saved state (see SavedDataUpgradeTests).")
    }

    // MARK: Other saved data

    /// Servers shared by every Apple TV user (user-independent keychain).
    /// If this can't be read, the next launch writes an empty directory
    /// over it, dropping every other user's servers and logins.
    func testSharedServerDirectory() throws {
        // v2 adds a server's `alternateURLs` (#34), v3 the levels every
        // profile shares (`contentRules`), v4 the libraries set to Not
        // Tracked (`contentRules.untrackedCategories`), v5 the Not on Home
        // and Blurred levels (`genreLevels`, `tagLevels`, #284), v6 the
        // libraries marked Adult (`contentRules.adultCategories`). Only the
        // newest has to cover every field.
        for name in ["shared-servers-v1", "shared-servers-v2", "shared-servers-v3", "shared-servers-v4", "shared-servers-v5",
                     "shared-servers-v6"] {
            try checkFormat(name, as: SharedServerDirectory.self,
                            required: ["servers[].id", "servers[].kind", "servers[].baseURL"],
                            unknownLosses: ["servers[].kind"], coversEveryField: name == "shared-servers-v6",
                            // Servers for one profile only never join the directory.
                            neverWritten: ["ServerConfig.onlyForProfileID",
                                           "ContentFilter.hiddenCategoryIDs", "ContentFilter.blurredCategoryIDs",
                                           "ContentFilter.mildCategoryLevels"])
            let dir = try JSONDecoder().decode(SharedServerDirectory.self, from: SavedJSON.load(name))
            XCTAssertEqual(dir.servers.map(\.kind), [.kavita, .suwayomi, .komga], name)
        }
        let v3 = try JSONDecoder().decode(SharedServerDirectory.self, from: SavedJSON.load("shared-servers-v3"))
        XCTAssertEqual(v3.contentRules?.filter.level(ofGenre: "Romance"), .blurred)
        XCTAssertEqual(v3.contentRules?.level(ofCategory: "2", server: UUID(uuidString: F.kavitaID)!), .hidden)
        XCTAssertEqual(v3.contentRules?.untrackedCategoryIDs(server: UUID(uuidString: F.kavitaID)!), [])
        let v4 = try JSONDecoder().decode(SharedServerDirectory.self, from: SavedJSON.load("shared-servers-v4"))
        XCTAssertEqual(v4.contentRules?.untrackedCategoryIDs(server: UUID(uuidString: F.kavitaID)!), ["4"])
        XCTAssertEqual(v4.contentRules?.level(ofCategory: "2", server: UUID(uuidString: F.kavitaID)!), .hidden)
        let v5 = try JSONDecoder().decode(SharedServerDirectory.self, from: SavedJSON.load("shared-servers-v5"))
        XCTAssertEqual(v5.contentRules?.filter.level(ofGenre: "Romance"), .blurred, "saved Blurred stays Blurred and Locked")
        XCTAssertEqual(v5.contentRules?.filter.level(ofGenre: "Thriller"), .coverBlurred)
        XCTAssertEqual(v5.contentRules?.filter.level(ofTag: "Spoilers"), .offHome)
        XCTAssertEqual(v5.contentRules?.level(ofCategory: "4", server: UUID(uuidString: F.kavitaID)!), .coverBlurred)
        XCTAssertEqual(v5.contentRules?.untrackedCategoryIDs(server: UUID(uuidString: F.kavitaID)!), ["4"])
        XCTAssertEqual(v5.contentRules?.adultCategoryIDs(server: UUID(uuidString: F.kavitaID)!), [], "none marked before Adult existed")
        let v6 = try JSONDecoder().decode(SharedServerDirectory.self, from: SavedJSON.load("shared-servers-v6"))
        XCTAssertEqual(v6.contentRules?.adultCategoryIDs(server: UUID(uuidString: F.kavitaID)!), ["5"])
        let v2 = try JSONDecoder().decode(SharedServerDirectory.self, from: SavedJSON.load("shared-servers-v2"))
        XCTAssertNil(v2.contentRules)
        XCTAssertEqual(v2.servers.first?.alternateURLs, [URL(string: "https://manga.example.com/kavita")!])
        let dir = try JSONDecoder().decode(SharedServerDirectory.self, from: SavedJSON.load("shared-servers-v1"))
        XCTAssertEqual(dir.removedServerIDs.count, 1)
        XCTAssertEqual(dir.credential(for: UUID(uuidString: F.kavitaID)!)?.apiKey, "fixture-kavita-key")
        XCTAssertEqual(dir.credential(for: UUID(uuidString: F.suwayomiID)!)?.suwayomiLogin, .token)
    }

    func testSharedServerDirectoryKeepsGoodServersNextToABadOne() throws {
        let original = try SavedJSON.parse(SavedJSON.load("shared-servers-v1"))
        let damaged = SavedJSON.replacing("servers[].baseURL", in: original) { value in
            (value as? String) == "http://suwayomi.local:4567" ? 42 : value
        }
        let dir = try JSONDecoder().decode(SharedServerDirectory.self, from: SavedJSON.data(damaged))
        XCTAssertEqual(dir.servers.map(\.kind), [.kavita, .komga])
        XCTAssertEqual(dir.credentials.count, 2)
    }

    /// Logins (keychain). Never shown in a fixture with real values.
    func testCredentials() throws {
        try checkFormat("credentials-v1", as: [ServerCredential].self, required: [], unknownLosses: [])
        let logins = try JSONDecoder().decode([ServerCredential].self, from: SavedJSON.load("credentials-v1"))
        XCTAssertEqual(logins.first?.apiKey, "fixture-kavita-key")
        XCTAssertEqual(logins.last?.suwayomiLogin, .basic)
    }

    /// Where each book was left inside a section.
    func testBookPositions() throws {
        // v2 adds the paragraph sent to the server (`sentPath`).
        for name in ["book-positions-v1", "book-positions-v2"] {
            try checkFormat(name, as: [String: BookPosition].self,
                            required: ["*.section"], unknownLosses: [], coversEveryField: name == "book-positions-v2",
                            via: BookPositionStore.decode)
        }
        let backing = InMemoryKeyValueStore()
        backing.set(try SavedJSON.load("book-positions-v1"), forKey: BookPositionStore.key)
        let store = BookPositionStore(backing: backing)
        let me = UUID(uuidString: F.meID)!
        let chapter = Chapter(id: "v3", seriesRef: SeriesRef(serverID: UUID(uuidString: "5A1D2C3B-CCCC-4E5F-8A9B-00000000000C")!,
                                                            seriesID: "k-55"), title: "Volume 3", number: 3, pageCount: 20)
        XCTAssertEqual(store.position(profile: me, chapter: chapter)?.fraction, 0.375)
    }

    func testOneBadBookPositionCostsOnlyThatOne() throws {
        let original = try SavedJSON.parse(SavedJSON.load("book-positions-v1"))
        guard var object = original as? [String: Any] else { return XCTFail("not an object") }
        object["junk"] = ["section": "not a number"]
        let positions = BookPositionStore.decode(try SavedJSON.data(object))
        XCTAssertEqual(positions.count, 2)
    }

    /// Tracker accounts (not the tokens: those are in the Keychain), links
    /// from series to tracker entries, and queued tracker pushes.
    func testTrackers() throws {
        // A tracker this build doesn't know can't be shown or pushed to.
        // v2 adds the books queued for Hardcover (`Target.books`), v3 a rating (`Target.stars`).
        for (name, trackers) in [("trackers-v1", ["anilist", "myanimelist"]), ("trackers-v2", ["anilist", "myanimelist", "hardcover"]),
                                 ("trackers-v3", ["anilist", "myanimelist", "hardcover"])] {
            let services = Set(trackers.flatMap { ["*.accounts.\($0).service", "*.links.*.\($0).service"] } + ["*.pending[].service"])
            try checkFormat(name, as: [String: TrackerProfileData].self,
                            required: services.union(trackers.map { "*.links.*.\($0).mediaID" })
                                .union(["*.pending[].seriesKey", "*.pending[].mediaID", "*.pending[].target"]),
                            unknownLosses: services, coversEveryField: name == "trackers-v3", via: TrackerStore.decode)
        }
        let v2 = try XCTUnwrap(TrackerStore.decode(SavedJSON.load("trackers-v2"))[F.meID])
        XCTAssertEqual(v2.pending.map(\.target.books), [nil, [1, 2]])
        let v3 = try XCTUnwrap(TrackerStore.decode(SavedJSON.load("trackers-v3"))[F.meID])
        XCTAssertEqual(v3.pending.map(\.target.stars), [4, nil])
        let backing = InMemoryKeyValueStore()
        backing.set(try SavedJSON.load("trackers-v1"), forKey: TrackerStore.key)
        let data = TrackerStore(backing: backing).data(profile: UUID(uuidString: F.meID)!)
        XCTAssertTrue(data.isActive(.aniList))
        XCTAssertFalse(data.isActive(.myAnimeList))
        XCTAssertFalse(data.updatesAutomatically)
        let ref = SeriesRef(serverID: UUID(uuidString: "5A1D2C3B-AAAA-4E5F-8A9B-00000000000A")!, seriesID: "12")
        XCTAssertEqual(data.links(for: ref)[.aniList]?.mediaID, 30013)
        XCTAssertEqual(data.pending.first?.target, TrackerProgress.Target(chapters: 14, volumes: 2))
    }

    func testOneBadTrackerLinkCostsOnlyThatLink() throws {
        let original = try SavedJSON.parse(SavedJSON.load("trackers-v1"))
        guard var all = original as? [String: Any], var me = all[F.meID] as? [String: Any],
              var links = me["links"] as? [String: Any],
              var series = links["5A1D2C3B-AAAA-4E5F-8A9B-00000000000A|12"] as? [String: Any] else { return XCTFail("shape") }
        series["anilist"] = ["service": "anilist", "mediaID": "not a number"]
        links["5A1D2C3B-AAAA-4E5F-8A9B-00000000000A|12"] = series
        me["links"] = links
        all[F.meID] = me
        let decoded = TrackerStore.decode(try SavedJSON.data(all))
        let kept = decoded[F.meID]?.links["5A1D2C3B-AAAA-4E5F-8A9B-00000000000A|12"]
        XCTAssertEqual(kept?.keys.sorted(), ["myanimelist"])
        XCTAssertEqual(decoded[F.meID]?.accounts.count, 2)
    }

    /// The iCloud offline queue: changes not yet uploaded.
    func testSyncJournal() throws {
        try checkFormat("sync-journal-v1", as: SyncJournal.self,
                        required: ["pending.*.key", "pending.*.kind", "deviceID"],
                        // Opaque bytes, not a value a build interprets.
                        unknownLosses: ["pending.*.payload"])
        let journal = try JSONDecoder().decode(SyncJournal.self, from: SavedJSON.load("sync-journal-v1"))
        XCTAssertEqual(journal.deviceID, "7C0FFEE0-0000-4000-8000-000000000001")
        XCTAssertEqual(journal.pending.count, 4)
        XCTAssertTrue(journal.pending.values.contains { $0.isDeleted })
    }

    /// Which Google Drive files this device wrote and read.
    func testSyncDriveFile() throws {
        try checkFormat("sync-drive-file-v1", as: GoogleDriveSyncStore.Saved.self, required: [], unknownLosses: [])
        // A state this build doesn't know never makes a second file.
        let unknown = Data(#"{"id":"x","state":"paused"}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(GoogleDriveSyncStore.Saved.self, from: unknown).state, .saved)
    }

    // MARK: Cover addresses

    /// The newest snapshot with `apiKey` in its Kavita covers' addresses: it
    /// leaves the saved text and nothing else does, and what the app writes
    /// from that state holds none.
    func testCoverKeysLeaveTheSavedState() throws {
        let coverKey = "apiKey=fixture-kavita-key&"
        let saved = String(decoding: try SavedJSON.load("appstate-v1-2026-12-21-cover-keys"), as: UTF8.self)
        XCTAssertEqual(saved.components(separatedBy: coverKey).count - 1, 3)
        let backing = InMemoryKeyValueStore()
        backing.set(Data(saved.utf8), forKey: StateStore.key)
        let store = StateStore(backing: backing)
        let state = store.load()

        let clean = saved.replacingOccurrences(of: coverKey, with: "")
        XCTAssertEqual(store.lastLoad, .decoded)
        XCTAssertEqual(backing.data(forKey: StateStore.key).map { String(decoding: $0, as: UTF8.self) }, clean)
        XCTAssertEqual(state, try decodeState(Data(clean.utf8)).0)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = TopShelfStore(directory: folder)
        var reader = state
        reader.activeProfileID = try XCTUnwrap(state.profiles.first { !state.favorites(profile: $0.id).isEmpty }).id
        let snapshot = TopShelfSnapshot.make(from: reader, hidden: Dictionary(uniqueKeysWithValues: state.servers.map { ($0.id, []) }))
        XCTAssertFalse(snapshot.covers.isEmpty)
        try shelf.save(snapshot)
        for (name, data) in ["state": try JSONEncoder().encode(state), "backup": MangaBackup.export(state: state),
                             "Top Shelf": try Data(contentsOf: shelf.snapshotURL)] {
            XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("fixture-kavita-key"), name)
        }
    }

    /// A backup file restores into a fresh install: one exported by this
    /// version (`backup-v3`) brings back everything, and older ones
    /// (`backup-v1`, from before Home's Continue Reading style, with
    /// Continue Reading as posters; `backup-v2`, from before sparse series
    /// reader settings) everything they hold. All three predate See All's
    /// list, the removal of "On Cover" and the Stump server, which the
    /// newest state has.
    func testBackupRestoresIntoAFreshInstall() throws {
        // v1 and v2 predate sparse series reader settings and lack the
        // newest fixture's second series override; v3 was exported from it.
        let sparse = "5A1D2C3B-CCCC-4E5F-8A9B-00000000000C|k-55"
        for name in ["backup-v1", "backup-v2", "backup-v3"] {
            let missingOverrides: Set<String> = name == "backup-v3" ? [] : [sparse]
            let records = try MangaBackup.parse(SavedJSON.load(name))
            XCTAssertFalse(records.isEmpty, name)
            let (saved, _) = try decodeState(SavedJSON.load(SavedFormats.newestAppState))
            var fresh = AppState.initial()
            let patch = MangaBackup.restorePatch(state: fresh, backup: records)
            SyncMapper.apply(patch, to: &fresh)

            XCTAssertEqual(Set(fresh.servers.map(\.id)), Set(saved.servers.filter { $0.kind != .stump }.map(\.id)), name)
            XCTAssertTrue(Set(saved.profiles.map(\.name)).isSubset(of: Set(fresh.profiles.map(\.name))), name)
            for profile in saved.profiles {
                guard let restored = fresh.profiles.first(where: { $0.name == profile.name }) else { continue }
                let before = saved.profileData[profile.id.uuidString] ?? ProfileData()
                let after = fresh.profileData[restored.id.uuidString] ?? ProfileData()
                XCTAssertEqual(Set(after.favorites.map(\.series.ref)), Set(before.favorites.map(\.series.ref)), profile.name)
                for (key, p) in before.progress {
                    XCTAssertEqual(after.progress[key]?.chapterID, p.chapterID, "\(profile.name) \(key)")
                    XCTAssertEqual(after.progress[key]?.page, p.page, "\(profile.name) \(key)")
                    XCTAssertTrue(p.readChapterIDs.isSubset(of: after.progress[key]?.readChapterIDs ?? []), key)
                }
                XCTAssertEqual(after.readerOverrides.keys.sorted(),
                               before.readerOverrides.keys.filter { !missingOverrides.contains($0) }.sorted(),
                               "\(name) \(profile.name)")
                for (key, override) in after.readerOverrides where !override.isLegacyFullCopy {
                    XCTAssertEqual(override, before.readerOverrides[key], "\(name) \(key)")
                }
                var expected = before.browse?.home
                // Every backup predates See All's list (2026-12-08), and
                // their "On Cover" server name reads as Under Title.
                expected?.seeAllLayout = .grid
                expected?.serverLabel = .underTitle
                if name == "backup-v1", let restoredHome = after.browse?.home {
                    // Not in a v1 backup: the restored layout keeps the default.
                    XCTAssertEqual(restoredHome.continueReadingStyle, .posters, profile.name)
                    expected?.continueReadingStyle = .posters
                }
                XCTAssertEqual(after.browse?.home, expected, "\(name) \(profile.name)")
            }
        }
    }

    // MARK: Helpers

    /// The three field checks of the `AppState` tests for another saved
    /// format: it loads, a missing field falls back, an unknown value
    /// loses nothing else.
    private func checkFormat<T: Codable>(_ name: String, as type: T.Type, required: Set<String>,
                                         unknownLosses: Set<String>,
                                         coversEveryField: Bool = true,
                                         neverWritten: Set<String> = [],
                                         via decode: ((Data) -> T?)? = nil,
                                         file: StaticString = #filePath, line: UInt = #line) throws {
        let decodeValue: (Data) -> T? = decode ?? { try? JSONDecoder().decode(T.self, from: $0) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func reencode(_ value: T) throws -> Any { try SavedJSON.parse(encoder.encode(value)) }

        let original = try SavedJSON.parse(SavedJSON.load(name))
        let value = try XCTUnwrap(decodeValue(try SavedJSON.data(original)), "\(name) doesn't load", file: file, line: line)
        let baseline = try reencode(value)
        XCTAssertEqual(SavedJSON.losses(before: original, after: baseline), [], name, file: file, line: line)
        if coversEveryField {
            let unset = FieldPresence.unsetFields(in: value).subtracting(neverWritten)
            XCTAssertEqual(unset, [], "\(name) doesn't set \(unset.sorted()): add a newer fixture", file: file, line: line)
        }

        for path in SavedJSON.fieldPaths(original).sorted() where !required.contains(path) {
            let dropped = SavedJSON.removing(path, from: original)
            guard let after = decodeValue(try SavedJSON.data(dropped)) else {
                XCTFail("\(name) doesn't load without \(path)", file: file, line: line)
                continue
            }
            XCTAssertEqual(try SavedJSON.canonical(SavedJSON.removing(path, from: reencode(after))),
                           try SavedJSON.canonical(SavedJSON.removing(path, from: baseline)),
                           "\(name): dropping \(path) changed other saved data", file: file, line: line)
        }
        for (path, values) in SavedJSON.stringLeaves(original) {
            guard !values.allSatisfy({ UUID(uuidString: $0) != nil }), !unknownLosses.contains(path) else { continue }
            let changed = SavedJSON.replacing(path, in: original, with: SavedFormats.unknownValues())
            guard let after = decodeValue(try SavedJSON.data(changed)) else {
                XCTFail("\(name) doesn't load with an unknown value at \(path)", file: file, line: line)
                continue
            }
            XCTAssertEqual(SavedJSON.losses(before: original, after: try reencode(after)), [],
                           "\(name): an unknown value at \(path) lost entries", file: file, line: line)
        }
    }
}
