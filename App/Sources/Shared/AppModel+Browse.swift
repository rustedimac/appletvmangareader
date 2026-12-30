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
    /// page through (Random, Author). Kept for an hour
    /// (`WholeCategory.lifetime`) for each login, content filter and
    /// library filter, so going back to the library or switching between
    /// the two sorts doesn't load it again. With
    /// `authors`, authors the listing left out are filled in too.
    /// `progress` gets the series loaded so far, then nil while authors
    /// are looked up.
    func wholeCategory(_ server: ServerConfig, _ category: MangaCategory, filter: LibraryFilter, authors: Bool,
                       progress: @MainActor (Int?) -> Void) async throws -> WholeCategoryList {
        let key = "\(clientKey(for: server))|\(credentialRevision)|\(category.id)|\(filter.key)"
        let client = client(for: server)
        return try await WholeCategory.list(
            // Reading changes what a progress filter (Unread, In Progress)
            // matches, so that list loads fresh each time.
            cached: filter.readProgress == .any ? wholeCategories[key] : nil,
            // A content filter re-checks hidden series every few minutes
            // (a series newly tagged adult on the server); so does this list.
            lifetime: contentFilter(for: server.id).isActive ? ContentFilteredServer.gateLifetime : WholeCategory.lifetime,
            authors: authors,
            parallel: client.loadsPagesInParallel ? WholeCategory.parallelPages : 1,
            fetch: { page, size in
                try await client.series(in: category, page: page, pageSize: size, sort: .titleAscending, filter: filter)
            },
            fill: { try await client.withAuthors($0, in: category) },
            progress: progress,
            save: { whole in
                // Nor what was typed to find a title: the next letters are another list.
                guard filter.readProgress == .any, filter.title.isEmpty else { return }
                // shortcut: keeps up to 4 libraries' lists (each up to 50,000 series), then starts over; evict the oldest if people switch among more.
                if wholeCategories[key] == nil, wholeCategories.count >= 4 { wholeCategories.removeAll() }
                wholeCategories[key] = whole
            })
    }

    // MARK: Reader settings by library

    /// The series' own reader settings, else its library's style on top of
    /// the profile default.
    func readerSettings(for series: SeriesSummary) -> ReaderSettings {
        state.readerSettings(for: series, profile: activeProfile.id, layout: macLayout)
    }

    /// Saves a change made in the reader: only the settings that changed
    /// become the series' own; the rest keep following the default.
    func recordReaderSettingsChange(from old: ReaderSettings, to new: ReaderSettings, for series: SeriesSummary) {
        let profile = activeProfile.id
        let layout = macLayout
        update { $0.recordReaderSettingsChange(from: old, to: new, for: series, profile: profile, layout: layout) }
    }

    func removeReaderSettings(for series: SeriesSummary) {
        let profile = activeProfile.id
        update { $0.removeReaderSettings(for: series.ref, profile: profile) }
    }

    /// What "Reset to Default" in the reader goes back to.
    func libraryDefaultReaderSettings(for series: SeriesSummary) -> ReaderSettings {
        state.defaultReaderSettings(for: series, profile: activeProfile.id, layout: macLayout)
    }

    // MARK: Continue Reading

    func filterContinueReading(_ series: [SeriesSummary]) -> [SeriesSummary] {
        state.filterContinueReading(series, profile: activeProfile.id)
    }

    /// Also Pick Up Again's remove (`row` names it in the Undo notice): one
    /// removal keeps a series out of both rows until it's read again.
    func removeFromContinueReading(_ ref: SeriesRef, row: HomeRowKind = .continueReading) {
        let profile = activeProfile.id
        let old = browsePreferences.dismissedContinueReading[ref.storageKey]
        updateBrowse { $0.dismissFromContinueReading(ref, at: Date()) }
        offerUndo("Removed from \(row.title)", as: "Remove from \(row.title)",
                  while: { [weak self] in self?.browsePreferences.dismissedContinueReading[ref.storageKey] },
                  redo: { [weak self] _ in self?.removeFromContinueReading(ref, row: row) }) { [weak self] in
            self?.update { $0.updateBrowse(profile: profile) { $0.dismissedContinueReading[ref.storageKey] = old } }
        }
    }

    // MARK: Pick Up Again

    /// Home's Pick Up Again row: started, not read for 60 days, not
    /// finished. Local like Favorites, so only what may show on Home.
    var pickUpAgainSeries: [SeriesSummary] {
        state.pickUpAgain(profile: activeProfile.id, gates: contentGates)
    }

    // MARK: Up to Date

    var caughtUpSeries: [SeriesSummary] {
        // Local like Favorites, so the content filter applies here too.
        visibleSeries(state.visibleCaughtUp(profile: activeProfile.id).map(\.series))
    }

    /// Called whenever series detail loads, with the summary the user
    /// navigated with, and after reading or marking. Saves only when the Up
    /// to Date row changes. `shown`: its cover as it was before (the Mac).
    func noteSeriesDetail(_ detail: SeriesDetail, summary: SeriesSummary, shown: SeriesSummary? = nil) {
        var count = SeriesCount(chapters: detail.chapters, seriesFormat: detail.summary.format ?? summary.format)
        count.authors = detail.authors
        seriesCounts.record(count, for: summary.ref)
        noteProgress(of: detail, for: summary.ref, shown: shown)
        #if targetEnvironment(macCatalyst)
        continueCards.note(detail, for: .init(profile: activeProfile.id, series: summary.ref))
        #endif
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
        guard prefs.pruneCaughtUp(seenIn: feeds, listingIsOwn: { syncsProgress(to: $0.serverID) }) else { return }
        let caughtUp = prefs.caughtUp
        updateBrowse { $0.caughtUp = caughtUp }
    }
}
