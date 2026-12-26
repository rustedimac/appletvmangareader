import Foundation

/// The kind of backend a server connection talks to.
public enum ServerKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case kavita
    case suwayomi
    case komga
    case opds
    /// Calibre's content server (its JSON API). Calibre-Web uses `.opds`.
    case calibre
    /// The built-in Free Library (public-domain Internet Archive items and
    /// Pepper&Carrot). Always there; never typed in by the user.
    case freeLibrary
    /// Plain folders of books: an SMB or WebDAV share, a folder picked in the
    /// Files app, or the app's own files (docs/FOLDERS.md).
    case folder
    /// Stump's own API. A Stump server added over OPDS stays `.opds`.
    case stump

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .kavita: return "Kavita"
        case .suwayomi: return "Suwayomi"
        case .komga: return "Komga"
        case .opds: return "OPDS"
        case .calibre: return "Calibre"
        case .freeLibrary: return "Free Library"
        case .folder: return "Folder"
        case .stump: return "Stump"
        }
    }

    /// The kinds offered when adding a server, in picker order.
    public static var userAddable: [ServerKind] { [.kavita, .komga, .stump, .suwayomi, .calibre, .opds, .folder] }
}

/// A saved server connection, shared by every profile. Credentials are not
/// stored here; each profile has its own `ServerCredential` in a `SecretStore`.
public struct ServerConfig: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var kind: ServerKind
    public var name: String
    /// The main address. Every URL the clients build starts with it;
    /// `FailoverTransport` swaps it for whichever address answers.
    public var baseURL: URL
    /// Other addresses of the same server, e.g. a remote or reverse-proxy
    /// address for when the Apple TV isn't on the home network. Tried in
    /// order after `baseURL` (see `ServerAddressRouter`). Saved only when
    /// there are some, so older builds and backups read the same JSON.
    public var alternateURLs: [URL]
    /// Who can use the server. Nil (the default, and every server saved
    /// before this existed) means every user: every in-app profile, and
    /// every Apple TV user through `SharedServerDirectory`. A profile id
    /// means only that profile: no other profile sees it, it never joins
    /// the shared directory, and it goes when that profile is removed.
    /// Saved only when set. See docs/SERVERS.md, "All users or just you".
    public var onlyForProfileID: UUID?

    public init(id: UUID = UUID(), kind: ServerKind, name: String, baseURL: URL, alternateURLs: [URL] = [],
                onlyForProfileID: UUID? = nil) {
        self.id = id
        self.kind = kind
        self.name = name
        self.baseURL = baseURL
        self.alternateURLs = alternateURLs
        self.onlyForProfileID = onlyForProfileID
    }

    /// True when every user can use the server (`onlyForProfileID` is nil).
    public var isShared: Bool { onlyForProfileID == nil }

    /// Every address in the order they're tried, main address first,
    /// without repeats.
    public var addresses: [URL] {
        var seen = Set<String>()
        return ([baseURL] + alternateURLs).filter { seen.insert($0.absoluteString).inserted }
    }

    /// Whether a request to `url` may carry this server's login: same
    /// scheme, host and port as one of its addresses.
    public func isOwnAddress(_ url: URL) -> Bool {
        addresses.contains(where: url.isSameOrigin(as:))
    }

    /// True when there's more than one address to choose from.
    public var hasAlternateAddresses: Bool { addresses.count > 1 }

    enum CodingKeys: String, CodingKey {
        case id, kind, name, baseURL, alternateURLs, onlyForProfileID
    }

    // Decoding is in "Saved data" below (tolerant of missing fields).

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(name, forKey: .name)
        try c.encode(baseURL, forKey: .baseURL)
        if !alternateURLs.isEmpty { try c.encode(alternateURLs, forKey: .alternateURLs) }
        try c.encodeIfPresent(onlyForProfileID, forKey: .onlyForProfileID)
    }
}

/// Credentials one profile uses for one server.
///
/// Kavita: `apiKey` is an auth key of the profile's Kavita user (made at
/// sign-in, or pasted from an OPDS URL); `username` is who it belongs to,
/// for display. The Kavita password is never stored.
///
/// Suwayomi: optional `username` and `password`. `suwayomiLogin` records
/// whether the server takes them through its `login` mutation (UI_LOGIN,
/// Bearer tokens) or as HTTP basic auth.
public struct ServerCredential: Codable, Hashable, Sendable {
    public var apiKey: String?
    public var username: String?
    public var password: String?
    public var suwayomiLogin: SuwayomiLoginMode?

