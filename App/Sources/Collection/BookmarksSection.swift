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
                                  : Platform.isMac ? "While reading, click the bookmark button at the top of the page."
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
        .readerCover(item: $reader) { ReaderHost(route: $0).buttonStyle(.automatic) }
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
        let detail = try await seriesDetail(target.series.ref)
        guard let chapter = detail.chapters.first(where: { $0.id == target.chapterID }) else {
            throw BookmarkTarget.ChapterGone()
        }
        var series = target.series
        series.libraryID = series.libraryID ?? detail.summary.libraryID
        // The reader doesn't wait for the bookmark sync.
        Task { await didLoadSeriesDetail(detail) }
        return ReaderRoute(series: series, chapters: detail.chapters, start: chapter, startPage: target.page,
                           startBookOffset: target.bookOffset, tags: detail.genres + (detail.tags ?? []))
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
            guard target.bookOffset == nil, !model.isBlurred(target.series) else { return }
            page = try await model.client(for: target.series.ref)?.pages(for: route.start)
                .first { $0.index == target.page }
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
