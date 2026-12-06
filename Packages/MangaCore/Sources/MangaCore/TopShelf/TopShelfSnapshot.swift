import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// The App Group the app and its Top Shelf extension share.
public enum AppGroup {
    public static let identifier = "group.com.rustedimac.MangaReader"

    /// The shared container, or nil when the app isn't signed with the App
    /// Group (CI simulator builds). Top Shelf content is skipped then.
    public static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }
}

/// What the Top Shelf shows, written by the app and read by the extension.
/// Kept tiny: the extension runs with a small memory limit, so it only
/// decodes this file and points at cover files the app already wrote.
public struct TopShelfSnapshot: Codable, Hashable, Sendable {
    public enum SectionKind: String, Codable, Sendable {
        case continueReading
        case favorites
    }

    public struct Item: Codable, Hashable, Sendable {
        /// Stable across snapshots (`SeriesRef.storageKey`).
        public var id: String
        public var serverID: UUID
        public var title: String
        /// File name of the cover inside the covers folder, if there is one.
        public var coverFile: String?
        /// Where the cover comes from, so the app can download it. In
        /// memory only: never saved (see `CodingKeys`).
        public var coverURL: URL? = nil
        /// Opens the series page.
        public var displayURL: URL
        /// Opens the reader.
        public var playURL: URL

        /// `coverURL` is left out on purpose. Kavita cover URLs carry the
        /// login's `?apiKey=`, and the snapshot is saved as plain JSON in
        /// the App Group, where the Top Shelf extension (and anything else
        /// signed into the group) can read it. The extension only needs
        /// `coverFile`; the app downloads covers from the snapshot it just
        /// built, before saving. A snapshot saved with a `coverURL` by an
        /// older build decodes without it, and the next save replaces it.
        enum CodingKeys: String, CodingKey {
            case id, serverID, title, coverFile, displayURL, playURL
        }
    }

    public struct Section: Codable, Hashable, Sendable {
        public var kind: SectionKind
        public var title: String
        public var items: [Item]
    }

    public var profileID: UUID?
    public var sections: [Section]

    public init(profileID: UUID?, sections: [Section]) {
        self.profileID = profileID
        self.sections = sections
    }

    public static let empty = TopShelfSnapshot(profileID: nil, sections: [])

    /// Every cover the snapshot refers to. Only a snapshot built by `make`
    /// has the cover URLs; a loaded one lists nothing here.
    public var covers: [(file: String, url: URL, serverID: UUID)] {
        var seen = Set<String>()
        var out: [(String, URL, UUID)] = []
        for item in sections.flatMap(\.items) {
            guard let file = item.coverFile, let url = item.coverURL, seen.insert(file).inserted else { continue }
            out.append((file, url, item.serverID))
        }
        return out
    }