    public init(apiKey: String? = nil, username: String? = nil, password: String? = nil,
                suwayomiLogin: SuwayomiLoginMode? = nil) {
        self.apiKey = apiKey
        self.username = username
        self.password = password
        self.suwayomiLogin = suwayomiLogin
    }
}

/// How a Suwayomi server takes a username and password.
public enum SuwayomiLoginMode: String, Codable, Hashable, Sendable {
    /// HTTP basic auth (`BASIC_AUTH` mode).
    case basic
    /// `login` mutation and Bearer tokens (`UI_LOGIN` mode).
    case token
}

/// A person using the Apple TV. Favorites, local progress and server
/// credentials are kept separately for each profile.
public struct Profile: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// SF Symbol name shown on the profile picker.
    public var symbol: String
    /// Index into the app's avatar color palette.
    public var colorIndex: Int

    public init(id: UUID = UUID(), name: String, symbol: String = "person.fill", colorIndex: Int = 0) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.colorIndex = colorIndex
    }
}

/// How a profile uses a particular server.
public struct ProfileServerSettings: Codable, Hashable, Sendable {
    /// Whether reading progress is written back to the server. Kavita
    /// progress belongs to the signed-in Kavita user, so this is normally on.
    /// Suwayomi has a single progress per server, so only one profile should
    /// sync; the others keep progress locally.
    public var syncProgressToServer: Bool
    /// Which Kavita libraries or Suwayomi categories this profile imports
    /// from the server, by `MangaCategory.id`. Nil means all of them,
    /// including ones added to the server later; that is the default for
    /// servers saved before this setting existed.
    public var selectedCategoryIDs: Set<String>?
    /// True when this profile turned the whole server off: it stays in
    /// Settings (to turn it back on) but nothing from it shows anywhere
    /// else for this profile. Nil (the default) means on. Each profile
    /// decides for itself; other profiles aren't affected.
    public var turnedOff: Bool?

    public init(syncProgressToServer: Bool = true, selectedCategoryIDs: Set<String>? = nil,
                turnedOff: Bool? = nil) {
        self.syncProgressToServer = syncProgressToServer
        self.selectedCategoryIDs = selectedCategoryIDs
        self.turnedOff = turnedOff
    }

    /// Whether the profile turned this server off.
    public var isTurnedOff: Bool { turnedOff == true }

    /// Whether a series in these categories is shown. A series whose
    /// categories aren't known (e.g. a favorite saved by an older version)
    /// is always shown.
    public func includes(categories ids: [String]?) -> Bool {
        guard let selected = selectedCategoryIDs, let ids else { return true }
        return ids.contains(where: selected.contains)
    }

    public func includes(_ series: SeriesSummary) -> Bool {
        includes(categories: series.memberCategoryIDs)
    }
}

/// A grouping of series on a server: a Kavita library or a Suwayomi category.
public struct MangaCategory: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var order: Int

    public init(id: String, name: String, order: Int = 0) {
        self.id = id
        self.name = name
        self.order = order
    }
}

/// Globally unique reference to a series: which server, and the id on it.
public struct SeriesRef: Codable, Hashable, Sendable {
    public var serverID: UUID
    public var seriesID: String

    public init(serverID: UUID, seriesID: String) {
        self.serverID = serverID
        self.seriesID = seriesID
    }
}

public struct SeriesSummary: Codable, Hashable, Identifiable, Sendable {
    public var ref: SeriesRef
    public var title: String
    public var coverURL: URL?
    public var unreadCount: Int?
    /// Kavita needs the library id when saving progress.
    public var libraryID: String?
    /// File format, when the server says. Nil means page images.
    public var format: ContentFormat?
    /// The Suwayomi categories the series is in ("0" is Default). Nil when
    /// unknown. Kavita uses `libraryID` instead.
    public var categoryIDs: [String]?
    /// Total and read pages, when the server reports them (Kavita). Used
    /// for poster progress badges.
    public var pageCount: Int?
    public var pagesRead: Int?
    /// Number of chapters (or volumes or books, see `countUnit`), when
    /// the listing includes it (Suwayomi, Komga, Free Library). Kavita
    /// listings don't; the app fetches it per poster as it appears.
    public var chapterCount: Int?
    /// What `chapterCount` counts. Nil means chapters.
    public var countUnit: SeriesCountUnit?
    /// Unread chapters for a listing that reports pages (Kavita), where
    /// `unreadCount` is pages. Fetched per poster with the chapter count
    /// (`SeriesCount.unread`), so the poster can show the same unread
    /// badge as a Suwayomi poster. Nil when unknown.
    public var unreadChapters: Int? = nil

