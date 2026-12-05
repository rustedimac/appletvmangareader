import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// PDFs read while they download (`RangedFile`): the page list comes back
/// as soon as CoreGraphics has read the file's index and page tree, pages
/// are drawn from whatever pieces they need, and the rest of the file
/// downloads behind them. When it's all there, the file becomes the
/// folder's `book.pdf` like any downloaded PDF.
///
/// Servers that ignore ranges, or PDFs CoreGraphics can't open this way,
/// fall back to `pdfPages(for:transport:)` (whole download with progress).
enum RangedPDF {
    /// The part-downloaded file, beside where `book.pdf` will be.
    static let partialFileName = "book.partial.pdf"

    private static let lock = NSLock()
    private static var files: [String: RangedFile] = [:]

    static func file(for folder: URL) -> RangedFile? {
        lock.withLock { files[folder.standardizedFileURL.path] }
    }

    static func register(_ file: RangedFile, folder: URL) {
        lock.withLock { files[folder.standardizedFileURL.path] = file }
    }

    static func unregister(folder: URL) {
        lock.withLock { files[folder.standardizedFileURL.path] = nil }
    }

    #if canImport(CoreGraphics)
    /// A PDF document that reads `file` through range requests.
    static func document(_ file: RangedFile) -> CGPDFDocument? {
        var callbacks = CGDataProviderDirectCallbacks(
            version: 0,
            getBytePointer: nil,
            releaseBytePointer: nil,
            getBytesAtPosition: { info, buffer, position, count in
                guard let info else { return 0 }
                let file = Unmanaged<RangedFile>.fromOpaque(info).takeUnretainedValue()
                return file.readBlocking(offset: Int64(position), count: count, into: buffer)
            },
            releaseInfo: { info in
                guard let info else { return }
                Unmanaged<RangedFile>.fromOpaque(info).release()
            })
        let info = Unmanaged.passRetained(file).toOpaque()
        guard let provider = CGDataProvider(directInfo: info, size: file.length, callbacks: &callbacks) else {
            Unmanaged<RangedFile>.fromOpaque(info).release()
            return nil
        }
        return CGPDFDocument(provider)
    }

    /// The page count and the first page's size, read on a thread that may
    /// block on the network.
    static func inspect(_ file: RangedFile) async throws -> (count: Int, first: PageSize?) {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let doc = document(file) else {
                    continuation.resume(throwing: MangaError.decoding("The PDF couldn't be opened."))
                    return
                }
                guard !doc.isEncrypted || doc.unlockWithPassword("") else {
                    continuation.resume(throwing: MangaError.decoding("The PDF is password protected."))
                    return
                }
                let count = doc.numberOfPages
                guard count > 0 else {
                    continuation.resume(throwing: MangaError.decoding("The PDF has no pages."))
                    return
                }
                let first = doc.page(at: 1).flatMap(LocalPDFRenderer.size(of:)).map { PageSize(width: $0.width, height: $0.height) }
                continuation.resume(returning: (count, first))
            }
        }
    }
    #endif
}

extension LocalArchiveCache {
    /// Pages of the PDF at `request`, available after the few hundred KB
    /// the first page needs when the server answers range requests
    /// (Kavita's `api/Reader/pdf` does). Otherwise the whole file is
    /// downloaded first, as `pdfPages(for:transport:)` does.
    ///
    /// Only the first page's size is known up front: reading every page's
    /// size would fetch a piece from all over the file. The readers fill
    /// sizes in as pages draw.
    public func streamingPDFPages(for request: URLRequest, transport: HTTPTransport) async throws -> [PageDescriptor] {
        #if canImport(CoreGraphics)
        guard let url = request.url else { throw MangaError.invalidURL("") }
        let key = Self.key(for: url) + "-pdf"
        let folder = directory.appendingPathComponent(key, isDirectory: true)
        let fm = FileManager.default
        if fm.fileExists(atPath: folder.appendingPathComponent(".complete").path) || inFlightFolders[key] != nil {
            return try await pdfPages(for: request, transport: transport)
        }
        if let running = RangedPDF.file(for: folder), let pages = streamingPages[key] {
            _ = running
            touch(folder)
            return pages
        }
        if let opening = openingStreams[key] { return try await opening.value }
        let task = Task { () throws -> [PageDescriptor] in
            try await self.openStream(request, transport: transport, key: key, folder: folder)
        }
        openingStreams[key] = task
        defer { openingStreams[key] = nil }
        return try await task.value
        #else
        return try await pdfPages(for: request, transport: transport)
        #endif
    }

    #if canImport(CoreGraphics)
    private func openStream(_ request: URLRequest, transport: HTTPTransport, key: String,
                            folder: URL) async throws -> [PageDescriptor] {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let partial = folder.appendingPathComponent(RangedPDF.partialFileName)
        let opened: RangedFile.Opened
        do {
            opened = try await RangedFile.open(request, transport: transport, file: partial)
        } catch MangaError.http(let status, _) where status == 416 || status == 400 {
            return try await pdfPages(for: request, transport: transport)
        }
        switch opened {
        case .whole(let data):
            // The server ignored the range: that was the whole file.
            guard data.prefix(1024).range(of: Data("%PDF".utf8)) != nil else {
                throw MangaError.decoding("The file isn't a PDF.")
            }
            try data.write(to: folder.appendingPathComponent(LocalPDFRenderer.fileName))
            try Data().write(to: folder.appendingPathComponent(".complete"))
            return try await pdfPages(for: request, transport: transport)
        case .ranged(let file):
            let info: (count: Int, first: PageSize?)
            do {
                info = try await RangedPDF.inspect(file)
            } catch {
                try? fm.removeItem(at: partial)
                // Not readable in pieces (or not a PDF): the whole download
                // says which, with progress.
                return try await pdfPages(for: request, transport: transport)
            }
            RangedPDF.register(file, folder: folder)
            let pages = (0..<info.count).map { index in
                PageDescriptor(index: index, url: LocalPDFRenderer.pageURL(folder: folder, index: index),
                               size: index == 0 ? info.first : nil)
            }
            streamingPages[key] = pages
            Task.detached(priority: .utility) { [weak self] in
                do {
                    try await file.fillAll()
                    try file.finish()
                    await self?.completeStream(key: key, folder: folder)
                } catch {
                    // Pages still read piece by piece; the next open tries
                    // the rest again.
                }
            }
            return pages
        }
    }

    private func completeStream(key: String, folder: URL) {
        let fm = FileManager.default
        let partial = folder.appendingPathComponent(RangedPDF.partialFileName)
        let whole = folder.appendingPathComponent(LocalPDFRenderer.fileName)
        do {
            try? fm.removeItem(at: whole)
            try fm.moveItem(at: partial, to: whole)
            try Data().write(to: folder.appendingPathComponent(".complete"))
        } catch {
            return
        }
        RangedPDF.unregister(folder: folder)
        streamingPages[key] = nil
        trim(keeping: folder)
    }
    #endif
}
