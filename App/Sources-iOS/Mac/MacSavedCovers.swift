#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

extension EnvironmentValues {
    /// Favorites and lists: covers of series as they were saved, whose bar and
    /// number the server hasn't said.
    @Entry var macCoversAreSaved = false
}

/// Loads what a saved cover on screen lacks, one series after another: the
/// request the details beside it make, kept as that is.
@MainActor
final class MacSavedCovers {
    static let shared = MacSavedCovers()
    /// Whose favorites are being checked (`AppModel.refreshStaleFavorites`).
    static var refreshing: Set<Profile.ID> = []
    private var waiting: [SeriesSummary] = []
    private var isRunning = false
    private var loadedAt: [AppModel.ProfileSeriesKey: Date] = [:]

    func show(_ series: SeriesSummary, _ model: AppModel) {
        guard isDue(series.ref, model), !model.asksPIN(toOpen: series),
              !waiting.contains(where: { $0.ref == series.ref }) else { return }
        waiting.append(series)
        guard !isRunning else { return }
        isRunning = true
        Task {
            while !waiting.isEmpty { await load(waiting.removeFirst().ref, model) }
            isRunning = false
        }
    }

    /// Scrolled away before its turn.
    func hide(_ ref: SeriesRef) { waiting.removeAll { $0.ref == ref } }

    private func load(_ ref: SeriesRef, _ model: AppModel) async {
        let profile = model.activeProfile.id
        guard isDue(ref, model), let server = model.state.server(ref.serverID), model.serverIssue(for: server) == nil,
              let detail = try? await model.seriesDetail(ref), model.activeProfile.id == profile else { return }
        model.noteProgress(of: detail, for: ref)
        loadedAt[.init(profile: profile, series: ref)] = .now
    }

    /// Not known yet, or loaded here an hour ago: it may have been read elsewhere.
    private func isDue(_ ref: SeriesRef, _ model: AppModel) -> Bool {
        guard model.knowsProgress(of: ref) else { return true }
        return loadedAt[.init(profile: model.activeProfile.id, series: ref)].map { $0.timeIntervalSinceNow < -3600 }
            ?? !model.isFavorite(ref) // the sidebar checks those
    }
}

extension PosterBadges {
    /// With nothing else to show, the unread chapters saved with the series.
    func filled(_ savedUnread: Int?) -> PosterBadges {
        // None may also mean no chapters yet: that isn't finished.
        guard corner == .none, let savedUnread, savedUnread > 0 else { return self }
        return PosterBadges(corner: .unread(savedUnread), progress: progress)
    }
}
#endif
