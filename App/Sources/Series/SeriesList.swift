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
    /// See `SeriesGrid`.
    var total: Int?
    var hasMore = false
    var onShow: (Int) -> Void = { _ in }
    #if os(iOS)
    @Environment(\.openSeriesSwipe) private var openSwipe
    @Environment(\.seriesSelection) private var selection
    #endif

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
                row(item)
                    .cardRow(last: index == series.count - 1, separatorLeading: SeriesListRow.coverWidth + Space.m)
                    .id(item.ref)
                    .onAppear { onShow(index) }
            }
        }
        #if targetEnvironment(macCatalyst)
        .macBlock(series, total: total, hasMore: hasMore)
        #endif
        .padding(.vertical, Space.s)
        .accessibilityIdentifier("series.list")
        #endif
    }

    #if os(iOS)
    /// Where the page allows it, a swipe left favorites the series, or
    /// unfavorites it (John, 2026-12-24). None while selecting: a slide
    /// picks series then.
    @ViewBuilder
    private func row(_ item: SeriesSummary) -> some View {
        let row = SeriesListRow(series: item, showsServer: showsServer)
        if let openSwipe {
            let favorite = model.isFavorite(item.ref)
            row.rowSwipe(favorite ? "Unfavorite" : "Favorite", symbol: favorite ? "heart.slash" : "heart",
                         identifier: "poster.swipe.favorite", enabled: selection?.isActive != true,
                         id: "\(item.id)", openRow: openSwipe, edge: .trailing) { model.toggleFavorite(item) }
        } else {
            row
        }
    }
    #endif
}

