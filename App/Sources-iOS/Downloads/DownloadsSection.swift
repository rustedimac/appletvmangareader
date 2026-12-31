import SwiftUI
import MangaCore

/// One downloaded series on the Downloads screen, as the active profile
/// may see it.
struct DownloadsSeriesItem: Identifiable {
    var series: SeriesSummary
    var chapters: Int
    var bytes: Int
    var isBlurred: Bool
    /// What VoiceOver says about the cover (`AppModel.blurNote`).
    var blurNote: String = ""
    var id: SeriesRef { series.ref }
}

extension AppModel {
    /// The summary to show and filter a downloaded series by: the saved
    /// series page's (genres, tags, age rating, library), else a bare one.
    func downloadedSummary(_ ref: SeriesRef, title: String) -> SeriesSummary {
        downloads?.store.series(ref)?.summary ?? SeriesSummary(ref: ref, title: title, coverURL: nil)
    }

    /// Whether the content filter lets a download show (docs/DOWNLOADS.md
    /// §6): never a Hidden series, nor one on a server the profile can't
    /// use; with a filter on and no gate loaded, nothing (fail closed).
    func showsDownload(of summary: SeriesSummary) -> Bool {
        !state.hidesServer(summary.ref.serverID, from: activeProfile.id) && contentLevel(of: summary) != .hidden
    }

    /// The active profile's downloaded series, newest first, with at least
    /// one chapter on the device.
    var downloadedSeriesItems: [DownloadsSeriesItem] {
        guard let downloads else { return [] }
        let servers = Set(servers.map(\.id))
        return downloads.index.series(for: activeProfile.id, servers: servers).compactMap { group in
            let done = group.chapters.filter { $0.state == .complete }
            guard !done.isEmpty else { return nil }
            let summary = downloadedSummary(group.ref, title: group.title)
            guard showsDownload(of: summary) else { return nil }
            return DownloadsSeriesItem(series: summary, chapters: done.count, bytes: done.reduce(0) { $0 + $1.bytes },
                                       isBlurred: isBlurred(summary), blurNote: blurNote(summary))
        }
    }

    /// The active profile's unfinished downloads it may see, queue order.
    var visibleDownloadQueue: [DownloadEntry] { visibleDownloadRows.map(\.entry) }

    /// The same with their series, each read from its file once.
    var visibleDownloadRows: [(entry: DownloadEntry, series: SeriesSummary)] {
        guard let downloads else { return [] }
        let servers = Set(servers.map(\.id))
        var read: [SeriesRef: SeriesSummary] = [:]
        return downloads.queue.compactMap { entry in
            guard servers.contains(entry.key.serverID) else { return nil }
            let ref = entry.key.seriesRef, series = read[ref] ?? downloadedSummary(ref, title: entry.seriesTitle)
            read[ref] = series
            return showsDownload(of: series) ? (entry, series) : nil
        }
    }
}

/// Collection > Downloads (docs/DOWNLOADS.md §1): how much room downloads
/// take, the queue (pause, resume, cancel, retry) and the downloaded
/// series, newest first. A series' hold menu deletes it; Edit, on the
/// Downloaded header, deletes several. Nothing here reacts to a sideways
/// drag: that turns Collection's pages. iPhone and iPad only; series open on
/// Collection's own stack.
struct DownloadsSection: View {
    @Environment(AppModel.self) private var model
    @State private var editMode: EditMode = .inactive
    @State private var selection: Set<SeriesRef> = []
    /// The series Delete (n) or a hold menu asks about: downloads can't be
    /// put back without downloading them again.
    @State private var deleting: Set<SeriesRef> = []
    @State private var confirmsDelete = false

