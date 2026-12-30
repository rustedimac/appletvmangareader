import SwiftUI
import MangaCore

extension AppModel {
    /// Collection > Updates: the profile's favorites with new chapters,
    /// newest arrival first, by the same content rules as Favorites. None
    /// for a guest.
    var newChapters: [FavoriteUpdate] {
        guard !isGuest else { return [] }
        let shown = Set(favorites.map(\.series.ref))
        return state.favoriteUpdates(profile: activeProfile.id).filter { shown.contains($0.series.ref) }
    }

    /// The favorites whose next chapter is likely soonest, by the same rules.
    var upcomingChapters: [UpcomingChapter] {
        isGuest ? [] : Array(state.upcomingChapters(favorites).prefix(UpdatesMetrics.upcoming))
    }

    /// Marks the new chapters of `updates` read, with one Undo for all of
    /// them on iPhone and iPad. Older unread chapters stay unread.
    func markNewChaptersRead(_ updates: [FavoriteUpdate]) async throws {
        var marked: [ReadMark] = []
        var failure: Error?
        let profile = activeProfile.id
        for update in updates {
            // Someone else is reading now: the rest would be changed for them.
            guard activeProfile.id == profile else { return }
            let ref = update.series.ref, ids = Set(update.chapters.map(\.id))
            do {
                let detail = try await seriesDetail(ref)
                let chapters = detail.chapters.filter { ids.contains($0.id) && !$0.isRead }
                guard !chapters.isEmpty else { continue }
                let libraryID = update.series.libraryID ?? detail.summary.libraryID
                // Kept before the server call: a mark the server missed is
                // still on this device, and can still be undone.
                marked.append(readMark(.read, chapters, of: ref, libraryID: libraryID))
                try await markRead(chapters, in: ref, libraryID: libraryID)
            } catch {
                failure = failure ?? error
            }
        }
        // Nor would the notice be theirs.
        guard activeProfile.id == profile else { return }
        let count = marked.reduce(0) { $0 + $1.undo.chapters.count }
        if count > 0 {
            offerUndo("Marked \(count == 1 ? "1 chapter" : "\(count.formatted()) chapters") read", of: marked)
        }
        if let failure { throw failure }
    }

    #if os(iOS)
    /// Downloads the new chapters of `updates`, not the older unread ones. A
    /// series that can't load doesn't stop the rest.
    func downloadNewChapters(_ updates: [FavoriteUpdate]) async throws {
        guard let downloads, downloads.canDownload else { return }
        var failure: Error?
        let profile = activeProfile.id
        for update in updates {
            // Someone else is reading now: the rest would be downloaded for them.
            guard activeProfile.id == profile else { return }
            let ids = Set(update.chapters.map(\.id))
            do {
                let detail = try await seriesDetail(update.series.ref)
                downloads.download(detail.chapters.filter { ids.contains($0.id) }, of: detail)
            } catch {
                failure = failure ?? error
            }
        }
        if let failure, activeProfile.id == profile { throw failure }
    }
    #endif
}

extension [FavoriteUpdate] {
    var chapterCount: Int { reduce(0) { $0 + $1.chapters.count } }
}

/// Collection > Updates (docs/COLLECTION.md, "New chapters of favorites"):
/// one row per favorite with new chapters, under Today, Yesterday, Last 7
/// Days and Earlier, then the favorites whose next chapter is likely soon
/// (`ReleaseRhythm`). Picking a row opens the chapter Continue opens, so
/// nobody skips ahead; holding it is the shared series menu. iPhone and iPad
/// have one download mark per row, for all of its new chapters.
struct UpdatesSection: View {
    @Environment(AppModel.self) private var model
    @Binding var path: NavigationPath
    @State private var reading: PlayRequest?
    @State private var isChecking = false
    /// The check that opening the page starts is over.
    @State private var hasChecked = false
    @State private var failure: String?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    #if targetEnvironment(macCatalyst)
    /// The corner field's words.
    var query = ""
    @Environment(\.macSearch) private var macSearch
    @Environment(\.macFieldWidth) private var macFieldWidth
    @Environment(\.macDetails) private var macDetails
    /// The series whose new chapters show as rows of their own.
    @State private var opened: Set<SeriesRef> = []
    @State private var chapterReader: ReaderRoute?
    /// A second click while the first one loads would start the reader over.
    @State private var isOpening = false
    #endif

