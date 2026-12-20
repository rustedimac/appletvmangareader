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
        .fullScreenCover(item: $reader) { ReaderHost(route: $0) }
        .bookmarkNoteEditor(item: $noteTarget)
    }

    private func section(_ group: BookmarkGroup) -> some View {
        VStack(alignment: .leading, spacing: platformValue(tv: 12, touch: Space.s)) {
            heading(group)
                .accessibilityIdentifier("bookmarks.series.\(group.series.ref.seriesID)")
            RowCard(tvSpacing: 12, separatorLeading: platformValue(tv: BookmarkRowMetrics.iconWidth + BookmarkRowMetrics.spacing,
                                                                   touch: 0)) {
                ForEach(group.bookmarks) { bookmark in
                    row(bookmark)
                }
                ForEach(group.highlights) { highlight in
                    highlightRow(highlight)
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
                .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(group.series.title).font(AppFont.ui(.headline)).lineLimit(1) // full-text: series page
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
            Task { await open(bookmark) }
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
        .onPlayButton { Task { await open(bookmark) } }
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
            Task { await open(highlight) }
        } label: {
            HStack(spacing: BookmarkRowMetrics.spacing) {
                Circle().fill(highlight.color.swatch)
                    .frame(width: platformValue(tv: 24, touch: 14), height: platformValue(tv: 24, touch: 14))
                    .frame(width: BookmarkRowMetrics.iconWidth, alignment: .leading)
                    .accessibilityLabel("\(highlight.color.title) highlight")
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("\u{201C}\(highlight.text)\u{201D}")
                        .lineLimit(2) // full-text: long-press menu
                    Text(chapter).font(AppFont.ui(.callout)).foregroundStyle(.secondary)
                        .lineLimit(1) // full-text: long-press menu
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
        .onPlayButton { Task { await open(highlight) } }
        .contextMenu {
            FullTextSection(highlight.text)
            #if os(iOS)
            Button("Copy") { UIPasteboard.general.string = highlight.text }
            #endif
            Button("Go to Series") { path.append(highlight.series) }
            Button("Remove Highlight", role: .destructive) { model.removeBookHighlight(highlight) }
        }
    }

    private func open(_ bookmark: Bookmark) async {
        await open(bookmark.series, chapterID: bookmark.chapterID, title: bookmark.chapterTitle, id: bookmark.id,
                   page: bookmark.page, offset: bookmark.bookOffset)
    }

    private func open(_ highlight: BookHighlight) async {
        await open(highlight.series, chapterID: highlight.chapterID, title: highlight.chapterTitle,
                   id: highlight.id.uuidString, page: highlight.section, offset: max(0, highlight.start))
    }

    /// Loads the series' chapters, then opens the reader on the page (in a
    /// book, on the character `offset` of section `page`).
    private func open(_ summary: SeriesSummary, chapterID: String, title: String, id: String,
                      page: Int, offset: Int?) async {
        guard opening == nil else { return }
        opening = id
        defer { opening = nil }
        do {
            let detail = try await model.seriesDetail(summary.ref)
            guard let chapter = detail.chapters.first(where: { $0.id == chapterID }) else {
                errorMessage = "\(title.isEmpty ? "That chapter" : title) is no longer on the server."
                return
            }
            errorMessage = nil
            var series = summary
            series.libraryID = series.libraryID ?? detail.summary.libraryID
            reader = ReaderRoute(series: series, chapters: detail.chapters, start: chapter, startPage: page,
                                 startBookOffset: offset)
            await model.didLoadSeriesDetail(detail)
        } catch {
            errorMessage = "Couldn't open \(summary.title): \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
        }
    }
}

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
