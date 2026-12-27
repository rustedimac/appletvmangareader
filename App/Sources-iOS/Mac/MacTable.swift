#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// Covers or a table, by place and on this Mac only (docs/MAC.md, "Tables").
@MainActor @Observable
final class MacTables {
    static let shared = MacTables()
    private static let key = "mac.tables", sortKey = "mac.tableSorts"
    private var choices = UserDefaults.standard.dictionary(forKey: MacTables.key) as? [String: Bool] ?? [:]
    /// "lastRead" or "-lastRead", by page.
    private var sorts = UserDefaults.standard.dictionary(forKey: MacTables.sortKey) as? [String: String] ?? [:]

    /// A page that is only a table, with a sort of its own. `first`: nil keeps
    /// the page's order until a header is clicked.
    func place(_ id: String, first: MacColumn?, sortable: Set<MacColumn>) -> MacTablePlace {
        let kept = sorts[id], column = kept.flatMap { MacColumn(rawValue: $0.replacingOccurrences(of: "-", with: "")) }
        let sorted = column.flatMap { sortable.contains($0) ? $0 : nil } ?? first
        let ascending = column != nil && column == sorted ? kept?.hasPrefix("-") == false : first?.startsAscending ?? true
        return MacTablePlace(id: id, sorted: sorted, ascending: ascending, sortable: sortable) { picked in
            self.sort(id, by: picked, ascending: picked == sorted ? !ascending : picked.startsAscending)
        }
    }

    func sort(_ id: String, by column: MacColumn, ascending: Bool) {
        sorts[id] = (ascending ? "" : "-") + column.rawValue
        UserDefaults.standard.set(sorts, forKey: Self.sortKey)
    }

    /// `otherwise`: with nothing chosen here, a place whose size is List.
    func isTable(_ place: String, otherwise: Bool) -> Bool { choices[place] ?? otherwise }

    func set(_ isTable: Bool, _ place: String) {
        choices[place] = isTable
        UserDefaults.standard.set(choices, forKey: Self.key)
    }
}

/// A page whose covers can be a table: a library, Favorites, a list. Its sort is
/// the Sort menu's, as the headers show and change it.
struct MacTablePlace {
    let id: String
    let sorted: MacColumn?
    let ascending: Bool
    /// The others have a plain header.
    let sortable: Set<MacColumn>
    /// The unread chapters it sorts by, for rows the server hasn't said more of yet.
    var unread: [SeriesRef: Int] = [:]
    let sort: (MacColumn) -> Void
}

struct MacLayoutButton {
    let isTable: Bool
    let show: (_ asTable: Bool) -> Void
}

extension EnvironmentValues {
    /// Nil where covers are only covers (Home, Search).
    @Entry var macTable: MacTablePlace?
    /// The title row's button for covers or a table.
    @Entry var macLayout: MacLayoutButton?
    @Entry var macRows: MacRows?
    /// Which of a series' rows this is.
    @Entry var macItem: String?
    @Entry var macPageSearch: MacPageSearch?
    /// The page puts its search in the bar itself, after buttons of its own.
    @Entry var macBarIsPages = false
    @Entry var macRowIsSelected = false
}

enum MacTableMetrics {
    static let header: CGFloat = 26
    /// With a small cover in front.
    static let coverRow: CGFloat = 40
    static let cover = CGSize(width: 23, height: 34)
    static let row: CGFloat = 28
    /// Between two columns; part of the first one's width.
    static let gap: CGFloat = 16
    /// How far a selected row's ground goes past its sides.
    static let plate: CGFloat = 6
}

/// A table's header row. It stays under the title row while the rows scroll.
struct MacTableHeader: View {
    static let space = "mac.table"
    let columns: [(column: MacColumn, width: CGFloat)]
    let place: MacTablePlace
    @Environment(\.macSeriesPage) private var page
    @State private var hasRowsBeneath = false
    @State private var id = UUID()