    var body: some View {
        let queue = model.visibleDownloadQueue
        let series = model.downloadedSeriesItems
        Group {
            if queue.isEmpty && series.isEmpty {
                ScrollView(.vertical) {
                    BrowseMessage(title: "No downloads",
                                  message: DeviceName.words("Open a series and tap the download button next to a chapter, or choose Download at the top of the page. Downloaded chapters open with no network."),
                                  systemImage: "arrow.down.circle")
                        .accessibilityIdentifier("downloads.empty")
                }
                .iPadReadingScrollColumn()
            } else {
                list(queue: queue, series: series)
                    .modifier(DownloadsListMargin())
                    .iPadReadingFormColumn()
            }
        }
        .confirmDestructive(deleting.count == 1 ? "Delete this series' downloads?"
                                                : "Delete the downloads of \(deleting.count.formatted()) series?",
                            isPresented: $confirmsDelete, action: "Delete",
                            actionID: "downloads.deleteSelected.confirm",
                            message: "They can be downloaded again.") {
            model.downloads?.delete(keys: keys(of: deleting))
            selection = []
            editMode = .inactive
        }
        .onChange(of: series.isEmpty) { _, empty in if empty { editMode = .inactive } }
    }

    private func list(queue: [DownloadEntry], series: [DownloadsSeriesItem]) -> some View {
        List(selection: $selection) {
            if !editMode.isEditing {
                Section {
                    DownloadsStorageBar()
                        .pageListRow(first: true, last: true)
                }
                .pageListSection()
                .listRowInsets(.horizontal, Space.s)
                if !queue.isEmpty {
                    Section {
                        ForEach(queue) { entry in
                            DownloadQueueRow(entry: entry)
                                .pageListRow(first: entry.id == queue.first?.id, last: entry.id == queue.last?.id)
                        }
                    } header: {
                        queueHeader(queue)
                    }
                    .pageListSection()
                    .listRowInsets(.horizontal, Space.s)
                }
            }
            if !series.isEmpty {
                Section {
                    ForEach(series) { item in
                        DownloadedSeriesRow(item: item) { delete([item.id]) }
                            // Said: iPad turns a picked row's text white, for a tinted ground it doesn't have.
                            .foregroundStyle(Color(uiColor: .label))
                            .pageListRow(first: item.id == series.first?.id, last: item.id == series.last?.id)
                            .tag(item.id)
                    }
                } header: {
                    downloadedHeader
                }
                .pageListSection()
                .listRowInsets(.horizontal, Space.s)
            }
        }
        .listStyle(.insetGrouped)
        // Rows on the sheet, no cards (`pageListRow`).
        .scrollContentBackground(.hidden)
        .environment(\.editMode, $editMode)
        .accessibilityIdentifier("downloads.list")
    }

    /// Edit, and while editing Delete (n) and Done: on the header, as the
    /// queue's Pause All is (a bottom bar would sit under the tab bar).
    private var downloadedHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.l) {
            SettingsHeader("Downloaded")
            Spacer(minLength: Space.m)
            if editMode.isEditing {
                Button(selection.isEmpty ? "Delete" : "Delete (\(selection.count))", role: .destructive) {
                    delete(selection)
                }
                .disabled(selection.isEmpty)
                .accessibilityIdentifier("downloads.deleteSelected")
            }
            Button(editMode.isEditing ? "Done" : "Edit") { // save-button-ok: ends Edit (selection), not a sheet
                withMotion {
                    editMode = editMode.isEditing ? .inactive : .active
                    selection = []
                }
            }
            .fontWeight(editMode.isEditing ? .semibold : .regular)
            .accessibilityIdentifier("downloads.edit")
        }
        .font(AppFont.ui(.callout))
        .textCase(nil)
    }

    private func queueHeader(_ queue: [DownloadEntry]) -> some View {
        let running = queue.filter { $0.state.isPending }
        let paused = queue.filter { $0.state == .paused }
        return HStack(alignment: .firstTextBaseline) {
            SettingsHeader("Queue")
            Spacer(minLength: Space.m)
            if !running.isEmpty {
                Button("Pause All") { model.downloads?.pause(running.map(\.key)) }
                    .accessibilityIdentifier("downloads.pauseAll")
            } else if !paused.isEmpty {
                Button("Resume All") { model.downloads?.resume(paused.map(\.key)) }
                    .accessibilityIdentifier("downloads.resumeAll")
            }
        }
        .font(AppFont.ui(.callout))
        .textCase(nil)
    }

    private func delete(_ refs: Set<SeriesRef>) {
        deleting = refs
        confirmsDelete = true
    }

    /// Every chapter of these series the active profile downloaded.
    private func keys(of refs: Set<SeriesRef>) -> [DownloadKey] {
        refs.flatMap { model.downloads?.entries(of: $0).map(\.key) ?? [] }
    }
}

