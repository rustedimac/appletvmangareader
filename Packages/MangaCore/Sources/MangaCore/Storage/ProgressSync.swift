import Foundation

/// A progress change not yet confirmed by the server (the push failed, or
/// the Apple TV was offline). Kept on the series until it is pushed or the
/// server turns out to have newer progress for that chapter.
public struct PendingProgress: Codable, Hashable, Sendable {
    public var chapterID: String
    /// Zero-based page.
    public var page: Int
    public var completed: Bool
    /// When it was read on this Apple TV.
    public var at: Date
    /// A book's paragraph in that section (`BookScrollSaving`).
    public var path: String?
    /// Mark as Unread, of the whole series when `chapterID` is empty.
    public var markedUnread = false

    public init(chapterID: String, page: Int, completed: Bool, at: Date, path: String? = nil) {
        self.chapterID = chapterID
        self.page = page
        self.completed = completed
        self.at = at
        self.path = path
    }

    /// Mark as Unread; nil is the whole series.
    public static func unread(_ chapterID: String?, at: Date) -> PendingProgress {
        var p = PendingProgress(chapterID: chapterID ?? "", page: 0, completed: false, at: at)
        p.markedUnread = true
        return p
    }

    private enum CodingKeys: String, CodingKey { case chapterID, page, completed, at, path, markedUnread }

    /// An undated change loses a tie with the server's, but isn't thrown away.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chapterID = try c.decode(String.self, forKey: .chapterID)
        page = try c.decode(Int.self, forKey: .page)
        completed = c.tolerant(.completed, default: false)
        at = c.tolerant(.at, default: .distantPast)
        path = c.tolerant(.path)
        markedUnread = c.tolerant(.markedUnread, default: false)
    }
}

/// Merges queued local progress with what a server reports. The furthest
/// read wins, per chapter, however old it is: finished beats any page, and
/// a later page beats an earlier one. The newer one wins a tie, and Mark
/// as Unread, here or on the server, beats what was read before it.
public enum ProgressSync {
    public struct Resolution: Equatable, Sendable {
        /// The server's detail with the winning local changes applied.
        public var detail: SeriesDetail
        /// Local changes further than the server's: push these.
        public var push: [PendingProgress]
        /// Local changes the server has already moved past (or chapters
        /// that no longer exist): forget these.
        public var dropped: [PendingProgress]
        /// Chapters the queued Mark as Unread applies to: read on the
        /// server before it, and not read again here since.
        public var unread: Set<String> = []
    }

    public static func reconcile(_ detail: SeriesDetail, pending: [PendingProgress]) -> Resolution {
        var d = detail
        var push: [PendingProgress] = []
        var dropped: [PendingProgress] = []
        var unread: Set<String> = []
        // Sent in the order they were read.
        for p in pending.sorted(by: { $0.at < $1.at }) {
            if p.markedUnread {
                let ids = Set(d.chapters.filter { c in
                    (p.chapterID.isEmpty || c.id == p.chapterID) && c.readState != .unread
                        && c.lastReadAt.map { $0 < p.at } ?? true
                }.map(\.id))
                if ids.isEmpty { dropped.append(p) } else { push.append(p) }
                unread.formUnion(ids)
                d = d.markingUnread(ids)
                continue
            }
            guard let i = d.chapters.firstIndex(where: { $0.id == p.chapterID }) else {
                dropped.append(p)
                continue
            }
            let server = d.chapters[i]
            let here = p.completed ? Int.max : p.page
            let there = server.isRead ? Int.max : server.lastPageRead
            // Unread on the first page, with a date: marked unread there.
            let serverIsNewer = server.lastReadAt.map { $0 >= p.at } ?? false
            if here < there || (serverIsNewer && (here == there || there == 0)) {
                dropped.append(p)
                continue
            }
            // Same effect the push has on the server: the page is the
            // position, and a chapter is read only when it was finished.
            d.chapters[i].lastPageRead = p.page
            d.chapters[i].isRead = p.completed
            d.chapters[i].lastReadAt = p.at
            // Sending the page replaces what the server has (`push` for Stump).
            unread.remove(p.chapterID)
            push.removeAll { $0.chapterID == p.chapterID && !$0.markedUnread }
            push.append(p)
        }
        return Resolution(detail: d, push: push, dropped: dropped, unread: unread)
    }

