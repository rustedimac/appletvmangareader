import Foundation
import MangaCore

/// Browsing preferences for the active profile (see `BrowsePreferences`).
extension AppModel {
    var browsePreferences: BrowsePreferences { state.browse(profile: activeProfile.id) }

    func updateBrowse(_ body: (inout BrowsePreferences) -> Void) {
        let profile = activeProfile.id
        update { $0.updateBrowse(profile: profile, body) }
    }

    var homeLayout: HomeLayout { browsePreferences.home }
    /// The profile's poster size (Normal or Large), which is also the
    /// layout of libraries that don't set their own.
    var gridDensity: GridDensity { browsePreferences.gridDensity }
    /// Where posters name their server in rows that mix servers.
    var posterServerLabel: PosterServerLabel { homeLayout.serverLabel }
    /// Posters (default) or cards for Home's Continue Reading row.
    var continueReadingStyle: ContinueReadingStyle { homeLayout.continueReadingStyle }

    // MARK: Libraries

    func libraryOptions(_ server: ServerConfig, _ category: MangaCategory) -> LibraryOptions {
        browsePreferences.options(for: LibraryKey(serverID: server.id, categoryID: category.id))
    }

    /// The library's options with its unset sort, grid order and filter
    /// taken from Library Defaults. Use this for the grid.
    func resolvedLibraryOptions(_ server: ServerConfig, _ category: MangaCategory) -> LibraryOptions {
        browsePreferences.resolvedOptions(for: LibraryKey(serverID: server.id, categoryID: category.id))
    }

    var libraryDefaults: LibraryDefaults { browsePreferences.libraryDefaults }

    func updateLibraryDefaults(_ body: (inout LibraryDefaults) -> Void) {
        updateBrowse { prefs in
            var defaults = prefs.libraryDefaults
            body(&defaults)
            defaults.filter = defaults.filter.forDefault
            prefs.libraryDefaults = defaults
        }
    }

    func setLibraryOptions(_ options: LibraryOptions, _ server: ServerConfig, _ category: MangaCategory) {
        updateBrowse { $0.setOptions(options, for: LibraryKey(serverID: server.id, categoryID: category.id)) }
    }

    /// Changes one of the library's own options (its override of Library
    /// Defaults). Applies at once: the grid reloads from the new options.
    func updateLibraryOptions(_ server: ServerConfig, _ category: MangaCategory,
                              _ body: (inout LibraryOptions) -> Void) {
        var options = libraryOptions(server, category)
        body(&options)
        setLibraryOptions(options, server, category)
    }

    /// List or grid size for the library: its own, else the profile's.
    func libraryDisplay(_ server: ServerConfig, _ category: MangaCategory) -> GridDensity {
        libraryOptions(server, category).display ?? gridDensity
    }

    // MARK: Random order

    /// The seed the library's Random order uses this run.
    func shuffleSeed(_ server: ServerConfig, _ category: MangaCategory) -> UInt64 {
        let key = LibraryKey(serverID: server.id, categoryID: category.id).storageKey
        return shuffleSeeds[key] ?? launchShuffleSeed
    }

    /// Sorts the library in Random order, or reshuffles it with a new seed
    /// when it already is.
    func reshuffle(_ server: ServerConfig, _ category: MangaCategory) {
        let key = LibraryKey(serverID: server.id, categoryID: category.id).storageKey
        shuffleSeeds[key] = RandomOrder.newSeed()
        if resolvedLibraryOptions(server, category).sort != .random {
            updateLibraryOptions(server, category) { $0.sort = .random }
        }
    }

    // MARK: Whole category (Random and Author order)

