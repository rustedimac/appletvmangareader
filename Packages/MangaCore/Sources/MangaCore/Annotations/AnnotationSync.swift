import Foundation

public extension SyncKind {
    /// One book's annotation layers (names, visibility) for a profile.
    static let annotationBook = SyncKind("annotationBook")
    /// One page's ink on one layer.
    static let annotationInk = SyncKind("annotationInk")
}

/// Annotations as sync records, in the scheme of docs/ICLOUD.md:
///
/// - `annotationBook/<profile>/<book>`: the layer list. Newest change wins.
/// - `annotationInk/<profile>/<book>/<layer>/<page>`: one page's ink on one
///   layer. Two devices that write on different pages never conflict; on
///   the same page the newest ink wins.
///
/// Dormant: nothing calls this yet. Annotations live in files, not in
/// `AppState`, so they aren't a `SyncMapper.Domain`; the sync engine and
/// the JSON backup pick these records up when annotation sync is switched
/// on (docs/ANNOTATIONS.md). The rules are here and tested so that step is
/// only wiring.
public enum AnnotationSync {
    /// A page's ink as it travels.
    public struct InkPayload: Codable, Equatable, Sendable {
        public var kind: AnnotationKind
        public var pageSize: PageSize?
        /// PencilKit drawing data in page units.
        public var ink: Data

        public init(kind: AnnotationKind = .ink, pageSize: PageSize? = nil, ink: Data) {
            self.kind = kind
            self.pageSize = pageSize
            self.ink = ink
        }
    }

    /// CloudKit refuses records over 1 MB. Ink over this size is left out
    /// of sync until it can travel as a file attachment.
    public static let largestInk = 700_000

