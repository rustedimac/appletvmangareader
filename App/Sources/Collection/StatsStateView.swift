import SwiftUI
import MangaCore

/// A Reading, Paused or Finished tile picked on What You Read.
struct StatsStateRoute: Hashable {
    let state: SeriesState
}

/// The series behind one of What You Read's state tiles, last read first
/// (`AppState.seriesByState`), each with when it was last read and how
/// many chapters. Picking one opens its series page. Only series the
/// profile can see by name, as on the tile.
struct StatsStateView: View {
    @Environment(AppModel.self) private var model
    let state: SeriesState
    @Binding var path: NavigationPath

    var body: some View {
        let entries = model.state.seriesByState(profile: model.activeProfile.id, gates: model.contentGates)[state] ?? []
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: platformValue(tv: 40, touch: Space.xl)) {
                #if os(tvOS)
                // tvOS pushed pages have no navigation title.
                Text(state.title)
                    .font(AppFont.ui(.title3, weight: .bold))
                    .lineLimit(1) // full-text: fixed label
                #endif
                if entries.isEmpty {
                    BrowseMessage(title: "No titles to show",
                                  message: "There are no titles to list here.",
                                  systemImage: "books.vertical")
                        .emptyStateFocus()
                } else {
                    RowCard(tvSpacing: 12, separatorLeading: HistoryMetrics.coverWidth + Space.m) {
                        ForEach(entries) { entry in
                            StatsSeriesRow(series: entry.series, detail: detail(entry),
                                           trailing: entry.readAt.formatted(.relative(presentation: .named)),
                                           identifier: "stats.state.series.\(entry.series.ref.seriesID)") {
                                path.append(entry.series)
                            }
                        }
                    }
                    .tvFocusSection()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, platformValue(tv: Space.l, touch: Space.s))
            .padding(.bottom, platformValue(tv: 60, touch: Space.xl))
            .backScrollsToTop()
        }
        .screenMargins()
        .browseBar(state.title, titled: true)
        .accessibilityIdentifier("stats.state.\(state.rawValue)")
    }

    /// "3 chapters read", with the server when there are several.
    private func detail(_ entry: HistoryEntry) -> String {
        var parts = [entry.chaptersRead == 1 ? "1 chapter read" : "\(entry.chaptersRead.formatted()) chapters read"]
        if model.servers.count > 1, let server = model.state.server(entry.series.ref.serverID) {
            parts.append(server.name)
        }
        return parts.joined(separator: " · ")
    }
}