    /// The category's series in title order, for the sorts no server can
    /// page through (Random, Author). Loaded once a run for each login,
    /// content filter and library filter, so going back to the library or
    /// switching between the two sorts doesn't load it again. With
    /// `authors`, authors the listing left out are filled in too.
    /// `progress` gets the series loaded so far, then nil while authors
    /// are looked up.
    func wholeCategory(_ server: ServerConfig, _ category: MangaCategory, filter: LibraryFilter, authors: Bool,
                       progress: (Int?) async -> Void) async throws -> WholeCategoryList {
        let key = "\(clientKey(for: server))|\(credentialRevision)|\(category.id)|\(filter.key)"
        let client = client(for: server)
        var whole: WholeCategoryList
        if let cached = wholeCategories[key] {
            whole = cached
        } else {
            let parallel = client.loadsPagesInParallel ? WholeCategory.parallelPages : 1
            let loaded = try await WholeCategory.load(parallel: parallel, fetch: { page, size in
                try await client.series(in: category, page: page, pageSize: size, sort: .titleAscending, filter: filter)
            }, progress: { await progress($0) })
            whole = WholeCategoryList(series: loaded.series, truncated: loaded.truncated)
            // shortcut: keeps up to 4 libraries' lists (each up to 50,000 series), then starts over; evict the oldest if people switch among more.
            if wholeCategories.count >= 4 { wholeCategories.removeAll() }
            wholeCategories[key] = whole
        }
        // Authors are a nicety: a failed lookup still sorts what's known,
        // and the next Author sort tries again.
        if authors, !whole.hasAuthors { await progress(nil) }
        if authors, !whole.hasAuthors, let filled = try? await client.withAuthors(whole.series, in: category) {
            try Task.checkCancellation()
            whole.series = filled
            whole.hasAuthors = true
            wholeCategories[key] = whole
        }
        return whole
    }

    // MARK: Reader settings by library

    /// The series' own reader settings, else its library's style on top of
    /// the profile default.
    func readerSettings(for series: SeriesSummary) -> ReaderSettings {
        state.readerSettings(for: series, profile: activeProfile.id)
    }

    /// Saves a change made in the reader: only the settings that changed
    /// become the series' own; the rest keep following the default.
    func recordReaderSettingsChange(from old: ReaderSettings, to new: ReaderSettings, for series: SeriesSummary) {
        let profile = activeProfile.id
        update { $0.recordReaderSettingsChange(from: old, to: new, for: series, profile: profile) }
    }

    /// What "Reset to Default" in the reader goes back to.
    func libraryDefaultReaderSettings(for series: SeriesSummary) -> ReaderSettings {
        state.defaultReaderSettings(for: series, profile: activeProfile.id)
    }

    // MARK: Continue Reading

    func filterContinueReading(_ series: [SeriesSummary]) -> [SeriesSummary] {
        state.filterContinueReading(series, profile: activeProfile.id)
    }

    func removeFromContinueReading(_ ref: SeriesRef) {
        updateBrowse { $0.dismissFromContinueReading(ref, at: Date()) }
    }

    // MARK: Up to Date

    var caughtUpSeries: [SeriesSummary] {
        // Local like Favorites, so the content filter applies here too.
        visibleSeries(state.visibleCaughtUp(profile: activeProfile.id).map(\.series))
    }

    /// Called whenever series detail loads, with the summary the user
    /// navigated with. Saves only when the Up to Date row changes.
    func noteSeriesDetail(_ detail: SeriesDetail, summary: SeriesSummary) {
        var count = SeriesCount(chapters: detail.chapters, seriesFormat: detail.summary.format ?? summary.format)
        count.authors = detail.authors
        seriesCounts.record(count, for: summary.ref)
        noteProgress(of: detail, for: summary.ref)
        var prefs = browsePreferences
        let before = prefs.caughtUp
        prefs.noteCaughtUp(detail, summary: summary, now: Date())
        guard prefs.caughtUp != before else { return }
        let caughtUp = prefs.caughtUp
        updateBrowse { $0.caughtUp = caughtUp }
    }

    /// Drops Up to Date series that Home's feeds show with new chapters.
    func pruneCaughtUp(seenIn feeds: [SeriesSummary]) {
        var prefs = browsePreferences
        guard prefs.pruneCaughtUp(seenIn: feeds) else { return }
        let caughtUp = prefs.caughtUp
        updateBrowse { $0.caughtUp = caughtUp }
    }
}

/// A category's whole series list (`AppModel.wholeCategory`).
struct WholeCategoryList {
    var series: [SeriesSummary]
    /// More than `WholeCategory.maxItems` series: the rest were left out.
    var truncated: Bool
    /// Authors were filled in (`MangaServer.withAuthors`).
    var hasAuthors = false
}
