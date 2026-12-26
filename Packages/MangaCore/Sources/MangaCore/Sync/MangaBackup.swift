import Foundation

/// A versioned JSON backup of everything that syncs: works with no Apple
/// Developer membership and no iCloud, and is a readable file an iPhone or
/// Mac version could import.
///
/// ```json
/// {
///   "format": "mangareader-backup",
///   "version": 1,
///   "exportedAt": "2026-11-25T10:00:00Z",
///   "app": "0.1.0",
///   "records": [
///     { "key": "favorite/<profile>/<server>|42", "kind": "favorite",
///       "modifiedAt": "2026-11-20T08:00:00Z", "value": { ... } }
///   ]
/// }
/// ```
///
/// Same records and merge rules as iCloud sync. Restoring merges: favorites
/// and servers are added, progress keeps the furthest-along position and
/// every read chapter, and settings take the backup's values. Nothing is
/// deleted. Logins and API keys are never in a backup, and neither is a
/// server whose address holds one.
public enum MangaBackup {
    public static let format = "mangareader-backup"
    public static let version = 1

    public enum BackupError: Error, Equatable, LocalizedError {
        case notABackup
        case newerVersion(Int)
        /// Turned down (or left unanswered) on the device it was sent to.
        case declined

        public var errorDescription: String? {
            switch self {
            case .notABackup: return "This file isn't an \(AppName.written) backup."
            case .newerVersion(let v): return "This backup was made by a newer version of the app (format \(v)). Update the app first."
            case .declined: return "It wasn't confirmed on the Apple TV."
            }
        }
    }

    // MARK: Export

    /// `wordLists` are the profiles' Word Lists (docs/WORD_LIST.md), kept
    /// outside `AppState`: one `wordListEntry` record per entry.
    public static func export(state: AppState, wordLists: [UUID: WordList] = [:], appVersion: String? = nil,
                              deviceID: String = "backup", now: Date = Date()) -> Data {
        let kept = state.serversKeptOnThisDevice
        let words = wordLists.flatMap { profile, list in
            var list = list
            kept.forEach { list.removeServer($0) }
            return list.entries.map { entry in
                var entry = entry
                for i in entry.appearances.indices {
                    entry.appearances[i].series = entry.appearances[i].series.withoutSecrets.withoutLoginInCover
                }
                return SyncRecord(key: SyncRecord.key(.wordListEntry, "\(profile.uuidString)/\(entry.id)"), kind: .wordListEntry,
                           payload: try? JSONEncoder().encode(entry), modifiedAt: entry.updatedAt, deviceID: deviceID)
            } + (list.playlists ?? []).map { playlist in
                SyncRecord(key: SyncRecord.key(.wordPlaylist, "\(profile.uuidString)/\(playlist.id.uuidString)"),
                           kind: .wordPlaylist, payload: try? JSONEncoder().encode(playlist),
                           modifiedAt: playlist.updatedAt, deviceID: deviceID)
            }
        }
        let records = (Array(SyncMerge.localRecords(state: state, reference: [:], deviceID: deviceID, now: now,
                                                    joining: true).values) + words).sorted { $0.key < $1.key }
        let iso = ISO8601DateFormatter()
        let items: [[String: Any]] = records.compactMap { r in
            guard let payload = r.payload,
                  let value = try? JSONSerialization.jsonObject(with: payload, options: [.fragmentsAllowed]) else { return nil }
            // Values without their own date are stamped with the export time,
            // so restoring brings back the settings in the backup.
            let stamp = r.modifiedAt == .distantPast ? now : r.modifiedAt
            return ["key": r.key, "kind": r.kind.rawValue, "modifiedAt": iso.string(from: stamp), "value": value]
        }
        var root: [String: Any] = ["format": format, "version": version, "exportedAt": iso.string(from: now), "records": items]
        if let appVersion { root["app"] = appVersion }
        return (try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }

    // MARK: Import

    public static func parse(_ data: Data) throws -> [SyncRecord] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["format"] as? String == format,
              let v = root["version"] as? Int,
              let items = root["records"] as? [[String: Any]] else { throw BackupError.notABackup }
        guard v <= version else { throw BackupError.newerVersion(v) }
        let iso = ISO8601DateFormatter()
        return items.compactMap { item in
            guard let key = item["key"] as? String, let kind = item["kind"] as? String,
                  key.hasPrefix(kind + "/"),
                  let value = item["value"],
                  let payload = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
            else { return nil }
            let date = (item["modifiedAt"] as? String).flatMap(iso.date(from:)) ?? .distantPast
            return SyncRecord(key: key, kind: SyncKind(kind), payload: payload, modifiedAt: date, deviceID: "backup")
        }
    }

