import SwiftUI
import MangaCore

extension AppModel {
    /// The active profile's favorites across every server, newest first,
    /// leaving out libraries/categories the profile doesn't import and
    /// anything its content filter hides.
    var favorites: [Favorite] { state.visibleFavorites(profile: activeProfile.id, gates: contentGates) }
}

/// Collection > Favorites: the poster grid, under the sort row on Apple TV
/// (iPhone and iPad sort from Collection's bar). Lives inside
/// `CollectionView`'s scroll view and navigation stack.
struct FavoritesSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.favorites.isEmpty {
                BrowseMessage(title: "No favorites yet",
                              message: "Open a series and choose Favorite to keep it here.",
                              systemImage: "heart")
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    #if os(tvOS)
                    FavoritesSortControl()
                    #endif
                    FavoritesGrid()
                        .padding(.top, platformValue(tv: 0, touch: Space.l))
                }
            }
        }
        .task(id: model.contentKey) { await model.refreshStaleFavorites() }
    }
}

/// The favorites in the profile's order. Its own view, so the sort it
/// depends on is read here and not only by `FavoritesSection`, whose body can
/// re-run during the press that changes the sort.
private struct FavoritesGrid: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sort = model.favoritesSort
        let favorites = model.sortedFavorites.map(\.series)
        SeriesGrid(series: favorites, showsServer: model.servers.count > 1)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("favorites.grid")
            .accessibilityValue(favorites.map(\.ref.seriesID).joined(separator: ","))
            // Rebuild on a new order: LazyVGrid can keep stale cell
            // positions when every item moves at once (a reversal).
            .id(sort)
            // Every poster here is a favorite: the heart would say nothing.
            .environment(\.hidesFavoriteMark, true)
    }
}

/// Favorites' sort (`FavoritesSort`): an icon menu in Collection's bar on
/// iPhone and iPad, a row above the grid on Apple TV. Picking Random deals a
/// new order. The choice is saved for the profile.
struct FavoritesSortControl: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sort = model.favoritesSort
        #if os(tvOS)
        SortBar(title: sort.key.title, value: sort.key.rawValue, order: sort.directionLabel,
                ascending: sort.ascending, seed: sort.seed, prefix: "favorites",
                flip: { change { $0.reversed() } }, shuffle: shuffle) { items(sort) }
        #else
        Menu {
            items(sort)
            if sort.key == .random {
                Button(action: shuffle) { Label("Shuffle Again", panelImage: "shuffle") }
                    .accessibilityIdentifier("favorites.shuffle")
            }
        } label: {
            Label("Sort: \(sort.key.title)", panelImage: "arrow.up.arrow.down")
        }
        .help("Sort")
        .accessibilityIdentifier("favorites.sort.menu")
        .accessibilityValue(sort.key.rawValue)
        #endif
    }

    private func items(_ sort: FavoritesSort) -> some View {
        SortMenuItems(fields: FavoritesSortKey.allCases, title: \.title, selected: sort.key,
                      order: sort.directionLabel, ascending: sort.ascending, identifier: "favorites.sort",
                      pick: { key in if key == .random { shuffle() } else { change { $0.selecting(key) } } },
                      flip: { change { $0.reversed() } })
    }

    /// Switches to Random with a new order, which stays until the next one.
    private func shuffle() {
        let model = self.model
        Task { @MainActor in model.shuffleFavorites() }
    }

    /// Writes the new sort after the press's own update pass. Written during
    /// it, SwiftUI sometimes dropped the change for the grid, which then kept
    /// the old order (about half the time in UI tests). Reads the current
    /// sort at that point, so quick presses build on each other.
    private func change(_ change: @escaping (FavoritesSort) -> FavoritesSort) {
        let model = self.model
        Task { @MainActor in model.setFavoritesSort(change(model.favoritesSort)) }
    }
}
