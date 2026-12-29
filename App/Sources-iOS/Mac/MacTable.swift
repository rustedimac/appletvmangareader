#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// Covers or a table, by place and on this Mac only (docs/MAC.md, "Tables").
@MainActor @Observable
final class MacTables {
    static let shared = MacTables()
    private static let key = "mac.tables", sortKey = "mac.tableSorts", widthKey = "mac.tableWidths", columnKey = "mac.tableColumns"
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

    /// Widths dragged and columns ticked by hand, by place, then column.
    private var widths = UserDefaults.standard.dictionary(forKey: MacTables.widthKey) as? [String: [String: Double]] ?? [:]
    private var columns = UserDefaults.standard.dictionary(forKey: MacTables.columnKey) as? [String: [String: Bool]] ?? [:]

    func dragged(_ place: String) -> [MacColumn: CGFloat] {
        Dictionary(uniqueKeysWithValues: (widths[place] ?? [:]).compactMap { name, width in MacColumn(rawValue: name).map { ($0, CGFloat(width)) } })
    }

    /// Nil: its usual width. A name has the room the others leave.
    func drag(_ place: String, _ column: MacColumn, to width: CGFloat?) { if !column.isName { widths[place, default: [:]][column.rawValue] = width.map(Double.init) } }
    func saveWidths() { UserDefaults.standard.set(widths, forKey: Self.widthKey) }

    /// Nil: not ticked or unticked here.
    func shows(_ column: MacColumn, _ place: String) -> Bool? { columns[place]?[column.rawValue] }

