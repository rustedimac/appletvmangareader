import Foundation
import MangaCore

/// Bookkeeping for Home's own reloads (`AppModel.homeRefresh`).
struct HomeRefreshState {
    /// When the last reload started. Nil until Home has loaded once.
    var lastStarted: Date?
    /// The reload waiting for the reader's saves to land.
    var afterReading: Task<Void, Never>?
}

/// Keeps Home current without a relaunch (John, 2026-11-29: a series he
/// had just read only showed on Home after reopening the app).
///
/// - While reading, the series goes to the front of Continue Reading from
///   local state alone (`noteReadingOnHome`): no server call.
/// - When the reader closes, or chapters are marked read or unread, Home
///   reloads once the saves have landed (`refreshHomeAfterReading`), from
///   wherever the reader was opened.
/// - Back in the foreground, and every `HomeRefreshPolicy.pollInterval`
///   while Home is on screen, it reloads if its rows are old enough
///   (`reloadHomeIfDue`), which picks up reading on other devices.
extension AppModel {
    /// Seconds between Home's reloads while it is on screen. UI tests
    /// shorten it with `-homePollSeconds`.
    var homePollInterval: TimeInterval {
        let override = UserDefaults.standard.double(forKey: "homePollSeconds")
        return override > 0 ? override : HomeRefreshPolicy.pollInterval
    }

    /// How long Home waits for each server (`HomeLoader.serverTimeout`).
    /// UI tests shorten it with `-homeServerTimeout <seconds>`.
    var homeServerTimeout: Duration {
        let override = UserDefaults.standard.double(forKey: "homeServerTimeout")
        return override > 0 ? .milliseconds(Int(override * 1000)) : HomeLoader.serverTimeout
    }

    /// The most Home waits for queued progress and content-filter lists
    /// before it asks for the feeds. Past it they finish in the background.
    static let homePreparationLimit: Duration = .seconds(2)

    /// Loads every server in parallel and reveals them all at once when
    /// the last one has answered or timed out (John 2026-12-01: "load
    /// everything at once, instead of displaying whatever that gets loaded
    /// first"). Each server gets `homeServerTimeout`; one that doesn't
    /// answer by then is left out and flagged (`ServerIssue`), which puts
    /// the "!" on the Library tab and on its row there. Until the reload is
    /// in, the rows from the last load stay (same servers, libraries and
    /// logins only). A newer reload, or cancelling the calling task, stops
    /// this one.
    func reloadHome() async {
        homeRefresh.lastStarted = Date()
        let key = contentKey
        let servers = self.servers
        // A cold launch shows the rows saved last time while this loads.
        restoreSavedHomeRows()
        let reload = home.beginReload(key: key, order: servers.map(\.id))
        // Queued progress goes up first so Continue Reading is current, and
        // filtered clients cache the hidden ids for the feeds to reuse. A
        // server that doesn't answer mustn't hold Home up here either.
        // Each step's time goes in Settings > Diagnostics > Home Loading.
        let log = AppModel.homeLoadLog
        let preparing = log.mark()
        await Deadline.waitAtMost(Self.homePreparationLimit) { [weak self] in
            await self?.syncPendingProgress()
            await self?.refreshHiddenSeries()
        }
        log.record(.preparation, since: preparing, outcome: "\(servers.count) servers to load")
        guard !Task.isCancelled, home.isCurrent(reload) else { return }
        let sources = servers.map(homeSource(for:))
        var sections: [HomeServerSection] = []
        for await (_, section) in HomeLoader.each(sources, timeout: homeServerTimeout, log: log) {
            guard !Task.isCancelled, home.isCurrent(reload) else { return }
            sections.append(section)
        }
        guard !Task.isCancelled, home.isCurrent(reload) else { return }
        // A failure that doesn't count yet keeps the server's rows from
        // before and asks for a quiet recheck (`ServerHealth`).
        let previous = Dictionary(home.sections(for: key).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        sections = sections.map { section in
            noteHomeResult(section)
            return keepingRows(section, previous: previous[section.id])
        }
        home.apply(sections, for: reload)
        saveHomeRows()
        // The Library's cards show each server's libraries: asked for once,
        // then kept (`LibraryStatsStore`), so they're there with the covers.
        for server in servers where servers.count > 1 && libraryStats(for: server) == nil {
            refreshLibraryStats(for: server)
        }
        // The Top Shelf's Continue Reading includes the servers' rows.
        scheduleTopShelf()
        // An Up to Date series that shows up with unread chapters isn't anymore.
        pruneCaughtUp(seenIn: home.sections.flatMap { $0.rows.flatMap(\.series) })
    }

    /// What Home loads for `server`.
    func homeSource(for server: ServerConfig) -> HomeSource {
        let syncs = syncsProgress(to: server.id)
        return HomeSource(server: client(for: server), includeContinueReading: syncs,
                          localContinueReading: syncs ? [] : localContinueReading(for: server),
                          untrackedCategoryIDs: state.untrackedCategoryIDs(server: server.id),
                          localReadDates: syncs ? state.localReadDates(server: server.id, profile: activeProfile.id) : [:])
    }

    /// Reloads Home when its last reload started at least `minimumAge`
    /// seconds ago; never before Home has loaded once. Returns whether a
    /// server couldn't be reached, or nil when nothing was reloaded.
    @discardableResult
    func reloadHomeIfDue(minimumAge: TimeInterval) async -> Bool? {
        guard !isPickingProfile,
              HomeRefreshPolicy.isDue(lastStarted: homeRefresh.lastStarted, now: Date(), minimumAge: minimumAge)
        else { return nil }
        await reloadHome()
        return home.sections(for: contentKey).contains { $0.issue?.kind == .connection }
    }

    /// The series being read goes to the front of Continue Reading right
    /// away, from what the app already knows. Not for a guest (nothing a
    /// guest reads may stay behind) and not for a series this profile's
    /// content filter keeps off Home.
    func noteReadingOnHome(_ series: SeriesSummary) {
        guard !isGuest, home.key == contentKey, visibleSeries([series]).isEmpty == false else { return }
        // Only written when the rows change, so page turns cost nothing.
        var snapshot = home
        if snapshot.noteReading(series, at: Date()) { home = snapshot }
    }

    /// After reading (or marking chapters): reloads Home in the background
    /// once the saves for `ref` are done, so it is current from wherever
    /// the reader was opened. Calls close together make one reload, and a
    /// reload that started in the meantime (Home coming back on screen)
    /// counts.
    func refreshHomeAfterReading(_ ref: SeriesRef) {
        guard homeRefresh.lastStarted != nil else { return }
        let asked = Date()
        homeRefresh.afterReading?.cancel()
        homeRefresh.afterReading = Task { [weak self] in
            await self?.waitForProgressSaves(ref)
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            if let started = self.homeRefresh.lastStarted, started >= asked { return }
            await self.reloadHome()
        }
    }
}
