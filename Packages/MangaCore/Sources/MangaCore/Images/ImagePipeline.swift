import Foundation
import CoreGraphics
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(UIKit)
import UIKit
#endif

/// Loads cover and page images for every screen. Use `ImagePipeline.shared`
/// (the SwiftUI environment's `imagePipeline` defaults to it).
public final class ImagePipeline: ImageLoading, @unchecked Sendable {
    public static let shared = ImagePipeline(chapterCache: ChapterPageCache(limit: ChapterPreloadSettings.load().cacheLimitBytes))

    let transport: HTTPTransport
    let disk: DiskImageCache?
    /// Preloaded chapters (pages on disk, thumbnails in memory). `nil`
    /// turns chapter preloading off.
    public let chapterCache: ChapterPageCache?
    private let memory: MemoryImageCache
    private let coalescer = FetchCoalescer()
    private let limiter: DownloadLimiter
    /// Kept covers are checked one at a time, apart from `limiter`, so a
    /// server that's off never holds up what's on screen.
    private let checkLimiter = DownloadLimiter(limit: 1)
    /// Per-attempt timeout and automatic retries for downloads.
    let retryPolicy: RetryPolicy
    private let retrySleep: @Sendable (TimeInterval) async throws -> Void
    private let lock = NSLock()
    private var pixelSizes: [String: PageSize] = [:]
    private var prefetchTasks: [String: Task<Void, Never>] = [:]
    /// When each kept cover was last checked (`checkAgain`).
    private var checkedAt: [String: Date] = [:]
    private var memoryWarningObserver: NSObjectProtocol?

