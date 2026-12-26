import Foundation

/// A reading tracker a profile can sign in to (docs/TRACKERS.md). Opt-in:
/// the app talks to one only after a profile signs in to it.
public enum TrackerService: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case aniList = "anilist"
    case myAnimeList = "myanimelist"
    case mangaUpdates = "mangaupdates"
    case kitsu
    case hardcover

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .aniList: return "AniList"
        case .myAnimeList: return "MyAnimeList"
        case .mangaUpdates: return "MangaUpdates"
        case .kitsu: return "Kitsu"
        case .hardcover: return "Hardcover"
        }
    }

    /// Signs in with a user name and password typed in the app; the others
    /// open their own page.
    public var signsInWithPassword: Bool { self == .mangaUpdates || self == .kitsu }

    /// What it knows a person by, for the sign-in field.
    public var userNameLabel: String { self == .kitsu ? "Kitsu email" : "\(displayName) username" }

    /// Signs in by allowing a code on the service's page
    /// (`HardcoverAuth`), on every platform.
    public var signsInWithCode: Bool { self == .hardcover }

    /// Tracks books: a link is a book, and finished volumes mark books
    /// read (`TrackerProgress.Target.books`).
    public var tracksBooks: Bool { self == .hardcover }

    /// The web page of an entry, for "Open on AniList".
    public func pageURL(mediaID: Int) -> URL {
        switch self {
        case .aniList: return URL(string: "https://anilist.co/manga/\(mediaID)")!
        case .myAnimeList: return URL(string: "https://myanimelist.net/manga/\(mediaID)")!
        case .mangaUpdates: return URL(string: "https://www.mangaupdates.com/series/\(String(mediaID, radix: 36))")!
        case .kitsu: return URL(string: "https://kitsu.app/manga/\(mediaID)")!
        case .hardcover: return URL(string: "https://hardcover.app/books/\(mediaID)")!
        }
    }
}

/// What a tracker keeps for a series on someone's list. The same five
/// states on every service (AniList's REPEATING is `rereading`, MAL has no
/// such state and gets `reading`).
public enum TrackerStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case reading, planning, completed, paused, dropped, rereading

    /// Unknown values from a newer build read as `reading`, which the push
    /// rules treat as "leave the status alone, raise the number".
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = TrackerStatus(rawValue: raw) ?? .reading
    }

    public var displayName: String {
        switch self {
        case .reading: return "Reading"
        case .planning: return "Plan to Read"
        case .completed: return "Completed"
        case .paused: return "Paused"
        case .dropped: return "Dropped"
        case .rereading: return "Rereading"
        }
    }
}

/// A series on a tracker, from a search or a lookup.
public struct TrackerMedia: Codable, Hashable, Sendable, Identifiable {
    public var service: TrackerService
    public var id: Int
    public var title: String
    /// Other titles (English, native, synonyms), for telling matches apart.
    public var alternativeTitles: [String]
    public var coverURL: URL?
    public var year: Int?
    /// "Manga", "Manhwa", "Light Novel", "One Shot"...
    public var format: String?
    /// Nil while the series is still running (or the tracker doesn't know).
    public var totalChapters: Int?
    public var totalVolumes: Int?

    public init(service: TrackerService, id: Int, title: String, alternativeTitles: [String] = [],
                coverURL: URL? = nil, year: Int? = nil, format: String? = nil,
                totalChapters: Int? = nil, totalVolumes: Int? = nil) {
        self.service = service
        self.id = id
        self.title = title
        self.alternativeTitles = alternativeTitles
        self.coverURL = coverURL
        self.year = year
        self.format = format
        self.totalChapters = totalChapters
        self.totalVolumes = totalVolumes
    }

    /// Whether one of its titles is this one.
    func isNamed(_ name: String) -> Bool {
        let name = SearchMatch.fold(name)
        return ([title] + alternativeTitles).contains { SearchMatch.fold($0) == name }
    }
}

/// A series on the signed-in person's list.
public struct TrackerEntry: Codable, Hashable, Sendable {
    public var mediaID: Int
    public var status: TrackerStatus
    /// Chapters read.
    public var progress: Int
    /// Volumes read.
    public var progressVolumes: Int

    public init(mediaID: Int, status: TrackerStatus, progress: Int = 0, progressVolumes: Int = 0) {
        self.mediaID = mediaID
        self.status = status
        self.progress = progress
        self.progressVolumes = progressVolumes
    }
}

/// Who is signed in, without the token (that is in `TrackerTokenStore`).
public struct TrackerAccount: Codable, Hashable, Sendable {
    public var service: TrackerService
    public var userID: Int
    public var userName: String
    /// True once the service turned the token down (expired or revoked):
    /// pushes stop and Settings asks to sign in again.
    public var needsSignIn: Bool

