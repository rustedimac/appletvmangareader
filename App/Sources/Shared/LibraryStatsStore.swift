import Foundation
import Observation
import MangaCore

/// Series counts for the Library: under each server name and on its
/// category buttons (`LibraryStats`). Loaded in the background when a
/// Library screen appears, so the screen never waits for them; until they
/// arrive (or when a server can't count) no number shows.
///
/// Counts come through `model.client(for:)`, so the profile's content
/// filter and picked libraries apply: a hidden series never adds to a
/// count. Entries are keyed by profile, server and everything that changes
/// what the client returns (`key(for:)`), kept in memory for the session,
/// and loaded again when older than `ttl`.
@MainActor
@Observable
final class LibraryStatsStore {
    struct Entry {
        var stats: LibraryStats
        var loadedAt: Date
    }

    private(set) var entries: [String: Entry] = [:]
    @ObservationIgnored private var inFlight: [String: Task<Void, Never>] = [:]
    @ObservationIgnored var ttl: TimeInterval = 10 * 60
    @ObservationIgnored var now: () -> Date = Date.init

    func stats(forKey key: String) -> LibraryStats? { entries[key]?.stats }

    /// Starts a load unless one is running or a fresh answer is saved.
    /// `categories` saves a request when the caller already has them.
    func refresh(key: String, client: MangaServer, categories: [MangaCategory]? = nil, force: Bool = false) {
        if inFlight[key] != nil { return }
        if !force, let entry = entries[key], now().timeIntervalSince(entry.loadedAt) < ttl { return }
        inFlight[key] = Task { [weak self] in
            let result = try? await LibraryStats.load(from: client, categories: categories)
            guard let self else { return }
            self.inFlight[key] = nil
            // A failed load keeps the last counts rather than blanking them.
            if let result { self.entries[key] = Entry(stats: result, loadedAt: self.now()) }
        }
    }

    /// Forgets everything (profile switch out of a guest session, tests).
    func removeAll() {
        inFlight.values.forEach { $0.cancel() }
        inFlight = [:]
        entries = [:]
    }
}

extension AppModel {
    /// The `LibraryStatsStore` key for a server as this profile sees it.
    /// `contentKey(for:)` covers picked libraries, the content filter, the
    /// server's settings and logins; the profile id keeps two profiles
    /// with the same picks apart.
    func libraryStatsKey(for server: ServerConfig) -> String {
        "\(activeProfile.id.uuidString)|\(isGuest ? "guest" : "")|\(contentKey(for: server))"
    }

    func libraryStats(for server: ServerConfig) -> LibraryStats? {
        libraryStats.stats(forKey: libraryStatsKey(for: server))
    }

    func refreshLibraryStats(for server: ServerConfig, categories: [MangaCategory]? = nil, force: Bool = false) {
        libraryStats.refresh(key: libraryStatsKey(for: server), client: client(for: server),
                             categories: categories, force: force)
    }
}
