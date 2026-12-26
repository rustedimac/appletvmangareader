import Foundation

/// One role on a series' author line: "Writer" and its names. No role
/// when the server doesn't say who did what.
public struct SeriesCredit: Hashable, Sendable {
    public var role: String?
    public var names: [String]
}

public extension SeriesDetail {
    /// "Writer" and "Artist" when the server names an artist, one
    /// "Writer & Artist" when they're the same people, else `authors`
    /// with no role (John, 2026-12-20).
    var credits: [SeriesCredit] {
        guard let artists = Self.unique(artists ?? []), !artists.isEmpty else {
            return Self.unique(authors).map { [SeriesCredit(role: nil, names: $0)] } ?? []
        }
        let writers = Self.unique(writers ?? []) ?? []
        if writers.map({ $0.lowercased() }) == artists.map({ $0.lowercased() }) {
            return [SeriesCredit(role: "Writer & Artist", names: writers)]
        }
        return (writers.isEmpty ? [] : [SeriesCredit(role: "Writer", names: writers)])
            + [SeriesCredit(role: "Artist", names: artists)]
    }

    /// Trimmed, each name once; nil when none are left.
    private static func unique(_ names: [String]) -> [String]? {
        var seen = Set<String>()
        let out = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        return out.isEmpty ? nil : out
    }
}
