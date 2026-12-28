import SwiftUI
import MangaCore

/// Collection > Bookmarks: every bookmarked page and book highlight of the
/// active profile, grouped by series, the series with the newest one first.
/// A highlight opens the book on its words. Picking a
/// bookmark opens the reader on that page. On iPhone and iPad the note button
/// beside it adds or edits its note; on Apple TV notes are read-only and the
/// focused row shows the whole note. Holding select offers the note (iPhone
/// and iPad), Remove and Go to Series.
/// The search box filters by note, chapter, series and page. Lives inside `CollectionView`'s scroll view and navigation
/// stack, whose path Go to Series pushes onto.
struct BookmarksSection: View {
    @Environment(AppModel.self) private var model
    @Binding var path: NavigationPath
    /// Held open wide on an iPhone Duo: the row shown on the right half
    /// (`BookmarkPane`), and what a tap on a row does instead of opening it.
    var pickedID: String?
    var pick: ((String) -> Void)?
    @State private var reader: ReaderRoute?
    @State private var opening: String?
    @State private var errorMessage: String?
    @State private var query = ""
    @State private var noteTarget: BookmarkNoteTarget?

    var body: some View {
        Group {
            let all = model.visibleBookmarks
            let highlights = model.visibleBookHighlights
            let groups = BookmarkGroup.make(all.filter { $0.matches(query) },
                                            highlights: highlights.filter { $0.matches(query) })
            if all.isEmpty && highlights.isEmpty {
                BrowseMessage(title: "No bookmarks yet",
                              message: Platform.isTV
                                  ? "While reading, open the menu and choose Bookmark This Page. In the page reader you can also press up on the remote."
                                  : "While reading, tap the middle of the page and then the bookmark at the top.",
                              systemImage: "bookmark")
            } else {
                LazyVStack(alignment: .leading, spacing: platformValue(tv: 50, touch: Space.xl)) {
                    BookmarkSearchField(query: $query, identifier: "bookmarks.search")
                    if groups.isEmpty {
                        Text("No bookmarks match \u{201C}\(query)\u{201D}.")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("bookmarks.noMatch")
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("bookmarks.error")
                    }
                    ForEach(groups) { group in
                        section(group)
                    }
                }
                // On the screen margin line with the section tabs and the
                // Favorites posters; the first heading sits about where
                // Favorites' sort row does.
                .padding(.top, platformValue(tv: Space.l, touch: Space.l))
                .padding(.bottom, platformValue(tv: 30, touch: Space.l))
            }
        }
        // Again after a server is added or a login changes.
        .task(id: model.contentKey) { await model.syncAllBookmarks() }
        .readerCover(item: $reader) { ChapterReader(route: $0).buttonStyle(.automatic) }
        .bookmarkNoteEditor(item: $noteTarget)
    }

    private func section(_ group: BookmarkGroup) -> some View {
        VStack(alignment: .leading, spacing: platformValue(tv: 12, touch: Space.s)) {
            heading(group)
                .accessibilityIdentifier("bookmarks.series.\(group.series.ref.seriesID)")
            RowCard(tvSpacing: 12, separatorLeading: platformValue(tv: BookmarkRowMetrics.iconWidth + BookmarkRowMetrics.spacing,
                                                                   touch: 0)) {
                ForEach(group.bookmarks) { bookmark in
                    row(bookmark).pickedRow(bookmark.id == pickedID)
                }
                ForEach(group.highlights) { highlight in
                    highlightRow(highlight).pickedRow(highlight.id.uuidString == pickedID)
                }
            }
        }
        .tvFocusSection()
    }

