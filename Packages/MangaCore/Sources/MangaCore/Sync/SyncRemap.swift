import Foundation

/// Local ids to replace with the ids another device already uses for the
/// same thing. When a device joins sync it usually has its own "Me" profile
/// and may have added the same Kavita server itself; without this they'd
/// show up twice. A restore uses the same match the other way round
/// (`MangaBackup.withLocalIDs`).
///
/// Servers match by kind and address, profiles by name (ignoring case).
public struct SyncRemap: Sendable, Equatable {
    /// local id → incoming id
    public var servers: [UUID: UUID] = [:]
    public var profiles: [UUID: UUID] = [:]

    public init(servers: [UUID: UUID] = [:], profiles: [UUID: UUID] = [:]) {
        self.servers = servers
        self.profiles = profiles
    }

    public var isEmpty: Bool { servers.isEmpty && profiles.isEmpty }

    /// Matches local servers and profiles that aren't in `incoming` to
    /// incoming ones that look the same.
    public static func matching(incoming: [SyncRecord], local state: AppState) -> SyncRemap {
        var remap = SyncRemap()
        let live = incoming.filter { !$0.isDeleted }

        let remoteProfiles = live.filter { $0.kind == .profile }.compactMap { r -> Profile? in
            guard var p = r.payload.flatMap({ SyncMapper.decode(Profile.self, $0) }),
                  let id = UUID(uuidString: r.id) else { return nil }
            p.id = id
            return p
        }
        let localProfileIDs = Set(state.profiles.map(\.id))
        var taken = Set<UUID>()
        for local in state.profiles where !remoteProfiles.contains(where: { $0.id == local.id }) {
            if let match = remoteProfiles.first(where: {
                !localProfileIDs.contains($0.id) && !taken.contains($0.id) && sameName($0.name, local.name)
            }) {
                remap.profiles[local.id] = match.id
                taken.insert(match.id)
            }
        }

        let remoteServers = live.filter { $0.kind == .server }.compactMap { r -> ServerConfig? in
            guard var s = r.payload.flatMap({ SyncMapper.decode(ServerConfig.self, $0) }),
                  let id = UUID(uuidString: r.id) else { return nil }
            s.id = id
            return s
        }
        let localServerIDs = Set(state.servers.map(\.id))
        taken = []
        for local in state.servers where !remoteServers.contains(where: { $0.id == local.id }) {
            if let match = remoteServers.first(where: {
                !localServerIDs.contains($0.id) && !taken.contains($0.id)
                    && $0.kind == local.kind
                    // Shared matches shared; a private server matches only the
                    // same person's (profiles are matched first, above).
                    && $0.onlyForProfileID == local.onlyForProfileID.map { remap.profiles[$0] ?? $0 }
                    && $0.addresses.contains { remote in local.addresses.contains { mine in sameAddress(remote, mine) } }
            }) {
                remap.servers[local.id] = match.id
                taken.insert(match.id)
            }
        }
        return remap
    }

    static func sameName(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(b.trimmingCharacters(in: .whitespaces)) == .orderedSame
    }

    /// Same scheme, host (any case), port, path (ignoring a trailing slash)
    /// and query: OPDS feeds often carry the user's key in the query, so
    /// the same path with another key is another person's server.
    static func sameAddress(_ a: URL, _ b: URL) -> Bool {
        func norm(_ u: URL) -> String {
            var c = URLComponents(url: u, resolvingAgainstBaseURL: false) ?? URLComponents()
            c.scheme = c.scheme?.lowercased()
            c.host = c.host?.lowercased()
            if c.port == 80 && c.scheme == "http" || c.port == 443 && c.scheme == "https" { c.port = nil }
            while c.path.hasSuffix("/") { c.path.removeLast() }
            c.fragment = nil
            return c.string ?? u.absoluteString
        }
        return norm(a) == norm(b)
    }

    func server(_ id: UUID) -> UUID { servers[id] ?? id }
    func profile(_ id: UUID) -> UUID { profiles[id] ?? id }

