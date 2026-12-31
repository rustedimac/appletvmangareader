import SwiftUI
import MangaCore

// Reading lists, collections and smart filters (Kavita), read-only.
// A grid of one kind's lists. A collection or smart filter opens a series
// grid; a reading list opens its chapters in order.

/// Every list of one kind on a server, as a grid of covers.
struct ServerCollectionsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isLargeCanvas) private var isLargeCanvas
    let server: ServerConfig
    let kind: ServerCollectionKind

    @State private var items: [ServerCollection] = []
    @State private var loaded = false
    @State private var errorMessage: String?
    /// The grid's measured width (`PosterGridMetrics.fit`); 0 until laid out.
    @State private var gridWidth: CGFloat = 0
    #if targetEnvironment(macCatalyst)
    @State private var picks = MacSelection<String>()
    #endif

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Space.m) {
                // The Mac's title row has it.
                if !Platform.isMac {
                    Text("\(kind.title) · \(server.name)")
                        .font(AppFont.ui(.title3, weight: .bold))
                        .fullTextWraps(1)
                        .accessibilityIdentifier("collections.title")
                        .fullTextMenu("\(kind.title) · \(server.name)")
                }
                if let errorMessage {
                    BrowseMessage(title: "Couldn't load \(kind.title.lowercased())", message: errorMessage,
                                  systemImage: "wifi.exclamationmark") { Task { await load() } }
                } else if !loaded {
                    ProgressView().frame(maxWidth: .infinity).padding(Space.xxl)
                } else if items.isEmpty {
                    BrowseMessage(title: "No \(kind.title.lowercased())", message: kind.emptyMessage,
                                  systemImage: kind.symbolName)
                        .emptyStateFocus()
                } else {
                    grid
                }
            }
            .padding(.bottom, Space.xl)
        }
        .readableButtons()
        .screenMargins()
        .task(id: model.contentKey(for: server)) { await load() }
    }

    private var grid: some View {
        let density = model.gridDensity
        let fit = PosterGridMetrics.fit(available: gridWidth, minimum: density.points(largeCanvas: isLargeCanvas),
                                        spacing: density.spacingPoints)
        return LazyVGrid(columns: fit.columns, alignment: .leading, spacing: density.spacingPoints + 8) {
            ForEach(items) { item in
                CollectionPoster(collection: item, server: server, width: fit.posterWidth)
                    #if targetEnvironment(macCatalyst)
                    .macPicked(item.collectionID, picks)
                    #endif
            }
        }
        #if targetEnvironment(macCatalyst)
        .modifier(MacKeyPicks(selection: picks, items: items.map { ($0.collectionID, $0.title) }, columns: fit.columns.count) { id in
            if let item = items.first(where: { $0.collectionID == id }) { MacSeriesRequest.shared.open(item, profile: model.activeProfile.id) }
        })
        #endif
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
        .padding(.vertical, Platform.isMac ? Space.s : 30) // the posters' own; a picked one's light
        .tvFocusSection()
    }

    private func load() async {
        do {
            let list = try await model.client(for: server).collections(kind)
            guard !Task.isCancelled else { return }
            items = ServerCollection.sorted(list)
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        loaded = true
    }
}

/// A list's cover (or its title on a plain card), title and caption.
private struct CollectionPoster: View {
    @Environment(AppModel.self) private var model
    let collection: ServerCollection
    let server: ServerConfig
    let width: CGFloat
    @FocusState private var isFocused: Bool

    var body: some View {
        #if os(tvOS)
        // Apple TV: only the cover is the card (the card style scales its
        // whole label); the title moves down out of the lifted cover's way.
        VStack(alignment: .leading, spacing: 14) {
            link { cover }
            caption
                .offset(y: isFocused ? PosterMetrics.focusedTitleDrop(forWidth: width) : 0)
                .animation(.easeOut(duration: 0.2), value: isFocused)
        }
        #else
        // iPhone and iPad: the whole cell opens the collection, title and
        // the gap under the cover included (John, 2026-12-02).
        link {
            VStack(alignment: .leading, spacing: 14) {
                cover
                caption
            }
            .contentShape(Rectangle())
        }
        #endif
    }