    /// Unread chapters, when known. A listing that reports pages read
    /// (Kavita) has pages in `unreadCount`, so only `unreadChapters` counts
    /// there. A page total alone (the demo server, a progress override)
    /// leaves `unreadCount` in chapters.
    public var unreadChapterCount: Int? {
        unreadChapters ?? (pagesRead == nil ? unreadCount : nil)
    }
    /// When the series got its place in a Home feed: last read (Continue
    /// Reading), added (Newly Added) or last new chapter (Recently
    /// Updated). Set by feeds when the server says, so rows from several
    /// servers can be merged in one order (`HomeMerge`).
    public var feedDate: Date? = nil
    /// The series' writers (Kavita writers, Suwayomi author then artist,
    /// Komga and OPDS authors), in the server's order. Nil when the
    /// listing didn't say (Kavita listings: the app fetches them per
    /// poster with the chapter count, `SeriesCount.authors`); empty when
    /// the server knows the series has none. Shown under the poster title
    /// and used by the Author sort (`AuthorOrder`).
    public var authors: [String]? = nil
    /// The writers and artists apart, when the listing names an artist
    /// (Suwayomi, Komga, the demo server), for Search's `writer:` and
    /// `artist:` and its role labels. Nil when the listing doesn't say.
    /// Never saved (not in `CodingKeys`).
    public var writers: [String]? = nil
    public var artists: [String]? = nil
    /// When the series was added to its server, when the listing says
    /// (Kavita `created`, Suwayomi `inLibraryAt`, Komga `created`, Calibre's
    /// first book). The Date Added sort of Favorites and Lists.
    public var serverAddedAt: Date? = nil
    /// When the server last added a chapter, when the listing says (Kavita
    /// `lastChapterAdded`, Suwayomi's newest fetched chapter, Calibre's
    /// newest book). The Last Updated sort of Favorites and Lists.
    public var latestChapterAt: Date? = nil
    /// Set by `ContentFilteredServer` on series the profile's filter puts
    /// at a partial level (Not on Home, Blurred, Blurred and Locked).
    /// Never saved (not in `CodingKeys`), so a favorite or Continue
    /// Reading entry can't keep a stale level; local lists ask
    /// `AppModel.contentLevel(of:)` instead.
    public var filterLevel: ContentLevel = .visible

    /// Whether the filter blurs this series' cover (`filterLevel`).
    public var isBlurred: Bool { filterLevel.blursCover }
    /// Chapters read, counting a started chapter by its pages read (2.25
    /// = two chapters and a quarter of the third), for series whose
    /// poster measures chapters. Set from fresh progress after reading
    /// (`SeriesProgressOverride`), so a series opened for the first time
    /// gets its bar before a whole chapter is done (John, 2026-12-08).
    /// Never saved (not in `CodingKeys`).
    public var chaptersRead: Double? = nil
    /// How the server says the series reads, when it says: Komga's
    /// reading direction, or a Kavita library's type (a Comic library
    /// reads left to right). Nil when the server doesn't say; the series
    /// then starts right to left, as manga do (`ServerReadingStyle`).
    public var serverReadingStyle: LibraryReadingStyle? = nil

    enum CodingKeys: String, CodingKey {
        case ref, title, coverURL, unreadCount, libraryID, format, categoryIDs, pageCount, pagesRead,
             chapterCount, countUnit, unreadChapters, feedDate, authors, serverAddedAt, latestChapterAt,
             serverReadingStyle
    }

    public var id: SeriesRef { ref }

