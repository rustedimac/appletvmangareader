import Foundation

/// An OPDS address can hold a login key (Kavita's `/api/opds/<key>`,
/// `?apiKey=…`), and so can the ids and covers of everything in the feed.
/// Such a server, and everything saved from it, stays on this device: it is
/// in no synced record and in no backup.
extension AppState {
    var serversKeptOnThisDevice: [UUID] {
        servers.filter { server in
            server.addresses.contains { $0.password != nil || server.kind == .opds && $0.holdsKey }
                || server.kind == .opds && savedSeriesNameAKey(of: server)
        }.map(\.id)
    }

    /// The ids of what was saved keep the address it was saved from.
    private func savedSeriesNameAKey(of config: ServerConfig) -> Bool {
        let server = config.id
        let idsFollow = config.idsFollowOPDS
        func namesAKey(_ id: String) -> Bool { OPDSSeriesID.texts(id).contains { URL(string: $0)?.namesKey(idsFollowOPDS: idsFollow) == true } }
        return profileData.values.contains { data in
            let series = data.favorites.map(\.series) + data.bookmarks.map(\.series) + (data.browse?.caughtUp ?? []).map(\.series)
                + data.ratings.map(\.series) + Array((data.readingLists?.series ?? [:]).values)
            // A section's id is its address too.
            let sections = data.serverSettings[server.uuidString]?.selectedCategoryIDs ?? []
            if (sections + series.filter { $0.ref.serverID == server }.flatMap { [$0.libraryID, $0.coverURL?.absoluteString].compactMap { $0 } })
                .contains(where: namesAKey) { return true }
            let chapters = data.progress.filter { $0.key.hasPrefix(server.uuidString) }.values
                .flatMap { [$0.chapterID] + $0.readChapterIDs + $0.unreadChapterIDs }
            let new = data.favorites.filter { $0.series.ref.serverID == server }.compactMap(\.updates)
                .flatMap { $0.chapters + [$0.next].compactMap { $0 } }.map(\.id)
            if (chapters + new + data.bookmarks.filter { $0.series.ref.serverID == server }.map(\.chapterID)).contains(where: namesAKey) { return true }
            var keys = series.map(\.ref.storageKey) + (data.readingLists?.lists ?? []).flatMap { $0.items.map(\.ref.storageKey) }
                + data.progress.keys + data.readerOverrides.keys
            if let browse = data.browse {
                keys += Array(browse.seriesBookmarksSection.keys) + browse.seriesGroupsByVolume.keys + browse.seriesChapterLayout.keys
                    + browse.dismissedContinueReading.keys + browse.libraries.keys
            }
            if let book = data.bookSettings {
                keys += Array(book.seriesLanguages.keys) + book.seriesDirections.keys + book.seriesWritings.keys + book.seriesWordsPerMinute.keys
                    + book.seriesStyles.keys
            }
            if let log = data.activity { keys += log.seriesKeys + log.hiddenFromHistory.keys }
            keys += data.stats?.activityHiddenSeries ?? []
            return keys.contains { $0.hasPrefix(server.uuidString) && namesAKey(String($0.dropFirst(server.uuidString.count + 1))) }
        }
    }

    /// A cover keeps the server's address from when it was saved, also after
    /// the login in it moved out. Sent without that login.
    var withoutLoginsInCovers: AppState {
        func clean(_ series: inout SeriesSummary) { series = series.withoutLoginInCover }
        var state = self
        for (profile, var data) in profileData {
            for i in data.favorites.indices { clean(&data.favorites[i].series) }
            for i in data.bookmarks.indices { clean(&data.bookmarks[i].series) }
            for i in data.ratings.indices { clean(&data.ratings[i].series) }
            for i in (data.browse?.caughtUp ?? []).indices { clean(&data.browse!.caughtUp[i].series) }
            for key in (data.readingLists?.series ?? [:]).keys { clean(&data.readingLists!.series[key]!) }
            state.profileData[profile] = data
        }
        return state
    }