    /// The series over its bookmarks. iPhone and iPad (the Look): a small
    /// cover, the title, and the server under it when there are several.
    @ViewBuilder
    private func heading(_ group: BookmarkGroup) -> some View {
        let server = model.servers.count > 1 ? model.state.server(group.series.ref.serverID)?.name : nil
        #if os(tvOS)
        HStack(spacing: 16) {
            Text(group.series.title).font(AppFont.ui(.headline))
            if let server { Text(server).font(AppFont.ui(.callout)).foregroundStyle(.secondary) }
        }
        #else
        HStack(spacing: Space.s) {
            PosterImage(url: group.series.coverURL, server: model.client(for: group.series.ref),
                        blurred: model.isBlurred(group.series))
                .frame(width: BookmarkRowMetrics.coverWidth, height: BookmarkRowMetrics.coverWidth * 1.5)
                .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(group.series.title).font(AppFont.ui(.headline)).rowLines()
                if let server { Text(server).font(AppFont.ui(.footnote)).foregroundStyle(.secondary) }
            }
        }
        .padding(.horizontal, Space.xxs)
        .accessibilityElement(children: .combine)
        #endif
    }

    private func row(_ bookmark: Bookmark) -> some View {
        HStack(spacing: platformValue(tv: Space.m, touch: Space.s)) {
            openButton(bookmark)
            if BookmarkNotes.canEdit { noteButton(bookmark) }
        }
    }

    /// Adds or edits the note; filled when there is one.
    private func noteButton(_ bookmark: Bookmark) -> some View {
        Button {
            noteTarget = BookmarkNoteTarget(bookmark: bookmark)
        } label: {
            Image(panelName: bookmark.note.isEmpty ? "square.and.pencil" : "note.text")
                .frame(minWidth: Size.minTarget, minHeight: Size.minTarget)
        }
        #if os(iOS)
        .buttonStyle(.borderless)
        #endif
        .accessibilityLabel(bookmark.note.isEmpty ? "Add Note" : "Edit Note")
        .accessibilityIdentifier("bookmark.note.\(bookmark.chapterID).\(bookmark.page)")
    }

    private func openButton(_ bookmark: Bookmark) -> some View {
        Button {
            pickOrOpen(BookmarkTarget(bookmark))
        } label: {
            #if os(tvOS)
            tvLabel(bookmark)
            #else
            touchLabel(bookmark)
            #endif
        }
        .listRowButtonStyle()
        .accessibilityIdentifier("bookmark.\(bookmark.chapterID).\(bookmark.page)")
        // Apple TV: Play/Pause opens the page too, like Select.
        .onPlayButton { pickOrOpen(BookmarkTarget(bookmark)) }
        .contextMenu {
            FullTextSection(bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle)
            if BookmarkNotes.canEdit {
                Button(bookmark.note.isEmpty ? "Add Note" : "Edit Note") {
                    noteTarget = BookmarkNoteTarget(bookmark: bookmark)
                }
            }
            Button("Go to Series") { path.append(bookmark.series) }
            Button("Remove Bookmark", role: .destructive) { model.removeBookmark(bookmark, undoable: true) }
        }
    }

    /// iPhone and iPad (the Look): "Ch. 2 · Page 8", the note under it.
    private func touchLabel(_ bookmark: Bookmark) -> some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("\(bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle) · \(bookmark.pageLabel)")
                    .fullTextOnFocus(1)
                BookmarkNoteLine(note: bookmark.note)
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            if opening == bookmark.id { ProgressView() }
        }
        .frame(maxWidth: .infinity, minHeight: Size.minTarget)
        .padding(.vertical, bookmark.note.isEmpty ? 0 : Space.xs)
    }

    #if os(tvOS)
    /// Apple TV: the red bookmark, the chapter and note, then page and date.
    private func tvLabel(_ bookmark: Bookmark) -> some View {
        HStack(spacing: BookmarkRowMetrics.spacing) {
            Image(panelName: "bookmark.fill").foregroundStyle(.red)
                // Leading, so the icon starts on the series heading's line.
                .frame(width: BookmarkRowMetrics.iconWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle).fullTextOnFocus(1)
                BookmarkNoteLine(note: bookmark.note)
            }
            .layoutPriority(1)
            Spacer(minLength: BookmarkRowMetrics.spacing)
            if opening == bookmark.id { ProgressView() }
            Text(bookmark.pageLabel).font(AppFont.ui(.callout)).foregroundStyle(.secondary).fixedSize()
            Text(bookmark.createdAt, format: .dateTime.year().month(.abbreviated).day())
                .font(AppFont.ui(.callout))
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .frame(maxWidth: .infinity)
    }
    #endif

    /// A highlight: its colour, the words, then the chapter and its note.
    /// The note is edited in the book, where the words are.
    private func highlightRow(_ highlight: BookHighlight) -> some View {
        let chapter = highlight.chapterTitle.isEmpty ? "Chapter" : highlight.chapterTitle
        return Button {
            pickOrOpen(BookmarkTarget(highlight))
        } label: {
            HStack(spacing: BookmarkRowMetrics.spacing) {
                Circle().fill(highlight.color.swatch)
                    .frame(width: platformValue(tv: 24, touch: 14), height: platformValue(tv: 24, touch: 14))
                    .frame(width: BookmarkRowMetrics.iconWidth, alignment: .leading)
                    .accessibilityLabel("\(highlight.color.title) highlight")
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("\u{201C}\(highlight.text)\u{201D}")
                        .rowLines(2)
                    Text(chapter).font(AppFont.ui(.callout)).foregroundStyle(.secondary)
                        .rowLines()
                    BookmarkNoteLine(note: highlight.note)
                }
                .layoutPriority(1)
                Spacer(minLength: BookmarkRowMetrics.spacing)
                if opening == highlight.id.uuidString { ProgressView() }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, platformValue(tv: 0, touch: Space.xs))
        }
        .listRowButtonStyle()
        .accessibilityIdentifier("highlight.\(highlight.id)")
        .onPlayButton { pickOrOpen(BookmarkTarget(highlight)) }
        .contextMenu {
            FullTextSection(highlight.text)
            Button("Go to Series") { path.append(highlight.series) }
            Button("Remove Highlight", role: .destructive) { model.removeBookHighlight(highlight) }
        }
    }

    private func pickOrOpen(_ target: BookmarkTarget) {
        if let pick { pick(target.id) } else { Task { await open(target) } }
    }

    private func open(_ target: BookmarkTarget) async {
        guard opening == nil else { return }
        opening = target.id
        defer { opening = nil }
        do {
            reader = try await model.readerRoute(for: target)
            errorMessage = nil
        } catch {
            errorMessage = target.message(for: error)
        }
    }
}