#if os(iOS)
extension EnvironmentValues {
    /// The list row a short swipe left open; nil where rows don't swipe
    /// (Collection: a swipe turns its pages).
    @Entry var openSeriesSwipe: Binding<String?>?
}
#endif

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
    #if os(iOS)
    /// The Library list's selection; nil where the page offers no Select.
    @Environment(\.seriesSelection) private var selection
    @Environment(\.hidesFavoriteMark) private var hidesFavoriteMark
    #endif
    #if targetEnvironment(macCatalyst)
    @Environment(\.macSeriesPage) private var macPage
    @Environment(\.macBlock) private var macBlock
    /// In a table (`MacSeriesTable`): its columns, and the row's place in it.
    var tableColumns: [(column: SeriesColumn, width: CGFloat)]?
    var number = 0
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
        #elseif targetEnvironment(macCatalyst)
        if let tableColumns { tableRow(tableColumns) } else { touchRow }
        #else
        touchRow
        #endif
    }

    #if targetEnvironment(macCatalyst)
    private func tableRow(_ columns: [(column: SeriesColumn, width: CGFloat)]) -> some View {
        let shown = badgeSeries, badges = PosterBadges(series: shown, caption: .chapters)
        let isSelected = macBlock.map { macPage?.selection.isSelected(MacSlot(block: $0, ref: series.ref)) == true } ?? false
        let style = isSelected ? AnyShapeStyle(AppColor.onTintFill) : AnyShapeStyle(.secondary)
        return HStack(spacing: 0) {
            ForEach(columns, id: \.column) { column, width in
                // A stack: an empty cell keeps its place.
                ZStack { cell(column, shown, badges, isSelected ? style : AnyShapeStyle(.primary), style) }
                    .lineLimit(1) // full-text: the tooltip
                    .monospacedDigit()
                    .frame(width: width - MacTableMetrics.gap, alignment: column.isTrailing ? .trailing : .leading)
                    .padding(.trailing, MacTableMetrics.gap)
            }
        }
        .foregroundStyle(style)
        .frame(height: MacTableMetrics.coverRow)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(series.title)
        .accessibilityValue(([showsFavoriteMark ? "Favorite" : "", model.blurNote(series)]
            + columns.compactMap { spoken($0.column, shown, badges) }).filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityIdentifier("poster.\(series.ref.seriesID)")
        .seriesMenu(series, title: [series.title])
        .macSelectable(series, isRow: true, fill: AppColor.tintFill)
        .help(series.title) // outside the menu
        .onAppear { requestCountIfNeeded(.chapters) }
        .onDisappear { model.seriesCounts.cancel(series.ref) }
    }

    @ViewBuilder
    private func cell(_ column: SeriesColumn, _ shown: SeriesSummary, _ badges: PosterBadges, _ titleStyle: AnyShapeStyle,
                      _ style: AnyShapeStyle) -> some View {
        switch column {
        case .title:
            HStack(spacing: Space.s) {
                PosterImage(url: series.coverURL, server: model.client(for: series.ref), blurred: model.isBlurred(series))
                    .frame(width: MacTableMetrics.cover.width, height: MacTableMetrics.cover.height)
                    .clipShape(RoundedRectangle(cornerRadius: Space.xxs))
                Text(series.title).foregroundStyle(titleStyle)
                if showsFavoriteMark { Image(panelName: "heart.fill").textStyle(.caption) }
            }
        case .unread: trailing(badges.corner, style: style)
        default: Text(text(column, shown) ?? "")
        }
    }

    private func text(_ column: SeriesColumn, _ shown: SeriesSummary) -> String? {
        switch column {
        case .number: number.formatted()
        case .author: shown.authorLine
        case .lastRead: model.lastRead(series.ref)?.tableDay
        case .added: series.serverAddedAt?.tableDay
        case .type: series.format.map { $0 == .images ? "Comic" : $0.browseTitle }
        case .server: serverName
        case .title, .unread: nil
        }
    }

    /// "Last Read Yesterday": the row is read as one line.
    private func spoken(_ column: SeriesColumn, _ shown: SeriesSummary, _ badges: PosterBadges) -> String? {
        switch column {
        case .title, .number: nil
        case .unread: badges.accessibilityValue
        default: text(column, shown).map { "\(column.title) \($0)" }
        }
    }
    #endif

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
                    .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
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
        .seriesMenu(series, title: [series.title])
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
    /// On the Mac a click selects (`macSelectable`).
    @ViewBuilder
    private func opener<Content: View>(@ViewBuilder label: () -> Content) -> some View {
        #if targetEnvironment(macCatalyst)
        if macPage != nil {
            label().accessibilityElement(children: .ignore)
        } else {
            NavigationLink(value: series, label: label)
        }
        #else
        NavigationLink(value: series, label: label)
        #endif
    }

    private var touchRow: some View {
        let style = PosterCaption.chapters
        let shown = badgeSeries
        let badges = PosterBadges(series: shown, caption: style)
        let blurred = model.isBlurred(series)
        return opener {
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
                    .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(series.title)
                        .foregroundStyle(.primary)
                        .lineLimit(2) // full-text: long-press menu
                        #if targetEnvironment(macCatalyst)
                        .macSelectedName(series.ref)
                        #endif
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
                if showsFavoriteMark {
                    Image(panelName: "heart.fill")
                        .textStyle(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                trailing(badges.corner)
            }
            .padding(.vertical, RowCardMetrics.verticalInset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(serverName.map { "\(series.title), \($0)" } ?? series.title)
        // Same as the poster: a Blurred cover says so (content levels).
        .accessibilityValue([showsFavoriteMark ? "Favorite" : "", model.blurNote(series), badges.accessibilityValue]
            .filter { !$0.isEmpty }.joined(separator: ", "))
        .selectableIdentifier("poster.\(series.ref.seriesID)", selecting: selection?.isActive == true)
        // The shared series menu, titled with the whole title and detail line.
        .seriesMenu(series, title: [series.title, detail(badges)], select: selection?.menuSelect(series))
        #if targetEnvironment(macCatalyst)
        .macSelectable(series, isRow: true)
        #endif
        // While selecting, a tap picks the series (`selectable`).
        .selectable(in: selection, item: series, label: serverName.map { "\(series.title), \($0)" } ?? series.title,
                    identifier: "poster.\(series.ref.seriesID)")
        .onAppear { requestCountIfNeeded(style) }
        .onDisappear { model.seriesCounts.cancel(series.ref) }
    }

    /// The poster's heart, by the same rules.
    private var showsFavoriteMark: Bool {
        !hidesFavoriteMark && model.browsePreferences.showsFavoriteMark && model.isFavorite(series.ref)
    }

    private func detail(_ badges: PosterBadges) -> String? {
        let parts = [authorText, badges.caption, serverName].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    #endif

    @ViewBuilder
    private func trailing(_ corner: PosterBadges.Corner, style: AnyShapeStyle = AnyShapeStyle(.secondary)) -> some View {
        switch corner {
        case .unread(let n):
            // Information, not a control: plain secondary digits like a
            // mail count, no tinted capsule (the row itself is the button).
            Text("\(n)")
                .textStyle(.caption, digits: true)
                .foregroundStyle(style)
                .accessibilityLabel("\(n) unread")
        case .finished:
            Image(panelName: "checkmark.circle.fill")
                .foregroundStyle(style)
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