    /// The state without those servers, with what `synced` already holds of lists,
    /// settings and sittings. Those sync whole: without it, a server that synced
    /// before would vanish from the lists of other devices. Only entries that
    /// are still here, as they were synced, and none that names a key.
    func toSync(alreadyIn synced: [String: SyncRecord]) -> AppState {
        let kept = serversKeptOnThisDevice
        let whole: Set<SyncKind> = [.readingList, .browse, .bookSettings, .readingSessions]
        let before = kept.isEmpty ? [] : synced.values.filter { whole.contains($0.kind) && !$0.isDeleted }
        var out = self
        // The day totals of other devices keep what Hide Activity takes out here.
        for profile in out.profileData.keys { out.profileData[profile]?.stats?.activityHiddenSeries = [] }
        for id in kept { out.removeServer(id) }
        // Nothing but what stays here: not a change for the others.
        for profile in kept.isEmpty ? [] : Array(out.profileData.keys) {
            if out.profileData[profile]?.browse?.isDefault == true, synced[SyncRecord.key(.browse, profile)]?.isDeleted != false {
                out.profileData[profile]?.browse = nil
            }
            if out.profileData[profile]?.bookSettings == BookSettings(), synced[SyncRecord.key(.bookSettings, profile)]?.isDeleted != false {
                out.profileData[profile]?.bookSettings = nil
            }
        }
        guard !before.isEmpty else { return out }
        var old = AppState()
        SyncMapper.apply(SyncPatch(records: before), to: &old)
        let keys = servers.filter { kept.contains($0.id) }.flatMap(\.addresses).flatMap(\.keyParts)
        func stays(_ key: String, _ series: SeriesSummary? = nil) -> Bool {
            guard let split = key.firstIndex(where: { $0 == "|" || $0 == "/" }) else { return true }
            let idsFollow = servers.contains { key.hasPrefix($0.id.uuidString) && $0.idsFollowOPDS }
            return !(OPDSSeriesID.texts(String(key[key.index(after: split)...])) + [series?.coverURL?.absoluteString].compactMap { $0 })
                .contains { $0.namesAKey(of: keys, idsFollowOPDS: idsFollow) }
        }
        for (profile, was) in old.profileData {
            guard let mine = profileData[profile] else { old.profileData[profile] = nil; continue }
            var was = was
            if var lists = was.readingLists {
                let series = lists.series
                for i in lists.lists.indices {
                    let list = mine.readingLists?.list(lists.lists[i].id)
                    lists.lists[i].items.removeAll { list?.contains($0.ref) != true || !stays($0.ref.storageKey, series[$0.ref.storageKey]) }
                }
                was.readingLists = lists
            }
            func here<V>(_ old: inout [String: V], _ now: [String: V]?) { old = old.filter { now?[$0.key] != nil && stays($0.key) } }
            if var browse = was.browse {
                here(&browse.libraries, mine.browse?.libraries)
                here(&browse.dismissedContinueReading, mine.browse?.dismissedContinueReading)
                here(&browse.seriesBookmarksSection, mine.browse?.seriesBookmarksSection)
                here(&browse.seriesGroupsByVolume, mine.browse?.seriesGroupsByVolume)
                here(&browse.seriesChapterLayout, mine.browse?.seriesChapterLayout)
                let caughtUp = Set(mine.browse?.caughtUp.map(\.series.ref) ?? [])
                browse.caughtUp.removeAll { !caughtUp.contains($0.series.ref) || !stays($0.series.ref.storageKey, $0.series) }
                was.browse = browse
            }
            if var book = was.bookSettings {
                here(&book.seriesLanguages, mine.bookSettings?.seriesLanguages)
                here(&book.seriesDirections, mine.bookSettings?.seriesDirections)
                here(&book.seriesWritings, mine.bookSettings?.seriesWritings)
                here(&book.seriesWordsPerMinute, mine.bookSettings?.seriesWordsPerMinute)
                here(&book.seriesStyles, mine.bookSettings?.seriesStyles)
                was.bookSettings = book
            }
            old.profileData[profile] = was
        }
        out.putBack(keptServers: kept, from: old, anyServer: true)
        for (profile, var data) in out.profileData {
            guard let mine = profileData[profile] else { continue }
            // Put back at the end: the same order as here again.
            if var lists = data.readingLists {
                for i in lists.lists.indices {
                    let refs = mine.readingLists?.list(lists.lists[i].id)?.items.map(\.ref) ?? []
                    let place = Dictionary(refs.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
                    lists.lists[i].items.sort { (place[$0.ref] ?? .max) < (place[$1.ref] ?? .max) }
                }
                data.readingLists = lists
            }
            if var log = data.activity, let was = old.profileData[profile]?.activity, let now = mine.activity {
                for (day, devices) in log.sessions {
                    for (device, list) in devices {
                        let named = was.sessions[day]?[device] ?? []
                        for i in list.indices where log.seriesKey(of: list[i]) == nil {
                            guard let key = now.sessions[day]?[device].flatMap({ now.seriesKey(of: $0[i]) }), stays(key),
                                  named.contains(where: { $0.start == list[i].start && was.seriesKey(of: $0) == key }) else { continue }
                            log.sessions[day]![device]![i].series = log.index(forSeries: key)
                        }
                    }
                }
                data.activity = log
            }
            out.profileData[profile] = data
        }
        return out
    }

    /// Lists, Home preferences and book settings sync whole, so another device's version
    /// arrives without what this one kept back. Puts it in again. `oldWins`:
    /// what arrived can hold older choices for a server that synced before.
    mutating func putBack(keptServers: [UUID], from old: AppState, anyServer: Bool = false, oldWins: Bool = false) {
        for (profile, was) in old.profileData {
            guard var data = profileData[profile] else { continue }
            for id in keptServers where anyServer || server(id) != nil {
                let prefix = id.uuidString + "|"
                if let book = was.bookSettings {
                    let prefix = id.uuidString + "/"
                    // Another device may have reset them.
                    var mine = BookSettings()
                    mine.takeSeries(prefix, from: book)
                    if data.bookSettings == nil, mine != BookSettings() { data.bookSettings = mine }
                    data.bookSettings?.takeSeries(prefix, from: book, oldWins: oldWins)
                }
                if let browse = was.browse {
                    var others = browse
                    others.removeServer(id)
                    if data.browse == nil, others != browse { data.browse = BrowsePreferences() }
                    data.browse?.libraries.putBack(prefix, from: browse.libraries, oldWins: oldWins)
                    data.browse?.dismissedContinueReading.putBack(prefix, from: browse.dismissedContinueReading, oldWins: oldWins)
                    data.browse?.seriesBookmarksSection.putBack(prefix, from: browse.seriesBookmarksSection, oldWins: oldWins)
                    data.browse?.seriesGroupsByVolume.putBack(prefix, from: browse.seriesGroupsByVolume, oldWins: oldWins)
                    data.browse?.seriesChapterLayout.putBack(prefix, from: browse.seriesChapterLayout, oldWins: oldWins)
                    let mine = Set(browse.caughtUp.map(\.series.ref).filter { $0.serverID == id })
                    if oldWins { data.browse?.caughtUp.removeAll { mine.contains($0.series.ref) } }
                    let known = Set(data.browse?.caughtUp.map(\.series.ref) ?? [])
                    data.browse?.caughtUp += browse.caughtUp.filter { $0.series.ref.serverID == id && !known.contains($0.series.ref) }
                    data.browse?.caughtUp.sort { $0.caughtUpAt > $1.caughtUpAt }
                }
                for list in was.readingLists?.lists ?? [] {
                    guard let i = data.readingLists?.lists.firstIndex(where: { $0.id == list.id }) else { continue }
                    for item in list.items where item.ref.serverID == id && data.readingLists?.lists[i].contains(item.ref) == false {
                        data.readingLists?.lists[i].items.append(item)
                        data.readingLists?.series[item.ref.storageKey] = was.readingLists?.series[item.ref.storageKey]
                    }
                }
            }
            profileData[profile] = data
        }
    }
}

private extension ServerConfig {
    /// A feed right at /api/opds has its ids where another has its key.
    var idsFollowOPDS: Bool {
        addresses.contains { $0.path.range(of: "/api/opds/?$", options: [.regularExpression, .caseInsensitive]) != nil }
    }
}

extension OPDSSeriesID {
    /// The addresses in a series or chapter id, or the id itself.
    static func texts(_ id: String) -> [String] {
        let book: OPDSBook
        switch OPDSSeriesID(id) {
        case .folder(let url)?: return [url.absoluteString]
        case .book(let one)?: book = one
        case nil:
            guard let one = OPDSBook(chapterID: id) else { return [id] }
            book = one
        }
        // Every text field: `testEveryAddressInABookIsLookedAt` fails when one is missing.
        return [book.title, book.stream, book.divina, book.file, book.fileType, book.cover, book.summary]
            .compactMap { $0 }.filter { $0.contains("://") }
    }
}

private extension String {
    /// Whether this address or id holds one of `keys` or names another.
    func namesAKey(of keys: [String], idsFollowOPDS: Bool) -> Bool {
        keys.contains(where: contains) || URL(string: self)?.namesKey(idsFollowOPDS: idsFollowOPDS) == true
    }
}

extension SyncMapper {
    /// Removing a server also takes its series out of lists, settings and
    /// sittings that stay. The records that put them in again, as they were in
    /// `synced`, with everything changed here since then kept.
    static func puttingBack(_ servers: [UUID], asIn synced: [SyncRecord], into state: AppState) -> [SyncRecord] {
        guard !servers.isEmpty else { return [] }
        var old = AppState(), new = state
        apply(SyncPatch(records: synced), to: &old)
        new.putBack(keptServers: servers, from: old)
        var without = old
        servers.forEach { without.removeServer($0) }
        // These records are only applied here, so what stays here is in them.
        let was = payloads(from: old, keptHere: true), stripped = payloads(from: without, keptHere: true)
        let now = payloads(from: state, keptHere: true), merged = payloads(from: new, keptHere: true)
        return now.compactMap { key, item in
            guard let before = was[key], let less = stripped[key], !samePayload(item.kind, before.payload, less.payload) else { return nil }
            var value = merged[key]?.payload ?? item.payload
            if samePayload(item.kind, item.payload, less.payload) {
                value = before.payload // nothing else changed: exactly as it was
            } else if item.kind == .readingSessions, let sittings = decode([SyncedSession].self, item.payload),
                      let named = decode([SyncedSession].self, before.payload) {
                value = encode(sittings.map { one in one.series.isEmpty ? named.first { $0.start == one.start } ?? one : one })
            }
            return samePayload(item.kind, value, item.payload) ? nil
                : SyncRecord(key: key, kind: item.kind, payload: value, modifiedAt: .distantPast, deviceID: "")
        }
    }
}

extension SeriesSummary {
    var withoutLoginInCover: SeriesSummary {
        guard let url = coverURL, url.user != nil || url.password != nil,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return self }
        (parts.user, parts.password) = (nil, nil)
        var series = self
        series.coverURL = parts.url
        return series
    }
}