#if targetEnvironment(macCatalyst)
/// Bookmarks and highlights as a table on the Mac, each a row. By Series is
/// what the headings are on iPhone and iPad.
struct MacBookmarks: View {
    @Environment(AppModel.self) private var model
    @Binding var path: NavigationPath
    let query: String
    @State private var reader: ReaderRoute?
    @State private var errorMessage: String?
    @State private var noteTarget: BookmarkNoteTarget?
    /// A second double-click while the first one loads would start the reader over.
    @State private var isOpening = false

    private struct Line: Identifiable {
        let target: BookmarkTarget
        let added: Date
        /// Among the series' own.
        let place: (Double, Int, Int)
        /// Nil: a bookmark.
        var highlight: BookHighlight?
        var id: String { target.id }
        /// What Note shows: the highlighted words, or the note.
        var note: String { highlight.map { "\u{201C}\($0.text)\u{201D}" } ?? (target.note.isEmpty ? target.words : target.note) }
    }

    var body: some View {
        Group { page }
            // Again after a server is added or a login changes.
            .task(id: model.contentKey) { await model.syncAllBookmarks() }
            .readerCover(item: $reader) { ChapterReader(route: $0) }
            .bookmarkNoteEditor(item: $noteTarget)
    }

    @ViewBuilder private var page: some View {
        let bookmarks = model.visibleBookmarks, highlights = model.visibleBookHighlights
        if bookmarks.isEmpty && highlights.isEmpty {
            MacEmptyPage(title: "No bookmarks yet",
                         message: "While reading, press Command-D or click the bookmark button at the top of the page.", image: "bookmark")
        } else {
            let place = MacTables.shared.place("bookmarks", first: .added, sortable: [.series, .chapter, .page, .note, .added])
            let found = (bookmarks.filter { $0.matches(query) }.map {
                Line(target: BookmarkTarget($0), added: $0.createdAt, place: ($0.chapterNumber ?? .infinity, $0.page, $0.bookOffset ?? 0))
            } + highlights.filter { $0.matches(query) }.map {
                Line(target: BookmarkTarget($0), added: $0.createdAt, place: (.infinity, $0.section, $0.start), highlight: $0)
            })
            .sorted { $0.added > $1.added }
            .sorted(by: place) { a, b in
                switch place.sorted {
                case .chapter: a.target.chapterTitle.localizedStandardCompare(b.target.chapterTitle)
                case .page: a.target.page.compared(to: b.target.page)
                case .note: a.note.localizedStandardCompare(b.note)
                case .added: a.added.compare(b.added)
                default: a.target.series.ref != b.target.series.ref
                    ? a.target.series.title.localizedStandardCompare(b.target.series.title)
                    : a.place < b.place ? .orderedAscending : a.place == b.place ? .orderedSame : .orderedDescending
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let errorMessage { Text(errorMessage).foregroundStyle(.secondary).accessibilityIdentifier("bookmarks.error") }
                    MacTable(columns: [.series, .chapter, .page, .note, .added], place: place, lines: TableLine.make(found)) { line, columns in
                        MacSeriesRow(series: line.target.series, item: line.id, page: line.highlight == nil ? line.target : nil, columns: columns,
                                     spoken: columns.compactMap { text($0.column, line) }.filter { !$0.isEmpty },
                                     identifier: "bookmark.\(line.target.chapterID).\(line.target.page)") { column in
                            if column == .note, let highlight = line.highlight {
                                HStack(spacing: Space.s) {
                                    Circle().fill(highlight.color.swatch).frame(width: 10, height: 10)
                                    Text(line.note)
                                }
                                .help([line.note, highlight.note].filter { !$0.isEmpty }.joined(separator: "\n"))
                            } else {
                                Text(text(column, line) ?? "").help(text(column, line) ?? "")
                            }
                        } extras: {
                            Button(line.target.pageLabel.map { "Open \($0)" } ?? "Open in the Book") { open(line.target) }
                            if let bookmark = model.bookmark(id: line.id) {
                                Button(bookmark.note.isEmpty ? "Add Note…" : "Edit Note…") { noteTarget = BookmarkNoteTarget(bookmark: bookmark) }
                            }
                            Button("Go to Series") { path.append(line.target.series) }
                            Button(line.highlight == nil ? "Remove Bookmark" : "Remove Highlight", role: .destructive) { remove([line.id]) }
                        }
                    }
                    .macBlock(found.map(\.target.series), items: found.map(\.id), isTable: true)
                    .environment(\.macRows, MacRows(noun: ("bookmark", "bookmarks"),
                                                    open: { _, item in if let line = found.first(where: { $0.id == item }) { open(line.target) } },
                                                    remove: .init(title: { $0 == 1 ? "Remove Bookmark" : "Remove \($0) Bookmarks" },
                                                                  run: { _, items in remove(items) }),
                                                    aside: { [model] item in model.bookmark(id: item).map { AnyView(MacBookmarkNote(bookmark: $0).id(item)) } }))
                    if found.isEmpty { MacNoMatch(place: "Bookmarks") }
                }
            }
        }
    }

