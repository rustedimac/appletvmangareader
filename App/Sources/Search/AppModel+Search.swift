import Foundation
import MangaCore

/// Search's saved state for the active profile (`SearchPreferences`): the
/// recent list, its off switch and By Server or Merged results. A guest
/// keeps no recents (their state is never saved anyway).
extension AppModel {
    var searchPreferences: SearchPreferences { state.searchPreferences(profile: activeProfile.id) }

    /// The recent list to show: none in a guest session or when it is off.
    /// A series entry shows only while the profile may see it now: a
    /// filter tightened since (or a server not loaded yet) leaves it out.
    var recentSearches: [RecentSearch] {
        guard !isGuest else { return [] }
        return searchPreferences.recents.filter { entry in
            guard let series = entry.series else { return true }
            return contentLevel(of: series) == .visible && !contentFilter(for: series.ref.serverID).mayHide(series)
        }
    }

    /// Puts an entry first in the recent list. Skipped for a guest, and for
    /// anything the profile may only open with the PIN.
    func recordRecentSearch(_ entry: RecentSearch) {
        guard !isGuest else { return }
        if entry.series?.isBlurred == true { return }
        updateSearchPreferences { $0.record(entry) }
    }

    func removeRecentSearch(_ id: RecentSearch.ID) {
        updateSearchPreferences { $0.remove(id) }
    }

    func clearRecentSearches() {
        updateSearchPreferences { $0.recents = [] }
    }

    func setKeepsRecentSearches(_ keeps: Bool) {
        updateSearchPreferences { $0.setKeepsRecents(keeps) }
    }

    func setMergesSearchResults(_ merges: Bool) {
        updateSearchPreferences { $0.mergesServers = merges }
    }

    private func updateSearchPreferences(_ change: (inout SearchPreferences) -> Void) {
        let profile = activeProfile.id
        update { $0.updateSearchPreferences(profile: profile, change) }
    }

    /// Genre and tag names the servers list that the profile may see on
    /// every server (Visible only), for the suggestions while typing.
    func searchTagNames() async -> [String] {
        let shown = servers
        let facets = await contentFacets(of: shown, keeping: .none)
        let filters = shown.map { contentFilter(for: $0.id) }
        let genres = facets.genres.filter { name in filters.allSatisfy { $0.level(ofGenre: name) == .visible } }
        let tags = facets.tags.filter { name in filters.allSatisfy { $0.level(ofTag: name) == .visible } }
        return genres + tags
    }
}