    var body: some View {
        HStack(spacing: 0) {
            ForEach(columns, id: \.column) { column, width in
                let ascending = column == place.sorted ? place.ascending : nil
                let spoken = column == .number ? "List Order" : column.title
                if place.sortable.contains(column) {
                    Button { place.sort(column) } label: { label(column, width, ascending) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(spoken)
                        .accessibilityValue(ascending.map { $0 ? "Sorted ascending" : "Sorted descending" } ?? "")
                        .accessibilityIdentifier("table.sort.\(column.title)")
                } else {
                    label(column, width, ascending).accessibilityLabel(spoken)
                }
            }
        }
        .frame(height: MacTableMetrics.header)
        .background { Color(uiColor: .systemBackground).padding(.horizontal, -Space.s) } // the rows' plates too
        .overlay(alignment: .bottom) { if hasRowsBeneath { Divider().padding(.horizontal, -Space.s) } }
        .onGeometryChange(for: Bool.self) { $0.frame(in: .named(Self.space)).minY > 0.5 } action: { hasRowsBeneath = $0 }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { page?.headers[id] = $0 }
        .onDisappear { page?.headers[id] = nil }
    }

    private func label(_ column: MacColumn, _ width: CGFloat, _ ascending: Bool?) -> some View {
        HStack(spacing: Space.xs) {
            Text(column.title).lineLimit(1) // full-text: fixed label
            if let ascending {
                Image(panelName: ascending ? "chevron.up" : "chevron.down").imageScale(.small)
            }
        }
        .font(AppFont.ui(.caption, weight: .semibold))
        .foregroundStyle(ascending == nil ? .secondary : .primary)
        .frame(width: width - MacTableMetrics.gap, height: MacTableMetrics.header, alignment: column.isTrailing ? .trailing : .leading)
        .padding(.trailing, MacTableMetrics.gap)
        .contentShape(Rectangle())
    }
}

extension MacColumn {
    var isTrailing: Bool { [.number, .unread, .size, .page].contains(self) }
}

/// A page's series as a table: `SeriesListRow`s in columns.
struct MacSeriesTable: View {
    @Environment(AppModel.self) private var model
    let place: MacTablePlace
    let series: [SeriesSummary]
    let showsServer: Bool
    let total: Int?
    let hasMore: Bool
    let onShow: (Int) -> Void
    @State private var width: CGFloat = 0

    var body: some View {
        let columns = MacColumn.layout(MacColumn.covers.filter(held.contains), in: width)
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
            Section {
                ForEach(Array(series.enumerated()), id: \.element.id) { index, item in
                    // In a stack, so SwiftUI knows each is one view: with an "if" on top
                    // it goes through all rows before the ones in view, at every frame.
                    HStack(spacing: 0) {
                        SeriesListRow(series: item, showsServer: showsServer, tableColumns: columns,
                                      number: place.ascending ? index + 1 : series.count - index, savedUnread: place.unread[item.ref])
                    }
                        .background { if index.isMultiple(of: 2) { MacTableStripe() } }
                        .id(item.ref)
                        .onAppear { onShow(index) }
                }
            } header: {
                MacTableHeader(columns: columns, place: place)
            }
        }
        .coordinateSpace(.named(MacTableHeader.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .macBlock(series, total: total, hasMore: hasMore, isTable: true)
        .padding(.bottom, Space.s)
        .accessibilityIdentifier("series.table")
    }

    /// A column with nothing in it isn't shown.
    private var held: Set<MacColumn> {
        var held: Set<MacColumn> = [.title, .unread]
        if place.sorted == .number { held.insert(.number) }
        // Nil: the listing doesn't say, and the rows on screen ask, as covers do.
        if model.browsePreferences.showsAuthor, series.contains(where: { $0.authors?.isEmpty != true }) { held.insert(.author) }
        if series.contains(where: { model.lastRead($0.ref) != nil }) { held.insert(.lastRead) }
        if series.contains(where: { $0.serverAddedAt != nil }) { held.insert(.added) }
        if series.contains(where: { $0.format != series[0].format }) { held.insert(.type) }
        if showsServer, series.contains(where: { $0.ref.serverID != series[0].ref.serverID }) { held.insert(.server) }
        return held
    }
}

/// Any other page's table: `row` for each line, in `columns`.
struct MacTable<Row: Identifiable, Content: View>: View {
    let columns: [MacColumn]
    let place: MacTablePlace
    let lines: [TableLine<Row>]
    @ViewBuilder let row: (Row, [(column: MacColumn, width: CGFloat)]) -> Content
    @State private var width: CGFloat = 0

