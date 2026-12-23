import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// A file on a share, read on demand in blocks for C libraries that read
/// synchronously: CoreGraphics drawing a PDF's first page
/// (`BookCovers.pdfCover`) and libarchive finding a RAR or 7z archive's
/// first page (`LibArchive.coverAndComicInfo(_:)`). Each miss fetches the
/// missing blocks (at least `minimumRead` bytes) with one ranged read and
/// keeps them, so only the parts the library looks at cross the network:
/// a 7z's header at the end of the file and its first page, a PDF's
/// cross-reference table and page 1.
///
/// Once `limit` bytes have been read, or a read fails, every further read
/// comes back empty, which the library takes as the end of the file.
///
/// Reads block the calling thread, so use it only inside `blocking`.
final class ShareReader: @unchecked Sendable {
    typealias Reader = @Sendable (Range<Int>) async throws -> Data

    let size: Int
    let limit: Int
    let minimumRead: Int
    let read: Reader
    static let blockSize = 128 * 1024

    private let lock = NSLock()
    private var blocks: [Int: Data] = [:]
    private var _bytesRead = 0
    /// Reads have stopped: one failed (`readError`) or `limit` was reached.
    /// For the thread doing the reads, once it's done.
    private(set) var failed = false
    private(set) var readError: Error?

    init(size: Int, limit: Int, minimumRead: Int = ShareReader.blockSize, read: @escaping Reader) {
        self.size = min(size, 1 << 50) // More than any file; the block sums can't overflow.
        self.limit = limit
        self.minimumRead = max(Self.blockSize, minimumRead)
        self.read = read
    }

    /// Bytes fetched so far.
    var bytesRead: Int {
        lock.lock()
        defer { lock.unlock() }
        return _bytesRead
    }

    /// Copies up to `count` bytes from `position` into `buffer`; returns
    /// how many were copied (0 past the end, after a failed read, or past
    /// the limit).
    func copy(into buffer: UnsafeMutableRawPointer, position: Int, count: Int) -> Int {
        lock.lock()
        defer { lock.unlock() }
        guard position >= 0, position < size, count > 0, !failed else { return 0 }
        let end = min(size, position + count)
        let bs = Self.blockSize
        let firstBlock = position / bs, lastBlock = (end - 1) / bs
        let lastFileBlock = (size - 1) / bs
        let readAheadBlocks = minimumRead / bs
        // Fetch every missing run of blocks with one read each, reading
        // ahead to `minimumRead` for libraries that read in small pieces.
        var b = firstBlock
        while b <= lastBlock {
            guard blocks[b] == nil else { b += 1; continue }
            var runEnd = b
            while runEnd + 1 <= min(lastFileBlock, max(lastBlock, b + readAheadBlocks - 1)), blocks[runEnd + 1] == nil {
                runEnd += 1
            }
            let start = b * bs, stop = min(size, (runEnd + 1) * bs)
            guard _bytesRead + (stop - start) <= limit else {
                failed = true
                return 0
            }
            let data: Data
            do {
                data = try fetch(start..<stop)
                guard data.count == stop - start else { throw FolderError("The file ended early.") }
            } catch {
                failed = true
                readError = error
                return 0
            }
            _bytesRead += data.count
            for block in b...runEnd {
                let lo = block * bs - start, hi = min(data.count, lo + bs)
                blocks[block] = data.subdata(in: lo..<hi)
            }
            b = runEnd + 1
        }
        var copied = 0
        for block in firstBlock...lastBlock {
            guard let data = blocks[block] else { break }
            let blockStart = block * bs
            let from = max(position, blockStart) - blockStart
            let to = min(end, blockStart + data.count) - blockStart
            guard to > from else { continue }
            data.withUnsafeBytes { raw in
                (buffer + copied).copyMemory(from: raw.baseAddress! + from, byteCount: to - from)
            }
            copied += to - from
        }
        return copied
    }

    private func fetch(_ range: Range<Int>) throws -> Data {
        final class Box: @unchecked Sendable { var result: Result<Data, Error> = .failure(CancellationError()) }
        let box = Box()
        let done = DispatchSemaphore(value: 0)
        let read = self.read
        Task.detached {
            do { box.result = .success(try await read(range)) } catch { box.result = .failure(error) }
            done.signal()
        }
        done.wait()
        return try box.result.get()
    }

    // MARK: Running blocking work

    /// Covers made at once. Each holds a thread while it waits on the
    /// share, so this also caps blocked threads.
    private static let gate = DispatchSemaphore(value: 3)
    private static let queue = DispatchQueue(label: "MangaCore.ShareReader", qos: .utility, attributes: .concurrent)

    /// Runs `work`, which reads `ShareReader`s, on a dispatch queue: its
    /// reads wait for async reads from the share, and that wait must never
    /// hold one of Swift concurrency's few threads.
    static func blocking<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async {
                gate.wait()
                defer { gate.signal() }
                continuation.resume(returning: work())
            }
        }
    }

    #if canImport(CoreGraphics)
    /// A CoreGraphics data provider reading through this file.
    func makeProvider() -> CGDataProvider? {
        var callbacks = CGDataProviderDirectCallbacks(
            version: 0, getBytePointer: nil, releaseBytePointer: nil,
            getBytesAtPosition: { info, buffer, position, count in
                guard let info else { return 0 }
                let file = Unmanaged<ShareReader>.fromOpaque(info).takeUnretainedValue()
                return file.copy(into: buffer, position: Int(position), count: count)
            },
            releaseInfo: { info in
                guard let info else { return }
                Unmanaged<ShareReader>.fromOpaque(info).release()
            })
        let info = Unmanaged.passRetained(self).toOpaque()
        guard let provider = CGDataProvider(directInfo: info, size: off_t(size), callbacks: &callbacks) else {
            Unmanaged<ShareReader>.fromOpaque(info).release()
            return nil
        }
        return provider
    }
    #endif
}