    public init(ref: SeriesRef, title: String, coverURL: URL?, unreadCount: Int? = nil, libraryID: String? = nil,
                categoryIDs: [String]? = nil, pageCount: Int? = nil, pagesRead: Int? = nil, chapterCount: Int? = nil,
                countUnit: SeriesCountUnit? = nil, format: ContentFormat? = nil) {
        self.ref = ref
        self.title = title
        self.coverURL = coverURL
        self.unreadCount = unreadCount
        self.libraryID = libraryID
        self.categoryIDs = categoryIDs
        self.pageCount = pageCount
        self.pagesRead = pagesRead
        self.chapterCount = chapterCount
        self.countUnit = countUnit
        self.format = format
    }

    /// The `MangaCategory` ids this series belongs to, or nil if unknown.
    public var memberCategoryIDs: [String]? {
        categoryIDs ?? libraryID.map { [$0] }
    }
}

public struct Chapter: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var seriesRef: SeriesRef
    /// Kavita volume id, needed for progress updates. Nil for Suwayomi.
    public var volumeID: String?
    public var title: String
    /// Sort key, ascending = reading order.
    public var number: Double
    public var pageCount: Int
    /// Zero-based index of the last page read.
    public var lastPageRead: Int
    public var isRead: Bool
    public var updatedAt: Date?
    /// When the chapter arrived on the server, where it says (Suwayomi's
    /// `fetchedAt`, Kavita's and Komga's created date). `updatedAt` can be
    /// the source's upload date or change with a rescan.
    public var addedAt: Date?
    /// When the server last saw progress on this chapter, for this user.
    /// Nil when it was never read. Used to resolve sync conflicts.
    public var lastReadAt: Date?
    /// File format, when the server says. Nil means page images. For EPUB
    /// and text, `pageCount` and `lastPageRead` count sections, not pages.
    public var format: ContentFormat?
    /// The scanlation team or translator that released this chapter, when
    /// the server says (Suwayomi's `scanlator`, Kavita's translators,
    /// ComicInfo `Translator`). See `ReleaseGroups`.
    public var group: String?
    /// The chapter's own number as the server gives it (1, 2, 10.5), not
    /// the reading-order `number`. Two releases of the same chapter share
    /// it. Nil when unknown, or for specials.
    public var chapterNumber: Double?
    /// This is a whole volume, whose `chapterNumber` counts volumes (Komga
    /// numbers both alike), or false for a chapter there. Nil where the
    /// server's numbers say which it is.
    public var isWholeVolume: Bool?
    /// The volume the chapter's file says it belongs to (ComicInfo
    /// `Volume` through Kavita, "Vol 2" in a Folder or Suwayomi name).
    /// Nil for chapters not gathered into a volume yet, and for specials.
    /// See `VolumeSections`.
    public var volume: Double?
    /// The chapter's place in its source's list (Suwayomi's
    /// `sourceOrder`), which its page addresses use. Nil elsewhere.
    public var sourceOrder: Int?
    /// Whether the server has the pages on its own disk (Suwayomi). Nil
    /// when it doesn't say.
    public var isDownloaded: Bool?

    /// More pages than any chapter has: a server's bigger number is cut to
    /// it, so page lists fit in memory and sums don't overflow.
    public static let pageLimit = 100_000

    public init(id: String, seriesRef: SeriesRef, volumeID: String? = nil, title: String, number: Double,
                pageCount: Int, lastPageRead: Int = 0, isRead: Bool = false, updatedAt: Date? = nil,
                format: ContentFormat? = nil, lastReadAt: Date? = nil,
                group: String? = nil, chapterNumber: Double? = nil, volume: Double? = nil,
                sourceOrder: Int? = nil, isDownloaded: Bool? = nil, addedAt: Date? = nil, isWholeVolume: Bool? = nil) {
        self.isWholeVolume = isWholeVolume
        self.sourceOrder = sourceOrder
        self.isDownloaded = isDownloaded
        self.addedAt = addedAt
        self.volume = volume
        self.group = group
        self.chapterNumber = chapterNumber
        self.format = format
        self.id = id
        self.seriesRef = seriesRef
        self.volumeID = volumeID
        self.title = title
        self.number = number
        self.pageCount = min(pageCount, Self.pageLimit)
        self.lastPageRead = min(lastPageRead, Self.pageLimit)
        self.isRead = isRead
        self.updatedAt = updatedAt
        self.lastReadAt = lastReadAt
    }
}