    var body: some View {
        let updates = model.newChapters
        Group {
            if model.favorites.isEmpty {
                BrowseMessage(title: "No favorites yet",
                              message: "Favorite a series, and its new chapters show up here.", systemImage: "heart")
                    .modifier(MiddleOfMacWindow(isOn: true))
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    if updates.isEmpty, isChecking || !hasChecked, isStale {
                        BrowseMessage(title: "Checking for new chapters…", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    } else if updates.isEmpty {
                        BrowseMessage(title: "You're up to date", message: checkedLine, systemImage: "checkmark.circle")
                            .frame(maxWidth: .infinity)
                            .modifier(MiddleOfMacWindow(isOn: model.upcomingChapters.isEmpty))
                    } else {
                        #if targetEnvironment(macCatalyst)
                        header(updates).padding(.vertical, Space.s)
                        table(updates)
                        #else
                        list(updates)
                        #endif
                    }
                    #if targetEnvironment(macCatalyst)
                    likelyTable(model.upcomingChapters)
                    if !query.isEmpty, !updates.contains(where: isFound), !model.upcomingChapters.contains(where: isFound) { MacNoMatch(place: "Updates") }
                    #else
                    upcoming(model.upcomingChapters)
                    #endif
                }
            }
        }
        .task(id: model.contentKey) { await check(maxAge: Self.fresh) }
        #if targetEnvironment(macCatalyst)
        .readerCover(item: $chapterReader) { ChapterReader(route: $0) }
        .toolbar {
            if !model.favorites.isEmpty {
                MacBarItem(isOff: macSearch?.showsAll == true) { moreMenu(updates) }
            }
            // After it: the bar's own would come first.
            MacSearchItem(search: macSearch, width: macFieldWidth, details: macDetails)
        }
        #endif
        .readerCover(item: $reading) { request in
            PlayReaderView(series: request.series)
                .buttonStyle(.automatic) // not the page's `readableButtons()`
                // As a list's Start Reading: dark like the reader it opens.
                .background(Color.black.ignoresSafeArea())
                .environment(\.colorScheme, .dark)
        }
        .alert("Something went wrong", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    private func list(_ updates: [FavoriteUpdate]) -> some View {
        VStack(alignment: .leading, spacing: platformValue(tv: 40, touch: Space.l)) {
            header(updates)
            ForEach(DayGroup.make(updates, date: \.newestArrival)) { group in
                VStack(alignment: .leading, spacing: 12) {
                    RowCardHeader(group.title)
                        .accessibilityIdentifier("updates.group.\(group.id)")
                    #if os(tvOS)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 40), count: 2), spacing: 24) {
                        ForEach(group.entries) { row($0) }
                    }
                    #else
                    RowCard(tvSpacing: 0, separatorLeading: UpdatesMetrics.coverWidth + Space.m) {
                        ForEach(group.entries) { update in
                            HStack(spacing: 0) {
                                row(update)
                                downloadButton(update)
                            }
                        }
                    }
                    #endif
                }
                .tvFocusSection()
            }
        }
        .padding(.top, platformValue(tv: 30, touch: Space.s))
        .padding(.bottom, platformValue(tv: 40, touch: Space.l))
    }

    #if targetEnvironment(macCatalyst)
    // MARK: The Mac's tables

    /// A favorite with new chapters, or one of them under it.
    private struct Line: Identifiable {
        let update: FavoriteUpdate
        var chapter: FavoriteUpdates.Item?
        var id: String { "\(update.id) \(chapter?.id ?? "")" }
    }

    private func table(_ updates: [FavoriteUpdate]) -> some View {
        let place = MacTables.shared.place("updates", first: .arrived, sortable: [.series, .new, .server, .arrived])
        let found = updates.filter(isFound)
            .sorted(by: place) { a, b in
                switch place.sorted {
                case .new: a.chapters.count.compared(to: b.chapters.count)
                case .arrived: a.newestArrival.compare(b.newestArrival)
                case .server: (server(a.series) ?? "").localizedStandardCompare(server(b.series) ?? "")
                default: a.series.title.localizedStandardCompare(b.series.title)
                }
            }
        let lines = found.flatMap { update in
            [Line(update: update)] + (opened.contains(update.id) && update.chapters.count > 1 ? update.chapters.map { Line(update: update, chapter: $0) } : [])
        }
        return MacTable(columns: [.series, .new] + (model.servers.count > 1 ? [.server] : []) + [.arrived], place: place,
                        lines: TableLine.make(lines, day: place.sorted == .arrived ? { $0.update.newestArrival } : nil)) { line, columns in
            if let chapter = line.chapter {
                var alone = line.update
                let _ = alone.chapters = [chapter]
                MacUpdatesChapter(update: alone, chapter: chapter, columns: columns,
                                  when: chapter.arrivedAt.map { TableDay.text($0, underHeading: place.sorted == .arrived) } ?? "",
                                  picked: { slots in
                                      found.compactMap { update in
                                          let items = slots.filter { $0.ref == update.id }.compactMap(\.item)
                                          var some = update
                                          if !items.contains("") { some.chapters = update.chapters.filter { items.contains($0.id) } }
                                          return items.isEmpty ? nil : some
                                      }
                                  }, run: run) { read(chapter, of: line.update) }
            } else {
                row(line.update, columns, isDated: place.sorted == .arrived)
            }
        }
        .macBlock(lines.map(\.update.series), items: lines.map { $0.chapter?.id ?? "" }, total: found.count, isTable: true)
        .environment(\.macRows, MacRows(holdsChapters: true, open: { series, item in
            if let line = lines.first(where: { $0.update.series.ref == series.ref && $0.chapter?.id == item }), let chapter = line.chapter {
                read(chapter, of: line.update)
            } else {
                reading = PlayRequest(series: series)
            }
        }))
    }

    private func row(_ update: FavoriteUpdate, _ columns: [(column: MacColumn, width: CGFloat)], isDated: Bool) -> some View {
        let names = update.names, isOpen = opened.contains(update.id)
        let when = TableDay.text(update.newestArrival, underHeading: isDated)
        return MacSeriesRow(series: update.series, item: "", columns: columns,
                            spoken: [names.first + names.rest, server(update.series) ?? "", when],
                            identifier: "updates.\(update.series.ref.seriesID)") { column in
            switch column {
            case .new:
                HStack(spacing: Space.xs) {
                    MacCellLink(title: names.first) { if let first = update.chapters.first { read(first, of: update) } }
                    Text(names.rest).padding(.leading, -Space.xs)
                    if update.chapters.count > 1 {
                        Button { if isOpen { opened.remove(update.id) } else { opened.insert(update.id) } } label: {
                            Image(panelName: "chevron.right") // row-ok: opens the rows below
                                .imageScale(.small)
                                .rotationEffect(.degrees(isOpen ? 90 : 0))
                                .frame(width: Space.l, height: MacTableMetrics.row)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .ownsDoubleClick()
                        .accessibilityLabel(isOpen ? "Hide New Chapters" : "Show New Chapters")
                    }
                }
            case .server: Text(server(update.series) ?? "")
            case .arrived: Text(when)
            default: EmptyView()
            }
        } extras: {
        }
    }

    private func isFound(_ update: FavoriteUpdate) -> Bool {
        ListSearch.matches(query, in: [update.series.title, server(update.series) ?? ""] + (update.series.authors ?? []))
    }

    private func isFound(_ chapter: UpcomingChapter) -> Bool { ListSearch.matches(query, in: [chapter.series.title]) }

    private func server(_ series: SeriesSummary) -> String? { model.state.server(series.ref.serverID)?.name }

    /// The chapter picked, not the one Continue opens.
    private func read(_ chapter: FavoriteUpdates.Item, of update: FavoriteUpdate) {
        guard !isOpening else { return }
        isOpening = true
        Task {
            defer { isOpening = false }
            do { chapterReader = try await model.readerRoute(update.series, chapterID: chapter.id) } catch {
                failure = error is BookmarkTarget.ChapterGone ? "That chapter is no longer on the server."
                    : (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    /// The favorites whose next chapter is likely soon.
    @ViewBuilder private func likelyTable(_ chapters: [UpcomingChapter]) -> some View {
        let found = chapters.filter(isFound)
        if !found.isEmpty {
            Text("Likely Next")
                .font(AppFont.ui(.headline))
                .padding(.top, Space.l)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("updates.upcoming")
            MacTable(columns: [.series, .likely], place: MacTablePlace(id: "likely", sorted: nil, ascending: true, sortable: [], sort: { _ in }),
                     lines: TableLine.make(found)) { chapter, columns in
                let day = Self.likelyDay(chapter.day), pace = "about every \(chapter.every) days"
                MacSeriesRow(series: chapter.series, columns: columns, spoken: [day, pace],
                             identifier: "updates.upcoming.\(chapter.series.ref.seriesID)") { _ in
                    Text(day).help("Comes \(pace)")
                } extras: {
                }
            }
            .macBlock(found.map(\.series), isTable: true)
        }
    }
    #endif

    private static func likelyDay(_ day: Date) -> String {
        Calendar.current.isDateInToday(day) ? "Today" : Calendar.current.isDateInTomorrow(day) ? "Tomorrow"
            : day.formatted(.dateTime.weekday(.wide).month().day())
    }

    // MARK: Likely Next

    @ViewBuilder private func upcoming(_ chapters: [UpcomingChapter]) -> some View {
        if !chapters.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                RowCardHeader("Likely Next")
                    .accessibilityIdentifier("updates.upcoming")
                #if os(tvOS)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 40), count: 2), spacing: 24) {
                    ForEach(chapters) { upcomingRow($0) }
                }
                #else
                RowCard(tvSpacing: 0, separatorLeading: UpdatesMetrics.coverWidth + Space.m) {
                    ForEach(chapters) { upcomingRow($0) }
                }
                #endif
            }
            .tvFocusSection()
            .padding(.bottom, platformValue(tv: 30, touch: Space.l))
        }
    }

    private func upcomingRow(_ chapter: UpcomingChapter) -> some View {
        let series = chapter.series, day = Self.likelyDay(chapter.day)
        let pace = "About every \(chapter.every) days"
        return Button {
            path.append(series)
        } label: {
            label(series, headline: day, detail: pace)
        }
        .listRowButtonStyle()
        .accessibilityIdentifier("updates.upcoming.\(series.ref.seriesID)")
        .playOpensReader(series)
        .seriesMenu(series, title: [series.title, day, pace]) {
            Button("Go to Series") { path.append(series) }
        }
    }

    // MARK: Header

    private func header(_ updates: [FavoriteUpdate]) -> some View {
        let count = updates.chapterCount
        return HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("\(count == 1 ? "1 new chapter" : "\(count.formatted()) new chapters") in \(updates.count.formatted()) series")
                    .font(AppFont.ui(.headline))
                    .accessibilityIdentifier("updates.count")
                Text(checkedLine)
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("updates.checked")
            }
            #if os(iOS) && !targetEnvironment(macCatalyst)
            Spacer(minLength: Space.s)
            moreMenu(updates)
            #endif
        }
    }

    #if os(iOS)
    /// On the Mac in the title row.
    private func moreMenu(_ updates: [FavoriteUpdate]) -> some View {
        Menu {
            UpdatesMenuItems(updates: updates, run: run) { Task { await check(maxAge: 0) } }
        } label: {
            Image(panelName: "ellipsis")
                .frame(width: BrowseBarMetrics.actionWidth, height: BrowseBarMetrics.actionWidth, alignment: Platform.isMac ? .center : .trailing)
                .contentShape(Rectangle())
        }
        #if !targetEnvironment(macCatalyst)
        .buttonStyle(.plain)
        #endif
        .accessibilityLabel("More")
        .accessibilityIdentifier("updates.more")
    }
    #endif

    /// "Checked 12 min ago", after the servers that can't be reached.
    private var checkedLine: String {
        if isChecking { return "Checking for new chapters…" }
        let favorites = model.favorites
        let servers = Set(favorites.map(\.series.ref.serverID))
        let down = model.serversWithIssues.filter {
            servers.contains($0.id) && model.serverIssue(for: $0)?.kind == .connection
        }.map(\.name)
        // The favorite checked longest ago: the whole list is at least this fresh.
        let oldest = favorites.map { $0.refreshedAt ?? .distantPast }.min() ?? .distantPast
        let checked: String
        if oldest == .distantPast {
            checked = "Not checked yet"
        } else if Date().timeIntervalSince(oldest) < 60 {
            checked = "Checked just now"
        } else {
            checked = "Checked \(oldest.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))"
        }
        return down.isEmpty ? checked : "Can't connect to \(down.formatted(.list(type: .and))). \(checked)"
    }

    /// Favorites checked longer ago than this are checked again when the page opens.
    private static let fresh: TimeInterval = 3600

    /// Whether there's something new isn't known yet.
    private var isStale: Bool {
        !model.state.favoritesNeedingRefresh(profile: model.activeProfile.id, maxAge: Self.fresh).isEmpty
    }

    private func check(maxAge: TimeInterval) async {
        isChecking = true
        await model.refreshStaleFavorites(maxAge: maxAge)
        isChecking = false
        hasChecked = true
    }

    // MARK: Rows

    private func row(_ update: FavoriteUpdate) -> some View {
        let series = update.series, detail = detail(update)
        return Button {
            reading = PlayRequest(series: series)
        } label: {
            label(series, headline: update.summaryLine, detail: detail.text, isError: detail.isError)
        }
        .listRowButtonStyle()
        .accessibilityIdentifier("updates.\(series.ref.seriesID)")
        // Apple TV: Play/Pause opens the same chapter as Select.
        .playOpensReader(series)
        .seriesMenu(series, title: [series.title, update.summaryLine, detail.text]) {
            Button("Go to Series") { path.append(series) }
        }
    }

    /// A row's cover, title, bold line and quiet line.
    private func label(_ series: SeriesSummary, headline: String, detail: String, isError: Bool = false) -> some View {
        HStack(spacing: Space.m) {
            PosterImage(url: series.coverURL, server: model.client(for: series.ref),
                        blurred: model.isBlurred(series))
                .frame(width: UpdatesMetrics.coverWidth, height: UpdatesMetrics.coverWidth * 1.5)
                .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(series.title).fullTextOnFocus(HistoryMetrics.textLines)
                Text(headline)
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .fullTextOnFocus(HistoryMetrics.textLines)
                Text(detail)
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(isError ? AppColor.errorText : Color.secondary)
                    .fullTextOnFocus(HistoryMetrics.textLines)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, platformValue(tv: 0, touch: Space.s))
    }

    /// The row's last line: what its downloads need or do, then the chapter
    /// that comes first for someone further behind, then when it arrived.
    private func detail(_ update: FavoriteUpdate) -> (text: String, isError: Bool) {
        #if os(iOS)
        let states = downloadStates(update)
        switch DownloadRowState.combined(states) {
        case .failed(let message): return (DownloadRowState.failureLine(message), true)
        case .downloading where states.count > 1:
            return ("\(states.filter { $0 == .downloaded }.count) of \(states.count) downloaded", false)
        case .downloading: return ("Downloading", false)
        case .queued(.waitingForSpace): return ("Waiting for space", false)
        case .queued(.waitingForNetwork): return ("Waiting for network", false)
        case .queued: return ("Queued", false)
        case .paused: return ("Paused", false)
        case .none, .downloaded: break
        }
        #endif
        return (update.nextLine ?? DayGroup<FavoriteUpdate>.when(update.newestArrival), false)
    }

    #if os(iOS)
    private func downloadStates(_ update: FavoriteUpdate) -> [DownloadRowState] {
        let entries = model.downloads?.entries(of: update.series.ref) ?? []
        return update.chapters.map { chapter in DownloadRowState(entries.first { $0.key.chapterID == chapter.id }) }
    }

    @ViewBuilder private func downloadButton(_ update: FavoriteUpdate) -> some View {
        if let downloads = model.downloads, downloads.canDownload {
            let ref = update.series.ref, ids = Set(update.chapters.map(\.id))
            let unfinished = downloads.entries(of: ref).filter { ids.contains($0.key.chapterID) && $0.state != .complete }
                .map(\.key)
            let count = update.chapters.count
            ChapterDownloadButton(title: "\(count == 1 ? "1 new chapter" : "\(count.formatted()) new chapters") of \(update.series.title)",
                                  identifier: "updates.download.\(ref.seriesID)",
                                  state: .combined(downloadStates(update)),
                                  download: { run { try await model.downloadNewChapters([update]) } },
                                  delete: { downloads.delete(keys: unfinished) },
                                  retry: { downloads.resume(unfinished) },
                                  target: RowCardMetrics.trailingTarget(sizeClass))
        }
    }
    #endif

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
            } catch {
                failure = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

#if os(iOS)
/// What can be done with all of them: the page's "…", and the Mac's sidebar.
struct UpdatesMenuItems: View {
    @Environment(AppModel.self) private var model
    let updates: [FavoriteUpdate]
    /// Says so when it fails.
    let run: (@escaping () async throws -> Void) -> Void
    let check: () -> Void

    var body: some View {
        if !updates.isEmpty {
            if model.downloads?.canDownload == true {
                Button { run { try await model.downloadNewChapters(updates) } } label: {
                    Label("Download All New", panelImage: "arrow.down.circle")
                }
                .accessibilityIdentifier("updates.downloadAll")
            }
            Button { run { try await model.markNewChaptersRead(updates) } } label: {
                Label("Mark All as Read", panelImage: "checkmark.circle")
            }
            .accessibilityIdentifier("updates.markAll")
        }
        Button(action: check) { Label("Check Now", panelImage: "arrow.clockwise") }
            .accessibilityIdentifier("updates.check")
    }
}
#endif

/// An empty page's message on the Mac.
private struct MiddleOfMacWindow: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        if isOn { content.frame(maxWidth: .infinity).containerRelativeFrame(.vertical) } else { content }
        #else
        content
        #endif
    }
}

