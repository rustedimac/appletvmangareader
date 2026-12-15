import SwiftUI
import MangaCore

/// Collection > Bookmarks: every bookmarked page of the active profile,
/// grouped by series, the series with the newest bookmark first. Picking a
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
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var body: some View {
        Group {
            let all = model.visibleBookmarks
            let groups = BookmarkGroup.make(all.filter { $0.matches(query) })
            if all.isEmpty {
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Text(group.series.title).font(AppFont.ui(.headline))
                if model.servers.count > 1, let server = model.state.server(group.series.ref.serverID) {
                    Text(server.name).font(AppFont.ui(.callout)).foregroundStyle(.secondary)
                }
            }
            #if os(iOS)
            .padding(.horizontal, RowCardMetrics.inset)
            #endif
            .accessibilityIdentifier("bookmarks.series.\(group.series.ref.seriesID)")
            RowCard(tvSpacing: 12, separatorLeading: BookmarkRowMetrics.iconWidth + BookmarkRowMetrics.spacing) {
                ForEach(group.bookmarks) { bookmark in
                    row(bookmark)
                }
            }
        }
        .tvFocusSection()
    }

    private func row(_ bookmark: Bookmark) -> some View {
        HStack(spacing: platformValue(tv: Space.m, touch: Space.s)) {
            openButton(bookmark)
            if BookmarkNotes.canEdit { noteButton(bookmark) }
        }
    }

    /// iPhone (compact width): page and date under the chapter.
    private var stacksDetails: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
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
            HStack(spacing: BookmarkRowMetrics.spacing) {
                Image(panelName: "bookmark.fill").foregroundStyle(.red)
                    // Leading, so the icon starts on the series heading's line.
                    .frame(width: BookmarkRowMetrics.iconWidth, alignment: .leading)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(bookmark.chapterTitle.isEmpty ? "Chapter" : bookmark.chapterTitle).fullTextOnFocus(1)
                    // On a phone the page and date go under the chapter,
                    // so the chapter and note keep the row's width.
                    if stacksDetails {
                        Text("\(bookmark.pageLabel) · \(bookmark.createdAt.formatted(.dateTime.year().month(.abbreviated).day()))")
                            .font(AppFont.ui(.callout))
                            .foregroundStyle(.secondary)
                            .lineLimit(1) // full-text: fixed label
                    }
                    BookmarkNoteLine(note: bookmark.note)
                }
                .layoutPriority(1)
                Spacer(minLength: BookmarkRowMetrics.spacing)
                if opening == bookmark.id { ProgressView() }
                if !stacksDetails {
                    Text(bookmark.pageLabel).font(AppFont.ui(.callout)).foregroundStyle(.secondary).fixedSize()
                    Text(bookmark.createdAt, format: .dateTime.year().month(.abbreviated).day())
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, stacksDetails || !bookmark.note.isEmpty ? platformValue(tv: 0, touch: Space.xs) : 0)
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

    /// Loads the series' chapters, then opens the reader on the page.
    private func open(_ bookmark: Bookmark) async {
        guard opening == nil else { return }
        opening = bookmark.id
        defer { opening = nil }
        do {
            let detail = try await model.seriesDetail(bookmark.series.ref)
            guard let chapter = detail.chapters.first(where: { $0.id == bookmark.chapterID }) else {
                errorMessage = "\(bookmark.chapterTitle.isEmpty ? "That chapter" : bookmark.chapterTitle) is no longer on the server."
                return
            }
            errorMessage = nil
            var series = bookmark.series
            series.libraryID = series.libraryID ?? detail.summary.libraryID
            reader = ReaderRoute(series: series, chapters: detail.chapters, start: chapter, startPage: bookmark.page,
                                 startBookOffset: bookmark.bookOffset)
            await model.didLoadSeriesDetail(detail)
        } catch {
            errorMessage = "Couldn't open \(bookmark.series.title): \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
        }
    }
}

/// One series' bookmarks for Collection > Bookmarks.
struct BookmarkGroup: Identifiable {
    let series: SeriesSummary
    let bookmarks: [Bookmark]
    var id: SeriesRef { series.ref }

    /// Groups newest-first bookmarks by series, keeping that order between
    /// series and sorting each series' bookmarks by chapter and page.
    static func make(_ bookmarks: [Bookmark]) -> [BookmarkGroup] {
        var order: [SeriesRef] = []
        var bySeries: [SeriesRef: [Bookmark]] = [:]
        for b in bookmarks {
            if bySeries[b.series.ref] == nil { order.append(b.series.ref) }
            bySeries[b.series.ref, default: []].append(b)
        }
        return order.compactMap { ref in
            guard let items = bySeries[ref], let first = items.first else { return nil }
            let sorted = items.sorted {
                ($0.chapterNumber ?? .infinity, $0.page) < ($1.chapterNumber ?? .infinity, $1.page)
            }
            return BookmarkGroup(series: first.series, bookmarks: sorted)
        }
    }
}

/// A bookmark row: the red bookmark, the chapter, then page and date.
enum BookmarkRowMetrics {
    static let iconWidth: CGFloat = platformValue(tv: 40, touch: 24)
    static let spacing: CGFloat = platformValue(tv: Space.m, touch: Space.m)
}
