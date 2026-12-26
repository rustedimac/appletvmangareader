import Foundation

// Offline downloads for iPhone and iPad (docs/DOWNLOADS.md). This file is
// the saved model: what is downloaded, for whom, and how far along. It has
// no disk or network code (`DownloadStore` does the disk work, the app's
// `DownloadManager` the downloading), so it is tested on every platform.

/// One downloaded (or queued) chapter on one server.
public struct DownloadKey: Codable, Hashable, Sendable, Comparable {
    public var serverID: UUID
    public var seriesID: String
    public var chapterID: String

    public init(serverID: UUID, seriesID: String, chapterID: String) {
        self.serverID = serverID
        self.seriesID = seriesID
        self.chapterID = chapterID
    }

    public init(_ chapter: Chapter) {
        self.init(serverID: chapter.seriesRef.serverID, seriesID: chapter.seriesRef.seriesID, chapterID: chapter.id)
    }

    public var seriesRef: SeriesRef { SeriesRef(serverID: serverID, seriesID: seriesID) }

    public static func < (a: DownloadKey, b: DownloadKey) -> Bool {
        (a.serverID.uuidString, a.seriesID, a.chapterID) < (b.serverID.uuidString, b.seriesID, b.chapterID)
    }
}

/// Where a download is.
public enum DownloadState: String, Codable, Sendable, CaseIterable {
    /// Waiting for its turn.
    case queued
    /// Pages are being fetched.
    case downloading
    /// The person paused it.
    case paused
    /// Starting it would go over the storage limit or leave too little
    /// free room on the device (`DownloadSpace`).
    case waitingForSpace
    /// No usable network: offline, cellular with Download over Cellular
    /// off, or Low Data Mode.
    case waitingForNetwork
    /// Gave up after its retries; `DownloadEntry.lastError` says why.
    case failed
    /// Every page is on disk and decodes. Only complete chapters open
    /// offline.
    case complete

    /// Still to do: the queue starts these when it can.
    public var isPending: Bool {
        switch self {
        case .queued, .downloading, .waitingForSpace, .waitingForNetwork: return true
        case .paused, .failed, .complete: return false
        }
    }
}

/// A saved chapter: what the Downloads screen lists and the queue runs.
public struct DownloadEntry: Codable, Hashable, Sendable, Identifiable {
    public var key: DownloadKey
    public var seriesTitle: String
    public var chapterTitle: String
    /// Reading-order sort key (`Chapter.number`).
    public var chapterNumber: Double
    /// Profiles that asked for it. A profile only sees its own downloads;
    /// the files go when the last owner removes it.
    public var owners: Set<UUID>
    /// Profiles whose Look-Ahead Cache holds it (docs/DOWNLOADS.md §6f). Kept
    /// apart from `owners`: it isn't a download, the Downloads screen and
    /// Remove After Reading never see it, and the files go only when
    /// neither an owner nor a cache holds them.
    public var cachedFor: Set<UUID>
    /// When a Look-Ahead Cache last asked for it, for keeping the newest
    /// series (`LookAheadCache.maxSeries`).
    public var cachedAt: Date?
    public var state: DownloadState
    /// Pages on disk, and pages in the chapter (0 until the page list has
    /// been fetched).
    public var pagesDone: Int
    public var pageCount: Int
    /// Bytes on disk for this chapter's pages.
    public var bytes: Int
    public var addedAt: Date
    public var completedAt: Date?
    /// Why the last attempt failed, for the queue row.
    public var lastError: String?
    /// The server no longer lists the chapter. It stays readable until the
    /// person deletes it.
    public var removedFromServer: Bool
    /// When each owner (profile uuidString) finished reading the chapter,
    /// for Remove After Reading. Set by `DownloadIndex.markFinished`.
    public var finishedBy: [String: Date]

    public var id: DownloadKey { key }

    /// Only a Look-Ahead Cache holds it: no profile downloaded it.
    public var isLookAheadCacheOnly: Bool { owners.isEmpty && !cachedFor.isEmpty }