enum UpdatesMetrics {
    /// Cover thumbnail width (2:3 covers), as tall as the row's three lines.
    static let coverWidth: CGFloat = platformValue(tv: 90, touch: 52)
    /// Rows under Likely Next.
    static let upcoming = 10
}

#if targetEnvironment(macCatalyst)
/// One of the new chapters under its series: a row like the others.
private struct MacUpdatesChapter: View {
    @Environment(AppModel.self) private var model
    @Environment(\.macSeriesPage) private var page
    @Environment(\.macBlock) private var block
    /// Only this chapter.
    let update: FavoriteUpdate
    let chapter: FavoriteUpdates.Item
    let columns: [(column: MacColumn, width: CGFloat)]
    let when: String
    /// The new chapters of the rows selected; a series' own row has all of its.
    let picked: (Set<MacSlot>) -> [FavoriteUpdate]
    let run: (@escaping () async throws -> Void) -> Void
    let read: () -> Void

    var body: some View {
        let title = chapter.title.isEmpty ? "Chapter" : chapter.title
        let isSelected = block.map { page?.selection.isSelected(MacSlot(block: $0, ref: update.series.ref, item: chapter.id)) == true } ?? false
        MacTableCells(columns: columns, height: MacTableMetrics.row, isSelected: isSelected) { column in
            switch column {
            case .new: MacCellLink(title: title, open: read)
            case .arrived: Text(when)
            default: Text("")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title) of \(update.series.title)")
        .accessibilityIdentifier("updates.chapter.\(chapter.id)")
        .contextMenu { menu(title, isSelected).menuInk() }
        .macSelectable(update.series, isRow: true, fill: AppColor.tintFill)
        .environment(\.macItem, chapter.id)
    }

    @ViewBuilder private func menu(_ title: String, _ isSelected: Bool) -> some View {
        if let page, isSelected, page.selectedCount > 1 {
            let picked = picked(page.selection.selected), count = picked.chapterCount == 1 ? "1 Chapter" : "\(picked.chapterCount.formatted()) Chapters"
            actions(picked, mark: "Mark \(count) as Read", download: "Download \(count)")
        } else {
            FullTextSection(update.series.title, title)
            Button(action: read) { Label("Read", panelImage: "book") }
            MacGoToSeries(series: update.series)
            Divider()
            actions([update], mark: "Mark as Read", download: "Download")
        }
    }

    @ViewBuilder private func actions(_ updates: [FavoriteUpdate], mark: String, download: String) -> some View {
        Button { run { try await model.markNewChaptersRead(updates) } } label: { Label(mark, panelImage: "checkmark.circle") }
        if model.downloads?.canDownload == true {
            Button { run { try await model.downloadNewChapters(updates) } } label: { Label(download, panelImage: "arrow.down.circle") }
        }
    }
}
#endif