private extension BookSettings {
    mutating func takeSeries(_ prefix: String, from old: BookSettings, oldWins: Bool = false) {
        seriesLanguages.putBack(prefix, from: old.seriesLanguages, oldWins: oldWins)
        seriesDirections.putBack(prefix, from: old.seriesDirections, oldWins: oldWins)
        seriesWritings.putBack(prefix, from: old.seriesWritings, oldWins: oldWins)
        seriesWordsPerMinute.putBack(prefix, from: old.seriesWordsPerMinute, oldWins: oldWins)
        seriesStyles.putBack(prefix, from: old.seriesStyles, oldWins: oldWins)
    }
}

private extension Dictionary where Key == String {
    /// Adds the entries of `old` under `prefix`.
    mutating func putBack(_ prefix: String, from old: Self, oldWins: Bool = false) {
        merge(old.filter { $0.key.hasPrefix(prefix) }) { new, old in oldWins ? old : new }
    }
}

extension URL {
    /// Whether an OPDS address looks like it holds a key: a login, Kavita's
    /// `/api/opds/<key>`, a query value named like one, or a long part that
    /// mixes letters and digits like a random one.
    var holdsKey: Bool {
        namesKey || !randomParts.isEmpty
    }

    var randomParts: [String] { (pathComponents + queryItems.compactMap(\.value)).filter(Self.looksRandom) }

