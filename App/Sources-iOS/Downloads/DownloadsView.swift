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
    var visibleDownloadQueue: [DownloadEntry] {
        guard let downloads else { return [] }
        let servers = Set(servers.map(\.id))
        return downloads.queue.filter { entry in
            servers.contains(entry.key.serverID)
                && showsDownload(of: downloadedSummary(entry.key.seriesRef, title: entry.seriesTitle))
        }
    }
}

/// Downloads (docs/DOWNLOADS.md §1), opened from the Collection bar: how
/// much room downloads take, the queue (pause, resume, cancel, retry) and
/// the downloaded series, newest first. Swipe a series
/// to delete it; Edit deletes several. iPhone and iPad only.
struct DownloadsView: View {
    /// The sheet's large-title inset.
    static let sheetMargin: CGFloat = 16

    @Environment(AppModel.self) private var model
    @State private var editMode: EditMode = .inactive
    @State private var selection: Set<SeriesRef> = []
    /// Delete (n) asks first: downloads can't be put back without
    /// downloading them again.
    @State private var confirmsDelete = false
    @State private var insets = EdgeInsets()
    @State private var path = NavigationPath()

    var body: some View {
        let queue = model.visibleDownloadQueue
        let series = model.downloadedSeriesItems
        NavigationStack(path: $path) {
            Group {
                if queue.isEmpty && series.isEmpty {
                    ScrollView(.vertical) {
                        BrowseMessage(title: "No downloads",
                                      message: "Open a series and tap the download button next to a chapter, or choose Download at the top of the page. Downloaded chapters open with no network.",
                                      systemImage: "arrow.down.circle")
                            .accessibilityIdentifier("downloads.empty")
                    }
                    .screenMargins()
                } else {
                    list(queue: queue, series: series)
                }
            }
            .browseBar("Downloads", showsActions: !series.isEmpty) {
                if !series.isEmpty {
                    Button(editMode.isEditing ? "Done" : "Edit") { // save-button-ok: ends Edit (selection), not the sheet
                        withAnimation {
                            editMode = editMode.isEditing ? .inactive : .active
                            selection = []
                        }
                    }
                    .fontWeight(editMode.isEditing ? .semibold : .regular)
                    .accessibilityIdentifier("downloads.edit")
                }
            }
            .toolbar {
                if editMode.isEditing {
                    ToolbarItem(placement: .bottomBar) {
                        Button(role: .destructive) {
                            confirmsDelete = true
                        } label: {
                            Text(selection.isEmpty ? "Delete" : "Delete (\(selection.count))")
                        }
                        .disabled(selection.isEmpty)
                        .accessibilityIdentifier("downloads.deleteSelected")
                    }
                }
            }
            .confirmDestructive(selection.count == 1 ? "Delete this series' downloads?"
                                                     : "Delete the downloads of \(selection.count) series?",
                                isPresented: $confirmsDelete, action: "Delete",
                                actionID: "downloads.deleteSelected.confirm",
                                message: "They can be downloaded again.") {
                model.downloads?.delete(keys: keys(of: selection))
                selection = []
                editMode = .inactive
            }
            .seriesNavigation(path: $path)
        }
        .task(id: model.contentFilterKey) { await model.refreshHiddenSeries() }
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
                }
            }
            if !series.isEmpty {
                Section {
                    ForEach(series) { item in
                        DownloadedSeriesRow(item: item)
                            .pageListRow(first: item.id == series.first?.id, last: item.id == series.last?.id)
                            .tag(item.id)
                            // Edit picks rows with check circles; Delete
                            // is at the bottom (no red minus as well).
                            .deleteDisabled(editMode.isEditing)
                    }
                    .onDelete { offsets in
                        model.downloads?.delete(keys: keys(of: Set(offsets.map { series[$0].id })))
                    }
                } header: {
                    SettingsHeader("Downloaded")
                }
                .pageListSection()
            }
        }
        .listStyle(.insetGrouped)
        // Rows on the sheet, no cards (`pageListRow`).
        .scrollContentBackground(.hidden)
        .environment(\.editMode, $editMode)
        // Always a sheet: its large title sits about 16 pt in, where the
        // List's own inset put the cards 26 pt in on iPad. Plus the safe
        // area (iPhone landscape), which these margins replace.
        .contentMargins(.leading, DownloadsView.sheetMargin + insets.leading, for: .scrollContent) // margin-ok: lines the rows up with the sheet's large title
        .contentMargins(.trailing, DownloadsView.sheetMargin + insets.trailing, for: .scrollContent) // margin-ok: as above
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { insets = $0 }
        .accessibilityIdentifier("downloads.list")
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

    /// Every chapter of these series the active profile downloaded.
    private func keys(of refs: Set<SeriesRef>) -> [DownloadKey] {
        refs.flatMap { model.downloads?.entries(of: $0).map(\.key) ?? [] }
    }
}