    #if targetEnvironment(macCatalyst)
    private func open() { MacSeriesRequest.shared.open(collection, profile: model.activeProfile.id) }
    #endif

    private func link<Content: View>(@ViewBuilder label: () -> Content) -> some View {
        Group {
            #if targetEnvironment(macCatalyst)
            // In the stack's path (`MacServerListsPage`), so a search from the
            // page comes back to it.
            Button(action: open) { label() }
            #else
            NavigationLink {
                if collection.kind.holdsChapters {
                    ReadingListView(server: server, list: collection)
                } else {
                    CollectionSeriesView(server: server, collection: collection)
                }
            } label: {
                label()
            }
            #endif
        }
        #if targetEnvironment(macCatalyst)
        .buttonStyle(PressDimButtonStyle(fills: false))
        .macPlateHover() // as on covers
        #else
        .posterButtonStyle()
        #endif
        .focused($isFocused)
        .accessibilityLabel(collection.title)
        .accessibilityValue(collection.caption ?? "")
        .accessibilityIdentifier("collection.\(collection.collectionID)")
        #if targetEnvironment(macCatalyst)
        .help(collection.title)
        .contextMenu {
            FullTextSection(collection.title, collection.caption)
            Button(action: open) { Label("Open", panelImage: collection.kind.symbolName) }
        }
        #else
        .fullTextMenu(collection.title, collection.caption)
        #endif
    }

    private var cover: some View {
        ZStack {
            PosterImage(url: collection.coverURL, server: model.client(for: server), title: collection.title)
            if collection.coverURL == nil {
                Image(panelName: collection.kind.symbolName)
                    .font(AppFont.ui(.largeTitle))
                    .foregroundStyle(PosterPlaceholder.text.opacity(0.7))
                    .offset(y: -width * 0.4)
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(collection.title)
                .textStyle(PosterMetrics.titleRole(forWidth: width))
                // Plain text color even inside the button (iPhone, iPad).
                .foregroundStyle(.primary)
                .lineLimit(2) // full-text: long-press menu; Apple TV: opens the collection page, whose header wraps
                .fixedSize(horizontal: false, vertical: true)
            if let caption = collection.caption {
                Text(caption)
                    .textStyle(.badge)
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: long-press menu; Apple TV: opens the collection page, whose header wraps
            }
        }
        .frame(width: width, alignment: .leading)
    }
}

/// The title and summary at the top of a list's screen.
private struct CollectionHeader: View {
    let collection: ServerCollection
    let server: ServerConfig

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            // The Mac's title row has it.
            if !Platform.isMac {
                Text(collection.title)
                    .font(AppFont.ui(.title3, weight: .bold))
                    .fullTextWraps(2)
                    .accessibilityIdentifier("collection.title")
            }
            Text([collection.kind.singularTitle, server.name, collection.caption]
                .compactMap { $0 }.joined(separator: " · "))
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .fullTextWraps(1)
            if let summary = collection.summary.map(SeriesDetailView.plainText), !summary.isEmpty {
                // Callout, as ExpandableText's default `uiFont` (its text view).
                ExpandableText(text: summary, collapsedLines: 3, identifier: "collection.summary", uiColor: .supportingLabel)
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: Size.readableText, alignment: .leading)
            }
        }
        .fullTextMenu(collection.title, [collection.kind.singularTitle, server.name, collection.caption].compactMap { $0 }.joined(separator: " · "))
    }
}

/// The series in a collection or smart filter, a page at a time.
struct CollectionSeriesView: View {
    @Environment(AppModel.self) private var model
    let server: ServerConfig
    let collection: ServerCollection