    private func text(_ column: MacColumn, _ line: Line) -> String? {
        switch column {
        case .chapter: line.target.chapterTitle
        case .page: line.target.bookOffset == nil ? (line.target.page + 1).formatted() : ""
        case .note: line.note
        case .added: TableDay.text(line.added)
        default: nil
        }
    }

    private func open(_ target: BookmarkTarget) {
        guard !isOpening else { return }
        isOpening = true
        Task {
            defer { isOpening = false }
            do {
                reader = try await model.readerRoute(for: target)
                errorMessage = nil
            } catch { errorMessage = target.message(for: error) }
        }
    }

    /// As they are now, for Undo: the page keeps this closure while a note changes.
    private func remove(_ ids: [String]) {
        let bookmarks = model.visibleBookmarks.filter { ids.contains($0.id) }
        let highlights = model.visibleBookHighlights.filter { ids.contains($0.id.uuidString) }
        model.undoCenter.asOne(ids.count > 1 ? "Removed \(ids.count) bookmarks" : bookmarks.isEmpty ? "Removed the highlight" : "Removed the bookmark",
                               as: ids.count > 1 ? "Remove Bookmarks" : bookmarks.isEmpty ? "Remove Highlight" : "Remove Bookmark") {
            for bookmark in bookmarks { model.removeBookmark(bookmark, undoable: true) }
            for highlight in highlights { model.removeBookHighlight(highlight) }
        }
    }
}