    /// Whether sending the queue stops for the whole server after `error`:
    /// it can't be reached or turned the login down. Any other error is
    /// about one series (deleted there, or hidden from this login), whose
    /// progress keeps waiting while the next ones go out.
    public static func stopsServer(after error: Error) -> Bool {
        if let error = error as? MangaError, error.isAuthFailure || error == .missingCredential { return true }
        return OfflineFallback.allowsSavedCopy(after: error)
    }

    /// Whether a mark that failed with `error` waits for the next sync, with
    /// nothing to tell: the server didn't answer, or not as it should.
    public static func waits(after error: Error) -> Bool {
        stopsServer(after: error) || RetryPolicy.isRetryable(error)
    }

    /// Sends one series' queued changes in order, then marks `unread`
    /// chapters; `sent` hears of each change the server took. The marks go
    /// last: a server dates them, and that date would beat a page read here
    /// after the mark if the connection broke between the two. A mark stays
    /// queued while a page read after it does. A change the server refuses
    /// (Komga: a page of an EPUB it doesn't count pages for) stays queued
    /// and the rest go on. Returns false when the server can't be reached,
    /// which ends it, or had an error that may pass by itself: try again
    /// later.
    @MainActor
    public static func push(_ changes: [PendingProgress], unread: Set<String> = [], of detail: SeriesDetail, to client: MangaServer,
                            isQueued: (PendingProgress) -> Bool, sent: (PendingProgress) -> Void) async -> Bool {
        var answered = true
        let covers = { (mark: PendingProgress, id: String) in
            mark.markedUnread && (mark.chapterID.isEmpty || mark.chapterID == id)
        }
        let pages = changes.filter { !$0.markedUnread }
        var unsent = Set(pages.map(\.chapterID))
        for change in pages {
            // Read on, or marked, while the last one was sent: a newer change replaced it.
            guard isQueued(change),
                  let chapter = detail.chapters.first(where: { $0.id == change.chapterID }) else { continue }
            do {
                // Stump keeps a book's finished record beside a new page.
                if client.config.kind == .stump, !change.completed, changes.contains(where: { covers($0, change.chapterID) }) {
                    try await client.markUnread(chapters: [chapter])
                }
                if let path = change.path, let client = client.unfiltered as? BookScrollSaving {
                    try await client.saveBookPlace(chapter: chapter, libraryID: detail.summary.libraryID,
                                                   section: change.page, path: path)
                } else {
                    try await client.saveProgress(chapter: chapter, libraryID: detail.summary.libraryID,
                                                  page: change.page, completed: change.completed)
                }
                unsent.remove(change.chapterID)
                sent(change)
            } catch {
                if OfflineFallback.allowsSavedCopy(after: error) { return false }
                if RetryPolicy.isRetryable(error) { answered = false }
            }
        }
        // Undone while the pages went out: no longer queued.
        let marks = changes.filter { $0.markedUnread && isQueued($0) }
        let chapters = detail.chapters.filter { c in
            unread.contains(c.id) && marks.contains { covers($0, c.id) }
        }
        do {
            if !chapters.isEmpty { try await client.markUnread(chapters: chapters) }
            for mark in marks where !unsent.contains(where: { covers(mark, $0) }) { sent(mark) }
        } catch {
            if waits(after: error) { answered = false }
        }
        return answered
    }

    /// Sends one series' queue after another. A series the server refuses
    /// keeps its queue and is passed over. Returns false when the server
    /// can't be reached (`send` says so too, with false) or refuses the
    /// login, which ends it, or had an error that may pass by itself.
    @MainActor
    public static func run(_ series: [SeriesRef], loginWorks: () async -> Bool,
                           send: (SeriesRef) async throws -> Bool) async -> Bool {
        var answered = true
        for ref in series {
            do {
                guard try await send(ref) else { return false }
            } catch {
                // Komga's 403 for one series reads like a refused login.
                if case MangaError.unauthorized = error, await loginWorks() { continue }
                if stopsServer(after: error) { return false }
                if RetryPolicy.isRetryable(error) { answered = false }
            }
        }
        return answered
    }
}

