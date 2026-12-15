import SwiftUI
import MangaCore

extension AppModel {
    /// The active profile's favorites across every server, newest first,
    /// leaving out libraries/categories the profile doesn't import and
    /// anything its content filter hides.
    var favorites: [Favorite] { state.visibleFavorites(profile: activeProfile.id, gates: contentGates) }
}

/// Collection > Favorites: the sort bar and the poster grid. Lives inside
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
                    FavoritesSortBar()
                    FavoritesGrid()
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

/// Sort options above the Favorites grid. Apple TV: a row of options;
/// picking the current one again flips the direction. iPhone and iPad: one
/// "Sort: Title" menu, like a library's Sort & View, because the row of
/// seven options ran off the side of an iPhone with nothing to show there
/// were more. The direction button flips the order on both (not for
/// Random); Shuffle switches to Random and deals a new order each press,
/// as on a list's page. The choice is saved for the profile.
struct FavoritesSortBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sort = model.favoritesSort
        #if os(tvOS)
        ScrollView(.horizontal) {
            HStack(spacing: 16) {
                Text("Sort")
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .foregroundStyle(.secondary)
                ForEach(FavoritesSortKey.allCases) { key in
                    OptionButton(title: key.title, isSelected: sort.key == key) {
                        changeSort { $0.selecting(key) }
                    }
                    .accessibilityIdentifier("favorites.sort.\(key.rawValue)")
                }
                directionButton(sort)
                shuffleButton(sort)
            }
            .padding(.vertical, 20)
        }
        .scrollClipDisabled()
        .tvFocusSection()
        #else
        HStack(spacing: Space.m) {
            Menu {
                Picker("Sort", selection: Binding(get: { sort.key },
                                                  set: { key in changeSort { $0.key == key ? $0 : $0.selecting(key) } })) {
                    ForEach(FavoritesSortKey.allCases) { key in
                        Text(key.title).tag(key)
                    }
                }
            } label: {
                Label("Sort: \(sort.key.title)", panelImage: "chevron.up.chevron.down")
                    .font(AppFont.ui(.callout))
                    .lineLimit(1) // full-text: fixed label
                    // A 44 pt tall touch; the look is unchanged.
                    .frame(minHeight: Size.minTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("favorites.sort.menu")
            .accessibilityValue(sort.key.rawValue)
            directionButton(sort)
            shuffleButton(sort)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .padding(.vertical, Space.s)
        #endif
    }

    /// Flips the order; not shown for Random, which has none.
    @ViewBuilder private func directionButton(_ sort: FavoritesSort) -> some View {
        if let direction = sort.directionLabel {
            Button {
                changeSort { $0.reversed() }
            } label: {
                Label(direction, panelImage: sort.ascending ? "arrow.up" : "arrow.down")
                    .font(AppFont.ui(.callout))
                    .lineLimit(1) // full-text: fixed label
                    #if os(iOS)
                    .frame(minHeight: Size.minTarget)
                    .contentShape(Rectangle())
                    #endif
            }
            .accessibilityIdentifier("favorites.sort.direction")
            .accessibilityValue(sort.ascending ? "ascending" : "descending")
        }
    }

    /// Shuffle, as on a list's page: switches to Random and deals a new
    /// order each press, which stays until the next press.
    private func shuffleButton(_ sort: FavoritesSort) -> some View {
        Button {
            let model = self.model
            Task { @MainActor in model.shuffleFavorites() }
        } label: {
            Label("Shuffle", panelImage: "shuffle")
                .font(AppFont.ui(.callout))
                .lineLimit(1) // full-text: fixed label
                #if os(iOS)
                .frame(minHeight: Size.minTarget)
                .contentShape(Rectangle())
                #endif
        }
        .accessibilityIdentifier("favorites.shuffle")
        .accessibilityValue(sort.seed.map(String.init) ?? "")
    }

    /// Writes the new sort after the press's own update pass. Written during
    /// it, SwiftUI sometimes dropped the change for the grid, which then kept
    /// the old order (about half the time in UI tests). Reads the current
    /// sort at that point, so quick presses build on each other.
    private func changeSort(_ change: @escaping (FavoritesSort) -> FavoritesSort) {
        let model = self.model
        Task { @MainActor in model.setFavoritesSort(change(model.favoritesSort)) }
    }
}
