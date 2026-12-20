import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// EPUB reading through Kavita's book API (`BookController`). Kavita
/// serves an EPUB one spine item at a time as scoped HTML; the app parses
/// that into blocks and lays it out itself, because tvOS has no WebKit.
/// Fixed-layout pages are read from the book file's package document
/// (`KavitaClient+BookPackage.swift`).
/// PDFs don't come through here: the app downloads the file and draws
/// its pages itself (`KavitaClient.pdfPages(for:)`), and they open in the
/// image readers.
extension KavitaClient: BookProviding, BookScrollSaving {
    public func bookManifest(for chapter: Chapter) async throws -> BookManifest {
        // Fixed pages and their direction come from the book file itself
        // (`fixedLayout(of:)`): Kavita's book API leaves them out.
        async let fixed = chapter.format == .epub ? fixedLayout(of: chapter) : nil
        var manifest = try await withAuth { client in
            let info: KavitaBookInfoDTO = try await client.get("api/Book/\(chapter.id)/book-info")
            // The table of contents is a nice extra; a book without one
            // still opens.
            let items: [KavitaBookChapterItemDTO] = (try? await client.get("api/Book/\(chapter.id)/chapters")) ?? []
            let title = [info.bookTitle, info.chapterTitle].compactMap { $0 }.first { !$0.isEmpty } ?? chapter.title
            let count = max(info.pages ?? 0, chapter.pageCount)
            return BookManifest(title: title, sectionCount: count, toc: Self.tocEntries(items, sectionCount: count))
        }
        // Kavita counts spine items as pages too; a different count would
        // put pages on the wrong side, so the book stays reflowable.
        if let fixed = await fixed, fixed.pages.count == manifest.sectionCount {
            manifest.fixedPages = fixed.pages
            manifest.pageProgression = fixed.progression
        }
        return manifest
    }

    public func bookSection(_ index: Int, of chapter: Chapter) async throws -> BookSection {
        let data: Data = try await withAuth { client in
            try await client.send(try client.request("GET", "api/Book/\(chapter.id)/book-page",
                                                     query: ["page": String(index)]))
        }
        let html = Self.decodeBookPage(data)
        let parser = HTMLBookParser(resolveURL: { [config] src in Self.resolveResource(src, baseURL: config.baseURL) })
        return parser.parse(html, section: index)
    }

    /// The page as Kavita serves it. Its pictures and stylesheets point at
    /// Kavita's `book-resources`, which load signed in.
    public func bookDocument(_ index: Int, of chapter: Chapter) async throws -> BookDocument? {
        let data: Data = try await withAuth { client in
            try await client.send(try client.request("GET", "api/Book/\(chapter.id)/book-page",
                                                     query: ["page": String(index)]))
        }
        return BookDocument(section: index, source: .html(Self.decodeBookPage(data), base: config.baseURL))
    }

    /// `api/Reader/get-progress`: Kavita's web reader saves the element at
    /// the top of the screen with the page. Only a nice extra, so any
    /// failure is just no mark.
    public func bookScrollMark(for chapter: Chapter) async -> BookScrollMark? {
        let progress: KavitaReadProgressDTO? = try? await withAuth { client in
            try await client.get("api/Reader/get-progress", query: ["chapterId": chapter.id])
        }
        guard let progress, let path = progress.bookScrollId?.trimmingCharacters(in: .whitespaces),
              !path.isEmpty else { return nil }
        return BookScrollMark(section: max(0, progress.pageNum ?? 0), path: path,
                              savedAt: BookScrollMark.kavitaDate(progress.lastModifiedUtc))
    }

    /// The same progress call as any save, with the place in the section,
    /// so Kavita's web reader opens there too.
    public func saveBookPlace(chapter: Chapter, libraryID: String?, section: Int, path: String) async throws {
        try await postProgress(chapter: chapter, libraryID: libraryID, page: section, completed: false, scroll: path)
    }

    static func tocEntries(_ items: [KavitaBookChapterItemDTO], sectionCount: Int) -> [BookTOCEntry] {
        items.map { item in
            let title = item.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            let section = min(max(0, item.page ?? 0), max(0, sectionCount - 1))
            return BookTOCEntry(title: (title?.isEmpty == false ? title! : "Section \(section + 1)"),
                                section: section,
                                anchor: item.part.flatMap { $0.isEmpty ? nil : $0 },
                                children: tocEntries(item.children ?? [], sectionCount: sectionCount))
        }
    }

    /// `book-page` is an `ActionResult<string>`: plain text, or a JSON
    /// string when the request asks for JSON (ours do).
    static func decodeBookPage(_ data: Data) -> String {
        let firstByte = data.first { !($0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09) }
        if firstByte == UInt8(ascii: "\""), let string = try? JSONDecoder().decode(String.self, from: data) {
            return string
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Kavita rewrites EPUB image sources to protocol-relative URLs on the
    /// host the request came in on (`//host/api/book/12/book-resources?...`).
    /// Send them to the server address the app was given instead, so they
    /// work behind reverse proxies and with `.local` names alike.
    static func resolveResource(_ src: String, baseURL: URL) -> URL? {
        let trimmed = src.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("//") {
            guard let parsed = URLComponents(string: "http:" + trimmed),
                  var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return nil }
            components.percentEncodedPath = parsed.percentEncodedPath
            components.percentEncodedQuery = parsed.percentEncodedQuery
            components.fragment = nil
            return components.url
        }
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() {
            return scheme == "http" || scheme == "https" ? url : nil
        }
        var base = baseURL.absoluteString
        if !base.hasSuffix("/") { base += "/" }
        return URL(string: trimmed, relativeTo: URL(string: base))?.absoluteURL
    }
}
