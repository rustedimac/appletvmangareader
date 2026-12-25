import SwiftUI
import MangaCore

/// A Reading, Paused or Finished tile picked on What You Read.
struct StatsStateRoute: Hashable {
    let state: SeriesState
}

/// The order of a state's series.
enum StatsStateOrder: String, CaseIterable, Identifiable {
    case lastRead, percentRead

    var id: String { rawValue }
    var title: String { self == .lastRead ? "Last Read" : "% Read" }
}

/// The series behind one of What You Read's state tiles
/// (`AppState.seriesByState`), each with when it was last read, how many
/// chapters and how much of it is read. Last read first, or most read
/// first with the % Read tab (Reading and Paused; Finished is all 100%).
/// Reading says over its list how many chapters are left and how long they
/// would take (`BacklogPace`).
/// Picking one opens its series page. Only series the profile can see by
/// name, as on the tile.
struct StatsStateView: View {
    @Environment(AppModel.self) private var model
    let state: SeriesState
    @Binding var path: NavigationPath
    @State private var order = StatsStateOrder.lastRead
    @FocusState private var focus: String?

    /// Last read first, with any progress changed since it was saved.
    private var lastRead: [HistoryEntry] {
        let lists = model.state.seriesByState(profile: model.activeProfile.id, gates: model.contentGates)
        return (lists[state] ?? []).map { entry in
            var entry = entry
            entry.series = model.withCurrentProgress(entry.series)
            return entry
        }
    }

    var body: some View {
        let lastRead = self.lastRead
        let sortable = state != .finished && lastRead.count > 1 && lastRead.contains { $0.readFraction != nil }
        // A series whose length isn't known goes last.
        let entries = sortable && order == .percentRead
            ? lastRead.sorted { ($0.readFraction ?? -1, $0.readAt) > ($1.readFraction ?? -1, $1.readAt) } : lastRead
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
                    if sortable {
                        SectionTabBar(tabs: StatsStateOrder.allCases, selection: $order, title: \.title,
                                      identifier: { "stats.state.order.\($0.rawValue)" }, focus: $focus,
                                      focusKey: { "order.\($0.rawValue)" }, trackIdentifier: "stats.state.orders")
                    }
                    if state == .reading, let backlog = model.state.backlogLine(entries, profile: model.activeProfile.id) {
                        Text(backlog)
                            .font(AppFont.ui(.callout))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("stats.state.backlog")
                    }
                    RowCard(tvSpacing: 12, separatorLeading: HistoryMetrics.coverWidth + Space.m) {
                        ForEach(entries) { entry in
                            StatsSeriesRow(series: entry.series, detail: detail(entry),
                                           trailing: entry.readAt.formatted(.relative(presentation: .named)),
                                           progress: state == .finished ? nil : entry.readFraction,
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
            .readableButtons()
        }
        .statsPageMargins()
        .browseBar(state.title, titled: true)
        .accessibilityIdentifier("stats.state.\(state.rawValue)")
    }

    /// "42% read · 3 chapters", with the server when there are several. No
    /// chapters before the first is finished.
    private func detail(_ entry: HistoryEntry) -> String {
        var parts: [String] = []
        if state != .finished, let fraction = entry.readFraction {
            parts.append("\(PosterBadges.percentText(fraction)) read")
        }
        if entry.chaptersRead > 0 || parts.isEmpty {
            parts.append(entry.chaptersRead == 1 ? "1 chapter" : "\(entry.chaptersRead.formatted()) chapters")
        }
        if model.servers.count > 1, let server = model.state.server(entry.series.ref.serverID) {
            parts.append(server.name)
        }
        return parts.joined(separator: " · ")
    }
}