public extension AppState {
    /// At most this many queued page changes are kept per series. Read and
    /// unread marks don't count and are never dropped for room: an offline
    /// Mark Previous as Read can queue many, and losing one would bring its
    /// chapter back unread. There is still one entry per chapter at most.
    static let maxPendingPerSeries = 30

    /// Queues a change for the server. One entry per chapter, the newest; a
    /// page read after Mark as Unread keeps the mark too, or the server's
    /// older finished mark would beat it.
    mutating func queuePending(_ change: PendingProgress, for ref: SeriesRef, profile: UUID) {
        mutateData(profile) { data in
            var p = data.progress[ref.storageKey]
                ?? SeriesProgress(chapterID: change.chapterID, page: change.page, updatedAt: change.at)
            let isPage = { (p: PendingProgress) in !p.completed && !p.markedUnread }
            p.pending.removeAll { $0.chapterID == change.chapterID && !($0.markedUnread && isPage(change)) }
            p.pending.append(change)
            var extra = p.pending.filter(isPage).count - Self.maxPendingPerSeries
            // The oldest page changes go first.
            while extra > 0, let i = p.pending.firstIndex(where: isPage) {
                p.pending.remove(at: i)
                extra -= 1
            }
            data.progress[ref.storageKey] = p
        }
    }

    /// Forgets queued changes the server now has (or has moved past):
    /// those for these chapters made no later than `through`. Nothing for a
    /// profile that was removed meanwhile.
    mutating func clearPending(_ ref: SeriesRef, chapterIDs: Set<String>, through: Date, profile: UUID) {
        guard profileData[profile.uuidString] != nil else { return }
        mutateData(profile) { data in
            guard var p = data.progress[ref.storageKey], !p.pending.isEmpty else { return }
            p.pending.removeAll { chapterIDs.contains($0.chapterID) && $0.at <= through }
            data.progress[ref.storageKey] = p
        }
    }

    /// Forgets the queued changes the server's copy beat, and moves this
    /// profile's place in the chapter to the server's, so the reader opens
    /// there and not at the older place here. A place saved after the
    /// change was queued stays.
    mutating func acceptServerProgress(_ resolution: ProgressSync.Resolution, for ref: SeriesRef, profile: UUID) {
        for p in resolution.dropped {
            clearPending(ref, chapterIDs: [p.chapterID], through: p.at, profile: profile)
            guard let local = progress(ref, profile: profile), local.chapterID == p.chapterID, local.lastAtPlace <= p.at,
                  let chapter = resolution.detail.chapters.first(where: { $0.id == p.chapterID }) else { continue }
            mutateData(profile) { $0.progress[ref.storageKey]?.page = chapter.lastPageRead }
        }
    }

    /// Whether a reader save should keep `chapterID` finished. Re-reading
    /// a chapter that was already read and leaving early (on the first
    /// page, or halfway) must not turn it back to unread or in progress,
    /// here or on the server: once finished, it stays read until someone
    /// marks it unread. `serverSaysRead` is the chapter's read state as
    /// the series page showed it; a local Mark as Unread overrides it.
    func keepsFinished(_ ref: SeriesRef, chapterID: String, completed: Bool,
                       serverSaysRead: Bool, profile: UUID) -> Bool {
        if completed || hasRead(ref, chapterID: chapterID, profile: profile) { return true }
        guard serverSaysRead else { return false }
        let p = progress(ref, profile: profile)
        if p?.ignoresServerProgress == true || p?.unreadChapterIDs.contains(chapterID) == true { return false }
        // Reading takes a chapter out of those; the mark waiting for the server still counts.
        if p?.pending.contains(where: { $0.markedUnread && ($0.chapterID.isEmpty || $0.chapterID == chapterID) }) == true { return false }
        return true
    }

    func pending(_ ref: SeriesRef, profile: UUID) -> [PendingProgress] {
        progress(ref, profile: profile)?.pending ?? []
    }

    /// Series on a server with changes waiting to be pushed.
    func seriesWithPending(server: UUID, profile: UUID) -> [SeriesRef] {
        let prefix = server.uuidString + "|"
        return (profileData[profile.uuidString]?.progress ?? [:])
            .filter { $0.key.hasPrefix(prefix) && !$0.value.pending.isEmpty }
            .sorted { $0.key < $1.key }
            .map { SeriesRef(serverID: server, seriesID: String($0.key.dropFirst(prefix.count))) }
    }