    /// Builds the Top Shelf for the active profile: Continue Reading, then
    /// Favorites with new chapters first. Series already in Continue Reading
    /// aren't repeated under Favorites. Empty sections are left out.
    ///
    /// Only series the profile may see are listed: in its imported
    /// libraries/categories and Visible under `TopShelfSafety.filter` (the
    /// content levels made stricter: no adult or NSFW series, whatever the
    /// settings). `gates` must be each server's `seriesGate(for:)` for that
    /// safety filter (`AppModel.topShelfGates`; `hidden` the older form,
    /// server id to hidden series ids): a server missing from it lists
    /// nothing (fails closed, see `ContentVisibility`). A `isPrivate` profile (one that asks for
    /// its PIN to open) shows nothing, since the Top Shelf is on screen for
    /// anyone.
    ///
    /// `homeContinueReading` is Home's merged Continue Reading row as last
    /// loaded (`AppModel.homeContinueReading`), so series a syncing server
    /// lists (read on another device or in the server's web UI) show too,
    /// not only those read in this app. It's merged with the local list by
    /// date, and series removed from Continue Reading on Home stay out.
    ///
    /// `gates`, when given, replaces `hidden`. Blurred series stay off the
    /// Top Shelf like Hidden ones, since it's on screen for anyone and opens
    /// series without asking for the PIN.
    public static func make(from state: AppState, hidden: [UUID: Set<String>] = [:],
                            gates: [UUID: SeriesGate]? = nil, isPrivate: Bool = false,
                            homeContinueReading: [SeriesSummary] = [],
                            continueLimit: Int = 10, favoritesLimit: Int = 12) -> TopShelfSnapshot {
        guard let profile = state.activeProfile?.id else { return .empty }
        guard !isPrivate else { return TopShelfSnapshot(profileID: profile, sections: []) }
        let serverIDs = Set(state.servers(shownTo: profile).map(\.id))
        let gates = gates ?? hidden.mapValues { SeriesGate(hidden: $0) }
        func mayShow(_ s: SeriesSummary) -> Bool {
            state.serverSettings(profile: profile, server: s.ref.serverID).includes(s)
                && ContentVisibility.level(of: s, filter: TopShelfSafety.filter(
                                               state.contentFilter(profile: profile, server: s.ref.serverID)),
                                           gates: gates) == .visible
        }

        // Local entries carry their last-read time as the feed date, so the
        // merge puts the newest first whichever list a series came from.
        let local = state.continueReading(profile: profile, limit: .max).map { entry -> SeriesSummary in
            var s = entry.series
            s.feedDate = entry.progress.updatedAt
            return s
        }
        let fromHome = homeContinueReading.filter { serverIDs.contains($0.ref.serverID) }
        let merged = HomeMerge.merge([fromHome, local])
        let continuing = state.filterContinueReading(merged, profile: profile)
            .filter { mayShow($0) }
            .prefix(continueLimit)
        let continueItems = continuing.map { s -> Item in
            // Play resumes this app's saved place unless the server has seen
            // newer reading (another device), when it opens the series page,
            // whose Continue button follows the server.
            let play: DeepLink
            if let p = state.progress(s.ref, profile: profile), !p.chapterID.isEmpty,
               s.feedDate.map({ p.updatedAt >= $0 }) ?? true {
                play = .read(s.ref, chapterID: p.chapterID, page: p.page, profile: profile)
            } else {
                play = .series(s.ref, profile: profile)
            }
            return item(s, title: s.title, play: play, profile: profile)
        }

        let shown = Set(continuing.map(\.ref))
        let favoriteItems = state.favoritesForTopShelf(profile: profile, limit: .max)
            .filter { serverIDs.contains($0.series.ref.serverID) && !shown.contains($0.series.ref) && mayShow($0.series) }
            .prefix(favoritesLimit)
            .map { fav -> Item in
                let s = fav.series
                let unread = fav.newChapterCount
                let title = unread > 0 ? "\(s.title) · \(unread) new" : s.title
                // Play resumes where the profile left off, or opens the series.
                let play: DeepLink
                if let p = state.progress(s.ref, profile: profile), !p.chapterID.isEmpty {
                    play = .read(s.ref, chapterID: p.chapterID, page: p.page, profile: profile)
                } else {
                    play = .series(s.ref, profile: profile)
                }
                return item(s, title: title, play: play, profile: profile)
            }

        var sections: [Section] = []
        if !continueItems.isEmpty {
            sections.append(Section(kind: .continueReading, title: "Continue Reading", items: continueItems))
        }
        if !favoriteItems.isEmpty {
            sections.append(Section(kind: .favorites, title: "Favorites", items: Array(favoriteItems)))
        }
        return TopShelfSnapshot(profileID: profile, sections: sections)
    }

    private static func item(_ s: SeriesSummary, title: String, play: DeepLink, profile: UUID) -> Item {
        Item(id: s.ref.storageKey, serverID: s.ref.serverID, title: title,
             coverFile: s.coverURL.map(coverFileName(for:)), coverURL: s.coverURL,
             displayURL: DeepLink.series(s.ref, profile: profile).url, playURL: play.url)
    }

