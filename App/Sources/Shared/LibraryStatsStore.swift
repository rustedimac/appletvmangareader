import Foundation
import Observation
import MangaCore

/// Series counts for the Library: under each server name and on its
/// category buttons (`LibraryStats`). The last counts show the moment a
/// Library screen opens, even on a fresh launch (they're kept on disk by
/// `LibraryStatsCache`); fresh ones load behind them and replace them only
/// when they arrive. A server that has never been counted under the
/// current key shows no number until its first answer.
///
/// Counts come through `model.client(for:)`, so the profile's content
/// filter and picked libraries apply: a hidden series never adds to a
/// count. Entries are keyed by the client key (`AppModel.clientKey(for:)`:
/// profile, server, addresses, picks and filter), so changing any of those
/// never shows a count made under the old ones. Within a launch an answer
/// is reused for `ttl`, unless what the client reads with changed since
/// (`source`, e.g. a new login); the first look in each launch always
/// loads again.
@MainActor
@Observable
final class LibraryStatsStore {
    typealias Entry = LibraryStatsCache.Entry

    private(set) var entries: [String: Entry] = [:]
    /// Which `source` each entry was loaded under this launch. Entries read
    /// from disk have none, so they're always loaded again once.
    @ObservationIgnored private var sources: [String: String] = [:]
    @ObservationIgnored private var inFlight: [String: Task<Void, Never>] = [:]
    @ObservationIgnored var ttl: TimeInterval = 10 * 60
    @ObservationIgnored var now: () -> Date = Date.init
    /// Where counts are kept between launches; nil keeps them in memory.
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    init(fileURL: URL? = LibraryStatsCache.defaultURL) {
        self.fileURL = fileURL
        // A small file (a few KB), read once so the first frame has counts.
        if let fileURL { entries = LibraryStatsCache.load(from: fileURL) }
    }

    func stats(forKey key: String) -> LibraryStats? { entries[key]?.stats }

    /// Starts a load unless one is running or a fresh answer from this
    /// launch, made under the same `source`, is saved. `categories` saves
    /// a request when the caller already has them.
    func refresh(key: String, source: String, serverID: UUID, client: MangaServer,
                 categories: [MangaCategory]? = nil, force: Bool = false) {
        if inFlight[key] != nil { return }
        if !force, sources[key] == source, let entry = entries[key],
           now().timeIntervalSince(entry.loadedAt) < ttl { return }
        inFlight[key] = Task { [weak self] in
            let result = try? await LibraryStats.load(from: client, categories: categories)
            guard let self else { return }
            self.inFlight[key] = nil
            // A failed load keeps the last counts rather than blanking them.
            guard let result else { return }
            self.sources[key] = source
            self.entries[key] = Entry(stats: result, loadedAt: self.now(), serverID: serverID)
            self.scheduleSave()
        }
    }

    /// Forgets a server's counts, e.g. after its login or address changed
    /// or it was removed: another account can see other libraries.
    func forget(server id: UUID) {
        let keys = entries.filter { $0.value.serverID == id }.map(\.key)
        guard !keys.isEmpty else { return }
        for key in keys {
            inFlight.removeValue(forKey: key)?.cancel()
            sources[key] = nil
            entries[key] = nil
        }
        scheduleSave()
    }

    /// Forgets everything (tests).
    func removeAll() {
        inFlight.values.forEach { $0.cancel() }
        inFlight = [:]
        sources = [:]
        entries = [:]
        scheduleSave()
    }

    /// Writes once the burst of answers from one Library screen settles,
    /// off the main thread.
    private func scheduleSave() {
        guard let fileURL else { return }
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            // A guest's counts stay in memory only.
            let snapshot = self.entries.filter { !$0.key.hasPrefix(LibraryStatsStore.guestPrefix) }
            await Task.detached(priority: .utility) {
                try? LibraryStatsCache.save(snapshot, to: fileURL)
            }.value
        }
    }

    static let guestPrefix = "guest|"
}

extension AppModel {
    /// The `LibraryStatsStore` key for a server as this profile sees it:
    /// the client key, which is stable across launches. Guests get their
    /// own keys, kept in memory only.
    func libraryStatsKey(for server: ServerConfig) -> String {
        (isGuest ? LibraryStatsStore.guestPrefix : "") + clientKey(for: server)
    }

    /// `.task(id:)` for a server's counts: changes with the key and with
    /// anything else the client reads with (logins), so either loads again.
    func libraryStatsTaskID(for server: ServerConfig) -> String {
        libraryStatsKey(for: server) + "#" + contentKey(for: server)
    }

    func libraryStats(for server: ServerConfig) -> LibraryStats? {
        libraryStats.stats(forKey: libraryStatsKey(for: server))
    }

    func refreshLibraryStats(for server: ServerConfig, categories: [MangaCategory]? = nil, force: Bool = false) {
        libraryStats.refresh(key: libraryStatsKey(for: server), source: contentKey(for: server),
                             serverID: server.id, client: client(for: server),
                             categories: categories, force: force)
    }
}
