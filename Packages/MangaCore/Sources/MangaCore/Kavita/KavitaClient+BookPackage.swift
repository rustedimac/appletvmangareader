import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Kavita's book API serves an EPUB's pages without its package document
/// (OPF), so on its own a fixed-layout book would read as flowing text.
/// The book file says what the pages are: `api/Reader/pdf` sends any book
/// file, EPUBs too, and answers range requests, so the app reads only the
/// end of the ZIP (its directory), `container.xml`, the OPF and one page,
/// a few small requests, never the whole book. Nothing on the server
/// changes. Any failure just leaves the book reflowable.
extension KavitaClient {
    /// The book's fixed pages and the way they turn; nil when it has no
    /// fixed pages or its file can't be read this way.
    /// Read once per book while the app runs: opening a book asks for its
    /// manifest more than once. Apple TV doesn't show fixed pages.
    func fixedLayout(of chapter: Chapter) async -> KavitaFixedLayout? {
        #if os(tvOS)
        return nil
        #else
        return await KavitaFixedLayoutCache.shared.value("\(config.baseURL.absoluteString)#\(chapter.id)") {
            await self.readFixedLayout(of: chapter)
        }
        #endif
    }

    private func readFixedLayout(of chapter: Chapter) async -> KavitaFixedLayout? {
        try? await withAuth { client in
            var request = try pdfDownloadRequest(chapter, client: client)
            request.setValue("*/*", forHTTPHeaderField: "Accept")
            // Only an extra: a slow answer mustn't hold the book back long.
            request.timeoutInterval = 15
            return try await Self.fixedLayout(request: request, transport: transport)
        }
    }

    static func fixedLayout(request: URLRequest, transport: HTTPTransport) async throws -> KavitaFixedLayout? {
        @Sendable func fetch(_ range: String) async throws -> (Data, HTTPURLResponse) {
            var ranged = request
            ranged.setValue("bytes=\(range)", forHTTPHeaderField: "Range")
            let (data, response) = try await transport.send(ranged)
            switch response.statusCode {
            case 206: return (data, response)
            case 401, 403: throw MangaError.unauthorized
            // 200 means the range was ignored: never read whole books here.
            default: throw MangaError.http(status: response.statusCode, body: "")
            }
        }
        let (tail, response) = try await fetch("-\(RangedZip.tailLength)")
        guard let total = response.value(forHTTPHeaderField: "Content-Range").flatMap(RangedFile.contentRangeTotal),
              total >= Int64(tail.count) else { return nil }
        let size = Int(total)
        let tailStart = size - tail.count
        let zip = try await RangedZip.open(size: size) { range in
            guard range.lowerBound >= tailStart else { return try await fetch("\(range.lowerBound)-\(range.upperBound - 1)").0 }
            let from = tail.startIndex + range.lowerBound - tailStart
            return tail.subdata(in: from..<min(tail.endIndex, from + range.count))
        }

        // Just enough of the book unpacked for `EPUBPackage` to read it.
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("kavita-package-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: folder) }
        @discardableResult
        func unpack(_ path: String) async throws -> Data? {
            let path = BookCovers.normalized(path)
            guard !path.isEmpty, let entry = zip.entries.first(where: { $0.path == path && !$0.isDirectory }) else { return nil }
            let data = try await zip.extract(entry)
            let url = folder.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
            return data
        }
        guard let container = try await unpack("META-INF/container.xml"),
              let root = XMLScan.firstAttribute("full-path", ofElement: "rootfile", in: container),
              try await unpack(root) != nil else { return nil }
        try await unpack("META-INF/com.apple.ibooks.display-options.xml")
        let package = try EPUBPackage(folder: folder)
        guard package.details.hasFixedPages, let first = package.details.spine.firstIndex(where: { $0.layout == .fixed }) else { return nil }
        // One page's size stands in for any page that doesn't say: reading
        // every page would cost a request each.
        try await unpack(package.manifest.sectionPaths[first])
        var pages = package.fixedPages
        if let known = pages.lazy.compactMap({ $0 }).first(where: { $0.width != nil }) {
            pages = pages.map { page in
                guard var page, page.width == nil else { return page }
                page.width = known.width
                page.height = known.height
                return page
            }
        }
        return KavitaFixedLayout(pages: pages, progression: package.details.pageProgression.readingDirection)
    }
}

/// What `KavitaClient.fixedLayout(of:)` reads from the book.
struct KavitaFixedLayout: Equatable {
    /// One per spine item, as Kavita counts its pages.
    var pages: [BookFixedLayout.Page?]
    var progression: ReadingDirection?
}

/// One read per book, shared by everyone who asks while it runs.
private actor KavitaFixedLayoutCache {
    static let shared = KavitaFixedLayoutCache()
    private var reads: [String: Task<KavitaFixedLayout?, Never>] = [:]

    func value(_ key: String, read: @escaping @Sendable () async -> KavitaFixedLayout?) async -> KavitaFixedLayout? {
        if let running = reads[key] { return await running.value }
        let task = Task { await read() }
        reads[key] = task
        return await task.value
    }
}
