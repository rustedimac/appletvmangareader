import Foundation

/// File > Open Recent on the Mac lists History, whose entries don't know their
/// chapter's title. These are the titles of the chapters opened there, kept
/// beside it: never synced, and gone with their entry.
public struct RecentTitles: Codable, Equatable, Sendable {
    public static let limit = 10

    private struct Title: Codable, Equatable {
        var chapterID: String
        var title: String
    }

    /// By profile, then series.
    private var titles: [UUID: [String: Title]] = [:]

    public init() {}

    public mutating func opened(_ chapter: Chapter, of ref: SeriesRef, profile: UUID) {
        titles[profile, default: [:]][ref.storageKey] = Title(chapterID: chapter.id, title: chapter.title)
    }

    /// Only what each profile's History still has.
    public mutating func keep(_ history: [UUID: [SeriesRef]]) {
        titles = titles.reduce(into: [:]) { kept, one in
            guard let refs = history[one.key] else { return }
            let keys = Set(refs.map(\.storageKey))
            let left = one.value.filter { keys.contains($0.key) }
            if !left.isEmpty { kept[one.key] = left }
        }
    }

    /// "Harbor Chronicles 2, Chapter 3"; the series alone where the chapter
    /// opens elsewhere than this Mac last had it.
    public func label(_ target: ContinueTarget, profile: UUID) -> String {
        guard let kept = titles[profile]?[target.series.ref.storageKey], kept.chapterID == target.chapterID,
              kept.title != target.series.title else { return target.series.title }
        return "\(target.series.title), \(kept.title)"
    }
}
