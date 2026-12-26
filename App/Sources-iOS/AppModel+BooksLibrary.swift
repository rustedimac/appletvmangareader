import Foundation
import MangaCore

/// Books: EPUBs, PDFs and comic archives that another app opens in the
/// app, copied into a folder only the app manages (`BooksLibrary`,
/// docs/BOOKS-AND-PDF.md "Books").
extension AppModel {
    /// What a file another app opened here became.
    enum BookOpening {
        /// In Books (copied now, or already there): the reader route for it,
        /// or nil when Books is hidden from the profile on screen.
        case added(BooksEntry, DeepLinkRoute?)
        /// Not copied, with the one-line reason.
        case refused(String)
    }

    /// Copies a file another app opened in the app into Books and returns
    /// the route that reads it. The first book adds Books to the Library
    /// tab. The original stays where it was; a copy the system made for
    /// the app (Documents/Inbox, from Mail and older share sheets) is
    /// removed. A guest reads what the owner set up, so a guest session
    /// adds nothing.
    func openBook(from url: URL) async -> BookOpening {
        guard !isGuest else { return .refused("End the guest session to add books to Books.") }
        let result = await Task.detached(priority: .userInitiated) {
            Result { try BookFileOpening.copyIntoBooks(url) }
        }.value
        switch result {
        case .failure(let error):
            let reason = (error as? LocalizedError)?.errorDescription ?? BookImportError.unreadable.errorDescription
            return .refused(reason ?? "\(AppName.written) couldn't read this file.")
        case .success(let imported):
            if !state.hasBooksLibrary { update { _ = $0.installBooksLibraryIfNeeded() } }
            // The folder reader keeps its listing for a few minutes.
            resetClients()
            let ref = SeriesRef(serverID: BooksLibrary.serverID, seriesID: imported.book.seriesID)
            let link = DeepLink.read(ref, chapterID: imported.book.chapterID, page: nil, profile: nil)
            return .added(imported.book, route(for: link))
        }
    }

    /// Delete Book in a Books chapter's hold menu. Returns true when its
    /// series is gone with it (the last book of a series, or a book that
    /// was a series of its own), so the series page closes.
    func deleteBook(_ chapter: Chapter) throws -> Bool {
        let seriesGone = try BooksStore().deleteBook(chapterID: chapter.id)
        resetClients()
        return seriesGone
    }
}

/// The file work of `openBook(from:)`, off the main actor.
enum BookFileOpening {
    static func copyIntoBooks(_ url: URL) throws -> BooksImport {
        // A file opened in place (Files, another app's share sheet) is
        // outside the app's sandbox until it's asked for.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        defer { removeInboxCopy(url) }
        // Coordinated, so a book in iCloud Drive is downloaded first and
        // nothing writes it while it's copied.
        var coordinationError: NSError?
        var result: Result<BooksImport, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [.withoutChanges], error: &coordinationError) { readable in
            result = Result { try BooksStore().importBook(at: readable) }
        }
        guard let result else { throw BookImportError.unreadable }
        return try result.get()
    }

    /// Documents/Inbox holds the copies the system hands the app. Books has
    /// its own copy now (or refused the file), so the Inbox one goes:
    /// otherwise it shows in the Files app and in On This iPhone.
    private static func removeInboxCopy(_ url: URL) {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let inbox = documents.appendingPathComponent("Inbox", isDirectory: true).standardizedFileURL.path
        let file = url.standardizedFileURL.path
        guard file.hasPrefix(inbox + "/") else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