public struct SeriesDetail: Codable, Hashable, Sendable {
    public var summary: SeriesSummary
    public var synopsis: String?
    public var authors: [String]
    /// The writers and artists apart, set when the server names an artist
    /// (Kavita's pencillers, Suwayomi's artist). Nil otherwise: `authors`
    /// then stands for everyone. See `credits`.
    public var writers: [String]? = nil
    public var artists: [String]? = nil
    public var genres: [String]
    public var status: String?
    /// Chapters sorted in reading order (first to last).
    public var chapters: [Chapter]
    /// When the server last added a chapter, if it tracks that (Kavita's
    /// `lastChapterAdded`). See `latestChapterDate`.
    public var latestChapterAt: Date? = nil
    /// When the series was added to the server, if the client reads it
    /// from series detail. See `serverAddedDate`.
    public var serverAddedAt: Date? = nil
    /// Which libraries/categories of its server the series is in, when the
    /// client knows their names. See `SeriesPlacement`.
    public var placement: SeriesPlacement? = nil
    /// Links the server keeps for the series (Kavita's web links, Komga's
    /// links), e.g. its AniList or MyAnimeList page (`TrackerWebLinks`).
    public var webLinks: [URL] = []
    /// Tags, where the server keeps them apart from genres (Kavita, Komga,
    /// ComicInfo in folders). Nil when it doesn't.
    public var tags: [String]? = nil
    /// The series' language as the server gives it, usually a code ("en",
    /// "pt-BR"). See `SeriesFacts.languageName(_:)`.
    public var language: String? = nil
    /// The year the series came out, when the server says (Kavita, Komga).
    public var releaseYear: Int? = nil
    /// The server's rating on a 0 to 5 scale, when it has one.
    public var rating: Double? = nil
    /// The series' age rating, when the server sets one.
    public var ageRating: AgeRating? = nil

    /// What smart lists may ask about the series (`SmartListRules`).
    public var facts: SeriesFacts {
        let rated = ageRating.flatMap { $0 == .unknown || $0 == .notApplicable ? nil : $0.title }
        return SeriesFacts(authors: authors, genres: genres, tags: tags ?? [],
                           language: language.flatMap(SeriesFacts.languageName), status: status,
                           rating: rating, ageRating: rated, chapterCount: chapters.isEmpty ? nil : chapters.count)
    }

    public init(summary: SeriesSummary, synopsis: String?, authors: [String], genres: [String],
                status: String?, chapters: [Chapter]) {
        self.summary = summary
        self.synopsis = synopsis
        self.authors = authors
        self.genres = genres
        self.status = status
        self.chapters = chapters
    }

    /// The chapter to open when the user presses "Continue", following
    /// Kavita's continue-point rule:
    /// 1. the unfinished chapter with progress that was read most recently;
    /// 2. else the first unread chapter after the last read one;
    /// 3. else the first unread chapter, or the first chapter if all are read.
    public var continueChapter: Chapter? {
        var latest: Chapter?
        for chapter in chapters where !chapter.isRead && chapter.lastPageRead > 0 {
            // Ties (or no dates) go to the later chapter in reading order.
            if latest == nil || (chapter.lastReadAt ?? .distantPast) >= (latest?.lastReadAt ?? .distantPast) {
                latest = chapter
            }
        }
        if let latest { return latest }
        if let lastRead = chapters.lastIndex(where: \.isRead),
           let next = chapters[(lastRead + 1)...].first(where: { !$0.isRead }) {
            return next
        }
        return chapters.first(where: { !$0.isRead }) ?? chapters.first
    }
}

/// One page of a chapter. `size` is known up front for Kavita (from
/// file-dimensions) and discovered after download for Suwayomi.
public struct PageDescriptor: Hashable, Sendable {
    public var index: Int
    public var url: URL
    public var size: PageSize?

    public init(index: Int, url: URL, size: PageSize? = nil) {
        self.index = index
        self.url = url
        self.size = size
    }
}

public struct PageSize: Codable, Hashable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    /// A page wider than it is tall is treated as a two-page spread.
    public var isWide: Bool { height > 0 && width / height > 1.0 }
}

/// Rows on a server's home screen.
public enum HomeFeed: String, CaseIterable, Sendable, Identifiable {
    case continueReading
    case recentlyUpdated
    case newlyAdded

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .continueReading: return "Continue Reading"
        case .recentlyUpdated: return "Recently Updated"
        case .newlyAdded: return "Newly Added"
        }
    }
}

