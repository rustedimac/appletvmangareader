import Foundation
import Network
import Observation
import UIKit
import MangaCore

/// Runs offline downloads on iPhone and iPad (docs/DOWNLOADS.md §4). One
/// per `AppModel` (`model.downloads`); never on Apple TV.
///
/// The queue lives in a `DownloadStore`'s index. Two chapters download at
/// a time, each one page after another, through the shared
/// `ImagePipeline`'s low-priority slots (`downloadPage`), so the pages a
/// reader has on screen always go first and the server sees at most two
/// download requests from here. Page lists come from the filtered client
/// of a profile that asked for the chapter (`model.downloadClient`), so its
/// login and content filter apply, whoever is reading now.
///
/// A download starts only while the network allows it (`DownloadNetwork`:
/// online, not Low Data Mode, cellular only when allowed) and there is room
/// (`DownloadSpace`); otherwise it waits as `.waitingForNetwork` or
/// `.waitingForSpace` and starts when that changes. Each page request keeps
/// the cellular rule by itself, for while the app is suspended. Going to
/// the background asks iOS for time to finish the pages in flight.
///
/// The Look-Ahead Cache (docs/DOWNLOADS.md §6f) runs through the same queue,
/// ahead of downloads, on cellular too, outside the storage limit.
@MainActor
@Observable
final class DownloadManager {
    /// The store's index, mirrored so views redraw as it changes.
    private(set) var index: DownloadIndex
    /// What the network allows right now.
    private(set) var network: DownloadNetwork
    /// Series whose page shows the saved copy because the server couldn't
    /// be reached: only downloaded chapters open there.
    private(set) var savedCopies: Set<SeriesRef> = []
    var settings: DownloadSettings {
        didSet {
            settings.save()
            if settings.lookAheadCache == LookAheadCache.off, oldValue.lookAheadCache != LookAheadCache.off { clearLookAheadCache() }
            if settings.limitMB != oldValue.limitMB { store.mutate { $0.requeueWaiting() } }
            pump()
        }
    }
    /// The series in the reader now, for the Look-Ahead Cache top-up. Set when
    /// a reader opens; kept after it closes so the next stop still tops
    /// that series up, until someone else is reading (`finishReading`).
    @ObservationIgnored private(set) var readingSeries: SeriesRef?

    @ObservationIgnored let store: DownloadStore
    @ObservationIgnored private weak var model: AppModel?
    /// Background session in the app, in-process for UI tests
    /// (`AppModel.installDownloads`).
    @ObservationIgnored private let fetcher: DownloadFetching
    @ObservationIgnored private var running: [DownloadKey: Task<Void, Never>] = [:]
    /// Which run of each key is current: a paused run's task ends after a
    /// resume started a new one, and must not clear or requeue the new run.
    @ObservationIgnored private var runIDs: [DownloadKey: UUID] = [:]
    /// Whether each chapter's pages were asked for with cellular allowed,
    /// while iOS may still be fetching some of them (`pump`).
    @ObservationIgnored private var askedWithCellular: [DownloadKey: Bool] = [:]
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    /// UI tests (`-downloadsDemoStates`): rows keep their seeded states.
    @ObservationIgnored var holdsQueue = false
    /// How many `whileStopped` are at work.
    @ObservationIgnored private var stops = 0
    /// False from launch until iOS says which network this is: nothing
    /// starts on a guess.
    @ObservationIgnored private var knowsNetwork: Bool

    /// Chapters downloading at once (docs/DOWNLOADS.md §4: the preload rule).
    static let concurrentChapters = 2

