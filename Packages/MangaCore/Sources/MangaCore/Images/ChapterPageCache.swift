import Foundation
import CoreGraphics

/// Preloaded chapters: every page's encoded bytes on disk, one folder per
/// chapter, plus small decoded thumbnails in memory. Which chapters stay is
/// `ChapterRetention` (the open chapter and the two opened before it, plus
/// the next chapter once it preloads). See docs/PRELOADING.md.
///
/// Why disk for pages: a decoded full-screen page is 8 MB or more (4K
/// even more), so holding a whole chapter decoded would take hundreds of
/// MB, more than Apple TV gives an app. Encoded pages are a few hundred KB,
/// decode in a few milliseconds when they come on screen, and the reader's
/// usual ±2 spread preload still keeps the neighbors decoded.
///
/// Pages of chapters it doesn't know go to `DiskImageCache` as before;
/// `ImagePipeline` asks this cache first.
public final class ChapterPageCache: @unchecked Sendable {
    /// `Library/Caches/ChapterPages`.
    public static var defaultDirectory: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("ChapterPages", isDirectory: true)
    }

    /// Where a guest's chapters go: temporary, emptied when the guest
    /// session starts and ends, and at every launch.
    static var ephemeralDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ChapterPagesGuest", isDirectory: true)
    }

    private let lock = NSLock()
    private let fm = FileManager.default
    private let persistentDirectory: URL
    private var directory: URL
    private let othersBeforeEviction: Int
    private(set) var isEphemeral = false

    private var retention: ChapterRetention
    /// Page file name (hash of the URL's cache key) → its chapter.
    private var members: [String: ChapterCacheKey] = [:]
    /// Bytes on disk per chapter.
    private var bytes: [ChapterCacheKey: Int] = [:]
    /// Pages on disk per chapter.
    private var pageCounts: [ChapterCacheKey: Int] = [:]
    private var thumbnails: [ChapterCacheKey: [String: LoadedImage]] = [:]
    private var thumbnailBytes = 0

    /// Bytes of pages kept on disk. Lowering it drops older chapters.
    public var limit: Int {
        get { lock.withLock { _limit } }
        set { lock.withLock { _limit = max(0, newValue); trimLocked(protecting: nil) } }
    }
    private var _limit: Int
    /// Bytes of decoded thumbnails kept in memory.
    public let thumbnailLimit: Int

    public init(directory: URL = ChapterPageCache.defaultDirectory, limit: Int = 500 * 1024 * 1024,
                thumbnailLimit: Int = 64 * 1024 * 1024,
                othersBeforeEviction: Int = ChapterRetention.defaultOthersBeforeEviction) {
        self.persistentDirectory = directory
        self.directory = directory
        self._limit = limit
        self.thumbnailLimit = thumbnailLimit
        self.othersBeforeEviction = othersBeforeEviction
        self.retention = ChapterRetention(othersBeforeEviction: othersBeforeEviction)
        try? fm.removeItem(at: Self.ephemeralDirectory)
        lock.withLock { loadStateLocked() }
    }

    // MARK: Chapters

    /// The reader opened a chapter. Its pages are cached from now on, and
    /// chapters opened 3 different chapters ago are removed.
    public func open(_ key: ChapterCacheKey, pages: [URL]) {
        lock.withLock {
            register(key, pages: pages)
            for old in retention.open(key) { removeLocked(old) }
            saveStateLocked()
        }
    }

    /// The next chapter starts preloading. It doesn't count as opened.
    public func setUpcoming(_ key: ChapterCacheKey, pages: [URL]) {
        lock.withLock {
            register(key, pages: pages)
            for old in retention.setUpcoming(key) { removeLocked(old) }
            saveStateLocked()
        }
    }

    /// Chapters being kept, open one first.
    public var keptChapters: [ChapterCacheKey] { lock.withLock { retention.kept } }
    public var currentChapter: ChapterCacheKey? { lock.withLock { retention.current } }

    /// Whether `url` belongs to a kept chapter.
    public func isMember(_ url: URL) -> Bool {
        lock.withLock { members[name(url)].map(retention.contains) ?? false }
    }

    /// Whether the page's bytes are on disk.
    public func contains(_ url: URL) -> Bool {
        lock.withLock { fileURLLocked(name(url)).map { fm.fileExists(atPath: $0.path) } ?? false }
    }

    /// Pages of `key` on disk.
    public func storedPages(_ key: ChapterCacheKey) -> Int { lock.withLock { pageCounts[key] ?? 0 } }

    /// Average page size of a chapter, once it has some pages.
    public func averagePageBytes(_ key: ChapterCacheKey) -> Int? {
        lock.withLock {
            guard let n = pageCounts[key], n > 0 else { return nil }
            return (bytes[key] ?? 0) / n
        }
    }

    /// Room left under the limit.
    public var freeBytes: Int { lock.withLock { max(0, _limit - totalLocked) } }

    /// Bytes on disk.
    public var usage: Int { lock.withLock { totalLocked } }

    // MARK: Pages (ImagePipeline)

    func data(for cacheKey: String) -> Data? {
        lock.withLock {
            guard let file = fileURLLocked(DiskImageCache.fileName(for: cacheKey)) else { return nil }
            return try? Data(contentsOf: file)
        }
    }

    /// Stores a page of a kept chapter. False when the page isn't one of
    /// theirs or doesn't fit (the caller then uses the general disk cache).
    @discardableResult
    func store(_ data: Data, for cacheKey: String) -> Bool {
        lock.withLock {
            let file = DiskImageCache.fileName(for: cacheKey)
            guard let chapter = members[file], retention.contains(chapter) else { return false }
            let url = chapterDirectory(chapter).appendingPathComponent(file)
            if fm.fileExists(atPath: url.path) { return true }
            while totalLocked + data.count > _limit {
                guard let victim = retention.evictionCandidate(toMakeRoomFor: chapter) else { return false }
                removeLocked(victim)
                retention.remove(victim)
                saveStateLocked()
            }
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard (try? data.write(to: url, options: .atomic)) != nil else { return false }
            bytes[chapter, default: 0] += data.count
            pageCounts[chapter, default: 0] += 1
            return true
        }
    }

    // MARK: Thumbnails

    func thumbnail(for cacheKey: String) -> LoadedImage? {
        lock.withLock {
            guard let chapter = members[DiskImageCache.fileName(for: cacheKey)] else { return nil }
            return thumbnails[chapter]?[cacheKey]
        }
    }

    func storeThumbnail(_ image: LoadedImage, for cacheKey: String) {
        lock.withLock {
            guard let chapter = members[DiskImageCache.fileName(for: cacheKey)], retention.contains(chapter),
                  thumbnails[chapter]?[cacheKey] == nil else { return }
            let cost = Self.cost(image)
            // Make room from the chapters read longest ago; the open and
            // upcoming chapters' thumbnails are never dropped for others.
            while thumbnailBytes + cost > thumbnailLimit {
                let older = retention.opened.dropFirst().reversed().first { thumbnails[$0] != nil && $0 != chapter }
                guard let older else { return }
                dropThumbnailsLocked(older)
            }
            thumbnails[chapter, default: [:]][cacheKey] = image
            thumbnailBytes += cost
        }
    }

    /// Thumbnails in memory (bytes). For tests and the debug overlay.
    public var thumbnailUsage: Int { lock.withLock { thumbnailBytes } }

    /// Memory warning: keep only the open and upcoming chapters' thumbnails.
    public func dropOlderThumbnails() {
        lock.withLock {
            let keep = Set([retention.current, retention.upcoming].compactMap { $0 })
            for key in thumbnails.keys where !keep.contains(key) { dropThumbnailsLocked(key) }
        }
    }

    // MARK: Whole cache

    /// Removes every preloaded page and thumbnail.
    public func removeAll() {
        lock.withLock {
            try? fm.removeItem(at: directory)
            resetLocked()
        }
    }

    /// Guest sessions: while on, chapters go to a temporary folder that is
    /// emptied when the guest starts and ends (and at launch), and nothing
    /// a guest opened changes the owner's kept chapters.
    public func setEphemeral(_ on: Bool) {
        lock.withLock {
            guard on != isEphemeral else { return }
            try? fm.removeItem(at: Self.ephemeralDirectory)
            isEphemeral = on
            directory = on ? Self.ephemeralDirectory : persistentDirectory
            resetLocked()
            if !on { loadStateLocked() }
        }
    }

    // MARK: Private (under lock)

    private func name(_ url: URL) -> String { DiskImageCache.fileName(for: ImagePipeline.cacheKey(url)) }

    private var totalLocked: Int { bytes.values.reduce(0, +) }

    private func register(_ key: ChapterCacheKey, pages: [URL]) {
        for url in pages { members[name(url)] = key }
    }

    private func chapterDirectory(_ key: ChapterCacheKey) -> URL {
        directory.appendingPathComponent(DiskImageCache.fileName(for: key.description), isDirectory: true)
    }

    private func fileURLLocked(_ file: String) -> URL? {
        guard let chapter = members[file], retention.contains(chapter) else { return nil }
        let url = chapterDirectory(chapter).appendingPathComponent(file)
        return fm.fileExists(atPath: url.path) ? url : nil
    }

    private func removeLocked(_ key: ChapterCacheKey) {
        try? fm.removeItem(at: chapterDirectory(key))
        bytes[key] = nil
        pageCounts[key] = nil
        dropThumbnailsLocked(key)
        members = members.filter { $0.value != key }
    }

    private func dropThumbnailsLocked(_ key: ChapterCacheKey) {
        guard let dropped = thumbnails.removeValue(forKey: key) else { return }
        thumbnailBytes -= dropped.values.reduce(0) { $0 + Self.cost($1) }
    }

    private func resetLocked() {
        retention = ChapterRetention(othersBeforeEviction: othersBeforeEviction)
        members = [:]
        bytes = [:]
        pageCounts = [:]
        thumbnails = [:]
        thumbnailBytes = 0
    }

    /// Drops chapters until the pages fit under the limit, oldest first,
    /// never `protecting`, and the open chapter last.
    private func trimLocked(protecting: ChapterCacheKey?) {
        while totalLocked > _limit {
            let order = Array(retention.opened.dropFirst().reversed()) + [retention.upcoming].compactMap { $0 }
                + [retention.current].compactMap { $0 }
            guard let victim = order.first(where: { $0 != protecting && bytes[$0] != nil }) else { return }
            removeLocked(victim)
            retention.remove(victim)
        }
        saveStateLocked()
    }

    private struct SavedState: Codable {
        var retention: ChapterRetention
    }

    private var stateURL: URL { directory.appendingPathComponent("state.json") }

    private func saveStateLocked() {
        guard !isEphemeral else { return }
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(SavedState(retention: retention)) {
            try? data.write(to: stateURL, options: .atomic)
        }
    }

    /// Reads which chapters were kept and how much they hold; removes
    /// folders no kept chapter owns (a crash mid-eviction, an old limit).
    private func loadStateLocked() {
        if let data = try? Data(contentsOf: stateURL),
           let saved = try? JSONDecoder().decode(SavedState.self, from: data),
           saved.retention.capacity == othersBeforeEviction {
            retention = saved.retention
        }
        let kept = Dictionary(retention.kept.map { (DiskImageCache.fileName(for: $0.description), $0) },
                              uniquingKeysWith: { a, _ in a })
        let folders = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for folder in folders where folder.lastPathComponent != "state.json" {
            guard let key = kept[folder.lastPathComponent] else {
                try? fm.removeItem(at: folder)
                continue
            }
            let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            bytes[key] = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            pageCounts[key] = files.count
            // Pages are found again once the chapter opens and lists them.
            for file in files { members[file.lastPathComponent] = key }
        }
        trimLocked(protecting: nil)
    }

    private static func cost(_ image: LoadedImage) -> Int { image.cgImage.bytesPerRow * image.cgImage.height }
}

/// Whether a decoded image is big enough to draw at `target` with `.fit`
/// without looking soft. Used to serve preloaded thumbnails to the scrubber
/// and the slider preview, whose sizes differ a little.
func thumbnailCovers(_ image: LoadedImage, target: CGSize?, scaling: ImageScaling) -> Bool {
    guard scaling == .fit, let target else { return false }
    let w0 = image.pixelSize.width, h0 = image.pixelSize.height
    guard w0 > 0, h0 > 0 else { return false }
    let sw = target.width > 0 && target.width.isFinite ? Double(target.width) / w0 : .infinity
    let sh = target.height > 0 && target.height.isFinite ? Double(target.height) / h0 : .infinity
    let scale = min(sw, sh, 1)
    guard scale.isFinite else { return false }
    // 2% slack for rounding.
    return Double(image.cgImage.height) >= h0 * scale * 0.98
}
