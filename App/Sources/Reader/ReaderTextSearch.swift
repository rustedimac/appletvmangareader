import Foundation
import Observation
import MangaCore

/// Search in an open PDF chapter in the image readers: the words on its
/// pages (`PDFTextLoader`, read the first time a search asks), and the
/// places a query is found, in page order. A hit's `section` is the page
/// index; `ReaderSession.searchText(_:)` starts a search and
/// `ReaderTextSearchPane` shows it.
///
/// The first search reads the pages one by one, so places appear as their
/// pages are read; the text is kept (here for the chapter, and in Caches
/// for the book), so later searches are instant. Scanned PDFs have no
/// words on their pages and say so.
@MainActor
@Observable
final class ReaderTextSearch {
    enum Problem: Equatable {
        /// The file couldn't be opened (or fetched) to read its words.
        case unreadable
        /// Every page is a picture: nothing to search.
        case noText
    }

    /// The query as searched; empty before the first search.
    private(set) var query = ""
    private(set) var hits: [BookSearchHit] = []
    /// Pages are still being read (places may still appear).
    private(set) var isReading = false
    private(set) var pagesRead = 0
    private(set) var pageCount = 0
    private(set) var problem: Problem?

    /// Each page's words, by page index, once read.
    @ObservationIgnored private var texts: [String?] = []
    @ObservationIgnored private var readTask: Task<Void, Never>?
    @ObservationIgnored private var chapterID: String?
    @ObservationIgnored private var finished = false

    /// Forgets the open chapter's text and search (a new chapter opened).
    func reset() {
        readTask?.cancel()
        readTask = nil
        texts = []
        chapterID = nil
        finished = false
        query = ""
        hits = []
        isReading = false
        pagesRead = 0
        pageCount = 0
        problem = nil
    }

    /// Searches `chapter` (a PDF whose pages are `pages`) for `query`,
    /// reading its pages first if they haven't been. An empty or one-letter
    /// query clears the search (`BookSearch.normalized`).
    func search(_ query: String, chapter: Chapter, pages: [PageDescriptor], server: MangaServer) {
        if chapterID != chapter.id {
            reset()
            chapterID = chapter.id
        }
        guard let q = BookSearch.normalized(query) else {
            self.query = ""
            hits = []
            return
        }
        self.query = q
        hits = []
        for (index, text) in texts.enumerated() {
            guard let text else { continue }
            if add(BookSearch.hits(section: index, text: text, query: q, limit: BookSearch.maxHits - hits.count)) { break }
        }
        if !finished, readTask == nil { read(chapter: chapter, pages: pages, server: server) }
    }

    /// What the line under the field says.
    var status: String? {
        switch problem {
        case .unreadable: return "This PDF couldn't be opened to search"
        case .noText: return "This PDF has no text to search"
        case nil: break
        }
        guard !query.isEmpty else { return nil }
        if isReading, hits.isEmpty, pageCount > 0 { return "Searching… page \(pagesRead) of \(pageCount)" }
        return TextSearchStatus.text(searching: isReading, count: hits.count, notFound: "Not found in this PDF")
    }

    // MARK: Reading

    private func read(chapter: Chapter, pages: [PageDescriptor], server: MangaServer) {
        isReading = true
        problem = nil
        let id = chapter.id
        // Weak, so a reader closed mid-read lets this go (and `deinit`
        // stops the reading).
        let owner = Owner(self)
        readTask = Task {
            let texts = await PDFTextLoader.shared.pageTexts(for: chapter, pages: pages, server: server) { index, count, text in
                await owner.value?.read(page: index, of: count, text: text, chapterID: id)
            }
            owner.value?.finish(texts, chapterID: id)
        }
    }

    private final class Owner: @unchecked Sendable {
        weak var value: ReaderTextSearch?
        init(_ value: ReaderTextSearch) { self.value = value }
    }

    deinit {
        readTask?.cancel()
    }

    private func read(page index: Int, of count: Int, text: String, chapterID id: String) {
        guard chapterID == id, !finished else { return }
        if texts.count != count { texts = Array(repeating: nil, count: count) }
        guard texts.indices.contains(index) else { return }
        texts[index] = text
        pageCount = count
        pagesRead = index + 1
        if !query.isEmpty, hits.count < BookSearch.maxHits {
            add(BookSearch.hits(section: index, text: text, query: query, limit: BookSearch.maxHits - hits.count))
        }
    }

    private func finish(_ read: [String]?, chapterID id: String) {
        guard chapterID == id, !Task.isCancelled else { return }
        readTask = nil
        isReading = false
        guard let read else {
            // Cancelled by a new chapter, or the file couldn't be opened.
            if texts.allSatisfy({ $0 == nil }) { problem = .unreadable }
            return
        }
        finished = true
        let hadAll = texts.count == read.count && !texts.contains(where: { $0 == nil })
        texts = read
        pageCount = read.count
        pagesRead = read.count
        if read.allSatisfy({ $0.isEmpty }) { problem = .noText }
        // Saved text arrives all at once, without pages one by one.
        if !hadAll, !query.isEmpty {
            hits = []
            for (index, text) in read.enumerated() {
                if add(BookSearch.hits(section: index, text: text, query: query,
                                       limit: BookSearch.maxHits - hits.count)) { break }
            }
        }
    }

    /// Adds places; true when the list is full.
    @discardableResult
    private func add(_ found: [BookSearchHit]) -> Bool {
        hits += found
        return hits.count >= BookSearch.maxHits
    }

    /// "Page 12", or "The Storm · Page 12" in a PDF with chapters of its own.
    static func heading(page: Int, chapter: String?) -> String {
        guard let chapter, !chapter.isEmpty else { return "Page \(page + 1)" }
        return "\(chapter) · Page \(page + 1)"
    }
}