    /// A file name for a cover that doesn't contain the URL (Kavita cover
    /// URLs carry an API key). Query parameters named `apiKey` are dropped
    /// first so a changed key doesn't re-download every cover.
    public static func coverFileName(for url: URL) -> String {
        var key = url.absoluteString
        if var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            c.queryItems = c.queryItems?.filter { $0.name.lowercased() != "apikey" }
            if c.queryItems?.isEmpty == true { c.queryItems = nil }
            key = c.url?.absoluteString ?? key
        }
        return hexDigest(key) + ".jpg"
    }

    static func hexDigest(_ s: String) -> String {
        #if canImport(CryptoKit)
        return SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
        #else
        // FNV-1a fallback for platforms without CryptoKit.
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return String(format: "%016llx", h)
        #endif
    }
}

/// Reads and writes the snapshot and covers the Top Shelf extension shows.
///
/// tvOS apps may only write to `Library/Caches` (and UserDefaults), in the
/// App Group container too: a write anywhere else fails. The first Top
/// Shelf (PR #33) wrote `<App Group>/TopShelf/snapshot.json` at the
/// container's top level, so on a real Apple TV every write failed silently
/// and the Top Shelf stayed empty (the simulator allows the write). So the
/// snapshot now goes in the App Group's UserDefaults, which tvOS keeps, and
/// the covers in the App Group's `Library/Caches/TopShelf/Covers`, which it
/// may purge (the app writes them again on its next run; until then items
/// show without a picture).
public struct TopShelfStore: Sendable {
    public let directory: URL
    /// The UserDefaults suite holding the snapshot, or nil to keep it in
    /// `directory` (tests).
    public let defaultsSuite: String?

    public init(directory: URL, defaultsSuite: String? = nil) {
        self.directory = directory
        self.defaultsSuite = defaultsSuite
    }

    static let snapshotKey = "TopShelfSnapshot"

    /// The App Group's store, or nil without the App Group.
    public static var shared: TopShelfStore? {
        AppGroup.containerURL.map {
            TopShelfStore(directory: $0.appendingPathComponent("Library/Caches/TopShelf", isDirectory: true),
                          defaultsSuite: AppGroup.identifier)
        }
    }

    private var defaults: UserDefaults? { defaultsSuite.flatMap(UserDefaults.init(suiteName:)) }

    public var snapshotURL: URL { directory.appendingPathComponent("snapshot.json") }
    public var coversDirectory: URL { directory.appendingPathComponent("Covers", isDirectory: true) }

    public func coverURL(_ file: String) -> URL { coversDirectory.appendingPathComponent(file) }

    public func hasCover(_ file: String) -> Bool {
        FileManager.default.fileExists(atPath: coverURL(file).path)
    }

    public func load() -> TopShelfSnapshot? {
        guard let data = savedData() else { return nil }
        return try? JSONDecoder().decode(TopShelfSnapshot.self, from: data)
    }

    private func savedData() -> Data? {
        if let defaults { return defaults.data(forKey: Self.snapshotKey) }
        return try? Data(contentsOf: snapshotURL)
    }

    /// Writes the snapshot. Returns false when nothing changed, so the
    /// caller can skip telling the system to reload the Top Shelf.
    @discardableResult
    public func save(_ snapshot: TopShelfSnapshot) throws -> Bool {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(snapshot)
        if let old = savedData(), old == data { return false }
        if let defaults {
            defaults.set(data, forKey: Self.snapshotKey)
            return true
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: snapshotURL, options: .atomic)
        return true
    }

    public func saveCover(_ data: Data, file: String) throws {
        try FileManager.default.createDirectory(at: coversDirectory, withIntermediateDirectories: true)
        try data.write(to: coverURL(file), options: .atomic)
    }

    /// Deletes covers no longer in `keep`.
    public func pruneCovers(keeping keep: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: coversDirectory.path)) ?? []
        for file in files where !keep.contains(file) {
            try? FileManager.default.removeItem(at: coverURL(file))
        }
    }
}