    /// The backup's Word Lists (entries and playlists), by profile. Not
    /// part of `restorePatch`: the lists live in their own files.
    public static func wordLists(in backup: [SyncRecord]) -> [UUID: WordList] {
        var entries: [UUID: [WordListEntry]] = [:], playlists: [UUID: [WordPlaylist]] = [:]
        for record in backup where record.kind == .wordListEntry || record.kind == .wordPlaylist {
            guard let profile = UUID(uuidString: String(record.id.prefix { $0 != "/" })), let payload = record.payload
            else { continue }
            if record.kind == .wordPlaylist {
                if let playlist = try? JSONDecoder().decode(WordPlaylist.self, from: payload) { playlists[profile, default: []].append(playlist) }
            } else if let entry = try? JSONDecoder().decode(WordListEntry.self, from: payload) {
                entries[profile, default: []].append(entry)
            }
        }
        return Dictionary(uniqueKeysWithValues: Set(entries.keys).union(playlists.keys).map { profile in
            var list = WordList(entries: entries[profile] ?? [])
            list.mergePlaylists(playlists[profile] ?? [])
            return (profile, list)
        })
    }

    /// The backup with this device's ids for the servers and profiles both
    /// have, so a restore changes no id here: content levels, downloads,
    /// ink, trackers and logins are kept under them. On a new install the
    /// profile takes the backup's id instead (`newInstallRemap`).
    ///
    /// Ids are UUIDs, so replacing their text reaches every place a record
    /// holds one: keys, refs, "server|series" strings, and folder cover
    /// URLs, which write it in lower case.
    public static func withLocalIDs(_ backup: [SyncRecord], in state: AppState) -> [SyncRecord] {
        var remap = SyncRemap.matching(incoming: backup, local: state)
        if isNewInstall(state) { remap.profiles = [:] }
        guard !remap.isEmpty else { return backup }
        let ids = (Array(remap.servers) + Array(remap.profiles)).flatMap { pair in
            let ours = pair.key.uuidString, theirs = pair.value.uuidString
            return [(theirs, ours), (theirs.lowercased(), ours.lowercased())]
        }
        func local(_ text: String) -> String {
            ids.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        }
        return backup.map { record in
            var record = record
            record.key = local(record.key)
            record.payload = record.payload.map { Data(local(String(decoding: $0, as: UTF8.self)).utf8) }
            return record
        }
    }

    /// One profile, with nothing added or read yet.
    static func isNewInstall(_ state: AppState) -> Bool {
        state.profiles.count == 1
            && state.servers.allSatisfy { [FreeLibrary.serverID, BooksLibrary.serverID].contains($0.id) }
            && state.profileData.values.allSatisfy {
                $0.progress.isEmpty && $0.favorites.isEmpty && $0.bookmarks.isEmpty && $0.ratings.isEmpty && $0.activity == nil
            }
    }

    /// On a new install, the backup's id for the profile: logins left in
    /// the keychain, ink and downloads may still be here under it.
    static func newInstallRemap(_ backup: [SyncRecord], in state: AppState) -> SyncRemap {
        guard isNewInstall(state) else { return SyncRemap() }
        return SyncRemap(profiles: SyncRemap.matching(incoming: backup, local: state).profiles)
    }

    /// The changes that restoring `backup` makes to `state`. No id here
    /// changes (`withLocalIDs`), except on a new install.
    ///
    /// A backup arrives from any device on the Wi-Fi that has the page's
    /// code, so it never moves a server that's already here to another
    /// address (its saved login would follow, to whoever runs that address)
    /// or changes who can use it (which content levels apply there would
    /// change too), and never writes data for a profile that neither exists
    /// here nor comes in the backup.
    public static func restorePatch(state: AppState, backup: [SyncRecord], deviceID: String = "local") -> SyncPatch {
        let remap = newInstallRemap(backup, in: state)
        var state = state
        remap.apply(to: &state)
        let readable = withLocalIDs(backup, in: state).filter { !$0.isDeleted && SyncMapper.canRead($0) }
        let profiles = Set(state.profiles.map(\.id))
            .union(readable.filter { $0.kind == .profile }.compactMap { UUID(uuidString: id(of: $0)) })
        let incoming = readable.compactMap { record -> SyncRecord? in
            if record.kind == .server { return keepingAddressAndUsers(record, in: state) }
            guard record.kind != .profile,
                  let owner = UUID(uuidString: String(id(of: record).prefix { $0 != "/" })) else { return record }
            guard profiles.contains(owner) else { return nil }
            return record.kind == .serverSettings ? keepingLibraries(record, in: state) : record
        }
        return SyncPatch(remap: remap, records: merged(incoming, into: state, deviceID: deviceID, now: Date()))
    }