/// The note of the bookmark selected, over its series' details.
private struct MacBookmarkNote: View {
    @Environment(AppModel.self) private var model
    let bookmark: Bookmark
    @State private var text = ""
    /// What the field was filled with or wrote last: only a change made here
    /// is written, not over a note that came from another device meanwhile.
    @State private var written = ""
    @State private var profile: UUID?
    /// In `AppModel.openNotes`: saved before another profile takes over.
    @State private var openID = UUID()
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text([bookmark.chapterTitle, bookmark.bookOffset == nil ? bookmark.pageLabel : ""].filter { !$0.isEmpty }.joined(separator: ", "))
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .lineLimit(1) // full-text: the row's tooltip
            TextField("Add a note", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(SettingsFieldFont.text)
                .characterLimit(.bookmarkNote, text: $text)
                .lineLimit(1...6) // full-text: scrolls
                .focused($isFocused)
                .padding(Space.s)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: Radius.small))
                .accessibilityIdentifier("bookmarkNote.field")
        }
        .padding(SeriesPanelMetrics.edge)
        .overlay(alignment: .bottom) { Divider() }
        .onAppear {
            text = bookmark.note
            written = text
            profile = model.activeProfile.id
            model.openNotes[openID] = { save() }
        }
        .onChange(of: bookmark.note) { _, now in if text == written { (text, written) = (now, now) } }
        // As it's typed, after a short pause, and when it's left.
        .task(id: text) {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { save() }
        }
        .onChange(of: isFocused) { _, now in if !now { save() } }
        .onDisappear {
            save()
            model.openNotes[openID] = nil
        }
    }

    private func save() {
        guard text != written, model.activeProfile.id == profile, model.bookmark(id: bookmark.id) != nil else { return }
        model.setBookmarkNote(text, for: bookmark)
        written = text
    }
}

/// Finds the bookmarked pages' pictures, one after another, for rows that stay
/// on screen: a download, what the reader kept, else the way the reader asks
/// for that page. Kept, small, while the app runs.
@MainActor
final class MacPagePictures {
    static let shared = MacPagePictures()
    /// Nil: there's none to show.
    private var found: [String: UIImage?] = [:]
    private var pages: [DownloadKey: [PageDescriptor]] = [:]
    private var chapters: [SeriesRef: [Chapter]] = [:]
    private var filter = ""
    /// One line a server: one that's off holds up only its own.
    private var last: [UUID: Task<Void, Never>] = [:]