    /// `fixedNetwork`, for UI tests: whatever the demo says, not the Mac's.
    init(model: AppModel, store: DownloadStore, fetcher: DownloadFetching,
         settings: DownloadSettings = .load(), fixedNetwork: DownloadNetwork? = nil) {
        self.model = model
        self.store = store
        self.fetcher = fetcher
        self.settings = settings
        self.knowsNetwork = fixedNetwork != nil
        self.index = store.index
        self.network = fixedNetwork ?? DownloadNetwork(isOnline: true)
        if fixedNetwork == nil {
            monitor.pathUpdateHandler = { [weak self] path in
                let now = DownloadNetwork(isOnline: path.status == .satisfied,
                                          // 5G may count as not expensive; the first interface is the one in use.
                                          isCellular: path.isExpensive || path.availableInterfaces.first?.type == .cellular,
                                          isConstrained: path.isConstrained)
                Task { @MainActor in self?.networkChanged(now) }
            }
            monitor.start(queue: DispatchQueue(label: "DownloadManager.network"))
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.noteAway()
                self?.enteredBackground()
            }
        })
        observers.append(center.addObserver(forName: UIApplication.willTerminateNotification, object: nil,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.noteAway() }
        })
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.endBackgroundTask()
                self?.clearLookAheadCacheIfAway()
                self?.removeFinished()
                self?.syncIfDue(.foreground)
            }
        })
        clearLookAheadCacheIfAway()
        removeFinished()
        pump()
    }

    // MARK: Reading

    /// Guests can't download (docs/DOWNLOADS.md §6).
    var canDownload: Bool { model?.guestSession == nil }

    /// Whose downloads these are: the active profile's.
    private var owner: UUID? { model.map { $0.activeProfile.id } }

    /// The active profile's download of `chapter`, if any.
    func entry(for chapter: Chapter) -> DownloadEntry? {
        guard let owner, let entry = index[DownloadKey(chapter)], entry.owners.contains(owner) else { return nil }
        return entry
    }

    func rowState(for chapter: Chapter) -> DownloadRowState { DownloadRowState(entry(for: chapter)) }

    /// "12 chapters downloaded · 840 MB · 3 waiting for Wi-Fi", or nil.
    func summaryLine(for ref: SeriesRef) -> String? {
        guard let owner else { return nil }
        return index.summaryLine(of: ref, for: owner, network: network)
    }

    /// The active profile's downloads of a series.
    func entries(of ref: SeriesRef) -> [DownloadEntry] {
        guard let owner else { return [] }
        return index.entries(of: ref, for: owner)
    }

    /// The saved series page, for opening it offline. Nil unless the
    /// active profile has a download of it or chapters of it in its
    /// Look-Ahead Cache.
    func savedSeries(_ ref: SeriesRef) -> SeriesDetail? {
        guard keepsSavedCopy(of: ref) else { return nil }
        return store.series(ref)
    }

    /// Whether the series page is saved with what the active profile holds
    /// of it: a download, or Look-Ahead Cache chapters.
    func keepsSavedCopy(of ref: SeriesRef) -> Bool {
        guard let owner else { return false }
        return !entries(of: ref).isEmpty || index.lookAheadCache(for: owner).contains { $0.key.seriesRef == ref }
    }

    /// Series the active profile has a finished download of, from their
    /// saved pages (Search's `is:downloaded`).
    var downloadedSeries: [SeriesSummary] {
        guard let owner else { return [] }
        let refs = Set(index.entries.values.filter { $0.owners.contains(owner) && $0.state == .complete }.map(\.key.seriesRef))
        return refs.compactMap { store.series($0)?.summary }
    }

    func isShowingSavedCopy(_ ref: SeriesRef) -> Bool { savedCopies.contains(ref) }

    func noteSavedCopy(_ ref: SeriesRef, shown: Bool) {
        if shown { if !savedCopies.contains(ref) { savedCopies.insert(ref) } } else if savedCopies.contains(ref) { savedCopies.remove(ref) }
    }

    /// Whether the active profile downloaded `chapter` and it's all there
    /// (the row's check mark).
    func isDownloaded(_ chapter: Chapter) -> Bool { entry(for: chapter)?.state == .complete }

    /// Whether the active profile can open `chapter` with no network: its
    /// download or its Look-Ahead Cache has all of it.
    func isReadableOffline(_ chapter: Chapter) -> Bool {
        guard let owner else { return false }
        return index.isReadable(DownloadKey(chapter), for: owner)
    }

    /// The book reader's client: downloaded books read from the device.
    func offlineBookServer(_ client: MangaServer) -> OfflineBookServer? {
        guard let owner else { return nil }
        let store = self.store
        return OfflineBookServer(base: client) { chapter in
            let key = DownloadKey(chapter)
            guard store.index.isReadable(key, for: owner) else { return nil }
            return store.offlineBook(key)
        }
    }

    /// A downloaded EPUB's original file, for Share Book…: shared from the
    /// device instead of fetched again.
    func bookFile(for chapter: Chapter) -> URL? {
        guard let owner else { return nil }
        let key = DownloadKey(chapter)
        guard store.index.isReadable(key, for: owner) else { return nil }
        return store.offlineBookFile(key)
    }

    /// The reader's client: downloaded chapters read from the device.
    func offlineWrapped(_ client: MangaServer) -> MangaServer {
        guard let owner else { return client }
        let store = self.store
        return OfflineServer(base: client) { chapter in
            let key = DownloadKey(chapter)
            guard store.index.isReadable(key, for: owner) else { return nil }
            return store.offlinePages(key)
        }
    }

    // MARK: Changing

    /// Queues chapters of a series for the active profile and saves the
    /// series page so it opens offline.
    func download(_ chapters: [Chapter], of detail: SeriesDetail) {
        // A book in Books is already a file on the device.
        guard !BooksLibrary.isBooks(detail.summary.ref.serverID) else { return }
        // Books only where the server hands them out as files.
        let offersBooks = model?.offersBookFiles(detail.summary.ref) ?? false
        let chapters = chapters.filter { !($0.format?.isText ?? false) || offersBooks }
        guard canDownload, let owner, !chapters.isEmpty else { return }
        store.saveSeries(detail)
        let title = detail.summary.title
        store.mutate { _ = $0.enqueue(chapters, seriesTitle: title, owner: owner) }
        refresh()
        pump()
    }

    func download(_ choice: DownloadChoice, of detail: SeriesDetail) {
        download(choice.chapters(in: detail), of: detail)
    }

    /// The active profile no longer wants these; files go once nobody does.
    func delete(_ chapters: [Chapter]) {
        delete(keys: chapters.map(DownloadKey.init))
    }

    func deleteAll(of ref: SeriesRef) {
        delete(keys: entries(of: ref).map(\.key))
    }

    /// These keys no longer belong to the active profile (the Downloads
    /// screen's Delete, Cancel and Edit). Deleting also lets its
    /// Look-Ahead Cache claim go; Remove After Reading keeps it
    /// (`DownloadIndex.removeRead`), since the cache ignores that rule.
    func delete(keys: [DownloadKey]) {
        guard let owner, !keys.isEmpty else { return }
        discard(store.mutate { $0.remove(keys, owner: owner) })
    }

    /// Ends a chapter's run and the pages iOS is still fetching for it.
    private func stop(_ key: DownloadKey) {
        running.removeValue(forKey: key)?.cancel()
        fetcher.cancel(key)
        askedWithCellular[key] = nil
    }

    /// Stops and deletes the files of downloads nobody holds any more. What
    /// waits for room gets another look.
    private func discard(_ orphaned: [DownloadKey]) {
        for key in orphaned { stop(key) }
        store.deleteFiles(orphaned)
        store.mutate { $0.requeueWaiting() }
        refresh()
        pump()
    }

    /// A server was removed: its downloads go, whoever owns them.
    func removeServer(_ id: UUID) {
        discard(store.mutate { $0.removeServer(id) })
        store.removePages(server: id)
    }

    /// A profile was removed: it owns nothing now.
    func removeOwner(_ id: UUID) {
        discard(store.mutate { $0.removeOwner(id) })
    }

    /// Settings > Delete All Downloads: every download on this device,
    /// whoever asked for it (the storage is the device's).
    func deleteEverything() {
        discard(store.mutate { $0.removeAll() })
    }

    // MARK: Pause and resume

    /// Pauses queued or running downloads; the pages saved so far stay.
    func pause(_ keys: [DownloadKey]) {
        for key in keys { stop(key) }
        store.mutate { $0.pause(keys) }
        refresh()
        pump()
    }

    /// Resumes paused downloads and retries failed ones.
    func resume(_ keys: [DownloadKey]) {
        store.mutate { $0.resume(keys) }
        refresh()
        pump()
    }

    /// Does `work` with no chapter downloading. They stay queued, never
    /// paused, so they go on by themselves, also when the app quits meanwhile.
    func whileStopped(_ work: () async -> Void) async {
        stops += 1
        let stopped = Array(running.keys)
        for key in stopped { stop(key) }
        store.mutate { index in
            for key in stopped where index[key]?.state == .downloading { index.setState(.queued, for: key) }
        }
        refresh()
        await work()
        stops -= 1
        pump()
    }

    /// The active profile's downloads that aren't finished: running,
    /// queued, waiting, paused or failed, in queue order.
    var queue: [DownloadEntry] {
        guard let owner else { return [] }
        return index.order.compactMap { index[$0] }.filter { $0.owners.contains(owner) && $0.state != .complete }
    }

    // MARK: Remove After Reading

    /// The active profile finished reading `chapter`: its download's clock
    /// starts (docs/DOWNLOADS.md §2). Removal happens on `removeFinished`,
    /// when the reader closes and when the app opens or comes back, so a
    /// chapter never disappears under the open reader.
    func chapterFinished(_ chapter: Chapter) {
        guard let owner, canDownload, index[DownloadKey(chapter)]?.owners.contains(owner) == true else { return }
        store.mutate { $0.markFinished([DownloadKey(chapter)], by: owner) }
        refresh()
    }

    /// Marked unread: reading it again, so it stays.
    func chaptersUnread(_ chapters: [Chapter]) {
        guard let owner else { return }
        store.mutate { $0.clearFinished(chapters.map(DownloadKey.init), by: owner) }
        refresh()
    }

    /// Deletes the active profile's finished downloads its Remove After
    /// Reading rule (the series' own, or the profile default) says should go.
    func removeFinished(now: Date = Date()) {
        guard let model, let owner, canDownload else { return }
        let state = model.state
        let due = DownloadRemoval.due(in: store.index, profile: owner, whileReading: !model.openReaders.allObjects.isEmpty,
                                      rule: { state.removeAfterReading(for: $0, profile: owner).value }, now: now)
        guard !due.isEmpty else { return }
        // Series Keep Next Chapters Downloaded is on for stay in it, so the top-up refills them.
        discard(store.mutate {
            $0.removeRead(due, owner: owner) { state.keepNextUnread(for: $0, profile: owner).value > 0 }
        })
    }

    // MARK: Look-Ahead Cache (docs/DOWNLOADS.md §6f)

    /// A reader opened on `ref`: the series the top-up looks at first.
    func noteReading(_ ref: SeriesRef?) {
        readingSeries = ref
    }

    /// Holds a series' window in the active profile's Look-Ahead Cache and lets
    /// the rest go (`LookAheadCache.plan`). Saves the series page so it opens
    /// offline with these chapters.
    func applyLookAheadCache(_ plan: LookAheadCache.Plan, of detail: SeriesDetail) {
        // Books are files on the device already: nothing to cache ahead.
        guard !BooksLibrary.isBooks(detail.summary.ref.serverID) else { return }
        let offersBooks = model?.offersBookFiles(detail.summary.ref) ?? false
        let chapters = plan.toCache.filter { !($0.format?.isText ?? false) || offersBooks }
        guard canDownload, let owner, !(chapters.isEmpty && plan.toDrop.isEmpty) else { return }
        if !chapters.isEmpty { store.saveSeries(detail) }
        let title = detail.summary.title
        let orphaned = store.mutate { (index: inout DownloadIndex) -> [DownloadKey] in
            let gone = index.dropFromLookAheadCache(plan.toDrop, profile: owner)
            index.cacheForLookAhead(chapters, seriesTitle: title, profile: owner)
            return gone
        }
        discard(orphaned)
    }

    /// Empties every profile's Look-Ahead Cache (Settings' Clear Look-Ahead Cache,
    /// turning it off, and coming back after `LookAheadCache.clearAfterAway`).
    /// Downloads stay, even of chapters that were cached first.
    func clearLookAheadCache() {
        discard(store.mutate { $0.clearLookAheadCache() })
    }

    /// Bytes only the Look-Ahead Cache holds, every profile's.
    var lookAheadCacheBytes: Int { index.lookAheadCacheBytes }

    private func noteAway(now: Date = Date()) {
        UserDefaults.standard.set(now, forKey: LookAheadCache.awaySinceKey)
    }

    /// At launch and when the app comes back: empties the cache when the
    /// app has been away long enough that the trip is over. An open reader
    /// may be showing one of its chapters: it stays, and the next top-up
    /// drops what has been read.
    private func clearLookAheadCacheIfAway(now: Date = Date()) {
        let awaySince = UserDefaults.standard.object(forKey: LookAheadCache.awaySinceKey) as? Date
        // Back in the foreground: the away time is used up.
        UserDefaults.standard.removeObject(forKey: LookAheadCache.awaySinceKey)
        guard LookAheadCache.shouldClear(awaySince: awaySince, whileReading: model?.openReaders.allObjects.isEmpty == false, now: now),
              store.index.entries.values.contains(where: { !$0.cachedFor.isEmpty }) else { return }
        clearLookAheadCache()
    }

    // MARK: Storage

    /// Bytes the downloads on this device take (the Look-Ahead Cache apart).
    var downloadedBytes: Int { index.downloadBytes }

    /// Failed or paused: try again.
    func retry(_ chapter: Chapter) {
        store.mutate { $0.resume([DownloadKey(chapter)]) }
        refresh()
        pump()
    }

    // MARK: Queue

    /// Starts what may start: up to two chapters, if the network and the
    /// free space allow.
    func pump() {
        guard !holdsQueue, stops == 0, knowsNetwork else { return }
        refresh()
        // Pages iOS already has keep the cellular rule they were asked for
        // with. When a chapter's rule changes (the setting, or the Look-Ahead
        // Cache takes it or lets it go), they're asked for again.
        let changed = askedWithCellular.filter { key, cellular in
            index[key].map(settings.allowsCellular(for:)) != cellular
        }.map(\.key)
        for key in changed { stop(key) }
        if !index.pending.isEmpty {
            // What the network doesn't allow now waits, so the row says why:
            // all of it offline; on cellular, downloads unless Download over
            // Cellular is on, while the Look-Ahead Cache goes on.
            let stopped = store.mutate { index in
                for key in changed where index[key]?.state == .downloading { index.setState(.queued, for: key) }
                return index.follow(network, settings: settings)
            }
            // Only the run: the pages iOS has wait for the network too, and
            // come in then even while the app is suspended.
            for key in stopped { running.removeValue(forKey: key)?.cancel() }
            refresh()
        }
        let ready = index.order.filter { index[$0]?.state == .queued && running[$0] == nil }
        // The Look-Ahead Cache first: a stop on a ride is short.
        let ahead = ready.filter { index[$0]?.cachedFor.isEmpty == false }
        let next = ahead + ready.filter { index[$0]?.cachedFor.isEmpty != false }
        guard !next.isEmpty, running.count < Self.concurrentChapters else { return }
        // Down the list until two run. What doesn't fit waits for room, all
        // marked at once: a queue can hold hundreds.
        let used = index.downloadBytes, free = Self.freeBytes()
        var averages: [SeriesRef: Int] = [:], tooBig: [DownloadKey] = []
        for key in next where running.count < Self.concurrentChapters {
            guard let entry = index[key] else { continue }
            let average = averages[key.seriesRef] ?? averagePageBytes(of: key.seriesRef) ?? DownloadSpace.defaultPageBytes
            averages[key.seriesRef] = average
            // The Look-Ahead Cache is outside the storage limit (it holds a few
            // chapters and empties itself) but still leaves room on the device.
            if DownloadSpace.canStart(estimatedBytes: DownloadSpace.estimate(pageCount: entry.pageCount, averagePageBytes: average),
                                      usedBytes: used, limitBytes: entry.isLookAheadCacheOnly ? nil : settings.limitBytes,
                                      freeBytes: free) {
                start(key)
            } else {
                tooBig.append(key)
            }
        }
        guard !tooBig.isEmpty else { return }
        store.mutate { index in for key in tooBig { index.setState(.waitingForSpace, for: key) } }
        refresh()
    }

    private func start(_ key: DownloadKey) {
        guard let entry = index[key], let model, let config = model.savedState.server(key.serverID),
              let chapter = chapter(for: key) else {
            store.mutate { $0.setState(.failed, for: key, error: "The server or chapter is gone.") }
            refresh()
            return
        }
        store.mutate { $0.setState(.downloading, for: key) }
        refresh()
        let client = model.downloadClient(for: config, profile: entry.requester(active: model.activeProfile.id))
        let fetcher = self.fetcher
        let cellular = settings.allowsCellular(for: entry)
        askedWithCellular[key] = cellular
        let downloader = ChapterDownloader(
            store: store,
            pageList: { chapter in try await RetryPolicy.pageLists.run { _ in try await client.pages(for: chapter) } },
            fetchPage: { url in try await fetcher.page(url, server: client, for: key, allowsCellular: cellular) },
            prefetch: { urls in fetcher.prefetch(urls, server: client, for: key, allowsCellular: cellular) })
        let isBook = chapter.format?.isText ?? false
        let run = UUID()
        runIDs[key] = run
        running[key] = Task { [weak self] in
            do {
                if isBook {
                    // EPUB and text: one file (docs/DOWNLOADS.md §7).
                    guard let source = client.unfiltered as? BookFileSource else { throw DownloadError.bookNotOffered }
                    try await downloader.runBook(chapter, fetch: {
                        let file = try await source.bookFile(for: chapter)
                        return (try await fetcher.file(file.request, for: key, allowsCellular: cellular), file.kind)
                    })
                } else {
                    try await downloader.run(chapter, onProgress: { Task { @MainActor in self?.refresh() } })
                }
                self?.finished(key, run: run, error: nil)
            } catch {
                self?.finished(key, run: run, error: error)
            }
        }
    }

    private func finished(_ key: DownloadKey, run: UUID, error: Error?) {
        guard runIDs[key] == run else { return } // a newer run owns the key now
        runIDs[key] = nil
        running[key] = nil
        if error == nil { askedWithCellular[key] = nil }
        if error == nil, let n = DownloadsDemo.offlineAfter,
           store.index.entries.values.filter({ $0.state == .complete }).count >= n {
            model?.setDemoServersUnreachable(true)
        }
        if let error {
            switch error {
            case is CancellationError, DownloadError.removed:
                // Deleted or paused while it ran: leave it as it is now.
                if index[key]?.state == .downloading { store.mutate { $0.setState(.queued, for: key) } }
            default:
                let allowed = index[key].map { network.allows($0, settings: settings) } ?? false
                if !allowed || ServerAddressRouter.isConnectivityError(error) && !network.isOnline {
                    store.mutate { $0.setState(.waitingForNetwork, for: key) }
                } else {
                    let message = (error as? DownloadError)?.errorDescription ?? (error as? BookImportError)?.errorDescription
                        ?? PageLoadFailure.message(for: error)
                    store.mutate { $0.setState(.failed, for: key, error: message) }
                }
            }
        }
        refresh()
        if running.isEmpty { endBackgroundTask() }
        pump()
    }

    private func networkChanged(_ now: DownloadNetwork) {
        guard now != network || !knowsNetwork else { return }
        knowsNetwork = true
        let cameOnline = now.isOnline && !network.isOnline
        let wentOffline = !now.isOnline && network.isOnline
        network = now
        pump()
        if cameOnline { syncIfDue(.networkUp) }
        if wentOffline { syncIfDue(.networkDown) }
    }

    // MARK: Back online (docs/DOWNLOADS.md §5)

    @ObservationIgnored private var syncTrigger = SyncTrigger()

    /// Once when the network comes back or the app comes to the foreground
    /// (debounced, never for a guest): push queued progress and bookmarks,
    /// wake waiting downloads, and top up Keep Next Chapters Downloaded.
    func syncIfDue(_ event: SyncTrigger.Event) {
        guard let model, syncTrigger.shouldSync(event, isGuest: model.guestSession != nil) else { return }
        store.mutate { $0.requeueWaiting() }
        refresh()
        pump()
        Task { await model.syncAfterReconnect() }
    }

    /// Picks up index changes made straight on the store.
    func reload() { refresh() }

    private func refresh() {
        let fresh = store.index
        if fresh != index { index = fresh }
    }

    private func chapter(for key: DownloadKey) -> Chapter? {
        store.manifest(key)?.chapter ?? store.series(key.seriesRef)?.chapters.first { $0.id == key.chapterID }
    }

    private func averagePageBytes(of ref: SeriesRef) -> Int? {
        let done = index.entries.values.filter { $0.key.seriesRef == ref && $0.pagesDone > 0 }
        let pages = done.reduce(0) { $0 + $1.pagesDone }
        return pages > 0 ? done.reduce(0) { $0 + $1.bytes } / pages : nil
    }

    static func freeBytes() -> Int? {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        guard let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let free = values.volumeAvailableCapacityForImportantUsage else { return nil }
        return Int(free)
    }

    // MARK: Background

    /// Asks iOS for time to finish the pages in flight. A later PR moves
    /// downloads to a background URLSession (docs/DOWNLOADS.md §4).
    private func enteredBackground() {
        guard !running.isEmpty, backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Downloads") { [weak self] in
            MainActor.assumeIsolated {
                // Out of time: stop cleanly; the pages saved so far stay.
                guard let self else { return }
                for (_, task) in self.running { task.cancel() }
                self.endBackgroundTask()
            }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
