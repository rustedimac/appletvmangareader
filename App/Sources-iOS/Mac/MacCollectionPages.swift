#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// Collection's pages that are tables on the Mac (docs/MAC.md, "Tables").
struct MacCollectionPage: View {
    let section: CollectionSection
    @Binding var path: NavigationPath
    let query: String

    /// What the corner field says; nil: the page is the iPad's.
    static func prompt(_ section: CollectionSection) -> String? {
        switch section {
        case .history: "Search History"
        case .updates: "Search Updates"
        case .bookmarks: "Search Bookmarks"
        case .downloads: "Search Downloads"
        case .wordList: "Search Words"
        default: nil
        }
    }

    var body: some View {
        switch section {
        case .history: MacHistory(path: $path, query: query)
        case .updates: ScrollView { UpdatesSection(path: $path, query: query).frame(maxWidth: .infinity, alignment: .leading) }
        case .bookmarks: MacBookmarks(path: $path, query: query)
        case .downloads: MacDownloads(path: $path, query: query)
        case .wordList: WordListSection(path: $path, macQuery: query)
        default: EmptyView()
        }
    }
}

/// Every series the profile has read. Under day headings while it's sorted by
/// when.
private struct MacHistory: View {
    @Environment(AppModel.self) private var model
    @Binding var path: NavigationPath
    let query: String

    var body: some View {
        let all = model.history
        let place = MacTables.shared.place("history", first: .lastRead, sortable: [.series, .read, .lastRead, .server])
        let isDated = place.sorted == .lastRead
        let found = all.filter { $0.matches(query, serverName: server($0)) }.sorted(by: place) { a, b in
            switch place.sorted {
            case .read: a.chaptersRead.compared(to: b.chaptersRead)
            case .lastRead: a.readAt.compare(b.readAt)
            case .server: (server(a) ?? "").localizedStandardCompare(server(b) ?? "")
            default: a.series.title.localizedStandardCompare(b.series.title)
            }
        }
        if all.isEmpty {
            MacEmptyPage(title: "Nothing read yet", message: "Series you read show up here, the most recent first.", image: "clock")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    MacTable(columns: [.series, .read, .lastRead] + (model.servers.count > 1 ? [.server] : []), place: place,
                             lines: TableLine.make(found, day: isDated ? \.readAt : nil)) { entry, columns in
                        MacSeriesRow(series: entry.series, columns: columns, spoken: columns.compactMap { text($0.column, entry, isDated) },
                                     identifier: "history.\(entry.series.ref.seriesID)") {
                            Text(text($0, entry, isDated) ?? "")
                        } extras: {
                            Button("Go to Series") { path.append(entry.series) }
                            Button("Remove from History", role: .destructive) { model.hideFromHistory(entry.series.ref) }
                        }
                    }
                    .macBlock(found.map(\.series), isTable: true)
                    .environment(\.macRows, MacRows(open: { [$path] series, _ in $path.wrappedValue.append(series) },
                                                    remove: .init(title: { $0 == 1 ? "Remove from History" : "Remove \($0) from History" },
                                                                  run: { [model] series, _ in model.hideFromHistory(series.map(\.ref)) })))
                    MacSearchEverywhere(query: query)
                }
            }
        }
    }

    private func server(_ entry: HistoryEntry) -> String? { model.state.server(entry.series.ref.serverID)?.name }

    private func text(_ column: MacColumn, _ entry: HistoryEntry, _ isDated: Bool) -> String? {
        switch column {
        case .read: entry.chaptersRead == 0 ? "Started" : entry.chaptersRead == 1 ? "1 chapter" : "\(entry.chaptersRead) chapters"
        case .lastRead: TableDay.text(entry.readAt, underHeading: isDated)
        case .server: server(entry)
        default: nil
        }
    }
}

extension Array {
    /// In the order a table's header asks for; those it calls the same keep theirs.
    func sorted(by place: MacTablePlace, _ compare: (Element, Element) -> ComparisonResult) -> [Element] {
        enumerated().sorted { a, b in
            switch compare(a.element, b.element) {
            case .orderedSame: a.offset < b.offset
            case .orderedAscending: place.ascending
            case .orderedDescending: !place.ascending
            }
        }
        .map(\.element)
    }
}

extension Comparable {
    func compared(to other: Self) -> ComparisonResult { self < other ? .orderedAscending : self == other ? .orderedSame : .orderedDescending }
}
#endif