    func picture(_ target: BookmarkTarget, _ model: AppModel) async -> UIImage? {
        // Another lock or level: nothing kept from before it.
        if filter != model.contentFilterKey { (filter, found, pages, chapters) = (model.contentFilterKey, [:], [:], [:]) }
        if let known = found[target.id] { return known }
        let server = target.series.ref.serverID, before = last[server]
        let mine = Task {
            await before?.value
            guard !Task.isCancelled, found[target.id] == nil else { return }
            // After a failure the row asks again when it's next on screen.
            do { found[target.id] = .some(try await look(target, model)) } catch {}
        }
        last[server] = mine
        await withTaskCancellationHandler { await mine.value } onCancel: { mine.cancel() }
        return found[target.id] ?? nil
    }

    /// For Quick Look, not kept. Nil also where asking for it would leave a trace.
    func page(_ chapter: Chapter, at page: Int, of series: SeriesSummary, size: CGSize, _ model: AppModel) async -> UIImage? {
        try? await look(BookmarkTarget(series: series, chapter: chapter, page: page), model, chapter: chapter, size: size)
    }

    private func look(_ target: BookmarkTarget, _ model: AppModel, chapter known: Chapter? = nil,
                      size: CGSize = CGSize(width: MacTableMetrics.cover.width * 2, height: MacTableMetrics.cover.height * 2)) async throws -> UIImage? {
        let ref = target.series.ref, key = DownloadKey(serverID: ref.serverID, seriesID: ref.seriesID, chapterID: target.chapterID)
        guard let client = model.client(for: ref), let kind = model.state.server(ref.serverID)?.kind else { return nil }
        guard !model.isBlurred(model.downloadedSummary(ref, title: target.series.title)) else { throw BookmarkTarget.ChapterGone() }
        var chapterPages = model.downloads?.localPages(key) ?? pages[key]
        if chapterPages == nil {
            // Asked again next time: that costs nothing, and it may be downloaded by then.
            guard kind.givesSinglePages() else { throw BookmarkTarget.ChapterGone() }
            // Not the model's: that one sends waiting progress and starts downloads.
            func find() -> Chapter? { known ?? chapters[ref]?.first { $0.id == target.chapterID } }
            // Suwayomi's each time: what it has downloaded changes.
            if find() == nil || kind == .suwayomi && known == nil {
                let detail = try await client.seriesDetail(ref.seriesID)
                guard !detail.summary.filterLevel.blursCover else { throw BookmarkTarget.ChapterGone() }
                chapters[ref] = detail.chapters
            }
            guard let chapter = find(), kind.givesSinglePages(of: chapter) else { throw BookmarkTarget.ChapterGone() }
            if kind == .suwayomi {
                chapterPages = try await client.page(target.page, of: chapter).map { [$0] }
            } else {
                chapterPages = try await client.pages(for: chapter)
                pages[key] = chapterPages
            }
        }
        guard let url = chapterPages?.first(where: { $0.index == target.page })?.url else { return nil }
        return UIImage(cgImage: try await ImagePipeline.shared.load(url, server: client, targetSize: size, scaling: known == nil ? .fill : .fit).cgImage)
    }
}

/// The bookmarked page over the series' cover, once it's there. A series drawn
/// blurred keeps its blurred cover.
struct MacPagePicture: View {
    @Environment(AppModel.self) private var model
    let target: BookmarkTarget
    @State private var picture: UIImage?

    var body: some View {
        ZStack {
            if let picture, !model.isBlurred(target.series) { Image(uiImage: picture).resizable().scaledToFill() }
        }
        .frame(width: MacTableMetrics.cover.width, height: MacTableMetrics.cover.height)
        .clipped()
        .task(id: target.id) {
            guard target.bookOffset == nil, !model.isBlurred(target.series), !model.asksPIN(toOpen: target.series) else { return }
            // Not for rows only scrolled past.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            picture = await MacPagePictures.shared.picture(target, model)
        }
    }
}
#endif

