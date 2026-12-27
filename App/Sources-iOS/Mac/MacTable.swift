#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// Covers or a table, by place and on this Mac only (docs/MAC.md, "Tables").
@MainActor @Observable
final class MacTables {
    static let shared = MacTables()
    private static let key = "mac.tables"
    private var choices = UserDefaults.standard.dictionary(forKey: MacTables.key) as? [String: Bool] ?? [:]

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
    let sorted: SeriesColumn?
    let ascending: Bool
    /// The others have a plain header.
    let sortable: Set<SeriesColumn>
    let sort: (SeriesColumn) -> Void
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
}

enum MacTableMetrics {
    static let header: CGFloat = 26
    /// With a small cover in front.
    static let coverRow: CGFloat = 40
    static let cover = CGSize(width: 24, height: 36)
    /// Between two columns; part of the first one's width.
    static let gap: CGFloat = 16
    /// How far a selected row's ground goes past its sides.
    static let plate: CGFloat = 6
}

/// A table's header row. It stays under the title row while the rows scroll.
struct MacTableHeader: View {
    struct Cell: Identifiable {
        let title: String
        var spoken: String?
        let width: CGFloat
        var isTrailing = false
        /// The table is sorted by it.
        var ascending: Bool?
        /// Nil: it can't be sorted by.
        var sort: (() -> Void)?
        var id: String { title }
    }

    static let space = "mac.table"
    let cells: [Cell]
    @Environment(\.macSeriesPage) private var page
    @State private var hasRowsBeneath = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(cells) { cell in
                if let sort = cell.sort {
                    Button(action: sort) { label(cell) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(cell.spoken ?? cell.title)
                        .accessibilityValue(cell.ascending.map { $0 ? "Sorted ascending" : "Sorted descending" } ?? "")
                        .accessibilityIdentifier("table.sort.\(cell.title)")
                } else {
                    label(cell).accessibilityLabel(cell.spoken ?? cell.title)
                }
            }
        }
        .frame(height: MacTableMetrics.header)
        .background { Color(uiColor: .systemBackground).padding(.horizontal, -Space.s) } // the rows' plates too
        .overlay(alignment: .bottom) { if hasRowsBeneath { Divider().padding(.horizontal, -Space.s) } }
        .onGeometryChange(for: Bool.self) { $0.frame(in: .named(Self.space)).minY > 0.5 } action: { hasRowsBeneath = $0 }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { page?.header = $0 }
        .onDisappear { page?.header = .null }
    }

    private func label(_ cell: Cell) -> some View {
        HStack(spacing: Space.xs) {
            Text(cell.title).lineLimit(1) // full-text: fixed label
            if let ascending = cell.ascending {
                Image(panelName: ascending ? "chevron.up" : "chevron.down").imageScale(.small)
            }
        }
        .font(AppFont.ui(.caption, weight: .semibold))
        .foregroundStyle(cell.ascending == nil ? .secondary : .primary)
        .frame(width: cell.width - MacTableMetrics.gap, height: MacTableMetrics.header, alignment: cell.isTrailing ? .trailing : .leading)
        .padding(.trailing, MacTableMetrics.gap)
        .contentShape(Rectangle())
    }
}

extension SeriesColumn {
    var isTrailing: Bool { self == .number || self == .unread }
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
        let columns = SeriesColumn.layout(held, in: width)
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
            Section {
                ForEach(Array(series.enumerated()), id: \.element.id) { index, item in
                    // In a stack, so SwiftUI knows each is one view: with an "if" on top
                    // it goes through all rows before the ones in view, at every frame.
                    HStack(spacing: 0) {
                        SeriesListRow(series: item, showsServer: showsServer, tableColumns: columns,
                                      number: place.ascending ? index + 1 : series.count - index)
                    }
                        .background { if index.isMultiple(of: 2) { MacTableStripe() } }
                        .id(item.ref)
                        .onAppear { onShow(index) }
                }
            } header: {
                MacTableHeader(cells: columns.map { column, width in
                    .init(title: column.title, spoken: column == .number ? "List Order" : nil, width: width, isTrailing: column.isTrailing,
                          ascending: column == place.sorted ? place.ascending : nil,
                          sort: place.sortable.contains(column) ? { place.sort(column) } : nil)
                })
            }
        }
        .coordinateSpace(.named(MacTableHeader.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .macBlock(series, total: total, hasMore: hasMore, isTable: true)
        .padding(.bottom, Space.s)
        .accessibilityIdentifier("series.table")
    }

    /// A column with nothing in it isn't shown.
    private var held: Set<SeriesColumn> {
        var held: Set<SeriesColumn> = [.unread]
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

extension Date {
    /// "Today", "Yesterday", then the date.
    var tableDay: String { Self.tableDays.string(from: self) }
    private static let tableDays: DateFormatter = {
        let days = DateFormatter()
        days.dateStyle = .medium
        days.doesRelativeDateFormatting = true
        return days
    }()
}
#endif