    /// Whose login fetches it: the profile reading now when it asked for
    /// this chapter, else one that did.
    public func requester(active: UUID) -> UUID {
        let asked = owners.union(cachedFor)
        return asked.contains(active) ? active : asked.min { $0.uuidString < $1.uuidString } ?? active
    }

    /// When `profile` finished reading this chapter, if it has.
    public func finishedAt(_ profile: UUID) -> Date? { finishedBy[profile.uuidString] }

    public init(key: DownloadKey, seriesTitle: String, chapterTitle: String, chapterNumber: Double,
                owners: Set<UUID>, cachedFor: Set<UUID> = [], cachedAt: Date? = nil,
                state: DownloadState = .queued, pagesDone: Int = 0, pageCount: Int = 0,
                bytes: Int = 0, addedAt: Date, completedAt: Date? = nil, lastError: String? = nil,
                removedFromServer: Bool = false, finishedBy: [String: Date] = [:]) {
        self.key = key
        self.seriesTitle = seriesTitle
        self.chapterTitle = chapterTitle
        self.chapterNumber = chapterNumber
        self.owners = owners
        self.cachedFor = cachedFor
        self.cachedAt = cachedAt
        self.state = state
        self.pagesDone = pagesDone
        self.pageCount = pageCount
        self.bytes = bytes
        self.addedAt = addedAt
        self.completedAt = completedAt
        self.lastError = lastError
        self.removedFromServer = removedFromServer
        self.finishedBy = finishedBy
    }

    /// 0...1, for the progress ring. 0 until the page list is known.
    public var fraction: Double {
        guard pageCount > 0 else { return state == .complete ? 1 : 0 }
        return min(1, Double(pagesDone) / Double(pageCount))
    }

    /// Average bytes per page so far, or nil before the first page.
    public var bytesPerPage: Int? { pagesDone > 0 ? bytes / pagesDone : nil }

    enum CodingKeys: String, CodingKey {
        case key, seriesTitle, chapterTitle, chapterNumber, owners, cachedFor, cachedAt, state, pagesDone,
             pageCount, bytes, addedAt, completedAt, lastError, removedFromServer, finishedBy
    }

    /// Tolerant, like every saved type (docs/UPGRADE_SAFETY.md): only the
    /// key is required. An unknown state from a newer build reads as
    /// queued, so the queue checks it again rather than losing it.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(DownloadKey.self, forKey: .key)
        seriesTitle = c.tolerant(.seriesTitle, default: "")
        chapterTitle = c.tolerant(.chapterTitle, default: "")
        chapterNumber = c.tolerant(.chapterNumber, default: 0)
        owners = c.tolerant(.owners, default: [])
        cachedFor = c.tolerant(.cachedFor, default: [])
        cachedAt = c.tolerant(.cachedAt)
        state = c.tolerant(.state, default: .queued)
        pagesDone = c.tolerant(.pagesDone, default: 0)
        pageCount = c.tolerant(.pageCount, default: 0)
        bytes = c.tolerant(.bytes, default: 0)
        addedAt = c.tolerant(.addedAt, default: .distantPast)
        completedAt = c.tolerant(.completedAt)
        lastError = c.tolerant(.lastError)
        removedFromServer = c.tolerant(.removedFromServer, default: false)
        // Whole or nothing: `Lossy` would skip the date strategy.
        finishedBy = c.tolerant(.finishedBy, default: [:])
    }
}

/// Every download on the device (`index.json`).
public struct DownloadIndex: Codable, Hashable, Sendable {
    public private(set) var entries: [DownloadKey: DownloadEntry] = [:]
    /// Queue order: keys in the order they were asked for. Complete
    /// entries stay in it harmlessly; `nextToStart` skips them.
    public private(set) var order: [DownloadKey] = []
    /// Series Remove After Reading emptied while Keep Next Chapters
    /// Downloaded was on for them, by profile id: they still take part, so
    /// the next top-up refills them (docs/DOWNLOADS.md §2). Deleting by hand
    /// drops the series.
    public private(set) var keptForKeepNext: [String: Set<SeriesRef>] = [:]

    public init() {}