    func show(_ column: MacColumn, _ on: Bool, _ place: String) {
        columns[place, default: [:]][column.rawValue] = on
        UserDefaults.standard.set(columns, forKey: Self.columnKey)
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
    /// A list's own numbers: with a search only some of its rows show.
    var numbers: [SeriesRef: Int] = [:]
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
    /// The ones a right-click offers, and the room for all.
    let choices: [MacColumn]
    let width: CGFloat
    @Environment(\.macSeriesPage) private var page
    @State private var hasRowsBeneath = false
    @State private var id = UUID()

    var body: some View {
        HStack(spacing: 0) {
            ForEach(columns, id: \.column) { column, width in
                let ascending = column == place.sorted ? place.ascending : nil
                let spoken = Self.spoken(column)
                Group {
                    if place.sortable.contains(column) {
                        Button { place.sort(column) } label: {
                            label(column, width, ascending)
                                .hoverFill(edge: EdgeInsets(top: 2, leading: -MacTableMetrics.plate, bottom: 2, trailing: MacTableMetrics.gap - MacTableMetrics.plate))
                        }
                            .buttonStyle(.plain)
                            .accessibilityLabel(spoken)
                            .accessibilityValue(ascending.map { $0 ? "Sorted ascending" : "Sorted descending" } ?? "")
                            .accessibilityIdentifier("table.sort.\(column.title)")
                    } else {
                        label(column, width, ascending).accessibilityLabel(spoken)
                    }
                }
                .overlay(alignment: .trailing) { edge(after: column) }
            }
        }
        .frame(height: MacTableMetrics.header)
        .contentShape(Rectangle())
        .contextMenu { menu }
        .background { Color(uiColor: .systemBackground).padding(.horizontal, -Space.s) } // the rows' plates too
        .overlay(alignment: .bottom) { if hasRowsBeneath { Divider().padding(.horizontal, -Space.s) } }
        .onGeometryChange(for: Bool.self) { $0.frame(in: .named(Self.space)).minY > 0.5 } action: { hasRowsBeneath = $0 }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { page?.headers[id] = $0 }
        .onDisappear { page?.headers[id] = nil }
    }

    private static func spoken(_ column: MacColumn) -> String { column == .number ? "List Order" : column.title }

    @ViewBuilder private var menu: some View {
        ForEach(columns.map(\.column).filter(place.sortable.contains), id: \.self) { order in
            Toggle("Sort by \(Self.spoken(order))", isOn: Binding(get: { order == place.sorted }, set: { _ in place.sort(order) }))
        }
        Divider()
        ForEach(choices, id: \.self) { choice in
            let isOn = columns.contains { $0.column == choice }
            Toggle(choice.title, isOn: Binding(get: { isOn }, set: { _ in MacTables.shared.show(choice, !isOn, place.id) }))
                .disabled(!isOn && !hasRoom(for: choice))
        }
    }

    private func hasRoom(for column: MacColumn) -> Bool {
        // In its own place: the last ones go for it.
        let shown = columns.map(\.column)
        let order = shown.filter { !choices.contains($0) } + choices.filter { $0 == column || shown.contains($0) }
        return MacColumn.layout(order, in: width, dragged: MacTables.shared.dragged(place.id)).contains { $0.column == column }
    }

    /// In the gap between two columns: a drag gives the one what it takes from the
    /// other, a double-click both their usual widths.
    @ViewBuilder private func edge(after column: MacColumn) -> some View {
        if let at = columns.firstIndex(where: { $0.column == column }), at + 1 < columns.count, column != .number {
            let next = columns[at + 1].column, both = columns[at].width + columns[at + 1].width, tables = MacTables.shared
            MacDragEdge(label: "Width of \(Self.spoken(column))", isTrailing: true) { columns[at].width } drag: { new in
                let new = min(max(new, column.narrowest), both - next.narrowest)
                for (other, width) in columns where column.isName || other == column || other == next { tables.drag(place.id, other, to: other == column ? new : other == next ? both - new : width) }
            } end: { tables.saveWidths() } reset: {
                for column in [column, next] { tables.drag(place.id, column, to: nil) }
                tables.saveWidths()
            }
        }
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
    /// Columns that had something in them stay while more rows load.
    @State private var had: Set<MacColumn> = []

    var body: some View {
        let held = held, tables = MacTables.shared
        let columns = MacColumn.layout(MacColumn.covers.filter { tables.shows($0, place.id) ?? held.contains($0) }, in: width, dragged: tables.dragged(place.id))
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
            Section {
                ForEach(Array(series.enumerated()), id: \.element.id) { index, item in
                    // In a stack, so SwiftUI knows each is one view: with an "if" on top
                    // it goes through all rows before the ones in view, at every frame.
                    HStack(spacing: 0) {
                        SeriesListRow(series: item, showsServer: showsServer, tableColumns: columns,
                                      number: place.numbers[item.ref] ?? index + 1, savedUnread: place.unread[item.ref])
                    }
                        .background { if index.isMultiple(of: 2) { MacTableStripe() } }
                        .id(item.ref)
                        .onAppear { onShow(index) }
                }
            } header: {
                MacTableHeader(columns: columns, place: place,
                               choices: MacColumn.covers.filter { ![.number, .title].contains($0) && ($0 != .server || showsServer) }, width: width)
            }
        }
        .coordinateSpace(.named(MacTableHeader.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: held, initial: true) { had = $1 }
        .onChange(of: series.first?.ref.serverID, initial: true) { _, server in
            if hasMore || total != nil, model.history.contains(where: { $0.series.ref.serverID == server }) { had.insert(.lastRead) }
        }
        .macBlock(series, total: total, hasMore: hasMore, isTable: true)
        .padding(.bottom, Space.s)
        .accessibilityIdentifier("series.table")
    }

    /// A column with nothing in it isn't shown. Last Read is there from the start
    /// where rows still to load may have been read.
    private var held: Set<MacColumn> {
        var held = had.subtracting(model.browsePreferences.showsAuthor ? [.number] : [.number, .author]).union([.title, .unread])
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
        let all = self.columns, tables = MacTables.shared
        let columns = MacColumn.layout(all.filter { tables.shows($0, place.id) ?? true }, in: width, dragged: tables.dragged(place.id))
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
                MacTableHeader(columns: columns, place: place, choices: Array(all.dropFirst()), width: width)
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
            PosterImage(url: series.coverURL, server: model.client(for: series.ref), blurred: model.isBlurred(series),
                        radius: Space.xxs)
                .overlay { if let page { MacPagePicture(target: page) } }
                .frame(width: MacTableMetrics.cover.width, height: MacTableMetrics.cover.height)
                .clipShape(RoundedRectangle(cornerRadius: Space.xxs))
            Text(series.title).foregroundStyle(isSelected ? AppColor.onTintFill : Color.primary)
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
    /// Rows with an `item` are a chapter each.
    var holdsChapters = false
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
