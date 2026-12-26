import Foundation

/// One group on a series' author line: its names and what they did, shown
/// as icons (John, 2026-12-21: words took too much room). No roles when
/// the server doesn't say who did what.
public struct SeriesCredit: Hashable, Sendable {
    public var role: Person.Role?
    public var names: [String]
}

public extension SeriesDetail {
    /// Writers then artists when the server names an artist who isn't the
    /// writer, else the names with no role (John, 2026-12-20/21).
    var credits: [SeriesCredit] {
        guard let artists = Self.unique(artists ?? []), !artists.isEmpty else {
            return Self.unique(authors).map { [SeriesCredit(role: nil, names: $0)] } ?? []
        }
        let writers = Self.unique(writers ?? []) ?? []
        if writers.map({ $0.lowercased() }) == artists.map({ $0.lowercased() }) {
            // One person did both: no icons (John, 2026-12-21).
            return [SeriesCredit(role: nil, names: writers)]
        }
        return (writers.isEmpty ? [] : [SeriesCredit(role: .writer, names: writers)])
            + [SeriesCredit(role: .artist, names: artists)]
    }

    /// Trimmed, each name once; nil when none are left.
    private static func unique(_ names: [String]) -> [String]? {
        var seen = Set<String>()
        let out = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        return out.isEmpty ? nil : out
    }
}

public extension Person.Role {
    /// The SF Symbol before the names on the series page.
    var symbol: String { self == .writer ? "pencil" : "paintbrush.pointed" }
    var title: String { self == .writer ? "Writer" : "Artist" }
}