    public subscript(key: DownloadKey) -> DownloadEntry? { entries[key] }

    // MARK: Adding and removing

    /// Queues chapters of one series for `owner`. A chapter already on the
    /// device (or queued) only gains the owner, so two profiles never
    /// download it twice. Books (EPUB, text) download as one file
    /// (`ChapterDownloader.runBook`). Returns the keys that were newly
    /// queued.
    @discardableResult
    public mutating func enqueue(_ chapters: [Chapter], seriesTitle: String, owner: UUID,
                                 now: Date = Date()) -> [DownloadKey] {
        var added: [DownloadKey] = []
        for chapter in chapters {
            let key = DownloadKey(chapter)
            if var existing = entries[key] {
                existing.owners.insert(owner)
                // Asking again retries a failed or paused one.
                if existing.state == .failed || existing.state == .paused {
                    existing.state = .queued
                    existing.lastError = nil
                    order.removeAll { $0 == key }
                    order.append(key)
                }
                entries[key] = existing
                continue
            }
            entries[key] = DownloadEntry(key: key, seriesTitle: seriesTitle, chapterTitle: chapter.title,
                                         chapterNumber: chapter.number, owners: [owner], pageCount: chapter.pageCount > 0 ? chapter.pageCount : 0,
                                         addedAt: now)
            order.append(key)
            added.append(key)
        }
        return added
    }

    /// Remove After Reading deleted these for `owner`. Series that
    /// `keepsNext` (Keep Next Chapters Downloaded is on for them) stay in
    /// Keep Next with no download left, so its top-up refills them.
    @discardableResult
    public mutating func removeRead(_ keys: [DownloadKey], owner: UUID,
                                    keepsNext: (SeriesRef) -> Bool) -> [DownloadKey] {
        let orphaned = remove(keys, owner: owner, keepingLookAheadCache: true)
        var kept = keptForKeepNext(owner)
        kept.formUnion(Set(keys.map(\.seriesRef)).filter(keepsNext))
        keptForKeepNext[owner.uuidString] = kept.isEmpty ? nil : kept
        return orphaned
    }

    /// `owner` no longer wants these (deleted by hand: their series leave
    /// Keep Next unless a download of them is left). Returns the keys
    /// nobody holds any more: delete their files. `keepingLookAheadCache`
    /// leaves the owner's Look-Ahead Cache claim (Remove After Reading,
    /// which the cache ignores); the person deleting a download drops both.
    @discardableResult
    public mutating func remove(_ keys: [DownloadKey], owner: UUID, keepingLookAheadCache: Bool = false) -> [DownloadKey] {
        if var kept = keptForKeepNext[owner.uuidString] {
            kept.subtract(keys.map(\.seriesRef))
            keptForKeepNext[owner.uuidString] = kept.isEmpty ? nil : kept
        }
        var orphaned: [DownloadKey] = []
        for key in keys {
            guard var entry = entries[key] else { continue }
            entry.owners.remove(owner)
            // Downloaded again, it hasn't been read yet.
            entry.finishedBy[owner.uuidString] = nil
            if !keepingLookAheadCache { entry.cachedFor.remove(owner) }
            if entry.owners.isEmpty && entry.cachedFor.isEmpty {
                drop(key)
                orphaned.append(key)
            } else {
                entries[key] = entry
            }
        }
        return orphaned
    }

    // MARK: Keep Next after Remove After Reading

    /// Whether `ref` takes part in `profile`'s Keep Next Chapters Downloaded
    /// though Remove After Reading left it with no download.
    public func keepsNext(_ ref: SeriesRef, for profile: UUID) -> Bool {
        keptForKeepNext[profile.uuidString]?.contains(ref) ?? false
    }

    public func keptForKeepNext(_ profile: UUID) -> Set<SeriesRef> {
        keptForKeepNext[profile.uuidString] ?? []
    }

    /// A profile was deleted: it owns nothing now. Returns the keys left
    /// with no owner.
    @discardableResult
    public mutating func removeOwner(_ owner: UUID) -> [DownloadKey] {
        keptForKeepNext[owner.uuidString] = nil
        return remove(entries.values.filter { $0.owners.contains(owner) || $0.cachedFor.contains(owner) }.map(\.key),
                      owner: owner)
    }