public struct Paged<Item: Sendable>: Sendable {
    public var items: [Item]
    public var hasMore: Bool
    /// Books the server has that the list leaves out (a Calibre library
    /// past `CalibreClient.maxBooks`); 0 when the list is whole.
    public var leftOut = 0
    /// The last page this answer covers, when hidden ones were skipped
    /// (`ContentFilteredServer`); nil: just the page asked for.
    public var lastPage: Int?

    public init(items: [Item], hasMore: Bool, leftOut: Int = 0, lastPage: Int? = nil) {
        self.items = items
        self.hasMore = hasMore
        self.leftOut = leftOut
        self.lastPage = lastPage
    }
}

// MARK: Saved data

// These are saved on the Apple TV (AppState, the shared server directory,
// the keychain), so a missing field or an unknown value falls back instead
// of losing the server, login, profile or series (see TolerantDecoding).

extension ServerConfig {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(ServerKind.self, forKey: .kind)
        baseURL = try c.decode(URL.self, forKey: .baseURL)
        name = c.tolerant(.name, default: baseURL.host ?? kind.rawValue)
        // Older builds and backups have no alternate addresses. Not
        // `tolerantArray`: JSONDecoder reads a URL from a string only when
        // asked for `URL` directly, not through `Lossy<URL>`.
        alternateURLs = c.tolerant(.alternateURLs, default: [])
        // Older builds and backups have no scope: the server is everyone's.
        onlyForProfileID = c.tolerant(.onlyForProfileID)
    }
}

extension ServerCredential {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apiKey = c.tolerant(.apiKey)
        username = c.tolerant(.username)
        password = c.tolerant(.password)
        // Unknown: the client finds out again on the next sign-in.
        suwayomiLogin = c.tolerant(.suwayomiLogin)
    }
}

extension Profile {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = c.tolerant(.name, default: "Profile")
        symbol = c.tolerant(.symbol, default: "person.fill")
        colorIndex = c.tolerant(.colorIndex, default: 0)
    }
}

extension ProfileServerSettings {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        syncProgressToServer = c.tolerant(.syncProgressToServer, default: true)
        selectedCategoryIDs = c.tolerant(.selectedCategoryIDs)
        turnedOff = c.tolerant(.turnedOff)
    }
}

extension SeriesSummary {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ref = try c.decode(SeriesRef.self, forKey: .ref)
        title = c.tolerant(.title, default: "")
        // Saved without a key, wherever it was read from.
        let savedCover: URL? = c.tolerant(.coverURL)
        coverURL = savedCover?.withoutCoverKey
        unreadCount = c.tolerant(.unreadCount)
        libraryID = c.tolerant(.libraryID)
        format = c.tolerant(.format)
        categoryIDs = c.tolerant(.categoryIDs)
        pageCount = c.tolerant(.pageCount)
        pagesRead = c.tolerant(.pagesRead)
        chapterCount = c.tolerant(.chapterCount)
        countUnit = c.tolerant(.countUnit)
        feedDate = c.tolerant(.feedDate)
        unreadChapters = c.tolerant(.unreadChapters)
        authors = c.tolerant(.authors)
        serverAddedAt = c.tolerant(.serverAddedAt)
        latestChapterAt = c.tolerant(.latestChapterAt)
        serverReadingStyle = c.tolerant(.serverReadingStyle)
    }
}

public extension SeriesSummary {
    /// Every chapter read, as far as this listing says, so Continue
    /// Reading leaves the series out (`BrowsePreferences.filterContinueReading`).
    /// False whenever the listing doesn't say:
    /// - pages read and total pages (Kavita): every page read
    /// - unread chapters fetched per poster (Kavita): none left
    /// - an unread count with a chapter count (Suwayomi): none
    ///   left. Not for Komga, whose unread count leaves out books in
    ///   progress (`booksUnreadCount`), so 0 doesn't mean read.
    var isFinished: Bool {
        if let pages = pageCount, let read = pagesRead { return pages > 0 && read >= pages }
        if let unread = unreadChapters { return unread == 0 && (chapterCount ?? 0) > 0 }
        guard countUnit != .book, unreadCount == 0, let chapters = chapterCount else { return false }
        return chapters > 0
    }
}