    /// The parts of a server's address that are its key.
    var keyParts: [String] {
        guard holdsKey else { return [] }
        let afterOPDS = path.range(of: "/api/opds/", options: .caseInsensitive).map { String(path[$0.upperBound...].prefix { $0 != "/" }) }
        // A shorter one would be found in ids that have nothing to do with it.
        return (randomParts + queryItems.filter { Self.isKeyName($0.name) }.compactMap(\.value)
            + [afterOPDS].compactMap { $0 }.filter { !Self.isVersion($0) }).filter { $0.count >= 6 }
    }

    private static func isKeyName(_ name: String) -> Bool {
        name.range(of: "key(?!word)|token|auth(?!or)|pass|pwd|secret", options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func isVersion(_ part: String) -> Bool { part.range(of: "^v[0-9.]+$", options: .regularExpression) != nil }

    /// As `holdsKey`, without the guess about random parts: the address of a
    /// series often has a random id.
    var namesKey: Bool { namesKey(idsFollowOPDS: false) }

    func namesKey(idsFollowOPDS: Bool) -> Bool {
        user != nil
            || !idsFollowOPDS && path.range(of: "/api/opds/(?!v[0-9.]+(/|$))[^/]", options: [.regularExpression, .caseInsensitive]) != nil
            || queryItems.contains { item in
                item.value?.isEmpty == false && Self.isKeyName(item.name)
            }
    }

    private var queryItems: [URLQueryItem] { URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems ?? [] }

    /// 16 characters or more, changing between letters and digits at least 3 times.
    private static func looksRandom(_ text: String) -> Bool {
        let kinds = text.filter { $0.isLetter || $0.isNumber }.map(\.isNumber)
        return text.count >= 16 && zip(kinds, kinds.dropFirst()).filter { $0 != $1 }.count >= 3
    }
}
