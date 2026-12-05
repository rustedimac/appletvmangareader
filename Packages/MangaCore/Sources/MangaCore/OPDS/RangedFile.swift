import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A remote file read in pieces with HTTP range requests, kept in a local
/// file of the same size as the pieces arrive. `RangedPDF` lets
/// CoreGraphics read a PDF through it, so a 1 GB book shows its first page
/// after the few hundred KB that page needs (the index at the end of the
/// file, the page's objects) instead of after the whole download, while
/// `fillAll` downloads the rest behind it.
///
/// Measured on a 207 MB, 470-page PDF (2026-12-03, plan/pdf-loading.md):
/// page count after 0.08 MB, page 1 drawn after 0.17 MB.
final class RangedFile: @unchecked Sendable {
    /// Pieces are fetched and kept in blocks of this size.
    static let blockSize = 128 * 1024
    /// A read of a missing block fetches up to this many bytes in one request
    /// (a scanned page is usually one picture of 0.3 to 3 MB).
    static let readAhead = 1024 * 1024
    /// `fillAll` asks for this much per request.
    static let fillChunk = 4 * 1024 * 1024

    let request: URLRequest
    let transport: HTTPTransport
    let length: Int64
    let file: URL

    private let lock = NSLock()
    private let handle: FileHandle
    private var present: [Bool]
    /// Blocks being fetched now, each with the fetch that brings it.
    private var pending: [Int: Task<Void, Error>] = [:]

    var blockCount: Int { present.count }

    var isComplete: Bool { lock.withLock { !present.contains(false) } }

    /// Bytes of the file held so far.
    var receivedBytes: Int64 {
        lock.withLock {
            var total: Int64 = 0
            for (i, has) in present.enumerated() where has { total += Int64(blockRange(i).count) }
            return total
        }
    }

    private init(request: URLRequest, transport: HTTPTransport, length: Int64, file: URL, handle: FileHandle) {
        self.request = request
        self.transport = transport
        self.length = length
        self.file = file
        self.handle = handle
        let blocks = Int((length + Int64(Self.blockSize) - 1) / Int64(Self.blockSize))
        present = Array(repeating: false, count: max(1, blocks))
    }

    deinit {
        try? handle.close()
    }

    enum Opened {
        /// The server sends pieces; read through this.
        case ranged(RangedFile)
        /// The server ignored the range and sent the whole file: here it is.
        case whole(Data)
    }