    var body: some View {
        let columns = MacColumn.layout(columns, in: width)
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
            Section {
                ForEach(lines) { line in
                    // In a stack, as in `MacSeriesTable`.
                    HStack(spacing: 0) {
                        switch line {
                        case .heading(let title):
                            Text(title)
                                .font(AppFont.ui(.caption, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.top, Space.m)
                                .padding(.bottom, Space.xs)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("table.heading.\(title)")
                        case .row(let item, let index):
                            row(item, columns).background { if index.isMultiple(of: 2) { MacTableStripe() } }
                        }
                    }
                }
            } header: {
                MacTableHeader(columns: columns, place: place)
            }
        }
        .coordinateSpace(.named(MacTableHeader.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(.bottom, Space.s)
    }
}

/// A row's cells, each in its column.
struct MacTableCells<Cell: View>: View {
    let columns: [(column: MacColumn, width: CGFloat)]
    var height = MacTableMetrics.coverRow
    let isSelected: Bool
    @ViewBuilder let cell: (MacColumn) -> Cell

    var body: some View {
        HStack(spacing: 0) {
            ForEach(columns, id: \.column) { column, width in
                // A stack: an empty cell keeps its place.
                ZStack { cell(column) }
                    .lineLimit(1) // full-text: the tooltip
                    .monospacedDigit()
                    .frame(width: width - MacTableMetrics.gap, alignment: column.isTrailing ? .trailing : .leading)
                    .padding(.trailing, MacTableMetrics.gap)
            }
        }
        .foregroundStyle(isSelected ? AnyShapeStyle(AppColor.onTintFill) : AnyShapeStyle(.secondary))
        .environment(\.macRowIsSelected, isSelected)
        .frame(height: height)
        .contentShape(Rectangle())
    }
}

/// Something in a row that opens on its own: a chapter.
struct MacCellLink: View {
    let title: String
    let open: () -> Void
    @Environment(\.macRowIsSelected) private var isSelected

    var body: some View {
        Button(action: open) {
            Text(title).foregroundStyle(isSelected ? AnyShapeStyle(AppColor.onTintFill) : AnyShapeStyle(.tint))
        }
        .buttonStyle(.plain)
        .ownsDoubleClick()
        .help("Read \(title)")
    }
}

/// The first cell of a series' row: its small cover and its name.
struct MacTableName: View {
    @Environment(AppModel.self) private var model
    let series: SeriesSummary
    let isSelected: Bool
    var showsFavorite = false
    /// Bookmarks: the page, in the cover's place once it's there.
    var page: BookmarkTarget?

    var body: some View {
        HStack(spacing: Space.s) {
            PosterImage(url: series.coverURL, server: model.client(for: series.ref), blurred: model.isBlurred(series))
                .overlay { if let page { MacPagePicture(target: page) } }
                .frame(width: MacTableMetrics.cover.width, height: MacTableMetrics.cover.height)
                .clipShape(RoundedRectangle(cornerRadius: Space.xxs))
            Text(series.title).foregroundStyle(isSelected ? AnyShapeStyle(AppColor.onTintFill) : AnyShapeStyle(.primary))
            if showsFavorite { Image(panelName: "heart.fill").textStyle(.caption) }
        }
    }
}

/// A series in the table of History, Updates, Downloads or Bookmarks: its name,
/// then what `cell` draws. `item`: which one, where a series has several rows.
struct MacSeriesRow<Cell: View, Extras: View>: View {
    @Environment(\.macSeriesPage) private var macPage
    @Environment(\.macBlock) private var block
    @Environment(AppModel.self) private var model
    let series: SeriesSummary
    var item: String?
    var page: BookmarkTarget?
    let columns: [(column: MacColumn, width: CGFloat)]
    /// What VoiceOver reads after the name.
    let spoken: [String]
    let identifier: String
    @ViewBuilder let cell: (MacColumn) -> Cell
    @ViewBuilder let extras: () -> Extras

    var body: some View {
        let isSelected = block.map { macPage?.selection.isSelected(MacSlot(block: $0, ref: series.ref, item: item)) == true } ?? false
        MacTableCells(columns: columns, isSelected: isSelected) { column in
            if column == .series { MacTableName(series: series, isSelected: isSelected, page: page) } else { cell(column) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(series.title)
        .accessibilityValue(([model.blurNote(series)] + spoken).filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityIdentifier(identifier)
        .seriesMenu(series, title: [series.title], extras: extras)
        .macSelectable(series, isRow: true, fill: AppColor.tintFill)
        .help(series.title) // outside the menu
        .environment(\.macItem, item)
    }
}

/// What a page's rows are and do, where they aren't covers.
struct MacRows {
    /// "3 bookmarks, 1 selected"; one and several.
    var noun = ("series", "series")
    /// Return and a double-click, with the row's `item`; nil reads the series.
    var open: ((SeriesSummary, String?) -> Void)?
    /// The Delete key and the menu's last item.
    var remove: Removal?
    /// Over the details, for the one row selected: a bookmark's note.
    var aside: ((String) -> AnyView?)?

    struct Removal {
        /// "Remove from History", for so many; nil: the menu has its own.
        var title: ((Int) -> String)?
        let run: ([SeriesSummary], [String]) -> Void
    }
}

/// An empty page's message, in the middle of the window.
struct MacEmptyPage: View {
    let title: String
    let message: String
    let image: String

    var body: some View {
        BrowseMessage(title: title, message: message, systemImage: image)
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical)
    }
}

/// The corner field of a page that searches itself.
struct MacPageSearch {
    let text: Binding<String>
    let prompt: String
}

/// Under the rows found: the same words everywhere.
struct MacSearchEverywhere: View {
    let query: String
    @Environment(\.macSearch) private var search

    var body: some View {
        if !query.isEmpty {
            Button {
                MacSeriesRequest.shared.words = query
                search?.open()
            } label: {
                Label("Search all libraries for \u{201C}\(query)\u{201D}", panelImage: "magnifyingglass")
                    .frame(height: MacTableMetrics.coverRow)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .accessibilityIdentifier("table.searchEverywhere")
        }
    }
}

/// Every other row's ground.
struct MacTableStripe: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Radius.cover + MacTableMetrics.plate).fill(Color.primary.opacity(0.03)).padding(.horizontal, -MacTableMetrics.plate)
    }
}

extension AppModel {
    /// When this profile last read it, by the app's own record.
    func lastRead(_ ref: SeriesRef) -> Date? { state.progress(ref, profile: activeProfile.id)?.updatedAt }
}
#endif