    // MARK: Look-Ahead Cache (docs/DOWNLOADS.md §6f)

    /// Holds chapters of one series in `profile`'s Look-Ahead Cache. A chapter
    /// already on the device (a download, or another profile's cache) only
    /// gains the claim, so nothing downloads twice; a failed one is tried
    /// again. Returns the keys that were newly queued.
    @discardableResult
    public mutating func cacheForLookAhead(_ chapters: [Chapter], seriesTitle: String, profile: UUID,
                                        now: Date = Date()) -> [DownloadKey] {
        var added: [DownloadKey] = []
        for chapter in chapters {
            let key = DownloadKey(chapter)
            if var existing = entries[key] {
                existing.cachedFor.insert(profile)
                existing.cachedAt = now
                if existing.state == .failed {
                    existing.state = .queued
                    existing.lastError = nil
                    order.removeAll { $0 == key }
                    order.append(key)
                }
                entries[key] = existing
                continue
            }
            entries[key] = DownloadEntry(key: key, seriesTitle: seriesTitle, chapterTitle: chapter.title,
                                         chapterNumber: chapter.number, owners: [], cachedFor: [profile],
                                         cachedAt: now, pageCount: max(0, chapter.pageCount), addedAt: now)
            order.append(key)
            added.append(key)
        }
        return added
    }

    /// `profile`'s Look-Ahead Cache lets these go. A download of them stays.
    /// Returns the keys nobody holds any more: delete their files.
    @discardableResult
    public mutating func dropFromLookAheadCache(_ keys: [DownloadKey], profile: UUID) -> [DownloadKey] {
        var orphaned: [DownloadKey] = []
        for key in keys {
            guard var entry = entries[key], entry.cachedFor.contains(profile) else { continue }
            entry.cachedFor.remove(profile)
            if entry.owners.isEmpty && entry.cachedFor.isEmpty {
                drop(key)
                orphaned.append(key)
            } else {
                entries[key] = entry
            }
        }
        return orphaned
    }

    /// Empties every profile's Look-Ahead Cache. Downloads stay, even of a
    /// chapter that was cached first. Returns the keys left with nobody.
    @discardableResult
    public mutating func clearLookAheadCache() -> [DownloadKey] {
        var orphaned: [DownloadKey] = []
        for key in entries.keys.sorted() where !(entries[key]?.cachedFor.isEmpty ?? true) {
            entries[key]?.cachedFor = []
            entries[key]?.cachedAt = nil
            if entries[key]?.owners.isEmpty == true {
                drop(key)
                orphaned.append(key)
            }
        }
        return orphaned
    }

    /// `profile`'s Look-Ahead Cache claims.
    public func lookAheadCache(for profile: UUID) -> [DownloadEntry] {
        entries.values.filter { $0.cachedFor.contains(profile) }
    }

    /// Bytes only a Look-Ahead Cache holds (a chapter that is also downloaded
    /// counts as a download).
    public var lookAheadCacheBytes: Int {
        entries.values.filter(\.isLookAheadCacheOnly).reduce(0) { $0 + $1.bytes }
    }

    /// Bytes downloads take, for the storage limit and the storage line.
    public var downloadBytes: Int {
        entries.values.filter { !$0.owners.isEmpty }.reduce(0) { $0 + $1.bytes }
    }

    /// A server was removed: everything on it goes, whoever owns it.
    @discardableResult
    public mutating func removeServer(_ serverID: UUID) -> [DownloadKey] {
        let keys = entries.keys.filter { $0.serverID == serverID }.sorted()
        for key in keys { drop(key) }
        keptForKeepNext = keptForKeepNext.compactMapValues { refs in
            let left = refs.filter { $0.serverID != serverID }
            return left.isEmpty ? nil : left
        }
        return keys
    }

