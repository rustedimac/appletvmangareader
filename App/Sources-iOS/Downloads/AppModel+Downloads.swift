import Foundation
import MangaCore

extension AppModel {
    /// Sets up `downloads`. UI tests get an empty store of their own each
    /// launch (`-uiTesting` keeps nothing between launches), and with
    /// `-downloadsDemo` pages drawn on the device (`DownloadsDemo`).
    func installDownloads(uiTesting: Bool) {
        guard downloads == nil else { return }
        guard uiTesting else {
            // Pages and books in a background URLSession, so a long queue
            // goes on while the app is suspended (docs/DOWNLOADS.md §4).
            BackgroundFetcher.shared.activate()
            downloads = DownloadManager(model: self, store: DownloadStore(recoveringFor: activeProfile.id),
                                        fetcher: BackgroundFetcher.shared)
            return
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("UITestDownloads", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        let store = DownloadStore(directory: folder)
        // UI tests download in the app process: the demo servers live here,
        // out of a background session's reach. `-downloadsBackgroundSession`
        // uses the real background session (with `-downloadsDemoPageHost`,
        // pages from a server on the Mac) to check downloads go on while the
        // app is suspended.
        let fetcher: DownloadFetching = DownloadsDemo.usesBackgroundSession
            ? BackgroundFetcher.shared
            : ForegroundFetcher(pipeline: DownloadsDemo.isEnabled ? DownloadsDemo.pipeline : .shared,
                                transport: DownloadsDemo.isEnabled ? DownloadsDemo.Transport() : URLSessionTransport())
        if DownloadsDemo.usesBackgroundSession { BackgroundFetcher.shared.activate() }
        let manager = DownloadManager(model: self, store: store, fetcher: fetcher,
                                      settings: DownloadSettings(),
                                      fixedNetwork: DownloadNetwork(isOnline: !DownloadsDemo.hasNoNetwork,
                                                                    isCellular: DownloadsDemo.isCellular))
        manager.holdsQueue = DownloadsDemo.seedsStates
        downloads = manager
        DownloadsDemo.prepareServers(model: self)
        DownloadsDemo.seedLibrary(model: self)
    }

    /// A server's client for a download `profile` asked for: its login and
    /// its libraries, also while someone else, or a guest, is reading.
    func downloadClient(for server: ServerConfig, profile: UUID) -> MangaServer {
        guard profile != activeProfile.id else { return client(for: server) }
        let state = savedState // a guest's own state knows no other profile
        return ContentFilteredServer.wrapping(
            makeClient(server, secrets.credential(profile: profile, server: server.id),
                       state.selectedCategories(profile: profile, server: server.id), transport),
            filter: state.contentFilter(profile: profile, server: server.id))
    }

    /// The series page saved with its downloads, when `error` says the
    /// server couldn't be reached (docs/DOWNLOADS.md §5). The profile's
    /// own progress goes on top: queued pushes for a server it syncs to
    /// (`ProgressSync.reconcile`, latest wins), or its local progress.
    /// Nil when there is no saved copy, the server answered (a deleted or
    /// hidden series keeps its error), or the content filter hides the
    /// series; with a filter on and no gate loaded for the server yet,
    /// that is every series (fail closed).
    func savedSeriesDetail(_ ref: SeriesRef, after error: Error) -> SeriesDetail? {
        guard let downloads, OfflineFallback.allowsSavedCopy(after: error),
              let saved = downloads.savedSeries(ref) ?? (keepsSeriesPage(ref) ? downloads.store.page(ref) : nil),
              !state.hidesServer(ref.serverID, from: activeProfile.id),
              contentLevel(of: saved.summary) != .hidden else { return nil }
        let profile = activeProfile.id
        let resolved: SeriesDetail
        if syncsProgress(to: ref.serverID) {
            resolved = ProgressSync.reconcile(saved, pending: state.pending(ref, profile: profile)).detail
        } else {
            let base = hidesServerProgress(ref.serverID) ? GuestSession.withoutServerProgress(saved) : saved
            resolved = state.applyingLocalProgress(to: base, profile: profile)
        }
        downloads.noteSavedCopy(ref, shown: true)
        return resolved
    }

    /// The server answered: keep the saved copy current for later offline
    /// visits, and the page no longer shows the saved copy.
    func noteServerSeriesDetail(_ detail: SeriesDetail) {
        guard let downloads else { return }
        downloads.noteSavedCopy(detail.summary.ref, shown: false)
        if downloads.keepsSavedCopy(of: detail.summary.ref) {
            downloads.store.saveSeries(detail)
        } else if keepsSeriesPage(detail.summary.ref) {
            downloads.store.savePage(detail)
        }
    }

    /// A favorite or a listed series keeps its page for offline, with no
    /// chapter downloaded (John 2026-12-21).
    func keepsSeriesPage(_ ref: SeriesRef) -> Bool {
        isFavorite(ref) || !state.readingListIDs(containing: ref, profile: activeProfile.id).isEmpty
    }

    /// Fetches a series just favorited or listed, so its page is saved
    /// for offline (`noteServerSeriesDetail`) before the network goes.
    func saveSeriesPage(_ ref: SeriesRef) {
        guard downloads != nil else { return }
        Task { _ = try? await seriesDetail(ref) }
    }

    /// `-downloadsDemo`: the demo servers stop answering, as if switched
    /// off, so a UI test can open a downloaded chapter offline.
    func setDemoServersUnreachable(_ unreachable: Bool) {
        DownloadsDemo.isUnreachable = unreachable
        for server in servers {
            (client(for: server).unfiltered as? SampleLibraryServer)?.isUnreachable = unreachable
        }
    }
}

extension AppModel {
    // MARK: Remove After Reading (docs/DOWNLOADS.md §2)

    var removeAfterReadingDefault: RemoveAfterReading {
        state.removeAfterReadingDefault(profile: activeProfile.id)
    }

    func setRemoveAfterReadingDefault(_ value: RemoveAfterReading) {
        let profile = activeProfile.id
        update { $0.setRemoveAfterReadingDefault(value, profile: profile) }
        downloads?.removeFinished()
    }

    func removeAfterReading(for ref: SeriesRef) -> RemoveAfterReadingChoice {
        state.removeAfterReading(for: ref, profile: activeProfile.id)
    }

    /// Nil: Reset to Default.
    func setRemoveAfterReading(_ value: RemoveAfterReading?, for ref: SeriesRef) {
        let profile = activeProfile.id
        update { $0.setRemoveAfterReading(value, for: ref, profile: profile) }
        downloads?.removeFinished()
    }
}

extension AppModel {
    // MARK: Keep Next Chapters Downloaded (docs/DOWNLOADS.md §2)

    var keepNextUnreadDefault: Int { state.keepNextUnreadDefault(profile: activeProfile.id) }

    func setKeepNextUnreadDefault(_ count: Int) {
        let profile = activeProfile.id
        update { $0.setKeepNextUnreadDefault(count, profile: profile) }
        Task { await keepNextUnreadForAll() }
    }

    func keepNextUnread(for ref: SeriesRef) -> KeepNextUnreadChoice {
        state.keepNextUnread(for: ref, profile: activeProfile.id)
    }

    /// Nil: Reset to Default. Takes effect at once for this series.
    func setKeepNextUnread(_ count: Int?, for ref: SeriesRef, detail: SeriesDetail?) {
        let profile = activeProfile.id
        update { $0.setKeepNextUnread(count, for: ref, profile: profile) }
        if let detail { keepNextUnread(in: detail) }
    }

    /// Queues the next unread chapters of a series loaded from its server,
    /// when the series takes part (`KeepNextUnread.applies`). The queue's
    /// network and space rules decide when they download.
    func keepNextUnread(in detail: SeriesDetail) {
        guard let downloads, downloads.canDownload else { return }
        let ref = detail.summary.ref
        let choice = keepNextUnread(for: ref)
        let hasDownloads = !downloads.entries(of: ref).isEmpty || downloads.index.keepsNext(ref, for: activeProfile.id)
        guard KeepNextUnread.applies(choice, hasDownloads: hasDownloads),
              showsDownload(of: detail.summary) else { return }
        let chapters = KeepNextUnread.chaptersToQueue(detail, count: choice.value, index: downloads.index,
                                                      profile: activeProfile.id)
        if !chapters.isEmpty { downloads.download(chapters, of: detail) }
    }

    /// At foreground and back online: every series that takes part is
    /// loaded (which tops it up through `seriesDetail`). At most 20 series
    /// a time, one after another, so the servers aren't flooded.
    func keepNextUnreadForAll() async {
        guard let downloads, downloads.canDownload else { return }
        let profile = activeProfile.id
        let downloaded = Set(downloads.index.entries(for: profile).map(\.key.seriesRef))
            .union(downloads.index.keptForKeepNext(profile))
        let refs = downloaded.union(state.keepNextUnreadSeries(profile: profile))
            .filter { KeepNextUnread.applies(keepNextUnread(for: $0), hasDownloads: downloaded.contains($0)) }
            .sorted { $0.storageKey < $1.storageKey }
        for ref in refs.prefix(20) {
            guard activeProfile.id == profile else { return }
            // Unreachable servers fall back to the saved copy: nothing to queue then.
            _ = try? await seriesDetail(ref)
        }
    }

    /// Back online or in the foreground again (`DownloadManager.syncIfDue`).
    func syncAfterReconnect() async {
        guard guestSession == nil else { return }
        await syncPendingProgress()
        await syncAllBookmarks()
        // A stop on a ride may be short: the Look-Ahead Cache goes first.
        await topUpLookAheadCache()
        await keepNextUnreadForAll()
        await checkFavoritesForNewChapters()
    }
}

extension AppModel {
    // MARK: Auto-Download New Chapters (docs/DOWNLOADS.md §6e)

    var autoDownloadNewDefault: Bool { state.autoDownloadNewDefault(profile: activeProfile.id) }

    func setAutoDownloadNewDefault(_ on: Bool) {
        let profile = activeProfile.id
        update { $0.setAutoDownloadNewDefault(on, profile: profile) }
        // Turning it on records what each favorite has now, so only
        // chapters added from here on download.
        if on { Task { await checkFavoritesForNewChapters() } }
        NewChaptersRefresh.schedule(model: self)
    }

    /// After favoriting: asks once per profile while Auto-Download is off.
    /// UI tests see it only with `-uiTestingAutoDownloadOffer`, so the
    /// tests that favorite aren't covered by it.
    func offerAutoDownloadIfDue() {
        guard guestSession == nil, state.offersAutoDownload(profile: activeProfile.id),
              !UITestingSeed.isUITesting || UITestingSeed.arguments.contains("-uiTestingAutoDownloadOffer")
        else { return }
        offersAutoDownload = true
    }

    /// Turn On sets the profile's switch; either answer (or swiping the
    /// sheet away) is final.
    func answerAutoDownloadOffer(turnOn: Bool) {
        guard offersAutoDownload else { return }
        offersAutoDownload = false
        let profile = activeProfile.id
        update { $0.markAutoDownloadOffered(profile: profile) }
        if turnOn { setAutoDownloadNewDefault(true) }
    }

    func autoDownloadNew(for ref: SeriesRef) -> AutoDownloadChoice {
        state.autoDownloadNew(for: ref, profile: activeProfile.id)
    }

    /// Nil: Reset to Default. Takes effect at once for this series.
    func setAutoDownloadNew(_ on: Bool?, for ref: SeriesRef, detail: SeriesDetail?) {
        let profile = activeProfile.id
        update { $0.setAutoDownloadNew(on, for: ref, profile: profile) }
        if let detail { autoDownloadNew(in: detail) }
        NewChaptersRefresh.schedule(model: self)
    }

    /// For a series just loaded from its server: queues chapters that
    /// appeared since this device last looked (`AutoDownloadNew.plan`),
    /// when it's a favorite with the setting on. A series that no longer
    /// takes part forgets what it saw, so turning it on again starts from
    /// that day's chapters, not the ones added while it was off.
    func autoDownloadNew(in detail: SeriesDetail) {
        guard let downloads, downloads.canDownload else { return }
        let ref = detail.summary.ref
        let profile = activeProfile.id
        var ledger = downloads.store.autoDownloadLedger
        guard AutoDownloadNew.applies(autoDownloadNew(for: ref), isFavorite: isFavorite(ref)),
              showsDownload(of: detail.summary) else {
            if ledger[profile, ref] != nil {
                ledger[profile, ref] = nil
                downloads.store.saveAutoDownloadLedger(ledger)
            }
            return
        }
        let plan = AutoDownloadNew.plan(detail, known: ledger[profile, ref]?.known, index: downloads.index,
                                        profile: profile)
        ledger[profile, ref] = .init(known: plan.known, checkedAt: Date())
        downloads.store.saveAutoDownloadLedger(ledger)
        if !plan.chapters.isEmpty { downloads.download(plan.chapters, of: detail) }
    }

    /// Unfavoriting forgets what the series' check saw.
    func forgetAutoDownload(_ ref: SeriesRef) {
        guard let downloads else { return }
        var ledger = downloads.store.autoDownloadLedger
        guard ledger[activeProfile.id, ref] != nil else { return }
        ledger[activeProfile.id, ref] = nil
        downloads.store.saveAutoDownloadLedger(ledger)
    }

    /// A server was removed: what its series' checks saw goes, whoever's.
    func forgetAutoDownload(server id: UUID) {
        guard let downloads else { return }
        let old = downloads.store.autoDownloadLedger
        var ledger = old
        ledger.removeServer(id)
        if ledger != old { downloads.store.saveAutoDownloadLedger(ledger) }
    }

    /// Empties the cache of unpacked books (a server was removed). Downloads copy their pages out of it, so they stop
    /// meanwhile and go on with the pages they have.
    func emptyArchiveCache() async {
        let busy = downloads?.index.pending.filter { $0.state == .queued || $0.state == .downloading }.map(\.key) ?? []
        downloads?.pause(busy)
        await LocalArchiveCache.shared.removeAll()
        downloads?.resume(busy)
    }

    /// At foreground, back online and from background refresh: loads the
    /// auto-downloading favorites not checked in the last half hour (which
    /// queues their new chapters through `seriesDetail`), never-checked
    /// and oldest first, at most 30, one after another so the servers
    /// aren't flooded. Unreachable servers fall back to the saved copy,
    /// which queues nothing.
    func checkFavoritesForNewChapters() async {
        guard let downloads, downloads.canDownload else { return }
        let profile = activeProfile.id
        let due = AutoDownloadNew.dueSeries(state.autoDownloadFavorites(profile: profile),
                                            ledger: downloads.store.autoDownloadLedger, profile: profile)
        for ref in due {
            guard activeProfile.id == profile, !Task.isCancelled else { return }
            _ = try? await seriesDetail(ref)
        }
    }

    /// Whether any favorite of the active profile auto-downloads (for
    /// scheduling background refresh).
    var hasAutoDownloadFavorites: Bool {
        guestSession == nil && !state.autoDownloadFavorites(profile: activeProfile.id).isEmpty
    }
}

extension AppModel {
    /// Whether a series' server hands out books (EPUB, text) as files, so
    /// they can be downloaded (`BookFileSource`: OPDS, Calibre, Komga).
    func offersBookFiles(_ ref: SeriesRef) -> Bool {
        client(for: ref)?.unfiltered is BookFileSource
    }
}
