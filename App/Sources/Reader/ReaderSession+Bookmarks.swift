import UIKit
import MangaCore

/// A message shown briefly over the page.
struct ReaderNotice: Equatable, Identifiable {
    let id = UUID()
    let text: String
    let systemImage: String
}

/// A request for the webtoon strip to scroll to a page of a chapter it holds.
struct PageJump: Equatable {
    let id = UUID()
    let chapterID: String
    let page: Int
}

/// Page bookmarks from inside the reader. The menu's Bookmark button and,
/// in the paged reader, a press up on the remote toggle the page on screen.
extension ReaderSession {
    /// Bookmarks in this series, in reading order.
    var seriesBookmarks: [Bookmark] { model.bookmarks(for: series.ref).filter { $0.bookOffset == nil } }

    /// Bookmarks among the pages on screen (a two-page spread has two).
    var visibleBookmarks: [Bookmark] {
        guard loadState == .loaded, edge == nil else { return [] }
        let pages = Set(visiblePages)
        return seriesBookmarks.filter { $0.chapterID == chapter.id && pages.contains($0.page) }
    }

    /// Pages of this chapter with a bookmark, for the Pages view's filter.
    var bookmarkedPagesInChapter: Set<Int> {
        if isTutorial { return tutorialBookmarks }
        return Set(seriesBookmarks.filter { $0.chapterID == chapter.id }.map(\.page))
    }

    var isShowingBookmarkedPage: Bool {
        if isTutorial {
            return loadState == .loaded && edge == nil && !tutorialBookmarks.isDisjoint(with: visiblePages)
        }
        return !visibleBookmarks.isEmpty
    }

    /// Bookmarks the page on screen, or removes the bookmark if any page on
    /// screen has one. `hint` goes after "Bookmarked page 3": Apple TV's
    /// Up press passes "press Up again to remove", so a press made while
    /// looking for a menu is undone by the same press.
    func toggleBookmark(hint: String? = nil) {
        guard loadState == .loaded, pageCount > 0, edge == nil else { return }
        if isTutorial { return toggleTutorialBookmark() }
        let existing = visibleBookmarks
        if existing.isEmpty {
            let page = min(currentPage, pageCount - 1)
            model.addBookmark(series: series, chapter: chapter, page: page)
            let text = "Bookmarked page \(page + 1)"
            show(ReaderNotice(text: hint.map { "\(text) · \($0)" } ?? text, systemImage: "bookmark.fill"))
        } else {
            model.removeBookmarks(existing)
            // The Mac's Undo says so.
            if !Platform.isMac { show(ReaderNotice(text: "Bookmark removed", systemImage: "bookmark.slash")) }
        }
        Haptics.stateChanged()
    }

    /// Any page of the chapter, from its small picture.
    func toggleBookmark(ofPage page: Int) {
        if let bookmark = seriesBookmarks.first(where: { $0.chapterID == chapter.id && $0.page == page }) {
            model.removeBookmark(bookmark, undoable: true)
        } else {
            model.addBookmark(series: series, chapter: chapter, page: page)
        }
    }

    /// Opens a bookmark: turns to its page, loading its chapter if needed.
    func open(_ bookmark: Bookmark) {
        isMenuPresented = false
        if bookmark.chapterID == chapter.id, loadState == .loaded {
            let page = min(bookmark.page, max(0, pageCount - 1))
            go(toPage: page)
            pageJump = PageJump(chapterID: chapter.id, page: page)
        } else if let target = chapters.first(where: { $0.id == bookmark.chapterID }) {
            Task { await load(chapter: target, startPage: bookmark.page) }
        }
    }

    func show(_ notice: ReaderNotice) {
        self.notice = notice
        UIAccessibility.post(notification: .announcement, argument: notice.text)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            if self?.notice?.id == notice.id { self?.notice = nil }
        }
    }
}
