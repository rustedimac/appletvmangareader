import SwiftUI
import MangaCore

#if os(iOS)
/// The List layout (`GridDensity.list`) of Library and Favorites on iPhone
/// and iPad: one row per series in a card, drawn row by row so big
/// libraries stay lazy. Each row has a small cover, the title, a detail
/// line (the poster caption: chapters, pages or progress, and the server
/// where posters show it) and the unread count or a finished check. Rows
/// keep the poster's identifiers (`poster.<id>`), scroll ids and paging.
/// tvOS has no list yet; there `GridDensity.list` draws the standard grid.
struct SeriesList: View {
    @Environment(AppModel.self) private var model
    let series: [SeriesSummary]
    var showsServer = false
    var onShow: (Int) -> Void = { _ in }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(series.enumerated()), id: \.element.id) { index, item in
                SeriesListRow(series: item, showsServer: showsServer)
                    .padding(.horizontal, RowCardMetrics.inset)
                    .cardRow(first: index == 0, last: index == series.count - 1,
                             separatorLeading: SeriesListRow.coverWidth + Space.m)
                    .id(item.ref)
                    .onAppear { onShow(index) }
            }
        }
        .padding(.vertical, Space.s)
        .accessibilityIdentifier("series.list")
    }
}

/// One series in the List layout.
struct SeriesListRow: View {
    @Environment(AppModel.self) private var model
    let series: SeriesSummary
    var showsServer = false

    static let coverWidth: CGFloat = 44

    var body: some View {
        let style = model.posterCaption
        let shown = badgeSeries
        let badges = PosterBadges(series: shown, caption: style == .off ? .chapters : style)
        let blurred = model.isBlurred(series)
        NavigationLink(value: series) {
            HStack(spacing: Space.m) {
                PosterImage(url: series.coverURL, server: model.client(for: series.ref), title: series.title,
                            blurred: blurred)
                    .frame(width: Self.coverWidth, height: Self.coverWidth * 1.5)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(series.title)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .accessibilityIdentifier("poster.title.\(series.ref.seriesID)")
                    if let detail = detail(badges) {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let read = badges.titleProgress ?? badges.progress {
                        TitleProgressBar(fraction: read)
                            .frame(maxWidth: 160)
                            .padding(.top, Space.xxs)
                            .accessibilityHidden(true)
                    }
                }
                Spacer(minLength: Space.s)
                trailing(badges.corner)
            }
            .padding(.vertical, Space.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(serverName.map { "\(series.title), \($0)" } ?? series.title)
        // Same as the poster: a Blurred cover says so (content levels).
        .accessibilityValue(blurred ? ["blurred, needs the parental PIN", badges.accessibilityValue]
            .filter { !$0.isEmpty }.joined(separator: ", ") : badges.accessibilityValue)
        .accessibilityIdentifier("poster.\(series.ref.seriesID)")
        .onAppear { requestCountIfNeeded(style) }
        .onDisappear { model.seriesCounts.cancel(series.ref) }
    }

    private func detail(_ badges: PosterBadges) -> String? {
        let parts = [badges.caption, serverName].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func trailing(_ corner: PosterBadges.Corner) -> some View {
        switch corner {
        case .unread(let n):
            // Information, not a control: plain secondary digits like a
            // mail count, no tinted capsule (the row itself is the button).
            Text("\(n)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel("\(n) unread")
        case .finished:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Finished")
        case .none:
            EmptyView()
        }
    }

    private var serverName: String? {
        guard showsServer else { return nil }
        return model.state.server(series.ref.serverID)?.name
    }

    /// Same as the poster: current progress, guests without the owner's.
    private var badgeSeries: SeriesSummary {
        let counted = series.withCount(model.seriesCounts.count(for: series.ref))
        return model.withCurrentProgress(model.isGuest ? GuestSession.withoutServerProgress(counted) : counted)
    }

    private func requestCountIfNeeded(_ style: PosterCaption) {
        guard style.needsChapterCount(badgeSeries), model.seriesCounts.count(for: series.ref) == nil,
              let client = model.client(for: series.ref) else { return }
        model.seriesCounts.request(series.ref, client: client)
    }
}
#endif