    /// - Parameters:
    ///   - memoryLimit: bytes of decoded images kept in memory.
    ///   - diskDirectory: where encoded images are cached; `nil` disables the disk cache.
    ///   - diskLimit: bytes kept on disk before the oldest files are removed.
    ///   - chapterCache: where preloaded chapters are kept (`nil`: none).
    ///   - maxConcurrentDownloads: parallel downloads across all servers.
    ///   - retryPolicy: time limit per download attempt and automatic
    ///     retries for timeouts, dropped connections and HTTP 5xx.
    ///   - sleep: waits between retries (tests pass one that returns at once).
    ///   - watchesMemoryPressure: empty the memory cache under system memory
    ///     pressure (tests turn it off so a busy machine can't drop entries).
    public init(transport: HTTPTransport = URLSessionTransport(session: ImagePipeline.makeSession()),
                memoryLimit: Int = 256 * 1024 * 1024,
                diskDirectory: URL? = ImagePipeline.defaultDiskDirectory,
                diskLimit: Int = 512 * 1024 * 1024,
                chapterCache: ChapterPageCache? = nil,
                maxConcurrentDownloads: Int = 6,
                retryPolicy: RetryPolicy = .images,
                sleep: @escaping @Sendable (TimeInterval) async throws -> Void = RetryPolicy.taskSleep,
                watchesMemoryPressure: Bool = true) {
        self.transport = transport
        self.retryPolicy = retryPolicy
        self.retrySleep = sleep
        self.disk = diskDirectory.map { DiskImageCache(directory: $0, limit: diskLimit) }
        self.chapterCache = chapterCache
        self.limiter = DownloadLimiter(limit: maxConcurrentDownloads)
        self.memory = MemoryImageCache(costLimit: memoryLimit, watchesMemoryPressure: watchesMemoryPressure)
        #if canImport(UIKit) && !os(watchOS)
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
        ) { [weak self] _ in self?.clearMemory() }
        #endif
    }

    deinit {
        if let memoryWarningObserver { NotificationCenter.default.removeObserver(memoryWarningObserver) }
    }

    /// Starts the fragment of a full page's URL wanted only as a small tile
    /// (a chapter grid), followed by the chapter's id. The cache keeps a
    /// small JPEG of it instead of the page, under its own key, so the
    /// reader never gets the small copy. Fragments aren't sent to the server.
    static let tileFragment = "tile-"
    /// Pixels a tile's copy still fills.
    static let tileSize = CGSize(width: 384, height: 576)

    /// `Library/Caches/ImagePipeline`.
    public static var defaultDiskDirectory: URL { DiskImageCache.defaultDirectory() }

    /// A session without URLCache (the pipeline caches itself) that allows a
    /// few parallel downloads per server.
    public static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpMaximumConnectionsPerHost = 6
        config.timeoutIntervalForRequest = 60
        return URLSession(configuration: config)
    }

    // MARK: ImageLoading

    public func load(_ url: URL, server: MangaServer, targetSize: CGSize?, scaling: ImageScaling) async throws -> LoadedImage {
        let target = Self.bucketed(targetSize)
        let key = Self.memoryKey(url, targetSize: target, scaling: scaling)
        if let hit = memory.image(forKey: key) {
            checkAgain(url, server: server)
            if ImageStats.isOn { ImageStats.served("memory", original: hit.pixelSize, decoded: hit.decodedSize, target: target) }
            return hit
        }
        if let thumb = preloadedThumbnail(url, targetSize: targetSize, scaling: scaling) {
            if ImageStats.isOn { ImageStats.served("thumbnail", original: thumb.pixelSize, decoded: thumb.decodedSize, target: target) }
            return thumb
        }
        let source = ImageStats.isOn ? statsSource(url) : ""
        let data = try await data(for: url, server: server, high: true)
        try Task.checkCancellation()
        let image = try ImageDecoder.decode(data, targetSize: target, scaling: scaling)
        store(image, key: key, url: url)
        checkAgain(url, server: server)
        if ImageStats.isOn { ImageStats.served(source, original: image.pixelSize, decoded: image.decodedSize, target: target) }
        return image
    }

    public func cachedImage(for url: URL, targetSize: CGSize?, scaling: ImageScaling) -> LoadedImage? {
        memory.image(forKey: Self.memoryKey(url, targetSize: Self.bucketed(targetSize), scaling: scaling))
            ?? preloadedThumbnail(url, targetSize: targetSize, scaling: scaling)
    }

    public func cachedImageAtAnySize(for url: URL) -> LoadedImage? {
        memory.largest(keyPrefix: "\(Self.cacheKey(url))|")
    }

    // MARK: Chapter preloading

    /// Loads one page of a chapter registered with `chapterCache` (opened or
    /// upcoming) into it: bytes on disk and, with `thumbnailSize`, a decoded
    /// thumbnail in memory. Uses a low-priority download slot, so pages on
    /// screen go first. Returns the page's original pixel size.
    @discardableResult
    public func preloadPage(_ url: URL, server: MangaServer, thumbnailSize: CGSize?) async throws -> PageSize {
        // A downloaded page is already on disk: nothing to preload or copy.
        if url.isFileURL {
            if let size = cachedPixelSize(for: url) { return size }
            guard let size = ImageDecoder.pixelSize(of: try await Self.readFile(url)) else { throw ImagePipelineError.undecodable }
            recordSize(size, url: url)
            return size
        }
        let key = Self.cacheKey(url)
        // Already done (an earlier visit to this chapter): nothing to read.
        if let chapterCache, chapterCache.contains(url) {
            let thumb = chapterCache.thumbnail(for: key)
            if thumbnailSize == nil || thumb != nil, let size = thumb?.pixelSize ?? cachedPixelSize(for: url) {
                return size
            }
        }
        var data = chapterCache?.data(for: key)
        if data == nil {
            let loaded = try await self.data(for: url, server: server, high: false)
            // From the general disk cache, or a download that landed
            // before the chapter was registered: keep it with the chapter.
            if chapterCache?.contains(url) == false { chapterCache?.store(loaded, for: key) }
            data = loaded
        }
        try Task.checkCancellation()
        guard let data else { throw ImagePipelineError.undecodable }
        if let thumbnailSize, let chapterCache, chapterCache.thumbnail(for: key) == nil {
            let thumb = try ImageDecoder.decode(data, targetSize: thumbnailSize, scaling: .fit)
            chapterCache.storeThumbnail(thumb, for: key)
            recordSize(thumb.pixelSize, url: url)
            return thumb.pixelSize
        }
        if let size = cachedPixelSize(for: url) { return size }
        guard let size = ImageDecoder.pixelSize(of: data) else { throw ImagePipelineError.undecodable }
        recordSize(size, url: url)
        return size
    }

    private func preloadedThumbnail(_ url: URL, targetSize: CGSize?, scaling: ImageScaling) -> LoadedImage? {
        guard let thumb = chapterCache?.thumbnail(for: Self.cacheKey(url)),
              thumbnailCovers(thumb, target: targetSize, scaling: scaling) else { return nil }
        return thumb
    }

    public func prefetch(_ urls: [URL], server: MangaServer, targetSize: CGSize?, onPixelSize: (@Sendable (URL, PageSize) -> Void)?) {
        for url in urls {
            let key = Self.cacheKey(url)
            lock.lock()
            defer { lock.unlock() }
            if prefetchTasks[key] != nil { continue }
            // Created under the lock so a fast finish can't run before the
            // task is registered.
            prefetchTasks[key] = Task(priority: .utility) { [weak self] in
                guard let self else { return }
                defer { self.finishPrefetch(key) }
                if let targetSize {
                    let target = Self.bucketed(targetSize)
                    let memKey = Self.memoryKey(url, targetSize: target, scaling: .fit)
                    if let hit = self.memory.image(forKey: memKey) {
                        onPixelSize?(url, hit.pixelSize)
                        return
                    }
                    guard let data = try? await self.data(for: url, server: server, high: false),
                          !Task.isCancelled,
                          let image = try? ImageDecoder.decode(data, targetSize: target, scaling: .fit) else { return }
                    self.store(image, key: memKey, url: url)
                    onPixelSize?(url, image.pixelSize)
                } else {
                    if let size = self.cachedPixelSize(for: url) {
                        onPixelSize?(url, size)
                        return
                    }
                    guard let data = try? await self.data(for: url, server: server, high: false),
                          let size = ImageDecoder.pixelSize(of: data) else { return }
                    self.recordSize(size, url: url)
                    onPixelSize?(url, size)
                }
            }
        }
    }

    public func cancelPrefetch(_ urls: [URL]) {
        lock.lock()
        let tasks = urls.compactMap { prefetchTasks.removeValue(forKey: Self.cacheKey($0)) }
        lock.unlock()
        tasks.forEach { $0.cancel() }
    }

    public func encodedData(for url: URL, server: MangaServer, high: Bool) async throws -> Data {
        try await data(for: url, server: server, high: high)
    }

    public func cachedPixelSize(for url: URL) -> PageSize? {
        lock.lock(); defer { lock.unlock() }
        return pixelSizes[Self.cacheKey(url)]
    }

    /// Drops decoded images (done automatically on a memory warning).
    /// Sizes and the disk cache are kept.
    public func clearMemory() {
        memory.removeAll()
        chapterCache?.dropOlderThumbnails()
    }

    /// Empties the memory and disk caches (a server was removed).
    public func clearAll() {
        memory.removeAll()
        disk?.removeAll()
        chapterCache?.removeAll()
    }

    /// Bytes in the disk cache.
    public var diskUsage: Int { disk?.size ?? 0 }

    // MARK: Offline downloads

    /// One page's encoded bytes for an offline download (docs/DOWNLOADS.md
    /// §4): from the preload or disk cache when a reader already loaded it,
    /// otherwise downloaded in a low-priority slot, so pages on screen go
    /// first, with the usual retries. Nothing is stored in the caches (the
    /// download keeps its own copy), and only bytes ImageIO can read are
    /// returned.
    public func downloadPage(_ url: URL, server: MangaServer) async throws -> Data {
        // Already on the device (a CBZ or PDF read here); a PDF still
        // arriving tries a page again instead of calling it missing.
        if url.isFileURL { return try await Self.readFile(url) }
        let key = Self.cacheKey(url)
        if let cached = chapterCache?.data(for: key) ?? disk?.data(for: key) { return cached }
        let data = try await retryPolicy.run(timingEachAttempt: false, sleep: retrySleep) { [self] _ in
            await limiter.acquire(key: key, high: false)
            let result: Result<Data, Error>
            do {
                try Task.checkCancellation()
                let policy = retryPolicy
                result = .success(try await RetryPolicy.withTimeout(policy.attemptTimeout) { [self] in
                    try await fetch(url, server: server)
                })
            } catch {
                result = .failure(error)
            }
            await limiter.release()
            return try result.get()
        }
        guard let size = ImageDecoder.pixelSize(of: data) else { throw ImagePipelineError.undecodable }
        recordSize(size, url: url)
        return data
    }

    /// A downloaded page's bytes, read straight from its file. PDF pages
    /// (`LocalPDFRenderer`) have no file until they're first drawn: those
    /// are drawn now, waiting on the download if the PDF is still arriving.
    static func readFile(_ url: URL) async throws -> Data {
        if let data = try? Data(contentsOf: url) { return data }
        if let drawn = try await LocalPDFRenderer.drawnPage(at: url) { return drawn }
        throw MangaError.notFound
    }

    // MARK: Internals

    /// Encoded bytes from disk, or one shared, rate-limited download.
    /// A file URL (a downloaded page) is read from its file: no transport,
    /// no download slot, and never copied into the other caches.
    func data(for url: URL, server: MangaServer, high: Bool) async throws -> Data {
        if url.isFileURL { return try await Self.readFile(url) }
        let key = Self.cacheKey(url)
        if let cached = chapterCache?.data(for: key) ?? disk?.data(for: key) { return cached }
        if high { await limiter.promote(key) }
        return try await coalescer.data(for: key) { [self] in
            if let cached = chapterCache?.data(for: key) ?? disk?.data(for: key) { return cached }
            // Each attempt holds a download slot only while it runs, and the
            // time limit starts once it has one, so waiting behind other
            // downloads never counts as a timeout.
            var data = try await retryPolicy.run(timingEachAttempt: false, sleep: self.retrySleep) { [self] _ in
                await limiter.acquire(key: key, high: high)
                let result: Result<Data, Error>
                do {
                    try Task.checkCancellation()
                    let policy = retryPolicy
                    result = .success(try await RetryPolicy.withTimeout(policy.attemptTimeout) { [self] in
                        try await fetch(url, server: server)
                    })
                } catch {
                    result = .failure(error)
                }
                await limiter.release()
                return try result.get()
            }
            if url.fragment?.hasPrefix(Self.tileFragment) == true,
               let small = try? ImageDecoder.decode(data, targetSize: Self.tileSize, scaling: .fill).cgImage.jpegData() {
                data = small
            }
            // Only keep bytes ImageIO can read, so a login page or error
            // body never gets cached as an image.
            if let size = ImageDecoder.pixelSize(of: data) {
                // Pages of a preloaded chapter live with the chapter.
                if chapterCache?.store(data, for: key) != true { disk?.store(data, for: key) }
                recordSize(size, url: url)
            }
            return data
        }
    }

    /// A cover replaced on its server keeps its address, so one kept for
    /// over a day is asked for again behind the one shown, once a day at
    /// most. What comes shows the next time the cover is drawn; a failure
    /// leaves the kept one.
    private func checkAgain(_ url: URL, server: MangaServer) {
        // A folder's addresses change with the file, and a tile is a whole
        // page on the server.
        guard url.scheme != FolderURL.scheme, url.fragment?.hasPrefix(Self.tileFragment) != true else { return }
        let key = Self.cacheKey(url)
        guard let disk, disk.isOld(key) else { return }
        let isDue = lock.withLock {
            if let last = checkedAt[key], -last.timeIntervalSinceNow < DiskImageCache.trustedFor { return false }
            checkedAt[key] = Date()
            return true
        }
        guard isDue else { return }
        Task(priority: .utility) { [self] in
            await checkLimiter.acquire(key: key, high: false)
            let fresh = try? await RetryPolicy.withTimeout(retryPolicy.attemptTimeout) { [self] in
                try await fetch(url, server: server)
            }
            await checkLimiter.release()
            guard let fresh, let size = ImageDecoder.pixelSize(of: fresh) else { return }
            disk.store(fresh, for: key)
            recordSize(size, url: url)
            memory.removeAll(forKeysStarting: key + "|")
        }
    }

    func fetch(_ url: URL, server: MangaServer) async throws -> Data {
        try await server.withImageRequest(url) { request in
            let (data, response) = try await Signposts.asyncInterval("Image download") {
                try await transport.send(request)
            }
            switch response.statusCode {
            case 200..<300: return data
            case 401, 403: throw MangaError.unauthorized
            case 404: throw MangaError.notFound
            default: throw MangaError.http(status: response.statusCode, body: String(decoding: data.prefix(200), as: UTF8.self))
            }
        }
    }

    /// Where `data(for:)` will find `url`'s bytes (`ImageStats` only).
    private func statsSource(_ url: URL) -> String {
        if url.isFileURL { return "file" }
        let key = Self.cacheKey(url)
        return chapterCache?.contains(url) == true || disk?.contains(key) == true ? "disk" : "net"
    }

    private func store(_ image: LoadedImage, key: String, url: URL) {
        let cost = image.cgImage.bytesPerRow * image.cgImage.height
        memory.set(image, forKey: key, cost: cost)
        recordSize(image.pixelSize, url: url)
    }

    private func recordSize(_ size: PageSize, url: URL) {
        lock.lock()
        pixelSizes[Self.cacheKey(url)] = size
        lock.unlock()
    }

    private func finishPrefetch(_ key: String) {
        lock.lock()
        prefetchTasks[key] = nil
        lock.unlock()
    }

    /// The URL without an `apiKey` (book pictures have one), so the cache
    /// survives key changes and different profiles share entries.
    static func cacheKey(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems, items.contains(where: { $0.name.lowercased() == "apikey" }) else {
            return url.absoluteString
        }
        let kept = items.filter { $0.name.lowercased() != "apikey" }
        components.queryItems = kept.isEmpty ? nil : kept
        return components.url?.absoluteString ?? url.absoluteString
    }

    /// Target sizes are rounded up to a multiple of 64 px so small layout
    /// changes reuse the cached decode. Unconstrained dimensions become 0.
    static func bucketed(_ size: CGSize?) -> CGSize? {
        guard let size else { return nil }
        func bucket(_ v: CGFloat) -> CGFloat {
            guard v > 0, v.isFinite else { return 0 }
            return (v / 64).rounded(.up) * 64
        }
        return CGSize(width: bucket(size.width), height: bucket(size.height))
    }

    static func memoryKey(_ url: URL, targetSize: CGSize?, scaling: ImageScaling) -> String {
        let w = Int(targetSize?.width ?? 0), h = Int(targetSize?.height ?? 0)
        return "\(cacheKey(url))|\(w)x\(h)|\(scaling == .fit ? "fit" : "fill")"
    }
}