    /// Keychain logins to move, computed from the state before the remap.
    func credentialMoves(in state: AppState) -> [SyncApplyEffects.CredentialMove] {
        var moves: [SyncApplyEffects.CredentialMove] = []
        for p in state.profiles {
            for s in state.servers where profile(p.id) != p.id || server(s.id) != s.id {
                moves.append(.init(fromProfile: p.id, fromServer: s.id, toProfile: profile(p.id), toServer: server(s.id)))
            }
        }
        return moves
    }

    /// Rewrites every id in the state. Data under the old id is merged into
    /// what's already under the new one (newest progress wins).
    func apply(to state: inout AppState) {
        for i in state.servers.indices {
            state.servers[i].id = server(state.servers[i].id)
            // A server for one profile only follows that profile's new id.
            state.servers[i].onlyForProfileID = state.servers[i].onlyForProfileID.map(profile)
        }
        if var rules = state.contentRules {
            func moved<V>(_ byServer: [String: V], _ stricter: (V, V) -> V) -> [String: V] {
                Dictionary(byServer.map { (k, v) in (UUID(uuidString: k).map { server($0).uuidString } ?? k, v) },
                           uniquingKeysWith: stricter)
            }
            rules.categoryLevels = moved(rules.categoryLevels) { $0.merging($1, uniquingKeysWith: max) }
            rules.untrackedCategories = moved(rules.untrackedCategories) { $0.union($1) }
            rules.adultCategories = moved(rules.adultCategories) { $0.union($1) }
            state.contentRules = rules
        }
        for i in state.profiles.indices { state.profiles[i].id = profile(state.profiles[i].id) }
        state.activeProfileID = state.activeProfileID.map(profile)

        /// Book settings have a "/" where other keys have a "|".
        func key(_ storageKey: String) -> String {
            guard let bar = storageKey.firstIndex(where: { $0 == "|" || $0 == "/" }),
                  let s = UUID(uuidString: String(storageKey[..<bar])) else { return storageKey }
            return server(s).uuidString + String(storageKey[bar...])
        }

        func moved<V>(_ bySeries: [String: V]) -> [String: V] {
            Dictionary(bySeries.map { (key($0.key), $0.value) }, uniquingKeysWith: { a, _ in a })
        }

        var newData: [String: ProfileData] = [:]
        for (pid, d) in state.profileData {
            var d = d
            d.serverSettings = Dictionary(d.serverSettings.map { (k, v) in
                (UUID(uuidString: k).map { server($0).uuidString } ?? k, v)
            }, uniquingKeysWith: { a, _ in a })
            for i in d.favorites.indices {
                d.favorites[i].series.ref.serverID = server(d.favorites[i].series.ref.serverID)
            }
            for i in d.bookmarks.indices {
                d.bookmarks[i].series.ref.serverID = server(d.bookmarks[i].series.ref.serverID)
            }
            for i in d.bookHighlights.indices {
                d.bookHighlights[i].series.ref.serverID = server(d.bookHighlights[i].series.ref.serverID)
            }
            for i in d.ratings.indices {
                d.ratings[i].series.ref.serverID = server(d.ratings[i].series.ref.serverID)
            }
            // Two servers that became one may both have held the series.
            var rated = Set<SeriesRef>()
            d.ratings = d.ratings.filter { rated.insert($0.series.ref).inserted }
            d.progress = Dictionary(d.progress.map { (k, v) in
                var v = v
                if let old = v.series?.ref.serverID { v.series?.ref.serverID = server(old) }
                return (key(k), v)
            }, uniquingKeysWith: { $0.updatedAt >= $1.updatedAt ? $0 : $1 })
            for i in (d.search?.recents ?? []).indices {
                if let old = d.search?.recents[i].series?.ref.serverID { d.search?.recents[i].series?.ref.serverID = server(old) }
            }
            d.readerOverrides = moved(d.readerOverrides)
            if var book = d.bookSettings {
                book.seriesLanguages = moved(book.seriesLanguages)
                book.seriesDirections = moved(book.seriesDirections)
                book.seriesWritings = moved(book.seriesWritings)
                book.seriesWordsPerMinute = moved(book.seriesWordsPerMinute)
                book.seriesStyles = moved(book.seriesStyles)
                d.bookSettings = book
            }
            if var b = d.browse {
                b.libraries = moved(b.libraries)
                b.seriesBookmarksSection = moved(b.seriesBookmarksSection)
                b.seriesGroupsByVolume = moved(b.seriesGroupsByVolume)
                b.seriesChapterLayout = moved(b.seriesChapterLayout)
                b.dismissedContinueReading = Dictionary(b.dismissedContinueReading.map { (key($0.key), $0.value) },
                                                        uniquingKeysWith: { max($0, $1) })
                for i in b.caughtUp.indices {
                    b.caughtUp[i].series.ref.serverID = server(b.caughtUp[i].series.ref.serverID)
                }
                d.browse = b
            }
            if var a = d.activity {
                a.hiddenFromHistory = Dictionary(a.hiddenFromHistory.map { (key($0.key), $0.value) },
                                                 uniquingKeysWith: { max($0, $1) })
                a.remapSeriesKeys(key)
                d.activity = a
            }
            if let excluded = d.stats?.activityHiddenSeries { d.stats?.activityHiddenSeries = Set(excluded.map(key)) }

            if var lists = d.readingLists {
                for i in lists.lists.indices {
                    for j in lists.lists[i].items.indices {
                        lists.lists[i].items[j].ref.serverID = server(lists.lists[i].items[j].ref.serverID)
                    }
                    // Two servers that became one may both have held the series.
                    var seen = Set<SeriesRef>()
                    lists.lists[i].items = lists.lists[i].items.filter { seen.insert($0.ref).inserted }
                }
                lists.series = Dictionary(lists.series.map { (k, v) -> (String, SeriesSummary) in
                    var v = v
                    v.ref.serverID = server(v.ref.serverID)
                    return (key(k), v)
                }, uniquingKeysWith: { a, _ in a })
                d.readingLists = lists
            }

            let newID = UUID(uuidString: pid).map { profile($0).uuidString } ?? pid
            if var existing = newData[newID] {
                existing.serverSettings.merge(d.serverSettings) { a, _ in a }
                for f in d.favorites where !existing.favorites.contains(where: { $0.series.ref == f.series.ref }) {
                    existing.favorites.append(f)
                }
                existing.progress.merge(d.progress) { $0.updatedAt >= $1.updatedAt ? $0 : $1 }
                existing.readerOverrides.merge(d.readerOverrides) { a, _ in a }
                for b in d.bookmarks where !existing.bookmarks.contains(where: { $0.id == b.id }) {
                    existing.bookmarks.append(b)
                }
                for h in d.bookHighlights where !existing.bookHighlights.contains(where: { $0.id == h.id }) {
                    existing.bookHighlights.append(h)
                }
                for r in d.ratings where !existing.ratings.contains(where: { $0.series.ref == r.series.ref }) {
                    existing.ratings.append(r)
                }
                for p in d.picturePresets where !existing.picturePresets.contains(where: { $0.id == p.id }) {
                    existing.picturePresets.append(p)
                }
                if existing.browse == nil { existing.browse = d.browse }
                existing.activity = ReadingActivity.merged(existing.activity, d.activity)
                if let more = d.readingLists {
                    // Both profiles' lists are kept, the second profile's after the first's.
                    var lists = existing.readingLists ?? ReadingLists()
                    let offset = (lists.lists.map(\.order).max() ?? -1) + 1
                    for var list in more.lists where lists.list(list.id) == nil {
                        list.order += offset
                        lists.lists.append(list)
                    }
                    lists.series.merge(more.series) { a, _ in a }
                    if lists.defaultSort == nil { lists.defaultSort = more.defaultSort }
                    if lists.skipsFinished == nil { lists.skipsFinished = more.skipsFinished }
                    if lists.moveOnAfter == nil { lists.moveOnAfter = more.moveOnAfter }
                    if lists.offersFavorites == nil { lists.offersFavorites = more.offersFavorites }
                    lists.normalize(renumber: false)
                    existing.readingLists = lists.isEmpty ? nil : lists
                }
                newData[newID] = existing
            } else {
                newData[newID] = d
            }
        }
        state.profileData = newData
    }
}
