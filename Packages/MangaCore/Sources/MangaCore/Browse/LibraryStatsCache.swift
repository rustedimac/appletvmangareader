import Foundation

/// The Library's last series counts (`LibraryStats`), kept on disk so the
/// next launch shows them the moment the Library opens, while fresh ones
/// load behind them.
///
/// A disposable cache, not saved state: it lives in Caches (never in
/// `AppState`, its backups or sync), the system may empty it, and anything
/// it can't read is dropped rather than migrated. Entries are keyed by the
/// app's client key (profile, server, addresses, picked libraries and
/// content filter), so a count saved under one filter is never shown under
/// another: a hidden series can't sneak into a number.
public enum LibraryStatsCache {
    public struct Entry: Equatable, Sendable {
        public var stats: LibraryStats
        public var loadedAt: Date
        public var serverID: UUID

        public init(stats: LibraryStats, loadedAt: Date, serverID: UUID) {
            self.stats = stats
            self.loadedAt = loadedAt
            self.serverID = serverID
        }
    }

    /// Entries kept on disk, newest first. Each is a few hundred bytes.
    public static let limit = 60

    /// `Caches/LibraryStats/stats.json`.
    public static var defaultURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("LibraryStats", isDirectory: true)
            .appendingPathComponent("stats.json")
    }

    /// Everything readable at `url`; an unreadable entry costs only itself,
    /// a missing or unreadable file gives none.
    public static func load(from url: URL) -> [String: Entry] {
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [:] }
        var entries: [String: Entry] = [:]
        for (key, lossy) in file.entries {
            guard let saved = lossy.value, let entry = saved.entry else { continue }
            entries[key] = entry
        }
        return entries
    }

    /// Writes the newest `limit` entries to `url`, atomically.
    public static func save(_ entries: [String: Entry], to url: URL) throws {
        let kept = entries.sorted { $0.value.loadedAt > $1.value.loadedAt }.prefix(limit)
        let file = Written(entries: Dictionary(uniqueKeysWithValues: kept.map { ($0.key, Saved($0.value)) }))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(file).write(to: url, options: .atomic)
    }

    // MARK: File format

    private struct File: Decodable {
        var entries: [String: Lossy<Saved>]

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            entries = (try? c.decodeIfPresent([String: Lossy<Saved>].self, forKey: .entries)) ?? [:]
        }
    }

    private struct Written: Encodable {
        var entries: [String: Saved]
    }

    private enum Keys: String, CodingKey { case entries }

    private struct Saved: Codable {
        var categories: [String: Int]?
        var total: Int?
        var categoryCount: Int?
        /// Missing in a file from before the Library's server cards, whose
        /// counts are then asked for again.
        var libraries: [MangaCategory]?
        var loadedAt: Date?
        var server: UUID?

        init(_ entry: Entry) {
            categories = entry.stats.categories
            total = entry.stats.totalSeries
            categoryCount = entry.stats.categoryCount
            libraries = entry.stats.libraries
            loadedAt = entry.loadedAt
            server = entry.serverID
        }

        /// Nil without the parts that make an entry trustworthy.
        var entry: Entry? {
            guard let loadedAt, let server, let categoryCount, let libraries else { return nil }
            return Entry(stats: LibraryStats(categories: categories ?? [:], totalSeries: total,
                                             categoryCount: categoryCount, libraries: libraries),
                         loadedAt: loadedAt, serverID: server)
        }
    }
}