    @State private var pager = LibraryPager<SeriesSummary>()

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Space.m) {
                CollectionHeader(collection: collection, server: server)
                if pager.isEmpty {
                    BrowseMessage(title: "Nothing here",
                                  message: collection.kind == .smartFilter
                                      ? "No series match this filter."
                                      : "This collection has no series you can see.",
                                  systemImage: "tray")
                        .emptyStateFocus()
                } else {
                    // As many as the server says, also in the line under them.
                    let total = pager.hasMore ? collection.itemCount.map { max($0, pager.items.count) } : nil
                    SeriesGrid(series: pager.items, total: total, hasMore: total == nil && pager.hasMore) { index in
                        if pager.shouldLoadMore(afterShowing: index) { Task { await loadMore() } }
                    }
                    #if targetEnvironment(macCatalyst)
                    // In the server's order: no column sorts.
                    .environment(\.macTable, MacTablePlace(id: "\(server.id.uuidString)|\(collection.kind)", sorted: nil, ascending: true, sortable: []) { _ in })
                    #endif
                }
                if let error = pager.errorMessage {
                    BrowseMessage(title: "Couldn't load the series", message: error, systemImage: "exclamationmark.triangle") {
                        pager.retry()
                        Task { await loadMore() }
                    }
                } else if pager.isLoading {
                    ProgressView().frame(maxWidth: .infinity).padding(Space.l)
                }
            }
            .padding(.bottom, Space.xl)
        }
        .readableButtons()
        .screenMargins()
        #if targetEnvironment(macCatalyst)
        .macLoadsRest(of: $pager, loadMore: loadMore)
        #endif
        .task(id: model.contentKey(for: server)) {
            pager.reset()
            await loadMore()
        }
    }

    private func loadMore() async {
        guard let ticket = pager.beginLoad() else { return }
        do {
            let page = try await model.client(for: server).series(in: collection, page: ticket.page,
                                                                  pageSize: pager.pageSize)
            pager.finish(ticket, page)
        } catch {
            pager.fail(ticket, error)
        }
    }
}

/// A reading list's chapters in list order. Continue opens the first one
/// not finished; each row opens its chapter, and its "…" goes to the series.
struct ReadingListView: View {
    @Environment(AppModel.self) private var model
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    let server: ServerConfig
    let list: ServerCollection

    #if targetEnvironment(macCatalyst)
    @Environment(\.openSeries) private var openSeries
    @State private var picks = MacSelection<ReadingListEntry.ID>()
    #endif