    public init(service: TrackerService, userID: Int, userName: String, needsSignIn: Bool = false) {
        self.service = service
        self.userID = userID
        self.userName = userName
        self.needsSignIn = needsSignIn
    }

    private enum CodingKeys: String, CodingKey { case service, userID, userName, needsSignIn }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        service = try c.decode(TrackerService.self, forKey: .service)
        userID = c.tolerant(.userID, default: 0)
        userName = c.tolerant(.userName, default: "")
        needsSignIn = c.tolerant(.needsSignIn, default: false)
    }
}

/// A sign-in, kept in the Keychain only.
public struct TrackerToken: Codable, Hashable, Sendable {
    public var accessToken: String
    /// Nil for AniList and MangaUpdates, whose tokens can't be refreshed.
    public var refreshToken: String?
    public var expiresAt: Date?

    public init(accessToken: String, refreshToken: String? = nil, expiresAt: Date? = nil) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }

    /// Expired, or will be within `margin` seconds.
    public func isExpired(now: Date = Date(), margin: TimeInterval = 60) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt.timeIntervalSince(now) <= margin
    }
}

/// A series linked to a tracker entry, for one profile.
public struct TrackerLink: Codable, Hashable, Sendable {
    public var service: TrackerService
    public var mediaID: Int
    public var title: String
    public var totalChapters: Int?
    public var totalVolumes: Int?
    /// True when the link came from the server's own metadata (a web link)
    /// rather than the person picking a match.
    public var fromServerMetadata: Bool
    public var linkedAt: Date

    public init(service: TrackerService, mediaID: Int, title: String, totalChapters: Int? = nil,
                totalVolumes: Int? = nil, fromServerMetadata: Bool = false, linkedAt: Date = Date()) {
        self.service = service
        self.mediaID = mediaID
        self.title = title
        self.totalChapters = totalChapters
        self.totalVolumes = totalVolumes
        self.fromServerMetadata = fromServerMetadata
        self.linkedAt = linkedAt
    }

    public init(media: TrackerMedia, fromServerMetadata: Bool = false, linkedAt: Date = Date()) {
        self.init(service: media.service, mediaID: media.id, title: media.title,
                  totalChapters: media.totalChapters, totalVolumes: media.totalVolumes,
                  fromServerMetadata: fromServerMetadata, linkedAt: linkedAt)
    }

    private enum CodingKeys: String, CodingKey {
        case service, mediaID, title, totalChapters, totalVolumes, fromServerMetadata, linkedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        service = try c.decode(TrackerService.self, forKey: .service)
        mediaID = try c.decode(Int.self, forKey: .mediaID)
        title = c.tolerant(.title, default: "")
        totalChapters = c.tolerant(.totalChapters)
        totalVolumes = c.tolerant(.totalVolumes)
        fromServerMetadata = c.tolerant(.fromServerMetadata, default: false)
        linkedAt = c.tolerant(.linkedAt, default: .distantPast)
    }
}

/// Progress waiting to go to a tracker (the push failed or the device was
/// offline). One per series and service; a newer one replaces it.
public struct TrackerPush: Codable, Hashable, Sendable {
    public var service: TrackerService
    /// `SeriesRef.storageKey`.
    public var seriesKey: String
    public var mediaID: Int
    public var target: TrackerProgress.Target
    public var at: Date

    public init(service: TrackerService, seriesKey: String, mediaID: Int, target: TrackerProgress.Target, at: Date) {
        self.service = service
        self.seriesKey = seriesKey
        self.mediaID = mediaID
        self.target = target
        self.at = at
    }

    private enum CodingKeys: String, CodingKey { case service, seriesKey, mediaID, target, at }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        service = try c.decode(TrackerService.self, forKey: .service)
        seriesKey = try c.decode(String.self, forKey: .seriesKey)
        mediaID = try c.decode(Int.self, forKey: .mediaID)
        target = try c.decode(TrackerProgress.Target.self, forKey: .target)
        at = c.tolerant(.at, default: .distantPast)
    }
}

/// Errors a tracker can report.
public enum TrackerError: Error, Equatable, Sendable, LocalizedError {
    /// The token was refused or expired: sign in again.
    case signInRequired
    /// This build has no client id for the service (`TrackerConfiguration`).
    case notConfigured
    /// The sign-in page came back without a usable result.
    case signInFailed(String)
    /// The service said slow down; try again after this many seconds.
    case rateLimited(retryAfter: Double?)

    public var errorDescription: String? {
        switch self {
        case .signInRequired: return "The tracker signed you out. Sign in again in Settings."
        case .notConfigured: return "Trackers aren't set up in this build."
        case .signInFailed(let why): return "Sign-in didn't finish. \(why)"
        case .rateLimited: return "The tracker is busy. The update will be retried."
        }
    }
}
