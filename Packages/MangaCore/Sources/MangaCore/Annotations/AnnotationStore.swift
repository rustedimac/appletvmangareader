import Foundation

/// Where annotations are kept: a book's index plus one ink blob per layer
/// and page. The ink is PencilKit's own drawing data, in page units
/// (`PageInk`); this package never looks inside it.
///
/// Annotations stay on the device. They are never sent to a manga server.
public protocol AnnotationStoring: AnyObject, Sendable {
    func book(_ key: AnnotationBookKey, profile: UUID) -> AnnotationBook?
    /// Saves the index. An index with no layers removes the book.
    func save(_ book: AnnotationBook, profile: UUID)
    func ink(_ key: AnnotationBookKey, profile: UUID, layer: UUID, page: Int) -> Data?
    /// Saves a page's ink (nil removes it).
    func setInk(_ data: Data?, _ key: AnnotationBookKey, profile: UUID, layer: UUID, page: Int)
    /// Removes a layer's ink on every page.
    func removeInk(_ key: AnnotationBookKey, profile: UUID, layer: UUID)
    func removeBook(_ key: AnnotationBookKey, profile: UUID)
    /// Removes everything a profile annotated (the profile was deleted).
    func removeProfile(_ profile: UUID)
    /// Every annotated book of a profile.
    func books(profile: UUID) -> [AnnotationBook]
}

/// Annotations as files:
///
///     <root>/<profile>/<book folder>/book.json
///     <root>/<profile>/<book folder>/<layer>/<page>.ink
///
/// Ink is too big for the app's saved state (one JSON blob, rewritten on
/// every change, and on Apple TV limited to about 1 MB), so it gets files.
/// Writes are atomic: a page's ink is either the old or the new drawing.
public final class FileAnnotationStore: AnnotationStoring, @unchecked Sendable {
    public static let indexName = "book.json"
    public static let inkExtension = "ink"

    public let root: URL
    private let files = FileManager()
    private let lock = NSLock()

    public init(root: URL) {
        self.root = root
    }

