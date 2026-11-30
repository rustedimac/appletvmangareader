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
/// download requests from here. Page lists come from the active profile's
/// filtered client (`model.client(for:)`), so a content filter applies to
/// downloads too.
///
/// A download starts only while the network allows it (`DownloadNetwork`:
/// online, not Low Data Mode, cellular only when allowed) and there is room
/// (`DownloadSpace`); otherwise it waits as `.waitingForNetwork` or
/// `.waitingForSpace` and starts when that changes. Going to the
/// background asks iOS for time to finish the pages in flight.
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
        didSet { settings.save(); pump() }
    }

    @ObservationIgnored let store: DownloadStore
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private let pipeline: ImagePipeline
    @ObservationIgnored private var running: [DownloadKey: Task<Void, Never>] = [:]
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    /// UI tests (`-downloadsDemoStates`): rows keep their seeded states.
    @ObservationIgnored var holdsQueue = false
    /// UI tests: the network is whatever the demo says, not the Mac's.
    @ObservationIgnored private let fixedNetwork: DownloadNetwork?

    /// Chapters downloading at once (docs/DOWNLOADS.md §4: the preload rule).
    static let concurrentChapters = 2

    init(model: AppModel, store: DownloadStore, pipeline: ImagePipeline = .shared,
         settings: DownloadSettings = .load(), fixedNetwork: DownloadNetwork? = nil) {
        self.model = model
        self.store = store
        self.pipeline = pipeline
        self.settings = settings
        self.fixedNetwork = fixedNetwork
        self.index = store.index
        self.network = fixedNetwork ?? DownloadNetwork(isOnline: true)
        if fixedNetwork == nil {
            monitor.pathUpdateHandler = { [weak self] path in
                let now = DownloadNetwork(isOnline: path.status == .satisfied, isCellular: path.isExpensive,
                                          isConstrained: path.isConstrained)
                Task { @MainActor in self?.networkChanged(now) }
            }
            monitor.start(queue: DispatchQueue(label: "DownloadManager.network"))
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.enteredBackground() }
        })
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        })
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

    /// "12 chapters downloaded · 840 MB", or nil.
    func summaryLine(for ref: SeriesRef) -> String? {
        guard let owner else { return nil }
        return index.summaryLine(of: ref, for: owner)
    }

    /// The active profile's downloads of a series.
    func entries(of ref: SeriesRef) -> [DownloadEntry] {
        guard let owner else { return [] }
        return index.entries(of: ref, for: owner)
    }

    /// The saved series page, for opening it offline. Nil unless the
    /// active profile has a download of it.
    func savedSeries(_ ref: SeriesRef) -> SeriesDetail? {
        guard !entries(of: ref).isEmpty else { return nil }
        return store.series(ref)
    }

    func isShowingSavedCopy(_ ref: SeriesRef) -> Bool { savedCopies.contains(ref) }

    func noteSavedCopy(_ ref: SeriesRef, shown: Bool) {
        if shown { if !savedCopies.contains(ref) { savedCopies.insert(ref) } } else if savedCopies.contains(ref) { savedCopies.remove(ref) }
    }

    /// Whether the active profile can open `chapter` from the device.
    func isDownloaded(_ chapter: Chapter) -> Bool { entry(for: chapter)?.state == .complete }

    /// The reader's client: downloaded chapters read from the device.
    func offlineWrapped(_ client: MangaServer) -> MangaServer {
        guard let owner else { return client }
        let store = self.store
        return OfflineServer(base: client) { chapter in
            let key = DownloadKey(chapter)
            guard store.index.isComplete(key, for: owner) else { return nil }
            return store.offlinePages(key)
        }
    }

    // MARK: Changing

    /// Queues chapters of a series for the active profile and saves the
    /// series page so it opens offline.
    func download(_ chapters: [Chapter], of detail: SeriesDetail) {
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

    private func delete(keys: [DownloadKey]) {
        guard let owner, !keys.isEmpty else { return }
        let orphaned = store.mutate { $0.remove(keys, owner: owner) }
        for key in orphaned { running.removeValue(forKey: key)?.cancel() }
        store.deleteFiles(orphaned)
        refresh()
        pump()
    }

    /// A server was removed: its downloads go, whoever owns them.
    func removeServer(_ id: UUID) {
        let gone = store.mutate { $0.removeServer(id) }
        for key in gone { running.removeValue(forKey: key)?.cancel() }
        store.deleteFiles(gone)
        refresh()
        pump()
    }

    /// A profile was removed: it owns nothing now.
    func removeOwner(_ id: UUID) {
        let gone = store.mutate { $0.removeOwner(id) }
        for key in gone { running.removeValue(forKey: key)?.cancel() }
        store.deleteFiles(gone)
        refresh()
        pump()
    }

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
        guard !holdsQueue else { return }
        refresh()
        guard network.allowsDownloads(settings) else {
            parkPending(as: .waitingForNetwork)
            return
        }
        let room = Self.concurrentChapters - running.count
        guard room > 0 else { return }
        let next = index.order.filter { index[$0]?.state == .queued && running[$0] == nil }.prefix(room)
        for key in next { start(key) }
    }

    private func start(_ key: DownloadKey) {
        guard let entry = index[key], let model, let config = model.state.server(key.serverID),
              let chapter = chapter(for: key) else {
            store.mutate { $0.setState(.failed, for: key, error: "The server or chapter is gone.") }
            refresh()
            return
        }
        // Room for it, guessing from what is already downloaded.
        let estimate = DownloadSpace.estimate(pageCount: max(entry.pageCount, chapter.pageCount),
                                              averagePageBytes: averagePageBytes(of: key.seriesRef))
        guard DownloadSpace.canStart(estimatedBytes: estimate, usedBytes: index.totalBytes,
                                     limitBytes: settings.limitBytes, freeBytes: Self.freeBytes()) else {
            store.mutate { $0.setState(.waitingForSpace, for: key) }
            refresh()
            return
        }
        store.mutate { $0.setState(.downloading, for: key) }
        refresh()
        let client = model.client(for: config)
        let pipeline = self.pipeline
        let downloader = ChapterDownloader(
            store: store,
            pageList: { chapter in try await RetryPolicy.pageLists.run { _ in try await client.pages(for: chapter) } },
            fetchPage: { url in try await pipeline.downloadPage(url, server: client) })
        running[key] = Task { [weak self] in
            do {
                try await downloader.run(chapter, onProgress: { Task { @MainActor in self?.refresh() } })
                self?.finished(key, error: nil)
            } catch {
                self?.finished(key, error: error)
            }
        }
    }

    private func finished(_ key: DownloadKey, error: Error?) {
        running[key] = nil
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
                if !network.allowsDownloads(settings) || ServerAddressRouter.isConnectivityError(error) && !network.isOnline {
                    store.mutate { $0.setState(.waitingForNetwork, for: key) }
                } else {
                    store.mutate { $0.setState(.failed, for: key, error: PageLoadFailure.message(for: error)) }
                }
            }
        }
        refresh()
        if running.isEmpty { endBackgroundTask() }
        pump()
    }

    /// Pending downloads that can't run now wait, so the row says why.
    private func parkPending(as state: DownloadState) {
        for (key, task) in running { task.cancel(); running[key] = nil }
        store.mutate { index in
            for entry in index.pending where entry.state == .queued || entry.state == .downloading {
                index.setState(state, for: entry.key)
            }
        }
        refresh()
    }

    private func networkChanged(_ now: DownloadNetwork) {
        guard fixedNetwork == nil, now != network else { return }
        network = now
        if now.allowsDownloads(settings) {
            store.mutate { $0.requeueWaiting() }
        }
        pump()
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
