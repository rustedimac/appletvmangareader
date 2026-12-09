import Foundation
import MangaCore

/// What Search's operators need from the profile's own data (iPhone and
/// iPad, `OperatorSearch`): favorites, series being read, downloads, and
/// each series' read state.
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
        var seen = Set<SeriesRef>()
        let all = (favorites + reading + downloaded).filter { seen.insert($0.ref).inserted }
        return OperatorSearch.Local(series: all) { state, series in
            let finished = finishedRefs.contains(series.ref) || Self.allRead(series)
            let started = startedRefs.contains(series.ref) || Self.someRead(series)
            switch state {
            case .favorite: return favoriteRefs.contains(series.ref)
            case .downloaded: return downloadedRefs.contains(series.ref)
            case .finished: return finished
            case .reading: return started && !finished
            case .unread: return !started && !finished
            case .ongoing, .completed: return nil
            }
        }
    }

    /// The server says every chapter is read.
    nonisolated static func allRead(_ s: SeriesSummary) -> Bool {
        guard let total = s.chapterCount, total > 0, let unread = s.unreadChapters ?? s.unreadCount else { return false }
        return unread == 0
    }

    /// The server says some, not all, is read.
    nonisolated static func someRead(_ s: SeriesSummary) -> Bool {
        if let read = s.pagesRead, read > 0 { return true }
        guard let total = s.chapterCount, let unread = s.unreadChapters ?? s.unreadCount else { return false }
        return unread < total
    }
}
