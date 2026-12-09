import Foundation

/// Home's last rows from each server, kept on disk so the next launch
/// shows them at once while fresh ones load behind them (John,
/// 2026-12-09: "even if they are not fully loaded, load from the cached
/// items first").
///
/// A disposable cache, not saved state: it lives in Caches (never in
/// `AppState`, its backups or sync), the system may empty it, and anything
/// it can't read is dropped rather than migrated. Entries are keyed by a
/// key that is stable across launches and covers everything that changes
/// what Home may show (profile, and for each server its addresses, picked
/// libraries, content filter and whether progress syncs), so rows saved
/// under one filter are never shown under another.
public enum HomeRowsCache {
    public struct Entry: Equatable, Sendable {
        /// Each server's rows, by server id.
        public var rows: [UUID: [HomeRow]]
        public var savedAt: Date

        public init(rows: [UUID: [HomeRow]], savedAt: Date) {
            self.rows = rows
            self.savedAt = savedAt
        }

        /// Keeps the servers that loaded: one with an issue and no rows
        /// adds nothing worth showing next time.
        public init(sections: [HomeServerSection], savedAt: Date) {
            var rows: [UUID: [HomeRow]] = [:]
            for section in sections where !section.rows.isEmpty {
                rows[section.server.id] = section.rows
            }
            self.init(rows: rows, savedAt: savedAt)
        }

        public var serverIDs: Set<UUID> { Set(rows.keys) }

        /// Sections for `servers`, in their order, using today's server
        /// settings. Servers with nothing saved are left out.
        public func sections(for servers: [ServerConfig]) -> [HomeServerSection] {
            servers.compactMap { server in
                rows[server.id].map { HomeServerSection(server: server, rows: $0) }
            }
        }
    }

    /// Entries kept on disk, newest first: one per profile and set of
    /// servers. Each is about as big as Home's posters' titles and links.
    public static let limit = 12

    /// `Caches/HomeRows/rows.json`.
    public static var defaultURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("HomeRows", isDirectory: true)
            .appendingPathComponent("rows.json")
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
        let kept = entries.sorted { $0.value.savedAt > $1.value.savedAt }.prefix(limit)
        let file = Written(entries: Dictionary(uniqueKeysWithValues: kept.map { ($0.key, Saved($0.value)) }))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(file).write(to: url, options: .atomic)
    }

    // MARK: File format

    private struct File: Decodable {
        var entries: [String: Lossy<Read>]

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            entries = (try? c.decodeIfPresent([String: Lossy<Read>].self, forKey: .entries)) ?? [:]
        }
    }

    private struct Written: Encodable {
        var entries: [String: Saved]
    }

    private enum Keys: String, CodingKey { case entries }

    /// What `save` writes.
    private struct Saved: Encodable {
        var servers: [SavedServer]
        var savedAt: Date

        init(_ entry: Entry) {
            servers = entry.rows.map { SavedServer(id: $0.key, rows: $0.value.map(SavedRow.init)) }
            savedAt = entry.savedAt
        }
    }

    private struct SavedServer: Encodable {
        var id: UUID
        var rows: [SavedRow]
    }

    private struct SavedRow: Encodable {
        var feed: String
        var series: [SeriesSummary]
        var hasMore: Bool

        init(_ row: HomeRow) {
            feed = row.feed.rawValue
            series = row.series
            hasMore = row.hasMore
        }
    }

    /// What `load` reads: every part optional, so a damaged part costs
    /// only itself.
    private struct Read: Decodable {
        var servers: [Lossy<ReadServer>]?
        var savedAt: Date?

        /// Nil without a date; servers and rows that can't be read are dropped.
        var entry: Entry? {
            guard let savedAt else { return nil }
            var rows: [UUID: [HomeRow]] = [:]
            for case let server? in (servers ?? []).map(\.value) {
                guard let id = server.id else { continue }
                let read = (server.rows ?? []).compactMap(\.value?.row)
                if !read.isEmpty { rows[id] = read }
            }
            return Entry(rows: rows, savedAt: savedAt)
        }
    }

    private struct ReadServer: Decodable {
        var id: UUID?
        var rows: [Lossy<ReadRow>]?
    }

    private struct ReadRow: Decodable {
        var feed: String?
        var series: [Lossy<SeriesSummary>]?
        var hasMore: Bool?

        var row: HomeRow? {
            guard let feed = feed.flatMap(HomeFeed.init(rawValue:)) else { return nil }
            return HomeRow(feed: feed, series: (series ?? []).compactMap(\.value), hasMore: hasMore ?? false)
        }
    }
}

extension HomeRow: Equatable {}