/// A downloaded series: cover, title, "3 chapters · 120 MB". Opens the
/// series page (which asks for the parental PIN when it's blurred).
private struct DownloadedSeriesRow: View {
    @Environment(AppModel.self) private var model
    let item: DownloadsSeriesItem

    static let coverWidth: CGFloat = 40

    var body: some View {
        NavigationLink(value: item.series) {
            HStack(spacing: Space.m) {
                PosterImage(url: item.series.coverURL, server: model.client(for: item.series.ref), blurred: item.isBlurred)
                    .frame(width: Self.coverWidth, height: Self.coverWidth * 1.5)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(item.series.title)
                        .lineLimit(2) // full-text: long-press menu
                    Text(detail)
                        .font(AppFont.ui(.caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(1) // full-text: long-press menu
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(item.blurNote)
        .accessibilityIdentifier("downloads.series.\(item.series.ref.seriesID)")
        .fullTextMenu(item.series.title, detail)
    }

    private var detail: String {
        var parts = ["\(item.chapters) \(item.chapters == 1 ? "chapter" : "chapters")", DownloadSize.label(item.bytes)]
        if model.servers.count > 1, let server = model.state.server(item.series.ref.serverID) { parts.append(server.name) }
        return parts.joined(separator: " · ")
    }
}

/// A chapter in the queue: its title, the series and where it is, and the
/// ring, which pauses, resumes or retries it. Swipe for Cancel and
/// Pause / Resume; the long-press menu has all of them.
private struct DownloadQueueRow: View {
    @Environment(AppModel.self) private var model
    let entry: DownloadEntry

    var body: some View {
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
            Button(action: primary) {
                DownloadStatusGlyph(state: DownloadRowState(entry), style: .queue)
                    .frame(width: Size.icon, height: Size.minTarget)
                    .contentShape(Rectangle().inset(by: -Space.s))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(primaryLabel)
            .accessibilityIdentifier("downloads.queue.toggle.\(entry.key.chapterID)")
        }
        .accessibilityElement(children: .contain)
        .accessibilityValue(DownloadRowState(entry).accessibilityValue)
        .accessibilityIdentifier("downloads.queue.\(entry.key.chapterID)")
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { cancel() } label: { Label("Cancel", panelImage: "xmark") }
        }
        .swipeActions(edge: .leading) {
            if entry.state == .paused || entry.state == .failed {
                Button { resume() } label: { Label(entry.state == .failed ? "Retry" : "Resume", panelImage: "arrow.clockwise") }
                    .tint(.accentColor)
            } else {
                Button { pause() } label: { Label("Pause", panelImage: "pause") }
                    .tint(.gray)
            }
        }
        .contextMenu {
            FullTextSection(entry.chapterTitle.isEmpty ? "Chapter" : entry.chapterTitle, entry.seriesTitle, status)
            if entry.state == .paused || entry.state == .failed {
                Button { resume() } label: { Label(entry.state == .failed ? "Retry" : "Resume", panelImage: "arrow.clockwise") }
            } else {
                Button { pause() } label: { Label("Pause", panelImage: "pause") }
            }
            Button(role: .destructive) { cancel() } label: { Label("Cancel Download", panelImage: "xmark") }
        }
    }

    /// "9 of 20 pages", "Queued", "Failed: …", after the series title.
    private var status: String {
        let status: String
        switch entry.state {
        case .downloading:
            status = entry.pageCount > 0 ? "\(entry.pagesDone) of \(entry.pageCount) pages" : "Starting"
        case .queued: status = "Queued"
        case .waitingForSpace: status = "Waiting for space"
        case .waitingForNetwork: status = "Waiting for network"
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
