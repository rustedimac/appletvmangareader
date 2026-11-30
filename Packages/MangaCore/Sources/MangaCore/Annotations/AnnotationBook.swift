import Foundation

/// One annotation overlay of a book: a named sheet of ink over its pages
/// that can be shown or hidden on its own.
public struct AnnotationLayer: Codable, Hashable, Identifiable, Sendable {
    /// Longest layer name, the app's shared limit for short names.
    public static let nameLimit = 32

    public var id: UUID
    public var name: String
    public var isVisible: Bool
    public var createdAt: Date
    /// When the name or visibility last changed (ink has its own dates).
    public var modifiedAt: Date

    public init(id: UUID = UUID(), name: String, isVisible: Bool = true, createdAt: Date = Date(),
                modifiedAt: Date? = nil) {
        self.id = id
        self.name = AnnotationLayer.cleanName(name) ?? "Layer"
        self.isVisible = isVisible
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
    }

    /// A name trimmed and cut to the limit; nil when nothing is left.
    public static func cleanName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(nameLimit))
    }

    private enum CodingKeys: String, CodingKey { case id, name, isVisible, createdAt, modifiedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = AnnotationLayer.cleanName(c.tolerant(.name, default: "")) ?? "Layer"
        isVisible = c.tolerant(.isVisible, default: true)
        createdAt = c.tolerant(.createdAt, default: .distantPast)
        modifiedAt = c.tolerant(.modifiedAt, default: createdAt)
    }
}

/// What kind of mark a page holds on a layer. Only ink exists today; the
/// field is saved so highlights and notes tied to recognized text (the
/// Japanese learner features) can join later without a migration. A kind
/// this build doesn't know is kept on disk and left alone.
public struct AnnotationKind: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// Freehand PencilKit ink in page units.
    public static let ink = AnnotationKind(rawValue: "ink")

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }
}

/// What the index knows about one page's ink on one layer.
public struct PageInkInfo: Codable, Hashable, Sendable {
    public var kind: AnnotationKind
    /// When this page's ink last changed.
    public var modifiedAt: Date
    /// The page image's size in pixels when the ink was made, so a changed
    /// file can be noticed and exports know the page's shape.
    public var pageSize: PageSize?

    public init(kind: AnnotationKind = .ink, modifiedAt: Date = Date(), pageSize: PageSize? = nil) {
        self.kind = kind
        self.modifiedAt = modifiedAt
        self.pageSize = pageSize
    }

    private enum CodingKeys: String, CodingKey { case kind, modifiedAt, pageSize }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = c.tolerant(.kind, default: .ink)
        modifiedAt = c.tolerant(.modifiedAt, default: .distantPast)
        pageSize = c.tolerant(.pageSize)
    }
}

/// Which book annotations belong to: one chapter or volume of a series on
/// a server.
public struct AnnotationBookKey: Codable, Hashable, Sendable {
    public var series: SeriesRef
    public var chapterID: String

    public init(series: SeriesRef, chapterID: String) {
        self.series = series
        self.chapterID = chapterID
    }

    /// "<server>|<series>|<chapter>", the id used in sync record keys.
    public var storageKey: String { "\(series.storageKey)|\(chapterID)" }

    /// A short, stable name that is safe as a folder name.
    public var folderName: String {
        // FNV-1a, 64 bit: stable across launches and platforms (unlike
        // `hashValue`) and needs no crypto library.
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in storageKey.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }
}

/// The index of one book's annotations for one profile: its layers and
/// which pages have ink on each. The ink itself is stored beside it, one
/// blob per layer and page (`AnnotationStoring`).
public struct AnnotationBook: Codable, Hashable, Sendable {
    public static let currentVersion = 1
    /// At most this many layers per book.
    public static let layerLimit = 3

    public var version: Int
    public var key: AnnotationBookKey
    /// In the order they were made; later layers draw on top.
    public private(set) var layers: [AnnotationLayer]
    /// The layer new ink goes to.
    public private(set) var activeLayerID: UUID?
    /// Off hides every layer without changing each layer's own switch.
    public var showsAnnotations: Bool
    /// layer id → page index (as a string, for JSON) → what's there.
    public private(set) var pages: [String: [String: PageInkInfo]]
    /// The book's page count when annotating began.
    public var pageCount: Int?
    /// Series and chapter titles, so lists and exports can name the book
    /// without asking the server.
    public var seriesTitle: String
    public var chapterTitle: String
    /// When the layer list or the master switch last changed.
    public var modifiedAt: Date

    public init(key: AnnotationBookKey, seriesTitle: String = "", chapterTitle: String = "",
                pageCount: Int? = nil, now: Date = Date()) {
        version = Self.currentVersion
        self.key = key
        layers = []
        activeLayerID = nil
        showsAnnotations = true
        pages = [:]
        self.pageCount = pageCount
        self.seriesTitle = seriesTitle
        self.chapterTitle = chapterTitle
        modifiedAt = now
    }

    private enum CodingKeys: String, CodingKey {
        case version, key, layers, activeLayerID, showsAnnotations, pages, pageCount, seriesTitle, chapterTitle
        case modifiedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = c.tolerant(.version, default: Self.currentVersion)
        key = try c.decode(AnnotationBookKey.self, forKey: .key)
        let read: [AnnotationLayer] = c.tolerantArray(.layers)
        layers = Array(read.prefix(Self.layerLimit))
        let ids = Set(layers.map(\.id))
        let active: UUID? = c.tolerant(.activeLayerID)
        activeLayerID = active.flatMap { ids.contains($0) ? $0 : nil } ?? layers.first?.id
        showsAnnotations = c.tolerant(.showsAnnotations, default: true)
        let all: [String: [String: PageInkInfo]] = c.tolerant(.pages, default: [:])
        pages = all.filter { UUID(uuidString: $0.key).map(ids.contains) ?? false }
        pageCount = c.tolerant(.pageCount)
        seriesTitle = c.tolerant(.seriesTitle, default: "")
        chapterTitle = c.tolerant(.chapterTitle, default: "")
        modifiedAt = c.tolerant(.modifiedAt, default: .distantPast)
    }