    static func encode<V: Encodable>(_ value: V) -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return (try? e.encode(value)) ?? Data()
    }

    public static func bookID(profile: UUID, key: AnnotationBookKey) -> String {
        "\(profile.uuidString)/\(key.storageKey)"
    }

    public static func inkID(profile: UUID, key: AnnotationBookKey, layer: UUID, page: Int) -> String {
        "\(bookID(profile: profile, key: key))/\(layer.uuidString)/\(page)"
    }

    /// Everything a profile annotated, as records keyed by `SyncRecord.key`.
    public static func records(store: any AnnotationStoring, profile: UUID, deviceID: String) -> [String: SyncRecord] {
        var out: [String: SyncRecord] = [:]
        for book in store.books(profile: profile) {
            let layerDates = book.layers.map(\.modifiedAt)
            let bookKey = SyncRecord.key(.annotationBook, bookID(profile: profile, key: book.key))
            out[bookKey] = SyncRecord(key: bookKey, kind: .annotationBook, payload: encode(book),
                                      modifiedAt: ([book.modifiedAt] + layerDates).max() ?? book.modifiedAt,
                                      deviceID: deviceID)
            for layer in book.layers {
                for page in book.inkedPages(layer: layer.id) {
                    guard let info = book.info(layer: layer.id, page: page),
                          let ink = store.ink(book.key, profile: profile, layer: layer.id, page: page),
                          ink.count <= largestInk else { continue }
                    let key = SyncRecord.key(.annotationInk,
                                             inkID(profile: profile, key: book.key, layer: layer.id, page: page))
                    out[key] = SyncRecord(key: key, kind: .annotationInk,
                                          payload: encode(InkPayload(kind: info.kind, pageSize: info.pageSize, ink: ink)),
                                          modifiedAt: info.modifiedAt, deviceID: deviceID)
                }
            }
        }
        return out
    }

    /// "<profile>/<server>|<series>|<chapter>[/<layer>/<page>]" → its parts.
    /// The chapter id may itself contain "/" or "|", so the layer and page
    /// are read from the end and the server and series from the start.
    static func parse(_ id: String, ink: Bool) -> (profile: UUID, key: AnnotationBookKey, layer: UUID?, page: Int?)? {
        guard let slash = id.firstIndex(of: "/"), let profile = UUID(uuidString: String(id[..<slash])) else { return nil }
        var rest = String(id[id.index(after: slash)...])
        var layer: UUID?
        var page: Int?
        if ink {
            guard let pageSlash = rest.lastIndex(of: "/"), let p = Int(rest[rest.index(after: pageSlash)...]) else { return nil }
            rest = String(rest[..<pageSlash])
            guard let layerSlash = rest.lastIndex(of: "/"),
                  let l = UUID(uuidString: String(rest[rest.index(after: layerSlash)...])) else { return nil }
            rest = String(rest[..<layerSlash])
            layer = l
            page = p
        }
        let parts = rest.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, let server = UUID(uuidString: String(parts[0])) else { return nil }
        let key = AnnotationBookKey(series: SeriesRef(serverID: server, seriesID: String(parts[1])),
                                    chapterID: String(parts[2]))
        return (profile, key, layer, page)
    }

    /// Applies records from another device. A record only lands when it is
    /// newer than what this device has. Returns how many changed something.
    @discardableResult
    public static func apply(_ records: [SyncRecord], to store: any AnnotationStoring) -> Int {
        var changed = 0
        // Layer lists first, so ink has a layer to land on.
        for record in records where record.kind == .annotationBook {
            guard let parsed = parse(record.id, ink: false) else { continue }
            let profile = parsed.profile, key = parsed.key
            let local = store.book(key, profile: profile)
            guard let payload = record.payload else {
                // The book's annotations were deleted elsewhere.
                if let local, localDate(local) < record.modifiedAt {
                    store.removeBook(key, profile: profile)
                    changed += 1
                }
                continue
            }
            guard var remote = try? JSONDecoder().decode(AnnotationBook.self, from: payload), remote.key == key else { continue }
            if let local {
                guard localDate(local) < record.modifiedAt else { continue }
                // Take the other device's layer list. Ink of layers it no
                // longer has goes; page lists are rebuilt from ink records,
                // so keep what this device knows for the layers that stay.
                for layer in local.layers where remote.layer(layer.id) == nil {
                    store.removeInk(key, profile: profile, layer: layer.id)
                }
                for layer in remote.layers {
                    for page in remote.inkedPages(layer: layer.id) where !local.hasInk(layer: layer.id, page: page) {
                        remote.noteInk(layer: layer.id, page: page, hasInk: false)
                    }
                    for page in local.inkedPages(layer: layer.id) {
                        if let info = local.info(layer: layer.id, page: page) {
                            remote.noteInk(layer: layer.id, page: page, hasInk: true, pageSize: info.pageSize,
                                           now: info.modifiedAt)
                        }
                    }
                }
            } else {
                // No ink has arrived yet; its records fill the page lists.
                for layer in remote.layers {
                    for page in remote.inkedPages(layer: layer.id) {
                        remote.noteInk(layer: layer.id, page: page, hasInk: false)
                    }
                }
            }
            store.save(remote, profile: profile)
            changed += 1
        }
        for record in records where record.kind == .annotationInk {
            guard let parsed = parse(record.id, ink: true), let layer = parsed.layer, let page = parsed.page else { continue }
            let profile = parsed.profile, key = parsed.key
            guard var book = store.book(key, profile: profile), book.layer(layer) != nil else { continue }
            let localAt = book.info(layer: layer, page: page)?.modifiedAt ?? .distantPast
            guard localAt < record.modifiedAt else { continue }
            if let payload = record.payload {
                guard let value = try? JSONDecoder().decode(InkPayload.self, from: payload) else { continue }
                book.noteInk(layer: layer, page: page, hasInk: true, pageSize: value.pageSize, now: record.modifiedAt)
                store.setInk(value.ink, key, profile: profile, layer: layer, page: page)
            } else {
                guard book.hasInk(layer: layer, page: page) else { continue }
                book.noteInk(layer: layer, page: page, hasInk: false)
                store.setInk(nil, key, profile: profile, layer: layer, page: page)
            }
            store.save(book, profile: profile)
            changed += 1
        }
        return changed
    }

    private static func localDate(_ book: AnnotationBook) -> Date {
        ([book.modifiedAt] + book.layers.map(\.modifiedAt)).max() ?? book.modifiedAt
    }
}
