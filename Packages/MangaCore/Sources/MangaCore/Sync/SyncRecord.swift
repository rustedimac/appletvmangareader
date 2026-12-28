import Foundation

/// What a synced record holds. A string, not an enum, so a record written by
/// a newer app version (say, bookmarks from a future iPhone app) survives a
/// round trip through an older one that doesn't know the kind yet.
public struct SyncKind: RawRepresentable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }

    public var description: String { rawValue }

    public static let server = SyncKind("server")
    public static let profile = SyncKind("profile")
    public static let serverSettings = SyncKind("serverSettings")
    public static let favorite = SyncKind("favorite")
    public static let progress = SyncKind("progress")
    public static let readerDefaults = SyncKind("readerDefaults")
    /// The default for PDFs.
    public static let pdfReaderDefaults = SyncKind("pdfReaderDefaults")
    public static let readerOverride = SyncKind("readerOverride")
    /// Home layout, poster size, per-library sort and reading style.
    public static let browse = SyncKind("browse")
    /// The profile finished the first-run welcome.
    public static let welcome = SyncKind("welcome")
    /// One bookmarked page.
    public static let bookmark = SyncKind("bookmark")
    /// The stars a profile gave a series.
    public static let rating = SyncKind("rating")
    /// Book (EPUB/text) reader settings.
    public static let bookSettings = SyncKind("bookSettings")
    /// How the Favorites tab is sorted.
    public static let favoritesSort = SyncKind("favoritesSort")
    /// Webtoon auto-scroll speed.
    public static let autoScroll = SyncKind("autoScroll")
    /// The built-in Free Library was removed (so it isn't added back).
    public static let freeLibrary = SyncKind("freeLibrary")
    /// One device's reading on one day (Collection > Stats). Each device
    /// writes only its own, so these never conflict.
    public static let readingDay = SyncKind("readingDay")
    /// One device's sittings on one day, per series (Collection > Stats).
    /// Like `readingDay`, each device writes only its own.
    public static let readingSessions = SyncKind("readingSessions")
    /// A series removed from Collection > History, with when.
    public static let historyHidden = SyncKind("historyHidden")
    /// When History & Stats were last cleared.
    public static let historyCleared = SyncKind("historyCleared")
    /// One of the profile's own lists of series (Collection > Lists),
    /// with the titles and covers of what is in it.
    public static let readingList = SyncKind("readingList")
    /// The sort of lists that don't set their own.
    public static let readingListSort = SyncKind("readingListSort")
    /// Whether Start Reading passes over finished series in lists that don't say.
    public static let readingListSkipsFinished = SyncKind("readingListSkipsFinished")
    /// When reading moves on to the next series in lists that don't say.
    public static let readingListMoveOnAfter = SyncKind("readingListMoveOnAfter")
    /// Whether adding a series to a list asks to favorite it too.
    public static let readingListOffersFavorites = SyncKind("readingListOffersFavorites")
    /// One Word List entry, keyed `<profile>/<entry id>`. In JSON backups
    /// only, not iCloud sync (the lists live outside `AppState`).
    public static let wordListEntry = SyncKind("wordListEntry")
    /// A Word List playlist, keyed by profile and playlist id; backups only.
    public static let wordPlaylist = SyncKind("wordPlaylist")
}

/// One synced piece of state, e.g. one favorite or one series' progress.
/// The unit of merging: two devices that change different records never
/// conflict.
///
/// `key` is `"<kind>/<id>"`, unique across kinds. A nil `payload` is a
/// deletion (a tombstone), kept so other devices learn about it.
public struct SyncRecord: Codable, Hashable, Sendable {
    public var key: String
    public var kind: SyncKind
    /// Canonical JSON of the value (see `SyncMapper`), or nil when deleted.
    public var payload: Data?
    /// When this value was last changed on the device that changed it. The
    /// newest change wins (progress merges per chapter, see `SyncMerge`).
    public var modifiedAt: Date
    /// The device that made the change. Breaks ties between equal timestamps.
    public var deviceID: String

    public init(key: String, kind: SyncKind, payload: Data?, modifiedAt: Date, deviceID: String) {
        self.key = key
        self.kind = kind
        self.payload = payload
        self.modifiedAt = modifiedAt
        self.deviceID = deviceID
    }

    private enum CodingKeys: String, CodingKey { case key, kind, payload, modifiedAt, deviceID }

    /// Saved in the offline queue and in backups. A record without a date
    /// loses every merge but is still offered; one without a device id
    /// counts as another device's.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        kind = try c.decode(SyncKind.self, forKey: .kind)
        payload = try c.decodeIfPresent(Data.self, forKey: .payload)
        modifiedAt = c.tolerant(.modifiedAt, default: .distantPast)
        deviceID = c.tolerant(.deviceID, default: "")
    }

    public var isDeleted: Bool { payload == nil }

    public static func key(_ kind: SyncKind, _ id: String) -> String { "\(kind.rawValue)/\(id)" }

    /// The id part of the key (after `"<kind>/"`).
    public var id: String { String(key.dropFirst(kind.rawValue.count + 1)) }
}

/// Read state of one chapter, with when it was set, so "read on the Apple TV"
/// and "marked unread on the phone" merge chapter by chapter.
public struct ReadMark: Codable, Hashable, Sendable {
    public var read: Bool
    public var at: Date

    public init(read: Bool, at: Date) {
        self.read = read
        self.at = at
    }
}

/// How a series' progress travels between devices. The position (chapter
/// and page) is last-writer-wins by `positionAt`; read chapters merge one by
/// one by their marks. Unread marks are kept so an "unread" survives a
/// device that still has the chapter as read.
public struct SyncedProgress: Codable, Hashable, Sendable {
    public var chapterID: String
    public var page: Int
    public var positionAt: Date
    public var marks: [String: ReadMark]
    /// The whole series was marked unread here: only local progress counts.
    /// Travels with the position. Nil (absent) means false.
    public var ignoresServerProgress: Bool?
    /// When the series' progress was last deleted, if it ever was. No place or
    /// mark dated then or before counts, whichever file it comes from.
    public var clearedAt: Date?

    public init(chapterID: String, page: Int, positionAt: Date, marks: [String: ReadMark] = [:],
                ignoresServerProgress: Bool? = nil, clearedAt: Date? = nil) {
        self.chapterID = chapterID
        self.page = page
        self.positionAt = positionAt
        self.marks = marks
        self.ignoresServerProgress = ignoresServerProgress
        self.clearedAt = clearedAt
    }

    /// As `SeriesProgress.hasPlace`.
    var hasPlace: Bool { !chapterID.isEmpty || ignoresServerProgress == true }
    public var readChapterIDs: Set<String> { Set(marks.filter { $0.value.read }.keys) }
    public var unreadChapterIDs: Set<String> { Set(marks.filter { !$0.value.read }.keys) }
}