    @State private var entries: [ReadingListEntry] = []
    @State private var loaded = false
    @State private var errorMessage: String?
    @State private var reader: ReaderRoute?
    @State private var opening: String?
    @State private var openError: String?
    /// The error is a mark's, not an open one's.
    @State private var marking = false
    @FocusState private var focus: String?

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Space.l) {
                CollectionHeader(collection: list, server: server)
                if let errorMessage {
                    BrowseMessage(title: "Couldn't load this list", message: errorMessage,
                                  systemImage: "exclamationmark.triangle") { Task { await load() } }
                } else if !loaded {
                    ProgressView().frame(maxWidth: .infinity).padding(Space.xxl)
                } else if entries.isEmpty {
                    BrowseMessage(title: "This list is empty",
                                  message: "It has no chapters from the libraries you can see.", systemImage: "list.number")
                        .emptyStateFocus()
                } else {
                    if let resume = ReadingListEntry.resumeEntry(in: entries) {
                        ActionRow {
                            Button {
                                open(resume)
                            } label: {
                                Label(ReadingListEntry.resumeLabel(in: entries), panelImage: "play.fill")
                                    .actionButtonSizing()
                            }
                            .focused($focus, equals: "resume")
                            .accessibilityIdentifier("readingList.continue")
                        }
                    }
                    RowCard(tvSpacing: Space.s, separatorLeading: Size.icon + Space.m, separates: !Platform.isMac) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            row(entry, position: index + 1)
                                #if targetEnvironment(macCatalyst)
                                // Not through a picked row's light.
                                .overlay(alignment: .bottom) {
                                    if index < entries.count - 1, !picks.isSelected(entry.id) { Divider().padding(.leading, Size.icon + Space.m) }
                                }
                                .macPicked(entry.id, picks)
                                #endif
                        }
                    }
                    .tvFocusSection()
                    #if targetEnvironment(macCatalyst)
                    .modifier(MacKeyPicks(selection: picks, items: entries.map { ($0.id, $0.title) }) { id in
                        if let entry = entries.first(where: { $0.id == id }) { open(entry) }
                    })
                    #endif
                }
            }
            .padding(.bottom, Space.xl)
            // A scroll view hears no clicks left of its content, where the rows light up.
            .padding(.leading, Platform.isMac ? Space.s : 0)
        }
        .readableButtons()
        .screenMargins()
        .padding(.leading, Platform.isMac ? -Space.s : 0) // margin-ok: the room inside, taken back
        .defaultFocus($focus, "resume")
        .task(id: model.contentKey(for: server)) { await load() }
        .readerCover(item: $reader, onDismiss: { Task { await load() } }) { route in
            ChapterReader(route: route)
        }
        .alert(marking ? "Couldn't mark the chapter" : "Couldn't open the chapter", isPresented: Binding(get: { openError != nil }, set: { if !$0 { openError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(openError ?? "")
        }
    }

    private func row(_ entry: ReadingListEntry, position: Int) -> some View {
        HStack(spacing: Space.m) {
            Button {
                open(entry)
            } label: {
                HStack(spacing: Space.m) {
                    Text("\(position)")
                        .font(AppFont.numbers(.callout))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: Size.icon, alignment: .trailing)
                    if Platform.isMac {
                        ReadMark(state: entry.isRead ? .read : entry.pagesRead > 0 ? .inProgress(page: entry.pagesRead, pageCount: entry.pageCount) : .unread)
                    }
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(entry.title).fullTextOnFocus(1)
                            .foregroundStyle(Platform.isMac && entry.isRead ? .secondary : .primary)
                        Text(entry.seriesTitle)
                            .font(TextStyle.detail)
                            .foregroundStyle(.secondary)
                            .fullTextOnFocus(1)
                        if let progress = entry.progress, !Platform.isMac {
                            TitleProgressBar(fraction: progress)
                                .frame(maxWidth: 300)
                                .padding(.top, Space.xxs)
                        }
                    }
                    Spacer(minLength: Space.m)
                    if opening == entry.id {
                        ProgressView()
                    } else if entry.isRead, !Platform.isMac {
                        Image(panelName: "checkmark.circle.fill")
                            .foregroundStyle(AppColor.successText)
                            .accessibilityHidden(true)
                    }
                }
                #if os(iOS)
                .padding(.vertical, RowCardMetrics.verticalInset)
                #endif
                #if targetEnvironment(macCatalyst)
                .frame(minHeight: Size.minTarget)
                // To the edge of the row's light, as "…" on its side.
                .padding(.leading, MacTableMetrics.plate)
                .contentShape(Rectangle())
                #endif
            }
            #if targetEnvironment(macCatalyst)
            .buttonStyle(PressDimButtonStyle(fills: false)) // the whole row has it
            .padding(.leading, -MacTableMetrics.plate)
            #else
            .listRowButtonStyle()
            #endif
            .accessibilityElement(children: .combine)
            .accessibilityValue(entry.isRead ? "read" : entry.progress.map { "\(Int(($0 * 100).rounded())) percent read" } ?? "unread")
            .accessibilityIdentifier("readingList.entry.\(entry.itemID)")
            // Apple TV: Play/Pause opens the chapter too, like Select.
            .onPlayButton { open(entry) }
            #if targetEnvironment(macCatalyst)
            .help("\(entry.title), \(entry.seriesTitle)")
            #else
            .fullTextMenu(entry.title, entry.seriesTitle)
            #endif
            seriesLink(entry) {
                Image(panelName: "ellipsis")
                    #if os(iOS)
                    // The whole trailing end of the row, full height, not
                    // just the glyph (John, 2026-11-29: "…" too hard to hit).
                    // The glyph keeps the row inset; the target goes on
                    // through the card's padding to its edge, like a
                    // chapter row's "…".
                    .padding(.trailing, RowCardMetrics.inset)
                    .frame(width: RowCardMetrics.trailingTarget(sizeClass), alignment: .trailing)
                    .frame(maxHeight: .infinity)
                    #if targetEnvironment(macCatalyst)
                    .padding(.trailing, MacTableMetrics.plate)
                    #endif
                    .contentShape(Rectangle())
                    #endif
                    .accessibilityLabel(Platform.isMac ? "More" : "Go to \(entry.seriesTitle)")
            }
            #if os(iOS)
            .padding(.trailing, -RowCardMetrics.inset)
            #if targetEnvironment(macCatalyst)
            .padding(.trailing, -MacTableMetrics.plate)
            #endif
            #endif
            .accessibilityIdentifier("readingList.series.\(entry.itemID)")
            .onPlayButton { open(entry) }
        }
        #if os(iOS)
        // Lets the "…" target take the row's height. The row fills its card
        // (like a chapter row): a capped row left the "…" in the middle of
        // a wide iPad card, short of its edge.
        .fixedSize(horizontal: false, vertical: true)
        #if targetEnvironment(macCatalyst)
        .frame(minHeight: Size.minTarget)
        .macPlateHover()
        // The light reaches the rows above and below, a click doesn't.
        .padding(.horizontal, MacTableMetrics.plate)
        .contentShape(Rectangle())
        .seriesMenu(entry.seriesSummary, title: [entry.title, entry.seriesTitle]) { ownItems(entry) }
        .padding(.horizontal, -MacTableMetrics.plate)
        #endif
        #else
        .frame(maxWidth: Size.formColumn + Size.heroColumn)
        #endif
    }

    private func seriesLink<Content: View>(_ entry: ReadingListEntry, @ViewBuilder label: () -> Content) -> some View {
        #if targetEnvironment(macCatalyst)
        // The row's own menu.
        label()
            .seriesMenu(entry.seriesSummary, title: [entry.title, entry.seriesTitle], isButton: true) { ownItems(entry) }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
        #else
        // A destination link: this screen was pushed with one, and a
        // value link here doesn't reach the stack's SeriesSummary route.
        NavigationLink { SeriesDetailView(series: entry.seriesSummary) } label: { label() }
        #endif
    }

    #if targetEnvironment(macCatalyst)
    @ViewBuilder private func ownItems(_ entry: ReadingListEntry) -> some View {
        Button { open(entry) } label: { Label("Read", panelImage: "book") }
        Button { openSeries?(entry.seriesSummary) } label: {
            Label("Go to Series", panelImage: "books.vertical")
        }
        // The list shows the server's marks: not one that stays on this Mac.
        if model.syncsProgress(to: entry.seriesRef.serverID) {
            Button { mark(entry, read: !entry.isRead) } label: {
                Label("Mark Chapter as \(entry.isRead ? "Unread" : "Read")", panelImage: entry.isRead ? "circle" : "checkmark.circle")
            }
        }
        Divider()
    }

    private func mark(_ entry: ReadingListEntry, read: Bool) {
        let ref = entry.seriesRef, library = entry.seriesSummary.libraryID, profile = model.activeProfile.id
        marking = true
        Task {
            do {
                let detail = try await model.seriesDetail(ref)
                guard model.activeProfile.id == profile else { return }
                guard let chapter = detail.chapters.first(where: { $0.id == entry.chapterID }) else {
                    openError = "The chapter isn't in \(entry.seriesTitle) anymore."
                    return
                }
                let mark = model.readMark(read ? .read : .unread, [chapter], of: ref, libraryID: library)
                // Marked on this Mac first: Undo also when only the server refuses.
                defer { model.offerUndo("Marked 1 chapter \(read ? "read" : "unread")", of: [mark], then: load) }
                if read { try await model.markRead([chapter], in: ref, libraryID: library) } else { try await model.markUnread([chapter], in: ref) }
            } catch {
                openError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            await load()
        }
    }
    #endif

    /// Loads the chapter's series (for the reader's chapter list and
    /// progress) and opens the reader at the chapter.
    private func open(_ entry: ReadingListEntry) {
        guard opening == nil else { return }
        opening = entry.id
        marking = false
        Task {
            defer { opening = nil }
            do {
                let detail = try await model.seriesDetail(entry.seriesRef)
                guard let chapter = detail.chapters.first(where: { $0.id == entry.chapterID }) else {
                    openError = "The chapter isn't in \(entry.seriesTitle) anymore."
                    return
                }
                var series = entry.seriesSummary
                series.coverURL = detail.summary.coverURL
                series.title = detail.summary.title.isEmpty ? series.title : detail.summary.title
                reader = ReaderRoute(series: series, chapters: detail.chapters, start: chapter, tags: detail.genres + (detail.tags ?? []))
            } catch {
                openError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func load() async {
        do {
            let fetched = try await model.client(for: server).readingListEntries(list)
            guard !Task.isCancelled else { return }
            entries = fetched
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            if entries.isEmpty {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
        loaded = true
    }
}
