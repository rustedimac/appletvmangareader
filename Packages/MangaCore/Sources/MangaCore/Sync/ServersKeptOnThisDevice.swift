import Foundation

/// An OPDS address can hold a login key (Kavita's `/api/opds/<key>`,
/// `?apiKey=…`), and so can the ids and covers of everything in the feed.
/// Such a server, and everything saved from it, stays on this device: it is
/// in no synced record and in no backup.
extension AppState {
    var serversKeptOnThisDevice: [UUID] {
        servers.filter { server in
            server.addresses.contains { $0.password != nil || server.kind == .opds && $0.holdsKey }
                || server.kind == .opds && savedSeriesNameAKey(of: server.id)
        }.map(\.id)
    }

    /// The ids of what was saved keep the address it was saved from.
    private func savedSeriesNameAKey(of server: UUID) -> Bool {
        let prefix = server.uuidString + "|"
        return profileData.values.contains { data in
            data.progress.keys.contains { $0.hasPrefix(prefix) && OPDSSeriesID.namesAKey(String($0.dropFirst(prefix.count))) }
                || data.favorites.contains { $0.series.ref.serverID == server && OPDSSeriesID.namesAKey($0.series.ref.seriesID) }
                || data.bookmarks.contains { $0.series.ref.serverID == server && OPDSSeriesID.namesAKey($0.series.ref.seriesID) }
        }
    }

    /// The state without those servers.
    var withoutServersKeptHere: AppState {
        var state = self
        for id in serversKeptOnThisDevice { state.removeServer(id) }
        return state
    }

    /// Lists, Home preferences and book settings sync whole, so another device's version
    /// arrives without what this one kept back. Puts it in again.
    mutating func putBack(keptServers: [UUID], from old: AppState) {
        for (profile, was) in old.profileData {
            guard var data = profileData[profile] else { continue }
            for id in keptServers where server(id) != nil {
                let prefix = id.uuidString + "|"
                if let book = was.bookSettings, data.bookSettings != nil {
                    let prefix = id.uuidString + "/"
                    data.bookSettings?.seriesLanguages.putBack(prefix, from: book.seriesLanguages)
                    data.bookSettings?.seriesDirections.putBack(prefix, from: book.seriesDirections)
                    data.bookSettings?.seriesWritings.putBack(prefix, from: book.seriesWritings)
                    data.bookSettings?.seriesWordsPerMinute.putBack(prefix, from: book.seriesWordsPerMinute)
                }
                if let browse = was.browse, data.browse != nil {
                    data.browse?.libraries.putBack(prefix, from: browse.libraries)
                    data.browse?.dismissedContinueReading.putBack(prefix, from: browse.dismissedContinueReading)
                    data.browse?.seriesBookmarksSection.putBack(prefix, from: browse.seriesBookmarksSection)
                    data.browse?.seriesGroupsByVolume.putBack(prefix, from: browse.seriesGroupsByVolume)
                    data.browse?.seriesChapterLayout.putBack(prefix, from: browse.seriesChapterLayout)
                    let known = Set(data.browse?.caughtUp.map(\.series.ref) ?? [])
                    data.browse?.caughtUp += browse.caughtUp.filter { $0.series.ref.serverID == id && !known.contains($0.series.ref) }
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

extension OPDSSeriesID {
    static func namesAKey(_ seriesID: String) -> Bool {
        switch OPDSSeriesID(seriesID) {
        case .folder(let url)?: return url.namesKey
        case .book(let book)?:
            let fields = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(book))) as? [String: Any]
            return fields?.values.contains { ($0 as? String).flatMap { URL(string: $0) }?.namesKey == true } == true
        case nil: return false
        }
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

private extension Dictionary where Key == String {
    /// The entries of `old` under `prefix` that aren't here.
    mutating func putBack(_ prefix: String, from old: Self) {
        merge(old.filter { $0.key.hasPrefix(prefix) }) { new, _ in new }
    }
}

extension URL {
    /// Whether an OPDS address looks like it holds a key: a login, Kavita's
    /// `/api/opds/<key>`, a query value named like one, or a long part that
    /// mixes letters and digits like a random one.
    var holdsKey: Bool {
        namesKey || pathComponents.contains(where: Self.looksRandom)
            || queryItems.contains { Self.looksRandom($0.value ?? "") }
    }

    /// As `holdsKey`, without the guess about random parts: the address of a
    /// series often has a random id.
    var namesKey: Bool {
        user != nil
            || path.range(of: "/api/opds/(?!v[0-9.]+(/|$))[^/]", options: [.regularExpression, .caseInsensitive]) != nil
            || queryItems.contains { item in
                item.value?.isEmpty == false && item.name
                    .range(of: "key|token|auth(?!or)|pass|pwd|secret", options: [.regularExpression, .caseInsensitive]) != nil
            }
    }

    private var queryItems: [URLQueryItem] { URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems ?? [] }

    /// 16 characters or more, changing between letters and digits at least 3 times.
    private static func looksRandom(_ text: String) -> Bool {
        let kinds = text.filter { $0.isLetter || $0.isNumber }.map(\.isNumber)
        return text.count >= 16 && zip(kinds, kinds.dropFirst()).filter { $0 != $1 }.count >= 3
    }
}