/// A bookmark or a book highlight as the reader opens it.
struct BookmarkTarget: Identifiable {
    let id: String
    let series: SeriesSummary
    let chapterID: String
    let chapterTitle: String
    /// The page, or a book's section.
    let page: Int
    /// In a book, the first character.
    let bookOffset: Int?
    /// "Page 8"; nil in a book.
    let pageLabel: String?
    /// In a book, the highlighted words or the first ones on the page.
    let words: String
    let note: String

    init(_ bookmark: Bookmark) {
        id = bookmark.id
        series = bookmark.series
        chapterID = bookmark.chapterID
        chapterTitle = bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle
        page = bookmark.page
        bookOffset = bookmark.bookOffset
        pageLabel = bookmark.bookOffset == nil ? bookmark.pageLabel : nil
        words = bookmark.excerpt
        note = bookmark.note
    }

    /// Where a chapter was left.
    init(series: SeriesSummary, chapter: Chapter, page: Int) {
        id = "\(series.ref.seriesID)|\(chapter.id)|\(page)"
        self.series = series
        chapterID = chapter.id
        chapterTitle = chapter.title
        self.page = page
        bookOffset = nil
        pageLabel = nil
        words = ""
        note = ""
    }

    init(_ highlight: BookHighlight) {
        id = highlight.id.uuidString
        series = highlight.series
        chapterID = highlight.chapterID
        chapterTitle = highlight.chapterTitle.isEmpty ? "Chapter" : highlight.chapterTitle
        page = highlight.section
        bookOffset = max(0, highlight.start)
        pageLabel = nil
        words = highlight.text
        note = highlight.note
    }

    struct ChapterGone: Error {}

    func message(for error: Error) -> String {
        if error is ChapterGone { return "\(chapterTitle == "Chapter" ? "That chapter" : chapterTitle) is no longer on the server." }
        return "Couldn't open \(series.title): \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
    }
}

extension AppModel {
    /// Loads the series' chapters for the reader to open on the bookmarked
    /// page (in a book, on the character `bookOffset` of section `page`).
    func readerRoute(for target: BookmarkTarget) async throws -> ReaderRoute {
        try await readerRoute(target.series, chapterID: target.chapterID, page: target.page, bookOffset: target.bookOffset)
    }

    /// `page`: nil opens where the chapter was left.
    func readerRoute(_ series: SeriesSummary, chapterID: String, page: Int? = nil, bookOffset: Int? = nil) async throws -> ReaderRoute {
        let detail = try await seriesDetail(series.ref)
        guard let chapter = detail.chapters.first(where: { $0.id == chapterID }) else {
            throw BookmarkTarget.ChapterGone()
        }
        var series = series
        series.libraryID = series.libraryID ?? detail.summary.libraryID
        // The reader doesn't wait for the bookmark sync.
        Task { await didLoadSeriesDetail(detail) }
        return ReaderRoute(series: series, chapters: detail.chapters, start: chapter, startPage: page,
                           startBookOffset: bookOffset, tags: detail.genres + (detail.tags ?? []))
    }
}