    /// `incoming` with what is here merged in: newer values here stay, and what
    /// would change nothing is left out.
    static func merged(_ incoming: [SyncRecord], into state: AppState, deviceID: String, now: Date) -> [SyncRecord] {
        let local = SyncMerge.localRecords(state: state, reference: [:], deviceID: deviceID, now: now, joining: true)
        // An older backup can hold a server that stays here.
        let all = SyncMerge.localRecords(state: state, reference: [:], deviceID: deviceID, now: now, joining: true, keptHere: true)
        var records: [SyncRecord] = []
        for b in incoming {
            guard let l = local[b.key] ?? all[b.key] else { records.append(b); continue }
            let merged: SyncRecord
            if b.kind == .progress {
                merged = SyncMerge.merge(l, b)
            } else if let here = dayRead(l), let there = dayRead(b) {
                // One device's day only grows. With equal times, the copy that
                // names more series: a removed server takes its names along, and
                // a backup leaves out those of a server that stays here.
                merged = here >= there ? l : b
            } else {
                merged = l.modifiedAt > b.modifiedAt ? l : b
            }
            if !SyncMapper.samePayload(b.kind, merged.payload, l.payload) { records.append(merged) }
        }
        return records
    }

    /// The reading time in a day's total or its sittings and how many of them
    /// name their series, nil for other kinds.
    private static func dayRead(_ record: SyncRecord) -> (seconds: Double, named: Int)? {
        guard let payload = record.payload else { return nil }
        switch record.kind {
        case .readingDay: return SyncMapper.decode(ReadingDay.self, payload).map { ($0.seconds, 0) }
        case .readingSessions: return SyncMapper.decode([SyncMapper.SyncedSession].self, payload).map { list in
            (Double(list.map(\.seconds).reduce(0, +)), list.filter { !$0.series.isEmpty }.count)
        }
        default: return nil
        }
    }

    /// The record's id: its key without the "<kind>/" prefix.
    static func id(of record: SyncRecord) -> String {
        String(record.key.dropFirst(record.kind.rawValue.count + 1))
    }

    /// A server record with the address of the same server here, if any,
    /// and who can use it.
    static func keepingAddressAndUsers(_ record: SyncRecord, in state: AppState) -> SyncRecord? {
        guard let uuid = UUID(uuidString: id(of: record)), let local = state.server(uuid) else { return record }
        guard let payload = record.payload, var value = SyncMapper.decode(ServerConfig.self, payload) else { return nil }
        // Every address: an alternate is one the login goes to as well.
        value.baseURL = local.baseURL
        value.alternateURLs = local.alternateURLs
        value.onlyForProfileID = local.onlyForProfileID
        var out = record
        out.payload = SyncMapper.encode(value)
        return out
    }

    /// Settings that say nothing about libraries take this device's choice,
    /// so restoring them again changes nothing.
    static func keepingLibraries(_ record: SyncRecord, in state: AppState) -> SyncRecord {
        guard let (profile, server) = SyncMapper.split(id(of: record)), let payload = record.payload,
              var value = SyncMapper.decode(SyncMapper.SyncedServerSettings.self, payload), !value.saysLibraries,
              let mine = state.profileData[profile.uuidString]?.serverSettings[server] else { return record }
        value.selectedCategoryIDs = mine.selectedCategoryIDs?.sorted()
        value.saysLibraries = true
        var out = record
        out.payload = SyncMapper.encode(value)
        return out
    }

    /// What restoring would change, for the person to confirm first, e.g.
    /// "3 favorites, 12 series' progress".
    public static func preview(_ patch: SyncPatch) -> String {
        summary(counts: Dictionary(patch.records.map { ($0.kind, 1) }, uniquingKeysWith: +))
    }

    /// A short summary for the person, e.g. "3 favorites, 12 series' progress".
    public static func summary(_ effects: SyncApplyEffects, savedWords: Int = 0) -> String {
        summary(counts: effects.appliedCount.merging([.wordListEntry: savedWords], uniquingKeysWith: +))
    }

    static func summary(counts: [SyncKind: Int]) -> String {
        let names: [(SyncKind, String, String)] = [
            (.server, "server", "servers"), (.profile, "profile", "profiles"),
            (.favorite, "favorite", "favorites"), (.progress, "series' progress", "series' progress"),
            (.readerDefaults, "reader default", "reader defaults"),
            (.readerOverride, "series reader setting", "series reader settings"),
            (.serverSettings, "server setting", "server settings"),
            (.bookmark, "bookmark", "bookmarks"), (.rating, "rating", "ratings"),
            (.readingList, "list", "lists"),
            (.wordListEntry, "Word List entry", "Word List entries"),
        ]
        let parts = names.compactMap { kind, one, many -> String? in
            guard let n = counts[kind], n > 0 else { return nil }
            return "\(n) \(n == 1 ? one : many)"
        }
        return parts.isEmpty ? "Nothing new: everything in the backup was already here." : parts.joined(separator: ", ")
    }
}
