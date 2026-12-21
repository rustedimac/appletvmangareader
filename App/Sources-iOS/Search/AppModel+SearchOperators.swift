import Foundation
import MangaCore

/// What Search's operators need from the profile's own data (iPhone and
/// iPad, `OperatorSearch`): favorites, series being read, downloads, lists,
/// bookmarks and highlights, and each series' read state.
extension AppModel {
    func operatorSearchLocal() -> OperatorSearch.Local {
        let profile = activeProfile.id
        let favorites = self.favorites.map(\.series)
        let progress = state.profileData[profile.uuidString]?.progress ?? [:]
        let reading = visibleSeries(progress.values.compactMap(\.series), upTo: .blurred)
        let downloaded = visibleSeries(downloads?.downloadedSeries ?? [], upTo: .blurred)
        let favoriteRefs = Set(favorites.map(\.ref))
        let downloadedRefs = Set(downloaded.map(\.ref))
        let startedRefs = Set(progress.values.compactMap { $0.series?.ref })
        let finishedRefs = Set(caughtUpSeries.map(\.ref))
        let marks = bookmarks
        let highlights = state.profileData[profile.uuidString]?.bookHighlights ?? []
        let marked = visibleSeries(marks.map(\.series) + highlights.map(\.series), upTo: .blurred)
        let markedRefs = Set(marks.map(\.series.ref))
        let highlightRefs = Set(highlights.map(\.series.ref))
        let noteRefs = Set(marks.filter { !$0.note.isEmpty }.map(\.series.ref)
                           + highlights.filter { !$0.note.isEmpty }.map(\.series.ref))
        let lists = readingLists.map { (name: SearchMatch.fold($0.name), series: listSeries($0.id)) }
        var seen = Set<SeriesRef>()
        let all = (favorites + reading + downloaded + marked + lists.flatMap(\.series))
            .filter { seen.insert($0.ref).inserted }.map(withCurrentProgress)
        let lastRead = Dictionary(progress.values.compactMap { p in
            p.updatedAt == .distantPast ? nil : p.series.map { ($0.ref, p.updatedAt) }
        }, uniquingKeysWith: max)
        return OperatorSearch.Local(series: all, state: { state, series in
            let finished = finishedRefs.contains(series.ref) || Self.allRead(series)
            let started = startedRefs.contains(series.ref) || Self.someRead(series)
            switch state {
            case .favorite: return favoriteRefs.contains(series.ref)
            case .downloaded: return downloadedRefs.contains(series.ref)
            case .finished: return finished
            case .reading: return started && !finished
            case .unread: return !started && !finished
            case .bookmarks: return markedRefs.contains(series.ref)
            case .notes: return noteRefs.contains(series.ref)
            case .highlights: return highlightRefs.contains(series.ref)
            case .ongoing, .completed, .hiatus, .cancelled: return nil
            }
        }, inList: { name, series in
            let n = SearchMatch.fold(name)
            return lists.contains { (n.isEmpty || $0.name.contains(n)) && $0.series.contains { $0.ref == series.ref } }
        }, lastRead: lastRead, counts: seriesCounts.counts, saveCounts: { [seriesCounts] in seriesCounts.save($0) })
    }

    /// The servers' collection names, for `collection:` suggestions.
    func searchCollectionNames() async -> [String] {
        var out: [String] = []
        for server in servers { out += await OperatorSearch.collectionNames(on: client(for: server)) }
        return out
    }

    /// The server says every chapter is read.
    nonisolated static func allRead(_ s: SeriesSummary) -> Bool {
        guard let total = s.chapterCount, total > 0, let unread = s.unreadChapterCount else { return false }
        return unread == 0
    }

    /// The server says some, not all, is read.
    nonisolated static func someRead(_ s: SeriesSummary) -> Bool {
        if let read = s.pagesRead, read > 0 { return true }
        guard let total = s.chapterCount, let unread = s.unreadChapterCount else { return false }
        return unread < total
    }
}
