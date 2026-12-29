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
    #if targetEnvironment(macCatalyst)
    @Environment(\.macSearch) private var search
    #endif

    var body: some View {
        let sort = model.favoritesSort
        let all = model.sortedFavorites.map(\.series)
        #if targetEnvironment(macCatalyst)
        let favorites = search?.narrowed(all) ?? all
        if favorites.isEmpty { MacNoMatch(place: "Favorites") }
        #else
        let favorites = all
        #endif
        SeriesGrid(series: favorites, showsServer: model.servers.count > 1)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("favorites.grid")
            .accessibilityValue(favorites.map(\.ref.seriesID).joined(separator: ","))
            // Rebuild on a new order: LazyVGrid can keep stale cell
            // positions when every item moves at once (a reversal).
            .id(sort)
            // Every poster here is a favorite: the heart would say nothing.
            .environment(\.hidesFavoriteMark, true)
            #if targetEnvironment(macCatalyst)
            .environment(\.macTable, table(sort))
            .environment(\.macCoversAreSaved, true)
            #endif
    }

    #if targetEnvironment(macCatalyst)
    private func table(_ sort: FavoritesSort) -> MacTablePlace {
        let keys: [MacColumn: FavoritesSortKey] = [.title: .title, .author: .author, .unread: .unread, .lastRead: .lastRead,
                                                      .added: .serverAdded, .server: .server]
        let sorted = keys.first { $0.value == sort.key }?.key
        return MacTablePlace(id: "favorites", sorted: sorted, ascending: sort.ascending, sortable: Set(keys.keys),
                             unread: Dictionary(model.favorites.compactMap { f in f.unreadChapters.map { (f.series.ref, $0) } }, uniquingKeysWith: { a, _ in a })) { [model] column in
            if let key = keys[column] { model.setFavoritesSort(column == sorted ? sort.reversed() : sort.selecting(key)) }
        }
    }
    #endif
}

/// Favorites' sort (`FavoritesSort`): an icon in Collection's bar on
/// iPhone and iPad, a row above the grid on Apple TV. Picking Random deals a
/// new order. The choice is saved for the profile.
struct FavoritesSortControl: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sort = model.favoritesSort
        SortControl(identifier: "favorites.sort", fields: FavoritesSortKey.allCases, title: \.title,
                    selected: sort.key, order: sort.directionLabel, ascending: sort.ascending,
                    random: .random, seed: sort.seed,
                    pick: { key in if key == .random { shuffle() } else { change { $0.selecting(key) } } },
                    flip: { change { $0.reversed() } })
            .sortRow()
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