    /// A Continue Reading row from this profile's own progress, newest
    /// first, for servers it doesn't sync to. Series in Not Tracked
    /// libraries and categories are left out.
    func localContinueReading(server: UUID, profile: UUID, limit: Int = 20) -> [SeriesSummary] {
        let prefix = server.uuidString + "|"
        let untracked = untrackedCategoryIDs(server: server)
        return (profileData[profile.uuidString]?.progress ?? [:])
            .filter { $0.key.hasPrefix(prefix) && !$0.value.chapterID.isEmpty }
            .compactMap { _, p in p.series.map { (p.lastAtPlace, $0) } }
            .filter { !ContentRules.isUntracked(memberOf: $0.1.memberCategoryIDs, in: untracked) }
            .sorted { $0.0 > $1.0 }
            .prefix(limit)
            .map { date, s in
                var s = s
                s.feedDate = date // merges with other servers by when it was read
                return s
            }
    }

    /// When `profile` last read each series on `server`, by series id. A
    /// mark made by hand isn't reading.
    func localReadDates(server: UUID, profile: UUID) -> [String: Date] {
        let prefix = server.uuidString + "|"
        var out: [String: Date] = [:]
        for (key, p) in profileData[profile.uuidString]?.progress ?? [:] where key.hasPrefix(prefix) && p.hasPlace {
            out[String(key.dropFirst(prefix.count))] = p.lastAtPlace
        }
        return out
    }
}

public extension SeriesSummary {
    /// A copy safe to keep in `AppState`: an API key in the cover URL must
    /// not leave the Keychain.
    var withoutSecrets: SeriesSummary {
        var s = self
        if let url = coverURL, var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let items = components.queryItems, items.contains(where: { $0.name.lowercased() == "apikey" }) {
            components.queryItems = items.filter { $0.name.lowercased() != "apikey" }
            if components.queryItems?.isEmpty == true { components.queryItems = nil }
            s.coverURL = components.url
        }
        return s
    }
}

/// How long to wait before retrying queued progress pushes after
/// consecutive failures: 5 s, 10 s, 20 s, ... up to 5 minutes, with up to
/// 20% random jitter so several Apple TVs don't retry in lockstep.
public struct RetryBackoff: Sendable, Equatable {
    public var base: Double
    public var maximum: Double
    public var jitter: Double

    public init(base: Double = 5, maximum: Double = 300, jitter: Double = 0.2) {
        self.base = base
        self.maximum = maximum
        self.jitter = jitter
    }

    /// Seconds to wait after `failures` failed attempts in a row (1 or more).
    /// `random` is a value in 0...1 (pass a fixed one in tests).
    public func delay(afterFailures failures: Int, random: Double = Double.random(in: 0...1)) -> Double {
        let n = max(1, failures)
        let exponential = base * pow(2, Double(min(n - 1, 30)))
        let capped = min(maximum, exponential)
        let factor = 1 - jitter * min(1, max(0, random))
        return capped * factor
    }
}

public extension AppState {
    /// Whether any series on these servers has changes waiting to be pushed.
    func hasPending(servers: [UUID], profile: UUID) -> Bool {
        servers.contains { !seriesWithPending(server: $0, profile: profile).isEmpty }
    }

    /// Stats' footnote while progress has waited over ten minutes for a
    /// server (a save on its way takes seconds); nil when none has.
    /// `servers`: the ones the profile syncs to.
    func unsentProgressLine(servers: [ServerConfig], profile: UUID, now: Date = Date()) -> String? {
        let waiting = servers.map { server in
            (server.name, seriesWithPending(server: server.id, profile: profile)
                .map { Set(pending($0, profile: profile).filter { now.timeIntervalSince($0.at) > 600 }.map(\.chapterID)).count }
                .reduce(0, +))
        }.filter { $0.1 > 0 }
        guard let first = waiting.first else { return nil }
        let count = waiting.reduce(0) { $0 + $1.1 }
        let place = waiting.count == 1 ? first.0 : "\(waiting.count) servers"
        return "Progress in \(count.formatted()) \(count == 1 ? "chapter" : "chapters") hasn't reached \(place) yet. "
            + "The app keeps trying."
    }
}
