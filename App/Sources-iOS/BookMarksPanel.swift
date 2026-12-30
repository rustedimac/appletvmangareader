import SwiftUI
import MangaCore

/// The book's bookmarks and highlights above the bar (from the Chapters
/// panel's bookmark button), in reading order: a bookmark shows the
/// page's first words, a highlight its colour and words, each with its
/// note. A row opens its place and the panel slides away.
struct BookMarksList: View {
    let session: BookReaderSession
    var onHeaderDrag: (CGFloat) -> Void = { _ in }
    var onHeaderDragEnd: (CGFloat, CGFloat) -> Void = { _, _ in }
    /// The Mac's Contents: no header, as tall as it's given.
    var isPanel = false
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.featureAccess) private var featureAccess

    /// A bookmark or a highlight, at its place in the book.
    private enum Mark: Identifiable {
        case bookmark(Bookmark)
        case highlight(BookHighlight)

        var id: String {
            switch self {
            case .bookmark(let b): return b.id
            case .highlight(let h): return h.id.uuidString
            }
        }

        var place: BookTextPlace {
            switch self {
            case .bookmark(let b): return BookTextPlace(section: b.page, offset: b.bookOffset ?? 0)
            case .highlight(let h): return BookTextPlace(section: h.section, offset: max(0, h.start))
            }
        }
    }

    private var marks: [Mark] {
        let bookmarks = session.model.bookmarks(for: session.series.ref)
            .filter { $0.chapterID == session.chapter.id && $0.bookOffset != nil }
        let all = bookmarks.map(Mark.bookmark) + session.chapterHighlights.map(Mark.highlight)
        return all.sorted { ($0.place.section, $0.place.offset) < ($1.place.section, $1.place.offset) }
    }

    private var maxHeight: CGFloat { verticalSizeClass == .compact ? 132 : 308 }

    var body: some View {
        let marks = self.marks
        VStack(spacing: 0) {
            if !isPanel { BookPanelHeader(title: "Bookmarks and Highlights", detail: detail(marks),
                            detailIdentifier: "book.marks.label", onDrag: onHeaderDrag, onDragEnd: onHeaderDragEnd) {
                if !marks.isEmpty && featureAccess.isUnlocked(.bookNotesExport) {
                    ShareLink(item: markdown(marks)) {
                        Image(panelName: "square.and.arrow.up")
                            .font(AppFont.ui(.body, weight: .semibold))
                            .frame(width: Size.minTarget, height: Size.minTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Share Highlights and Notes")
                    .accessibilityIdentifier("book.marks.share")
                }
                Button { session.panel = .chapters } label: {
                    Image(panelName: "list.bullet")
                        .font(AppFont.ui(.body, weight: .semibold))
                        .frame(width: Size.minTarget, height: Size.minTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Chapters")
                .accessibilityIdentifier("book.marks.chapters")
            } }
            if marks.isEmpty {
                Text("Bookmark a page from the top bar, or \(Platform.isMac ? "select" : "hold on") text and choose Highlight.")
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Space.l)
                    .padding(.bottom, Space.l)
                    .accessibilityIdentifier("book.marks.empty")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(marks.enumerated()), id: \.element.id) { index, mark in
                            row(mark).accessibilityIdentifier("book.marks.\(index)")
                        }
                    }
                    .padding(.horizontal, isPanel ? Space.s : Space.l)
                }
                .frame(maxHeight: isPanel ? .infinity : maxHeight)
                .fixedSize(horizontal: false, vertical: !isPanel)
                .padding(.bottom, Space.s)
                if isPanel, featureAccess.isUnlocked(.bookNotesExport) {
                    ShareLink("Share Highlights and Notes", item: markdown(marks))
                        .foregroundStyle(.tint)
                        .padding(.vertical, Space.s)
                        .frame(maxWidth: .infinity)
                        .overlay(alignment: .top) { Divider() }
                        .accessibilityIdentifier("book.marks.share")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.marks")
    }

    /// The book's marks and notes as Markdown (`BookNotesExport`).
    private func markdown(_ marks: [Mark]) -> String {
        var highlights: [BookHighlight] = [], bookmarks: [Bookmark] = []
        for mark in marks {
            switch mark {
            case .bookmark(let b): bookmarks.append(b)
            case .highlight(let h): highlights.append(h)
            }
        }
        let chapter = session.chapter.title
        let title = chapter.isEmpty || chapter == session.series.title ? session.series.title
            : "\(session.series.title) · \(chapter)"
        return BookNotesExport.markdown(title: title, highlights: highlights, bookmarks: bookmarks)
    }

    private func detail(_ marks: [Mark]) -> String {
        let bookmarks = marks.filter { if case .bookmark = $0 { return true } else { return false } }.count
        let highlights = marks.count - bookmarks
        return "\(bookmarks) \(bookmarks == 1 ? "bookmark" : "bookmarks") · "
            + "\(highlights) \(highlights == 1 ? "highlight" : "highlights")"
    }

    private func row(_ mark: Mark) -> some View {
        Button {
            Task {
                await session.jump(to: mark.place)
                session.panel = nil
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                icon(mark)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(words(mark))
                        .font(AppFont.ui(.body))
                        .lineLimit(2) // full-text: long-press menu
                    if !note(mark).isEmpty {
                        Text(note(mark))
                            .font(AppFont.ui(.callout))
                            .foregroundStyle(.secondary)
                            .lineLimit(2) // full-text: long-press menu
                    }
                    if isPanel, case .highlight(let highlight) = mark { MarkPlace(session: session, place: mark.place, isPlaced: highlight.isPlaced) }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, Space.xs)
            .padding(.horizontal, isPanel ? Space.s : 0)
            .frame(minHeight: Size.minTarget)
            .contentShape(Rectangle())
            .hoverFill()
        }
        .buttonStyle(.plain)
        #if targetEnvironment(macCatalyst)
        .contextMenu {
            switch mark {
            case .highlight(let highlight):
                BookHighlightMenuItems(session: session, highlight: highlight) {
                    Task {
                        await session.jump(to: mark.place)
                        session.openHighlightPlace = nil
                        session.openHighlightID = highlight.id
                    }
                }
            case .bookmark(let bookmark):
                Button("Remove Bookmark", role: .destructive) { session.model.removeBookmark(bookmark, undoable: true) }
            }
        }
        .help([words(mark), note(mark)].filter { !$0.isEmpty }.joined(separator: "\n"))
        #else
        .fullTextMenu(words(mark), note(mark))
        #endif
    }

    /// "The Pool of Tears · Page 2": the chapter, and the page while its part of
    /// the book is laid out.
    private struct MarkPlace: View {
        let session: BookReaderSession
        let place: BookTextPlace
        /// A server's highlight finds its place once its part of the book is open.
        let isPlaced: Bool
        @State private var page: Int?

        var body: some View {
            let chapter = BookScrubber.stop(in: session.chapterStops, section: place.section)?.entry.title
            Text([chapter, page.map { "Page \($0 + 1)" }].compactMap(\.self).joined(separator: " · "))
                .font(TextStyle.fineDetail)
                .foregroundStyle(.secondary)
                .lineLimit(1) // full-text: the row opens it
                .task(id: [session.pageCount, place.offset, isPlaced ? 1 : 0]) {
                    page = isPlaced ? await session.page(forTextOffset: place.offset, inSection: place.section) : nil
                }
        }
    }

    @ViewBuilder private func icon(_ mark: Mark) -> some View {
        switch mark {
        case .bookmark:
            Image(panelName: "bookmark.fill")
                .foregroundStyle(.red)
                .accessibilityLabel("Bookmark")
        case .highlight(let h):
            Circle()
                .fill(h.color.swatch)
                .frame(width: 14, height: 14)
                .accessibilityLabel("\(h.color.title) highlight")
        }
    }

    private func words(_ mark: Mark) -> String {
        switch mark {
        case .bookmark(let b): return b.pageLabel
        case .highlight(let h): return "“\(h.text)”"
        }
    }

    private func note(_ mark: Mark) -> String {
        switch mark {
        case .bookmark(let b): return b.note
        case .highlight(let h): return h.note
        }
    }
}
