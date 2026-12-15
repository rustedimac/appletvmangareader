import SwiftUI
import MangaCore

/// Search in the book (`TextSearchPane`): every place found with the words
/// around it under its chapter's name. Picking one opens its page and calls
/// `onOpen` (which closes the drawer or panel). Apple TV: the drawer's
/// Search tab. iPhone/iPad: the Search panel, opened from the Chapters
/// panel's magnifier.
///
/// Identifiers: `book.search.field`, `book.search.status`,
/// `book.search.hit.<section>.<n>`.
struct BookSearchPane: View {
    let session: BookReaderSession
    var onOpen: () -> Void

    var body: some View {
        TextSearchPane(placeholder: "Search in Book", identifier: "book.search",
                       query: session.searchQuery, hits: session.searchHits, status: status,
                       search: { session.search($0) }, heading: chapterTitle,
                       open: { await session.jump(to: $0) }, onOpen: onOpen)
    }

    private var status: String? {
        guard session.searchState != .idle else { return nil }
        return TextSearchStatus.text(searching: session.searchState == .searching, count: session.searchHits.count,
                                     notFound: "Not found in this book")
    }

    private func chapterTitle(_ hit: BookSearchHit) -> String {
        BookChapterNav.current(in: session.chapterStops, at: BookCursor(section: hit.section, page: 0))?.entry.title
            ?? session.chapter.title
    }
}