    /// Asks for the first block. A 206 with the total size starts a ranged
    /// file at `file`; a 200 means the server sent the whole thing.
    static func open(_ request: URLRequest, transport: HTTPTransport, file: URL) async throws -> Opened {
        var first = request
        first.setValue("bytes=0-\(blockSize - 1)", forHTTPHeaderField: "Range")
        let (data, response) = try await transport.send(first)
        switch response.statusCode {
        case 206: break
        case 200..<300: return .whole(data)
        case 401, 403: throw MangaError.unauthorized
        case 404: throw MangaError.notFound
        default: throw MangaError.http(status: response.statusCode, body: "")
        }
        guard let range = response.value(forHTTPHeaderField: "Content-Range"),
              let total = contentRangeTotal(range), total > 0 else {
            throw MangaError.decoding("The server didn't say how big the file is.")
        }
        let fm = FileManager.default
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: file)
        guard fm.createFile(atPath: file.path, contents: nil) else {
            throw MangaError.decoding("Couldn't make a file for the download.")
        }
        let handle = try FileHandle(forUpdating: file)
        try handle.truncate(atOffset: UInt64(total))
        let ranged = RangedFile(request: request, transport: transport, length: total, file: file, handle: handle)
        try ranged.store(data, at: 0)
        return .ranged(ranged)
    }

    /// The total from "bytes 0-131071/207449570"; nil for "*".
    static func contentRangeTotal(_ header: String) -> Int64? {
        guard let slash = header.lastIndex(of: "/") else { return nil }
        return Int64(header[header.index(after: slash)...].trimmingCharacters(in: .whitespaces))
    }

    // MARK: Reading

    /// Copies `count` bytes at `offset` into `buffer`, fetching what's
    /// missing first. Blocks the calling thread (CoreGraphics reads PDFs
    /// synchronously), so never call it from the main thread or a Swift
    /// concurrency thread. Returns the bytes copied, 0 on failure.
    func readBlocking(offset: Int64, count: Int, into buffer: UnsafeMutableRawPointer) -> Int {
        guard offset >= 0, offset < length, count > 0 else { return 0 }
        let count = Int(min(Int64(count), length - offset))
        if !has(offset: offset, count: count) {
            let semaphore = DispatchSemaphore(value: 0)
            let failed = LockedFlag()
            Task.detached(priority: .userInitiated) {
                do { try await self.ensure(offset: offset, count: count) } catch { failed.set() }
                semaphore.signal()
            }
            semaphore.wait()
            if failed.isSet { return 0 }
        }
        return lock.withLock {
            do {
                try handle.seek(toOffset: UInt64(offset))
                guard let data = try handle.read(upToCount: count) else { return 0 }
                data.copyBytes(to: buffer.assumingMemoryBound(to: UInt8.self), count: data.count)
                return data.count
            } catch {
                return 0
            }
        }
    }

    /// The bytes at `offset`, fetched if missing (tests, small reads).
    func read(offset: Int64, count: Int) async throws -> Data {
        let count = Int(min(Int64(count), length - offset))
        try await ensure(offset: offset, count: count)
        return try lock.withLock {
            try handle.seek(toOffset: UInt64(offset))
            return try handle.read(upToCount: count) ?? Data()
        }
    }

    func has(offset: Int64, count: Int) -> Bool {
        let blocks = blocks(offset: offset, count: count)
        return lock.withLock { blocks.allSatisfy { present[$0] } }
    }

    /// Makes sure the bytes are here, fetching missing blocks (and up to
    /// `readAhead` after them) in as few requests as possible.
    func ensure(offset: Int64, count: Int) async throws {
        let wanted = blocks(offset: offset, count: max(count, Self.readAhead))
        let needed = blocks(offset: offset, count: count)
        try await fetch(wanted, mustHave: needed)
    }

    /// Downloads every block not held yet, in order, reporting progress.
    func fillAll(progress: DownloadProgress? = nil) async throws {
        let perChunk = Self.fillChunk / Self.blockSize
        var start = 0
        while start < blockCount {
            try Task.checkCancellation()
            let end = min(blockCount, start + perChunk)
            try await fetch(start..<end, mustHave: start..<end)
            progress?.report(received: receivedBytes, expected: length)
            start = end
        }
    }

    // MARK: Pieces

    func blockRange(_ index: Int) -> Range<Int64> {
        let start = Int64(index) * Int64(Self.blockSize)
        return start..<min(length, start + Int64(Self.blockSize))
    }

    func blocks(offset: Int64, count: Int) -> Range<Int> {
        let first = Int(offset / Int64(Self.blockSize))
        let lastByte = min(length, offset + Int64(max(1, count))) - 1
        let last = Int(lastByte / Int64(Self.blockSize))
        return first..<min(blockCount, last + 1)
    }

    /// Fetches the missing blocks of `wanted` (runs of them, one request
    /// each), and waits for any of `mustHave` that another fetch is
    /// already bringing.
    private func fetch(_ wanted: Range<Int>, mustHave: Range<Int>) async throws {
        var waits: [Task<Void, Error>] = []
        var runs: [Range<Int>] = []
        lock.withLock {
            var runStart: Int?
            for i in wanted {
                let missing = !present[i] && pending[i] == nil
                if missing, runStart == nil { runStart = i }
                if !missing, let s = runStart { runs.append(s..<i); runStart = nil }
                if !present[i], let task = pending[i], mustHave.contains(i) { waits.append(task) }
            }
            if let s = runStart { runs.append(s..<wanted.upperBound) }
            for run in runs {
                let task = Task { try await self.download(run) }
                for i in run { pending[i] = task }
                if run.overlaps(mustHave) { waits.append(task) }
            }
        }
        for task in waits { try await task.value }
    }

    private func download(_ run: Range<Int>) async throws {
        defer { lock.withLock { for i in run { pending[i] = nil } } }
        let start = blockRange(run.lowerBound).lowerBound
        let end = blockRange(run.upperBound - 1).upperBound
        var r = request
        r.setValue("bytes=\(start)-\(end - 1)", forHTTPHeaderField: "Range")
        let (data, response) = try await transport.send(r)
        guard response.statusCode == 206 || (response.statusCode == 200 && start == 0 && Int64(data.count) == length) else {
            if response.statusCode == 401 || response.statusCode == 403 { throw MangaError.unauthorized }
            throw MangaError.http(status: response.statusCode, body: "")
        }
        guard Int64(data.count) == end - start else {
            throw MangaError.decoding("The server sent \(data.count) bytes for a \(end - start) byte range.")
        }
        try store(data, at: start)
    }

    private func store(_ data: Data, at offset: Int64) throws {
        try lock.withLock {
            try handle.seek(toOffset: UInt64(offset))
            try handle.write(contentsOf: data)
            for i in blocks(offset: offset, count: data.count) {
                let range = blockRange(i)
                // Only whole blocks count (a short read at the start of a
                // block leaves it missing).
                if range.lowerBound >= offset, range.upperBound <= offset + Int64(data.count) { present[i] = true }
            }
        }
    }

    /// Ends the local file and returns it (once `isComplete`).
    func finish() throws {
        try lock.withLock { try handle.synchronize() }
    }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}