/// The rows on the page's margin (iPad: its reading column), `Space.s` of it
/// theirs: the gap after Edit's check circles. Between two of the pager's
/// pages the list's own margin was 8 pt, and it takes no content margins.
private struct DownloadsListMargin: ViewModifier {
    @Environment(\.contentMargin) private var margin

    func body(content: Content) -> some View {
        content.safeAreaPadding(.horizontal, margin.value - Space.s)
    }
}

/// A downloaded series: cover, title, "3 chapters · 120 MB". Opens the
/// series page (which asks for the parental PIN when it's blurred).
private struct DownloadedSeriesRow: View {
    @Environment(AppModel.self) private var model
    let item: DownloadsSeriesItem
    let onDelete: () -> Void

    static let coverWidth: CGFloat = 40

    var body: some View {
        NavigationLink(value: item.series) {
            HStack(spacing: Space.m) {
                PosterImage(url: item.series.coverURL, server: model.client(for: item.series.ref), blurred: item.isBlurred)
                    .frame(width: Self.coverWidth, height: Self.coverWidth * 1.5)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(item.series.title)
                        .lineLimit(2) // full-text: long-press menu
                    Text(detail)
                        .font(AppFont.ui(.caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(1) // full-text: long-press menu
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(item.blurNote)
        .accessibilityIdentifier("downloads.series.\(item.series.ref.seriesID)")
        .contextMenu {
            FullTextSection(item.series.title, detail)
            Button(role: .destructive, action: onDelete) { Label("Delete Downloads", panelImage: "trash") }
                .accessibilityIdentifier("downloads.series.delete")
        }
    }

    private var detail: String {
        var parts = ["\(item.chapters) \(item.chapters == 1 ? "chapter" : "chapters")", DownloadSize.label(item.bytes)]
        if model.servers.count > 1, let server = model.state.server(item.series.ref.serverID) { parts.append(server.name) }
        return parts.joined(separator: " · ")
    }
}

#if targetEnvironment(macCatalyst)
/// Downloads as a table on the Mac: what is loading or waiting on top, the
/// finished series below, sorted by their headers.
struct MacDownloads: View {
    @Environment(AppModel.self) private var model
    let query: String
    @State private var deleting: [DownloadsSeriesItem] = []
    @State private var confirmsDelete = false

    private enum Line: Identifiable {
        case waiting(DownloadEntry, SeriesSummary)
        case done(DownloadsSeriesItem)

        /// `MacSlot.item`.
        var id: String {
            switch self {
            case .waiting(let entry, _): "\(entry.key.serverID)|\(entry.key.seriesID)|\(entry.key.chapterID)"
            case .done(let item): "\(item.id)"
            }
        }
        var series: SeriesSummary {
            switch self {
            case .waiting(_, let series): series
            case .done(let item): item.series
            }
        }
    }

    var body: some View {
        let queue = model.visibleDownloadRows, all = model.downloadedSeriesItems
        if queue.isEmpty && all.isEmpty {
            MacEmptyPage(title: "No downloads",
                         message: "Right-click a chapter and choose Download, or use the download button beside it. Downloaded chapters open with no network.",
                         image: "arrow.down.circle")
        } else {
            let several = model.servers.count > 1
            let place = MacTables.shared.place("downloads", first: nil, sortable: [.series, .chapters, .size, .server])
            let waiting = queue.map { Line.waiting($0.entry, $0.series) }.filter(isFound)
            let done = all.filter { isFound(.done($0)) }.sorted(by: place) { a, b in
                switch place.sorted {
                case .chapters: a.chapters.compared(to: b.chapters)
                case .size: a.bytes.compared(to: b.bytes)
                case .server: server(a.series).localizedStandardCompare(server(b.series))
                case .series: a.series.title.localizedStandardCompare(b.series.title)
                default: .orderedSame
                }
            }.map(Line.done)
            let lines: [TableLine<Line>] = waiting.isEmpty ? TableLine.make(done)
                : [.heading("Queue")] + TableLine.make(waiting) + (done.isEmpty ? [] : [.heading("Downloaded")] + TableLine.make(done))
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    DownloadsStorageBar().padding(.vertical, Space.s)
                    if !queue.isEmpty { queueButton(queue.map(\.entry)) }
                    MacTable(columns: [.series, .chapters, .size, .status] + (several ? [.server] : []), place: place, lines: lines) { line, columns in
                        MacSeriesRow(series: line.series, item: line.id, columns: columns, spoken: spoken(line),
                                     identifier: "downloads.\(line.id)") { column in
                            cell(column, line)
                        } extras: {
                            if case .waiting(let entry, _) = line { DownloadQueueRow(entry: entry, part: .menu) } else {
                                Button(role: .destructive) { remove([line.id], waiting) } label: { Label("Delete Downloads", panelImage: "trash") }
                            }
                        }
                    }
                    .macBlock((waiting + done).map(\.series), items: (waiting + done).map(\.id), isTable: true)
                    .environment(\.macRows, MacRows(noun: waiting.isEmpty ? ("series", "series") : ("download", "downloads"),
                                                    remove: .init { _, items in remove(items, waiting) }))
                    if waiting.isEmpty, done.isEmpty { MacNoMatch(place: "Downloads") }
                }
            }
            .confirmDestructive(deleting.count == 1 ? "Delete the downloads of “\(deleting[0].series.title)”?" : "Delete the downloads of \(deleting.count.formatted()) series?",
                                isPresented: $confirmsDelete, action: "Delete", actionID: "downloads.deleteSelected.confirm",
                                message: "They can be downloaded again.") {
                model.downloads?.delete(keys: deleting.flatMap { model.downloads?.entries(of: $0.id).map(\.key) ?? [] })
            }
        }
    }

    /// The Delete key: a waiting one is cancelled, for the others it asks.
    private func remove(_ items: [String], _ waiting: [Line]) {
        let items = Set(items)
        model.downloads?.delete(keys: waiting.compactMap { line in
            if items.contains(line.id), case .waiting(let entry, _) = line { entry.key } else { nil }
        })
        deleting = model.downloadedSeriesItems.filter { items.contains("\($0.id)") }
        confirmsDelete = !deleting.isEmpty
    }

    private func isFound(_ line: Line) -> Bool {
        var texts = [line.series.title, server(line.series)]
        if case .waiting(let entry, _) = line { texts.append(entry.chapterTitle) }
        return ListSearch.matches(query, in: texts)
    }

    private func server(_ series: SeriesSummary) -> String { model.state.server(series.ref.serverID)?.name ?? "" }

    @ViewBuilder private func cell(_ column: MacColumn, _ line: Line) -> some View {
        switch (column, line) {
        case (.chapters, .waiting(let entry, _)): Text(entry.chapterTitle.isEmpty ? "Chapter" : entry.chapterTitle)
        case (.chapters, .done(let item)): Text(item.chapters == 1 ? "1 chapter" : "\(item.chapters) chapters")
        case (.size, .done(let item)): Text(DownloadSize.label(item.bytes))
        case (.status, .waiting(let entry, _)): DownloadQueueRow(entry: entry, part: .status)
        case (.server, _): Text(server(line.series))
        default: Text("")
        }
    }

    private func spoken(_ line: Line) -> [String] {
        switch line {
        case .waiting(let entry, _): [entry.chapterTitle, DownloadRowState(entry).accessibilityValue, entry.state == .failed ? entry.lastError ?? "" : ""]
        case .done(let item): [item.chapters == 1 ? "1 chapter" : "\(item.chapters.formatted()) chapters", DownloadSize.label(item.bytes)]
        }
    }

    private func queueButton(_ queue: [DownloadEntry]) -> some View {
        MacQueueButton(queue: queue).padding(.vertical, Space.xs)
    }
}

/// Pause All or Resume All: over the queue, and in the sidebar's menu.
struct MacQueueButton: View {
    @Environment(AppModel.self) private var model
    let queue: [DownloadEntry]

    var body: some View {
        let running = queue.filter { $0.state.isPending }, paused = queue.filter { $0.state == .paused }
        if !running.isEmpty {
            Button("Pause All") { model.downloads?.pause(running.map(\.key)) }.accessibilityIdentifier("downloads.pauseAll")
        } else if !paused.isEmpty {
            Button("Resume All") { model.downloads?.resume(paused.map(\.key)) }.accessibilityIdentifier("downloads.resumeAll")
        }
    }
}
#endif

/// A chapter in the queue: its title, the series and where it is, and the
/// ring, which pauses, resumes or retries it. The long-press menu has
/// those and Cancel.
private struct DownloadQueueRow: View {
    @Environment(AppModel.self) private var model
    let entry: DownloadEntry

    #if targetEnvironment(macCatalyst)
    @Environment(\.macRowIsSelected) private var isSelected
    #endif
    /// In the Mac's table its status and its menu are drawn apart.
    enum Part { case row, status, menu }
    var part = Part.row

    var body: some View {
        switch part {
        case .row: row
        case .status:
            // The button first, so it's at one place whatever the words are.
            HStack(spacing: Space.s) {
                #if targetEnvironment(macCatalyst)
                button.ownsDoubleClick().padding(.horizontal, Space.xxs)
                    .background { if isSelected { Circle().fill(Color(uiColor: .systemBackground)) } } // on the selected row's ground
                #endif
                // The bar only with room for it.
                ViewThatFits(in: .horizontal) {
                    if entry.state == .downloading, entry.pageCount > 0 {
                        HStack(spacing: Space.s) {
                            ProgressView(value: Double(entry.pagesDone), total: Double(entry.pageCount)).frame(width: 60)
                            Text(status)
                        }
                    }
                    Text(entry.state == .failed ? "Failed" : status)
                }
                .help(status)
            }
        case .menu: menu
        }
    }

    private var row: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(entry.chapterTitle.isEmpty ? "Chapter" : entry.chapterTitle)
                    .lineLimit(1) // full-text: long-press menu
                // The series in grey, a failure in red.
                Text("\(Text(entry.seriesTitle.isEmpty ? "" : entry.seriesTitle + " · ").foregroundColor(.secondary))\(Text(status).foregroundColor(entry.state == .failed ? AppColor.errorText : .secondary))")
                    .font(AppFont.ui(.caption))
                    .lineLimit(2) // full-text: long-press menu
            }
            Spacer(minLength: Space.s)
            button
        }
        .accessibilityElement(children: .contain)
        .accessibilityValue(DownloadRowState(entry).accessibilityValue)
        .accessibilityIdentifier("downloads.queue.\(entry.key.chapterID)")
        .contextMenu {
            FullTextSection(entry.chapterTitle.isEmpty ? "Chapter" : entry.chapterTitle, entry.seriesTitle, status,
                            copy: "\(entry.seriesTitle) \(entry.chapterTitle)")
            menu
        }
    }

    private var button: some View {
        Button(action: primary) {
            DownloadStatusGlyph(state: DownloadRowState(entry), style: .queue)
                .frame(width: Size.icon, height: Size.minTarget)
                .contentShape(Rectangle().inset(by: -Space.s))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(primaryLabel)
        .accessibilityIdentifier("downloads.queue.toggle.\(entry.key.chapterID)")
    }

    @ViewBuilder private var menu: some View {
        if entry.state == .paused || entry.state == .failed {
            Button { resume() } label: { Label(entry.state == .failed ? "Retry" : "Resume", panelImage: "arrow.clockwise") }
        } else {
            Button { pause() } label: { Label("Pause", panelImage: "pause") }
        }
        Button(role: .destructive) { cancel() } label: { Label("Cancel Download", panelImage: "xmark") }
    }

    /// "9 of 20 pages", "Queued", "Failed: …", after the series title.
    private var status: String {
        let status: String
        switch entry.state {
        case .downloading:
            status = entry.pageCount > 0 ? "\(entry.pagesDone) of \(entry.pageCount) pages" : "Starting"
        case .queued: status = "Queued"
        case .waitingForSpace: status = "Waiting for space"
        case .waitingForNetwork: status = "Waiting for \(model.downloads?.network.awaited ?? "network")"
        case .paused: status = "Paused"
        case .failed: status = "Failed" + (entry.lastError.map { ": \($0)" } ?? "")
        case .complete: status = "Downloaded"
        }
        return status
    }

    private var primaryLabel: String {
        switch entry.state {
        case .paused: return "Resume"
        case .failed: return "Retry"
        default: return "Pause"
        }
    }

    private func primary() {
        if entry.state == .paused || entry.state == .failed { resume() } else { pause() }
    }

    private func pause() { model.downloads?.pause([entry.key]) }
    private func resume() { model.downloads?.resume([entry.key]) }
    private func cancel() { model.downloads?.delete(keys: [entry.key]) }
}

