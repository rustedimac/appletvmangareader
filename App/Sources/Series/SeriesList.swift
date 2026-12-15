import SwiftUI
import MangaCore

/// The List layout (`GridDensity.list`) of Library and Favorites: one row
/// per series, drawn lazily so big libraries stay light. Each row has a
/// small cover, the title, a detail line (the authors, the poster caption:
/// chapters, pages or progress, and the server where posters show it) and the unread
/// count or a finished check. Rows keep the poster's identifiers
/// (`poster.<id>`), scroll ids and paging.
///
/// iPhone and iPad: one column of rows in a card. Apple TV: two columns of
/// focus platters from margin to margin (one 1,760 pt row would be a
/// runway, docs/DESIGN_GUIDE.md §1), read across then down, from the right
/// when the library's grid order is right to left.
struct SeriesList: View {
    @Environment(AppModel.self) private var model
    let series: [SeriesSummary]
    var showsServer = false
    /// Apple TV: fill the columns right to left (manga order).
    var rightToLeft = false
    /// Lets the library move focus to a row (A–Z jump).
    var focus: FocusState<SeriesRef?>.Binding? = nil
    var onShow: (Int) -> Void = { _ in }

    var body: some View {
        #if os(tvOS)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SeriesListMetrics.columnSpacing,
                                                     alignment: .top),
                                 count: SeriesListMetrics.columns),
                  alignment: .leading, spacing: SeriesListMetrics.rowSpacing) {
            ForEach(Array(series.enumerated()), id: \.element.id) { index, item in
                SeriesListRow(series: item, showsServer: showsServer, focus: focus)
                    .id(item.ref)
                    .onAppear { onShow(index) }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, rightToLeft ? .rightToLeft : .leftToRight)
        .padding(.vertical, SeriesListMetrics.rowSpacing)
        .tvFocusSection()
        // Rows stay their own elements under the list's identifier.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("series.list")
        #else
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(series.enumerated()), id: \.element.id) { index, item in
                // `cardRow` insets the row (John 2026-11-30: a second inset
                // here pushed the covers and counts in by twice the margin,
                // off the separator line).
                SeriesListRow(series: item, showsServer: showsServer)
                    .cardRow(first: index == 0, last: index == series.count - 1,
                             separatorLeading: SeriesListRow.coverWidth + Space.m)
                    .id(item.ref)
                    .onAppear { onShow(index) }
            }
        }
        .padding(.vertical, Space.s)
        .accessibilityIdentifier("series.list")
        #endif
    }
}

#if os(tvOS)
/// The Apple TV list: two equal columns across the 1,760 pt safe width.
enum SeriesListMetrics {
    static let columns = 2
    /// Rows side by side are focusable neighbours (`Space.l`, 40).
    static let columnSpacing: CGFloat = Space.l
    /// Rows above one another: a custom stack of buttons (`Space.m`, 24).
    static let rowSpacing: CGFloat = Space.m
    /// The cover's inset in its platter on every side: the system
    /// button's vertical content inset.
    static let coverInset: CGFloat = 15
}
#endif

/// One series in the List layout.
struct SeriesListRow: View {
    @Environment(AppModel.self) private var model
    #if os(tvOS)
    @Environment(\.openSeriesFromPoster) private var openSeries
    #endif
    let series: SeriesSummary
    var showsServer = false
    /// Lets the library move focus to this row (A–Z jump).
    var focus: FocusState<SeriesRef?>.Binding? = nil
    #if os(tvOS)
    @State private var markError: String?
    /// Mark Series as Unread waits for OK (`ConfirmSeriesUnread`).
    @State private var confirmsSeriesUnread = false
    #endif
    /// Asks for a new list's name (Add to List > New List).
    @State private var listPrompt: ListNamePrompt?
    #if os(iOS)
    /// The Library list's selection; nil where the page offers no Select.
    @Environment(\.seriesSelection) private var selection
    #endif