#if os(iOS)
/// The right half of Collection > Bookmarks on an iPhone Duo held open wide:
/// the picked bookmark's page, or its words in a book, and the way to open
/// it. A series drawn blurred shows no page.
struct BookmarkPane: View {
    @Environment(AppModel.self) private var model
    let target: BookmarkTarget
    /// Shown by `CollectionView`: this half goes away as the phone turns or
    /// folds, and the reader must stay.
    @Binding var reader: ReaderRoute?
    @State private var route: ReaderRoute?
    @State private var page: PageDescriptor?
    @State private var pageRatio: CGFloat = 2 / 3
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(target.series.title)
                    .font(AppFont.ui(.headline))
                    .fullTextWraps(2)
                    .fullTextMenu(target.series.title)
                    .accessibilityAddTraits(.isHeader)
                Text([target.chapterTitle, target.pageLabel].compactMap(\.self).joined(separator: " · "))
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
                    .fullTextWraps(2)
                BookmarkNoteLine(note: target.note)
            }
            if !target.words.isEmpty {
                Text("\u{201C}\(target.words)\u{201D}")
                    .fullTextWraps(8)
                    .fullTextMenu(target.words)
            }
            if let page {
                RemoteImage(url: page.url, server: model.client(for: target.series.ref)) { size in
                    if size.height > 0 { pageRatio = size.width / size.height }
                }
                .aspectRatio(pageRatio, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                .accessibilityLabel(target.pageLabel ?? "")
                .accessibilityIdentifier("bookmarkPane.page")
            }
            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("bookmarkPane.error")
                Button {
                    self.errorMessage = nil
                    Task { await load() }
                } label: {
                    Text("Try Again").frame(minHeight: Size.minTarget).contentShape(Rectangle())
                }
            } else {
                Button { reader = route } label: {
                    ActionCapsule(title: target.pageLabel.map { "Open \($0)" } ?? "Open")
                        // The capsule is 32 pt; the button reaches 44.
                        .padding(.vertical, (Size.minTarget - ContinueCardMetrics.actionHeight) / 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressDimButtonStyle())
                .disabled(route == nil)
                .accessibilityIdentifier("bookmarkPane.open")
            }
        }
        .padding(.vertical, Space.l)
        // From 0, so a wide Open button at the largest text sizes doesn't take
        // width from the other half.
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { await load() }
    }

    private func load() async {
        do {
            let route = try await model.readerRoute(for: target)
            self.route = route
            guard target.bookOffset == nil, !model.isBlurred(route.series) else { return }
            page = try await model.client(for: target.series.ref)?.page(target.page, of: route.start)
        } catch {
            // Without its picture the page still opens.
            if route == nil { errorMessage = target.message(for: error) }
        }
    }
}
#endif

/// One series' bookmarks and book highlights for Collection > Bookmarks.
struct BookmarkGroup: Identifiable {
    let series: SeriesSummary
    let bookmarks: [Bookmark]
    var highlights: [BookHighlight] = []
    var id: SeriesRef { series.ref }

    /// Groups newest-first bookmarks and highlights by series, the series
    /// with the newest one first, each series' bookmarks by chapter and page
    /// and its highlights by place in the book.
    static func make(_ bookmarks: [Bookmark], highlights: [BookHighlight] = []) -> [BookmarkGroup] {
        let newest = (bookmarks.map { ($0.series, $0.createdAt) } + highlights.map { ($0.series, $0.createdAt) })
            .sorted { $0.1 > $1.1 }
        var seen = Set<SeriesRef>()
        let bySeries = Dictionary(grouping: bookmarks, by: \.series.ref)
        let marksBySeries = Dictionary(grouping: highlights, by: \.series.ref)
        return newest.compactMap { series, _ in
            guard seen.insert(series.ref).inserted else { return nil }
            let sorted = (bySeries[series.ref] ?? []).sorted {
                ($0.chapterNumber ?? .infinity, $0.page) < ($1.chapterNumber ?? .infinity, $1.page)
            }
            let marks = (marksBySeries[series.ref] ?? []).sorted {
                $0.chapterID != $1.chapterID
                    ? $0.chapterTitle.localizedStandardCompare($1.chapterTitle) == .orderedAscending
                    : ($0.section, $0.start) < ($1.section, $1.start)
            }
            return BookmarkGroup(series: series, bookmarks: sorted, highlights: marks)
        }
    }
}

extension BookHighlightColor {
    /// The colour as SwiftUI draws it (swatches, list dots).
    var swatch: Color {
        let (r, g, b) = rgb
        return Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) // color-ok: highlight colours (BookHighlightColor)
    }
}

/// A bookmark row: the red bookmark, the chapter, then page and date.
enum BookmarkRowMetrics {
    static let iconWidth: CGFloat = platformValue(tv: 40, touch: 24)
    static let spacing: CGFloat = platformValue(tv: Space.m, touch: Space.m)
    /// The series heading's cover (iPhone and iPad).
    static let coverWidth: CGFloat = 30
}
