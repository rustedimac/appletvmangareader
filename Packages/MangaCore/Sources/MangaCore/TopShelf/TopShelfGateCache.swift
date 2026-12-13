import Foundation

/// The Top Shelf publisher's per-server gates (`SeriesGate` for each
/// server's `TopShelfSafety` filter), each kept for `lifetime`.
///
/// Kept per server so that adding, removing or editing one server only
/// asks that server again. The older cache was all or nothing: one slow or
/// unreachable server sent every publish back to every server, and a
/// newer publish could cancel it before anything was written, so the shelf
/// stayed on old content (John, 2026-12-06: added servers showed on Home
/// but not on the Top Shelf).
public struct TopShelfGateCache: Sendable {
    public var lifetime: TimeInterval
    private var entries: [UUID: Entry] = [:]

    private struct Entry: Sendable {
        var key: String
        var at: Date
        var gate: SeriesGate
    }

    public init(lifetime: TimeInterval = 10 * 60) {
        self.lifetime = lifetime
    }

    /// `server`'s gate when it was stored for the same `key` (the server's
    /// settings, login and filter) less than `lifetime` ago.
    public func gate(for server: UUID, key: String, now: Date = Date()) -> SeriesGate? {
        guard let e = entries[server], e.key == key, now.timeIntervalSince(e.at) < lifetime else { return nil }
        return e.gate
    }

    public mutating func store(_ gate: SeriesGate, for server: UUID, key: String, now: Date = Date()) {
        entries[server] = Entry(key: key, at: now, gate: gate)
    }

    /// Drops servers that are gone.
    public mutating func keep(only servers: Set<UUID>) {
        entries = entries.filter { servers.contains($0.key) }
    }

    public var count: Int { entries.count }
}