    // MARK: Reading

    public var canAddLayer: Bool { layers.count < Self.layerLimit }

    public var activeLayer: AnnotationLayer? { layers.first { $0.id == activeLayerID } }

    public func layer(_ id: UUID) -> AnnotationLayer? { layers.first { $0.id == id } }

    /// Layers whose ink is on screen now, bottom first.
    public var visibleLayers: [AnnotationLayer] {
        showsAnnotations ? layers.filter(\.isVisible) : []
    }

    public func hasInk(layer: UUID, page: Int) -> Bool {
        pages[layer.uuidString]?[String(page)] != nil
    }

    public func info(layer: UUID, page: Int) -> PageInkInfo? {
        pages[layer.uuidString]?[String(page)]
    }

    /// Pages with ink on a layer, in order.
    public func inkedPages(layer: UUID) -> [Int] {
        (pages[layer.uuidString] ?? [:]).keys.compactMap(Int.init).sorted()
    }

    /// Pages with ink on any layer, in order.
    public var annotatedPages: [Int] {
        Set(layers.flatMap { inkedPages(layer: $0.id) }).sorted()
    }

    /// Nothing worth keeping: no layers at all.
    public var isEmpty: Bool { layers.isEmpty }

    /// Whether the server now serves a different number of pages than when
    /// the book was annotated, so ink may sit on the wrong page.
    public func pagesMayHaveShifted(currentPageCount: Int) -> Bool {
        guard let pageCount, !annotatedPages.isEmpty else { return false }
        return pageCount != currentPageCount
    }

    // MARK: Layers

    /// "Layer 1", "Layer 2", ...: the first number no layer is using.
    public var nextLayerName: String {
        let used = Set(layers.map(\.name))
        for n in 1...(Self.layerLimit + 1) where !used.contains("Layer \(n)") { return "Layer \(n)" }
        return "Layer"
    }

    /// Adds a layer and makes it the active one. Nil at the limit.
    @discardableResult
    public mutating func addLayer(named name: String? = nil, id: UUID = UUID(), now: Date = Date()) -> AnnotationLayer? {
        guard canAddLayer else { return nil }
        let layer = AnnotationLayer(id: id, name: name.flatMap(AnnotationLayer.cleanName) ?? nextLayerName,
                                    createdAt: now)
        layers.append(layer)
        activeLayerID = layer.id
        modifiedAt = now
        return layer
    }

    /// Renames a layer. An empty name is ignored.
    @discardableResult
    public mutating func renameLayer(_ id: UUID, to name: String, now: Date = Date()) -> Bool {
        guard let i = layers.firstIndex(where: { $0.id == id }), let clean = AnnotationLayer.cleanName(name),
              layers[i].name != clean else { return false }
        layers[i].name = clean
        layers[i].modifiedAt = now
        return true
    }

    public mutating func setLayer(_ id: UUID, visible: Bool, now: Date = Date()) {
        guard let i = layers.firstIndex(where: { $0.id == id }), layers[i].isVisible != visible else { return }
        layers[i].isVisible = visible
        layers[i].modifiedAt = now
    }

    public mutating func setActiveLayer(_ id: UUID) {
        guard layers.contains(where: { $0.id == id }) else { return }
        activeLayerID = id
    }

    /// Removes a layer and its page list. The caller deletes its ink.
    /// Returns the pages that had ink.
    @discardableResult
    public mutating func deleteLayer(_ id: UUID, now: Date = Date()) -> [Int] {
        guard let i = layers.firstIndex(where: { $0.id == id }) else { return [] }
        let inked = inkedPages(layer: id)
        layers.remove(at: i)
        pages[id.uuidString] = nil
        if activeLayerID == id {
            // The neighbour that took its place, else the one before.
            activeLayerID = layers.indices.contains(i) ? layers[i].id : layers.last?.id
        }
        modifiedAt = now
        return inked
    }

    /// The layer a new stroke goes to. Makes the first layer when there is
    /// none, and shows the active layer (and annotations as a whole) when
    /// hidden: nobody should draw ink they can't see.
    public mutating func layerForDrawing(now: Date = Date()) -> AnnotationLayer {
        if layers.isEmpty { addLayer(now: now) }
        if activeLayer == nil { activeLayerID = layers.first?.id }
        if !showsAnnotations {
            showsAnnotations = true
            modifiedAt = now
        }
        if let id = activeLayerID { setLayer(id, visible: true, now: now) }
        return activeLayer ?? layers[0]
    }

    // MARK: Pages

    /// Records that a page has ink on a layer (or, with `hasInk` false,
    /// that it was cleared).
    public mutating func noteInk(layer: UUID, page: Int, hasInk: Bool, pageSize: PageSize? = nil,
                                 now: Date = Date()) {
        guard layers.contains(where: { $0.id == layer }), page >= 0 else { return }
        var layerPages = pages[layer.uuidString] ?? [:]
        if hasInk {
            let old = layerPages[String(page)]
            layerPages[String(page)] = PageInkInfo(kind: old?.kind ?? .ink, modifiedAt: now,
                                                   pageSize: pageSize ?? old?.pageSize)
        } else {
            layerPages[String(page)] = nil
        }
        pages[layer.uuidString] = layerPages.isEmpty ? nil : layerPages
    }
}