    /// `Application Support/Annotations`, where the app keeps them.
    public static func defaultRoot() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        return base.appendingPathComponent("Annotations", isDirectory: true)
    }

    private func profileFolder(_ profile: UUID) -> URL {
        root.appendingPathComponent(profile.uuidString, isDirectory: true)
    }

    private func bookFolder(_ key: AnnotationBookKey, _ profile: UUID) -> URL {
        profileFolder(profile).appendingPathComponent(key.folderName, isDirectory: true)
    }

    private func inkURL(_ key: AnnotationBookKey, _ profile: UUID, _ layer: UUID, _ page: Int) -> URL {
        bookFolder(key, profile).appendingPathComponent(layer.uuidString, isDirectory: true)
            .appendingPathComponent("\(page).\(Self.inkExtension)")
    }

    private func readIndex(_ folder: URL) -> AnnotationBook? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(Self.indexName)) else { return nil }
        return try? Self.decoder.decode(AnnotationBook.self, from: data)
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    static let decoder = JSONDecoder()

    public func book(_ key: AnnotationBookKey, profile: UUID) -> AnnotationBook? {
        lock.lock(); defer { lock.unlock() }
        // Two books can't share a folder unless their keys hash alike; then
        // the folder belongs to whichever got there first.
        guard let book = readIndex(bookFolder(key, profile)), book.key == key else { return nil }
        return book
    }

    public func save(_ book: AnnotationBook, profile: UUID) {
        lock.lock(); defer { lock.unlock() }
        let folder = bookFolder(book.key, profile)
        if book.isEmpty {
            try? files.removeItem(at: folder)
            return
        }
        if let existing = readIndex(folder), existing.key != book.key { return }
        guard let data = try? Self.encoder.encode(book) else { return }
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appendingPathComponent(Self.indexName), options: .atomic)
    }

    public func ink(_ key: AnnotationBookKey, profile: UUID, layer: UUID, page: Int) -> Data? {
        lock.lock(); defer { lock.unlock() }
        return try? Data(contentsOf: inkURL(key, profile, layer, page))
    }

    public func setInk(_ data: Data?, _ key: AnnotationBookKey, profile: UUID, layer: UUID, page: Int) {
        lock.lock(); defer { lock.unlock() }
        let url = inkURL(key, profile, layer, page)
        guard let data else {
            try? files.removeItem(at: url)
            return
        }
        try? files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    public func removeInk(_ key: AnnotationBookKey, profile: UUID, layer: UUID) {
        lock.lock(); defer { lock.unlock() }
        try? files.removeItem(at: bookFolder(key, profile).appendingPathComponent(layer.uuidString, isDirectory: true))
    }

    public func removeBook(_ key: AnnotationBookKey, profile: UUID) {
        lock.lock(); defer { lock.unlock() }
        let folder = bookFolder(key, profile)
        if let existing = readIndex(folder), existing.key != key { return }
        try? files.removeItem(at: folder)
    }

    public func removeProfile(_ profile: UUID) {
        lock.lock(); defer { lock.unlock() }
        try? files.removeItem(at: profileFolder(profile))
    }

    /// Removes what every profile annotated in a removed server's books. A
    /// book whose index can't be read stays: nothing says whose it is.
    public func removeServer(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        func folders(in url: URL) -> [URL] {
            (try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        }
        for book in folders(in: root).flatMap(folders) where readIndex(book)?.key.series.serverID == id {
            try? files.removeItem(at: book)
        }
    }

    public func books(profile: UUID) -> [AnnotationBook] {
        lock.lock(); defer { lock.unlock() }
        let folders = (try? files.contentsOfDirectory(at: profileFolder(profile), includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap(readIndex).sorted { $0.key.storageKey < $1.key.storageKey }
    }
}

/// Annotations that are never written anywhere: a guest session's, and
/// tests'. Gone when the store is.
public final class MemoryAnnotationStore: AnnotationStoring, @unchecked Sendable {
    private struct BookID: Hashable {
        var profile: UUID
        var key: AnnotationBookKey
    }

    private struct InkID: Hashable {
        var book: BookID
        var layer: UUID
        var page: Int
    }

    private var indexes: [BookID: AnnotationBook] = [:]
    private var inks: [InkID: Data] = [:]
    private let lock = NSLock()

    public init() {}

    public func book(_ key: AnnotationBookKey, profile: UUID) -> AnnotationBook? {
        lock.lock(); defer { lock.unlock() }
        return indexes[BookID(profile: profile, key: key)]
    }

    public func save(_ book: AnnotationBook, profile: UUID) {
        lock.lock(); defer { lock.unlock() }
        let id = BookID(profile: profile, key: book.key)
        if book.isEmpty {
            indexes[id] = nil
            inks = inks.filter { $0.key.book != id }
        } else {
            indexes[id] = book
        }
    }

    public func ink(_ key: AnnotationBookKey, profile: UUID, layer: UUID, page: Int) -> Data? {
        lock.lock(); defer { lock.unlock() }
        return inks[InkID(book: BookID(profile: profile, key: key), layer: layer, page: page)]
    }

    public func setInk(_ data: Data?, _ key: AnnotationBookKey, profile: UUID, layer: UUID, page: Int) {
        lock.lock(); defer { lock.unlock() }
        inks[InkID(book: BookID(profile: profile, key: key), layer: layer, page: page)] = data
    }

    public func removeInk(_ key: AnnotationBookKey, profile: UUID, layer: UUID) {
        lock.lock(); defer { lock.unlock() }
        let id = BookID(profile: profile, key: key)
        inks = inks.filter { !($0.key.book == id && $0.key.layer == layer) }
    }

    public func removeBook(_ key: AnnotationBookKey, profile: UUID) {
        lock.lock(); defer { lock.unlock() }
        let id = BookID(profile: profile, key: key)
        indexes[id] = nil
        inks = inks.filter { $0.key.book != id }
    }

    public func removeProfile(_ profile: UUID) {
        lock.lock(); defer { lock.unlock() }
        indexes = indexes.filter { $0.key.profile != profile }
        inks = inks.filter { $0.key.book.profile != profile }
    }

    public func books(profile: UUID) -> [AnnotationBook] {
        lock.lock(); defer { lock.unlock() }
        return indexes.filter { $0.key.profile == profile }.values.sorted { $0.key.storageKey < $1.key.storageKey }
    }
}

/// One open book's annotations: the index in memory, with every change
/// written through to the store. The reader holds one per chapter.
public struct AnnotationSession: Sendable {
    public let store: any AnnotationStoring
    public let profile: UUID
    public private(set) var book: AnnotationBook

    /// Opens (or starts) a book's annotations. Nothing is written until
    /// the first layer exists.
    public init(store: any AnnotationStoring, profile: UUID, key: AnnotationBookKey, seriesTitle: String = "",
                chapterTitle: String = "", pageCount: Int? = nil, now: Date = Date()) {
        self.store = store
        self.profile = profile
        if var saved = store.book(key, profile: profile) {
            if !seriesTitle.isEmpty { saved.seriesTitle = seriesTitle }
            if !chapterTitle.isEmpty { saved.chapterTitle = chapterTitle }
            book = saved
        } else {
            book = AnnotationBook(key: key, seriesTitle: seriesTitle, chapterTitle: chapterTitle,
                                  pageCount: pageCount, now: now)
        }
    }

    private func persist() { store.save(book, profile: profile) }

    /// Changes the index and saves it.
    public mutating func update(_ change: (inout AnnotationBook) -> Void) {
        let before = book
        change(&book)
        if book != before { persist() }
    }

    public func ink(layer: UUID, page: Int) -> Data? {
        guard book.hasInk(layer: layer, page: page) else { return nil }
        return store.ink(book.key, profile: profile, layer: layer, page: page)
    }

    /// Saves the active layer's ink for a page, making the first layer if
    /// needed. Empty ink (nil) clears the page. Returns the layer written.
    @discardableResult
    public mutating func setInk(_ data: Data?, page: Int, pageSize: PageSize? = nil, pageCount: Int? = nil,
                                now: Date = Date()) -> UUID? {
        if data == nil, book.activeLayer == nil { return nil }
        let layer = book.layerForDrawing(now: now).id
        setInk(data, layer: layer, page: page, pageSize: pageSize, pageCount: pageCount, now: now)
        return layer
    }

    public mutating func setInk(_ data: Data?, layer: UUID, page: Int, pageSize: PageSize? = nil,
                                pageCount: Int? = nil, now: Date = Date()) {
        guard book.layer(layer) != nil else { return }
        if data != nil, book.annotatedPages.isEmpty, let pageCount { book.pageCount = pageCount }
        book.noteInk(layer: layer, page: page, hasInk: data != nil, pageSize: pageSize, now: now)
        store.setInk(data, book.key, profile: profile, layer: layer, page: page)
        persist()
    }

    /// Deletes a layer and all its ink.
    public mutating func deleteLayer(_ id: UUID, now: Date = Date()) {
        guard book.layer(id) != nil else { return }
        book.deleteLayer(id, now: now)
        store.removeInk(book.key, profile: profile, layer: id)
        persist()
    }
}