    /// The cover is 1.5× as tall. Apple TV: 60 × 90, which sets the row's
    /// height (the two text lines need 72), so every row is the same.
    static let coverWidth: CGFloat = platformValue(tv: 60, touch: 44)

    var body: some View {
        #if os(tvOS)
        if let focus {
            tvRow.focused(focus, equals: series.ref)
        } else {
            tvRow
        }
        #else
        touchRow
        #endif
    }

    #if os(tvOS)
    /// A link to the series, or a button where a link can't reach the
    /// stack (Search's `TVSearchField`), as `SeriesPoster` does.
    @ViewBuilder
    private func opener<Content: View>(@ViewBuilder label: () -> Content) -> some View {
        if let openSeries {
            Button(action: { openSeries(series) }, label: label)
        } else {
            NavigationLink(value: series, label: label)
        }
    }

    /// A focus platter like a settings row: cover, title over the detail
    /// line, and the unread count or finished check at the trailing end.
    /// Both text lines are always there (an empty detail keeps its line),
    /// so titles line up across the two columns.
    private var tvRow: some View {
        let style = PosterCaption.chapters
        let badges = PosterBadges(series: badgeSeries, caption: style)
        let blurred = model.isBlurred(series)
        let detail = tvDetail(badges)
        return opener {
            HStack(spacing: Space.m) {
                // No title card on a cover this small (it showed "…"); the
                // title is right beside it.
                PosterImage(url: series.coverURL, server: model.client(for: series.ref), blurred: blurred)
                    .frame(width: Self.coverWidth, height: Self.coverWidth * 1.5)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(series.title)
                        .fullTextOnFocus(1)
                    Text(detail.isEmpty ? " " : detail)
                        .font(TextStyle.detail)
                        .foregroundStyle(.secondary)
                        .fullTextOnFocus(1)
                }
                Spacer(minLength: Space.s)
                trailing(badges.corner)
            }
            // The cover sits as far from the platter's leading edge as from
            // its top and bottom (the system button's content inset is 30
            // at the sides and 15 above and below; measured 2026-11-30).
            .padding(.leading, SeriesListMetrics.coverInset - RowMetrics.textLeading)
            .frame(maxWidth: .infinity, alignment: .leading)
            // A right-to-left list flips the columns, not the row.
            .environment(\.layoutDirection, .leftToRight)
        }
        .accessibilityLabel(serverName.map { "\(series.title), \($0)" } ?? series.title)
        .accessibilityValue(([model.blurNote(series), detail, badges.accessibilityValue])
            .filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityIdentifier("poster.\(series.ref.seriesID)")
        // Play/Pause opens the reader, Select the series page.
        .playOpensReader(series)
        .contextMenu {
            CollectionMenuItems(series: series, prompt: $listPrompt)
            Button {
                confirmsSeriesUnread = true
            } label: {
                Label("Mark Series as Unread", panelImage: "circle")
            }
            .accessibilityIdentifier("poster.menu.seriesUnread")
        }
        .listNamePrompt($listPrompt)
        .alert("Couldn't mark as unread", isPresented: Binding(get: { markError != nil }, set: { if !$0 { markError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(markError ?? "")
        }
        .modifier(ConfirmSeriesUnread(isPresented: $confirmsSeriesUnread) {
            Task {
                do {
                    try await model.markSeriesUnread(series.ref)
                } catch {
                    markError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
        })
        .onAppear { requestCountIfNeeded(style) }
        .onDisappear { model.seriesCounts.cancel(series.ref) }
    }

    /// "42 chapters · 40% read · Server": the row has no bar, so a started
    /// series says how far it is in words.
    private func tvDetail(_ badges: PosterBadges) -> String {
        var parts = [authorText, badges.caption].compactMap { $0 }
        if badges.corner != .finished, let read = badges.titleProgress ?? badges.progress, read > 0 {
            parts.append("\(PosterBadges.percentText(read)) read")
        }
        if let serverName { parts.append(serverName) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    #endif

    #if os(iOS)
    private var touchRow: some View {
        let style = PosterCaption.chapters
        let shown = badgeSeries
        let badges = PosterBadges(series: shown, caption: style)
        let blurred = model.isBlurred(series)
        return NavigationLink(value: series) {
            HStack(spacing: Space.m) {
                // While selecting, the checkbox leads the row (John,
                // 2026-12-14).
                if let selection, selection.isActive {
                    SelectionCheckbox(isSelected: selection.isSelected(series.id), onCover: false)
                }
                // No title card on a cover this small (it showed "…"); the
                // title is right beside it.
                PosterImage(url: series.coverURL, server: model.client(for: series.ref), blurred: blurred)
                    .frame(width: Self.coverWidth, height: Self.coverWidth * 1.5)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(series.title)
                        .foregroundStyle(.primary)
                        .lineLimit(2) // full-text: long-press menu
                        .accessibilityIdentifier("poster.title.\(series.ref.seriesID)")
                    if let detail = detail(badges) {
                        Text(detail)
                            .font(TextStyle.detail)
                            .foregroundStyle(.secondary)
                            .lineLimit(1) // full-text: long-press menu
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
            .padding(.vertical, RowCardMetrics.verticalInset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(serverName.map { "\(series.title), \($0)" } ?? series.title)
        // Same as the poster: a Blurred cover says so (content levels).
        .accessibilityValue([model.blurNote(series), badges.accessibilityValue]
            .filter { !$0.isEmpty }.joined(separator: ", "))
        .selectableIdentifier("poster.\(series.ref.seriesID)", selecting: selection?.isActive == true)
        // The whole title and detail line, then Favorite, Add to List and,
        // on a list's page, Remove from List.
        .contextMenu {
            FullTextSection(series.title, detail(badges))
            if let selection, !selection.isActive {
                SelectMenuItem(identifier: "poster.menu.select") { selection.begin(with: series.id) }
            }
            CollectionMenuItems(series: series, prompt: $listPrompt)
        }
        // While selecting, a tap picks the series (`selectable`).
        .selectable(in: selection, item: series, label: serverName.map { "\(series.title), \($0)" } ?? series.title,
                    identifier: "poster.\(series.ref.seriesID)")
        .listNamePrompt($listPrompt)
        .onAppear { requestCountIfNeeded(style) }
        .onDisappear { model.seriesCounts.cancel(series.ref) }
    }

    private func detail(_ badges: PosterBadges) -> String? {
        let parts = [authorText, badges.caption, serverName].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    #endif

    @ViewBuilder
    private func trailing(_ corner: PosterBadges.Corner) -> some View {
        switch corner {
        case .unread(let n):
            // Information, not a control: plain secondary digits like a
            // mail count, no tinted capsule (the row itself is the button).
            Text("\(n)")
                .textStyle(.caption, digits: true)
                .foregroundStyle(.secondary)
                .accessibilityLabel("\(n) unread")
        case .finished:
            Image(panelName: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Finished")
        case .none:
            EmptyView()
        }
    }

    /// The authors lead the detail line, unless Show Author is off.
    private var authorText: String? {
        model.browsePreferences.showsAuthor ? badgeSeries.authorLine : nil
    }

    private var serverName: String? {
        guard showsServer else { return nil }
        return model.state.server(series.ref.serverID)?.name
    }

    /// Same as the poster: current progress, guests without the owner's.
    private var badgeSeries: SeriesSummary {
        let counted = series.withCount(model.seriesCounts.count(for: series.ref))
        return model.withCurrentProgress(model.hidesServerProgress(counted.ref.serverID)
                                       ? GuestSession.withoutServerProgress(counted) : counted)
    }

    private func requestCountIfNeeded(_ style: PosterCaption) {
        let needsAuthors = model.browsePreferences.showsAuthor && badgeSeries.authors == nil
        guard style.needsChapterCount(badgeSeries) || needsAuthors, model.seriesCounts.count(for: series.ref) == nil,
              let client = model.client(for: series.ref) else { return }
        model.seriesCounts.request(series.ref, client: client)
    }
}