/// How much room downloads take on this device, next to the app's other
/// data (image caches, preloaded chapters) and the free space.
struct DownloadsStorageBar: View {
    @Environment(AppModel.self) private var model
    @State private var other = 0
    @State private var free: Int?

    var body: some View {
        let downloaded = model.downloads?.downloadedBytes ?? 0
        let total = max(1, downloaded + other + (free ?? 0))
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("Storage")
                Spacer(minLength: Space.s)
                Text(free.map { "\(DownloadSize.label($0)) free" } ?? "")
                    .foregroundStyle(.secondary)
            }
            GeometryReader { proxy in
                let width = proxy.size.width
                HStack(spacing: 2) {
                    segment(Color.accentColor, width: width, part: downloaded, of: total)
                    segment(Color.secondary.opacity(0.55), width: width, part: other, of: total)
                    Rectangle().fill(Color.secondary.opacity(0.18))
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.l) { legend(downloaded) }
                VStack(alignment: .leading, spacing: Space.xs) { legend(downloaded) }
            }
            .font(AppFont.ui(.caption))
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Storage")
        .accessibilityValue("Downloads \(DownloadSize.label(downloaded)), other app data \(DownloadSize.label(other))"
                            + (free.map { ", \(DownloadSize.label($0)) free" } ?? ""))
        .accessibilityIdentifier("downloads.storage")
        .task { refresh() }
    }

    @ViewBuilder
    private func legend(_ downloaded: Int) -> some View {
        key(Color.accentColor, "Downloads", downloaded)
        key(Color.secondary.opacity(0.55), "Other App Data", other)
    }

    private func key(_ color: Color, _ title: String, _ bytes: Int) -> some View {
        HStack(spacing: Space.xs) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text("\(title) \(DownloadSize.label(bytes))")
                .lineLimit(1) // full-text: fixed label
        }
    }

    /// A slice at least 3 pt wide once it holds anything, so it shows.
    private func segment(_ color: Color, width: CGFloat, part: Int, of total: Int) -> some View {
        let w = part > 0 ? max(3, width * CGFloat(part) / CGFloat(total)) : 0
        return Rectangle().fill(color).frame(width: w)
    }

    private func refresh() {
        let pipeline = ImagePipeline.shared
        other = pipeline.diskUsage + (pipeline.chapterCache?.usage ?? 0)
        free = DownloadManager.freeBytes()
    }
}