    /// Delete All Downloads.
    @discardableResult
    public mutating func removeAll() -> [DownloadKey] {
        let keys = entries.keys.sorted()
        entries = [:]
        order = []
        keptForKeepNext = [:]
        return keys
    }

    private mutating func drop(_ key: DownloadKey) {
        entries[key] = nil
        order.removeAll { $0 == key }
    }

    // MARK: Progress

    public mutating func update(_ key: DownloadKey, _ change: (inout DownloadEntry) -> Void) {
        guard var entry = entries[key] else { return }
        change(&entry)
        entries[key] = entry
    }

    public mutating func setState(_ state: DownloadState, for key: DownloadKey, error: String? = nil, now: Date = Date()) {
        update(key) { entry in
            entry.state = state
            entry.lastError = state == .failed ? error : nil
            if state == .complete { entry.completedAt = entry.completedAt ?? now }
        }
    }

    /// `profile` finished reading these chapters (Remove After Reading
    /// counts from here). Only its own downloads; the first time counts.
    public mutating func markFinished(_ keys: [DownloadKey], by profile: UUID, at date: Date = Date()) {
        for key in keys where entries[key]?.owners.contains(profile) == true {
            update(key) { entry in
                if entry.finishedBy[profile.uuidString] == nil { entry.finishedBy[profile.uuidString] = date }
            }
        }
    }

    /// Reading it again (marked unread): the clock stops.
    public mutating func clearFinished(_ keys: [DownloadKey], by profile: UUID) {
        for key in keys { update(key) { $0.finishedBy[profile.uuidString] = nil } }
    }

    /// The person paused or resumed one download, or the whole queue.
    public mutating func pause(_ keys: [DownloadKey]) {
        for key in keys where entries[key]?.state.isPending == true { setState(.paused, for: key) }
    }

    public mutating func resume(_ keys: [DownloadKey]) {
        for key in keys {
            guard let state = entries[key]?.state, state == .paused || state == .failed else { continue }
            setState(.queued, for: key)
        }
    }

    /// An app launch: nothing is mid-download any more.
    public mutating func resetInterrupted() {
        for (key, entry) in entries where entry.state == .downloading { entries[key]?.state = .queued }
    }

    /// The queue's conditions changed (network back, room freed): waiting
    /// downloads get another look.
    public mutating func requeueWaiting() {
        for (key, entry) in entries where entry.state == .waitingForSpace || entry.state == .waitingForNetwork {
            entries[key]?.state = .queued
        }
    }

    /// Pending downloads follow the network: what it doesn't allow waits
    /// for it, and what waited for it and may run now is queued again.
    /// Returns the ones that were running, to stop.
    @discardableResult
    public mutating func follow(_ network: DownloadNetwork, settings: DownloadSettings) -> [DownloadKey] {
        var stopped: [DownloadKey] = []
        for entry in pending {
            let allowed = network.allows(entry, settings: settings)
            if allowed, entry.state == .waitingForNetwork {
                setState(.queued, for: entry.key)
            } else if !allowed, entry.state == .queued || entry.state == .downloading {
                if entry.state == .downloading { stopped.append(entry.key) }
                setState(.waitingForNetwork, for: entry.key)
            }
        }
        return stopped
    }

    /// A chapter's run ended with `error`: the chapter waits for the network
    /// or failed. One that was stopped (paused, held, no network for it)
    /// stays as the stop left it, whatever its last page ended with.
    public mutating func runEnded(_ key: DownloadKey, error: Error, stopped: Bool,
                                  network: DownloadNetwork, settings: DownloadSettings) {
        guard let entry = entries[key] else { return }
        if stopped || error is CancellationError || error as? DownloadError == .removed {
            if entry.state == .downloading { setState(.queued, for: key) }
        } else if !network.allows(entry, settings: settings)
                    || ServerAddressRouter.isConnectivityError(error) && !network.isOnline {
            setState(.waitingForNetwork, for: key)
        } else {
            setState(.failed, for: key, error: (error as? DownloadError)?.errorDescription
                ?? (error as? BookImportError)?.errorDescription ?? PageLoadFailure.message(for: error))
        }
    }

    // MARK: Reading

