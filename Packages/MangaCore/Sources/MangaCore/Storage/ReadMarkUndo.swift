import Foundation

/// What decides whether an Undo of read marks may still run, however long ago
/// they were made: only while the series is as the marks left it. It compares
/// what was read, not dates, so the same marks coming back from a server or
/// another device don't count as a change.
public struct ReadMarkUndo: Sendable {
    public enum Kind: Sendable { case read, unread, seriesUnread }

    public let kind: Kind
    /// The chapters the marks changed, as they were before.
    public let chapters: [Chapter]
    private let before: Place?
    private let left: Place?

    private struct Place: Equatable {
        var chapterID: String
        var page: Int
        var read: Set<String>
        var unread: Set<String>
        var ignoresServer: Bool

        init?(_ progress: SeriesProgress?) {
            guard let progress else { return nil }
            chapterID = progress.chapterID
            page = progress.page
            read = progress.readChapterIDs
            unread = progress.unreadChapterIDs
            ignoresServer = progress.ignoresServerProgress
        }
    }

    /// Made before the marks. `ids`: what they mark, when that's more than `chapters`.
    public init(_ kind: Kind, chapters: [Chapter], ids: Set<String>? = nil, of ref: SeriesRef, in state: AppState, profile: UUID) {
        self.kind = kind
        self.chapters = chapters
        let ids = ids ?? Set(chapters.map(\.id))
        var marked = state
        switch kind {
        case .read: marked.markRead(ref, chapterIDs: ids, profile: profile)
        case .unread: marked.markUnread(ref, chapterIDs: ids, profile: profile)
        case .seriesUnread: marked.markSeriesUnread(ref, profile: profile)
        }
        before = Place(state.progress(ref, profile: profile))
        left = Place(marked.progress(ref, profile: profile))
    }

    /// Nothing was read or marked on this device since, nor came in from
    /// another. The marks may not be saved yet.
    public func isStill(in state: AppState, of ref: SeriesRef, profile: UUID) -> Bool {
        let now = Place(state.progress(ref, profile: profile))
        return now == left || now == before
    }

    /// The server has each chapter as marked, or as before if the mark hasn't
    /// arrived there.
    public func isStill(on server: [Chapter]) -> Bool {
        let now = Dictionary(server.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return chapters.allSatisfy { was in
            guard let chapter = now[was.id] else { return false }
            let isMarked = kind == .read ? chapter.isRead : !chapter.isRead && chapter.lastPageRead == 0
            return isMarked || (chapter.isRead == was.isRead && chapter.lastPageRead == was.lastPageRead)
        }
    }
}