    /// The downloads `profile` sees, on the servers it can use.
    public func entries(for profile: UUID, servers: Set<UUID>? = nil) -> [DownloadEntry] {
        entries.values.filter { $0.owners.contains(profile) && (servers?.contains($0.key.serverID) ?? true) }
    }

    /// `profile`'s downloads grouped by series, newest download first, each
    /// series' chapters in reading order.
    public func series(for profile: UUID, servers: Set<UUID>? = nil) -> [DownloadedSeries] {
        let grouped = Dictionary(grouping: entries(for: profile, servers: servers), by: \.key.seriesRef)
        return grouped.map { ref, items in
            DownloadedSeries(ref: ref, title: items.first?.seriesTitle ?? "",
                             chapters: items.sorted { ($0.chapterNumber, $0.key.chapterID) < ($1.chapterNumber, $1.key.chapterID) })
        }
        .sorted { ($0.latestAddedAt, $0.ref.seriesID) > ($1.latestAddedAt, $1.ref.seriesID) }
    }

    /// Whether `profile` downloaded this chapter and it is all there.
    public func isComplete(_ key: DownloadKey, for profile: UUID) -> Bool {
        guard let entry = entries[key] else { return false }
        return entry.state == .complete && entry.owners.contains(profile)
    }

    /// Whether `profile` can open this chapter offline: complete, and its
    /// download or in its Look-Ahead Cache.
    public func isReadable(_ key: DownloadKey, for profile: UUID) -> Bool {
        guard let entry = entries[key], entry.state == .complete else { return false }
        return entry.owners.contains(profile) || entry.cachedFor.contains(profile)
    }

    /// Bytes on disk for every download and Look-Ahead Cache (all profiles:
    /// the device's room).
    public var totalBytes: Int { entries.values.reduce(0) { $0 + $1.bytes } }

    /// The pending downloads in queue order.
    public var pending: [DownloadEntry] { order.compactMap { entries[$0] }.filter { $0.state.isPending } }

    /// The next downloads to start, in queue order, so that at most
    /// `concurrent` run at once.
    public func nextToStart(concurrent: Int) -> [DownloadKey] {
        let running = entries.values.filter { $0.state == .downloading }.count
        let room = max(0, concurrent - running)
        guard room > 0 else { return [] }
        return Array(order.filter { entries[$0]?.state == .queued }.prefix(room))
    }

    // MARK: Saving

    enum CodingKeys: String, CodingKey { case entries, order, keptForKeepNext }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let list: [DownloadEntry] = c.tolerantArray(.entries)
        for entry in list { entries[entry.key] = entry }
        let savedOrder: [DownloadKey] = c.tolerantArray(.order)
        var seen = Set<DownloadKey>()
        order = savedOrder.filter { entries[$0] != nil && seen.insert($0).inserted }
        // Entries the order lost (a newer build, a partial write) go last.
        order += entries.keys.filter { !seen.contains($0) }.sorted()
        let kept: [String: [String]] = c.tolerantDictionary(.keptForKeepNext)
        keptForKeepNext = kept.compactMapValues { keys in
            let refs = Set(keys.compactMap(SeriesRef.init(storageKey:)))
            return refs.isEmpty ? nil : refs
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(entries.values.sorted { $0.key < $1.key }, forKey: .entries)
        try c.encode(order, forKey: .order)
        if !keptForKeepNext.isEmpty {
            try c.encode(keptForKeepNext.mapValues { $0.map(\.storageKey).sorted() }, forKey: .keptForKeepNext)
        }
    }
}

/// One series on the Downloads screen.
public struct DownloadedSeries: Hashable, Sendable, Identifiable {
    public var ref: SeriesRef
    public var title: String
    /// Reading order.
    public var chapters: [DownloadEntry]

    public var id: SeriesRef { ref }
    public var bytes: Int { chapters.reduce(0) { $0 + $1.bytes } }
    public var completeCount: Int { chapters.filter { $0.state == .complete }.count }
    public var latestAddedAt: Date { chapters.map(\.addedAt).max() ?? .distantPast }
}
