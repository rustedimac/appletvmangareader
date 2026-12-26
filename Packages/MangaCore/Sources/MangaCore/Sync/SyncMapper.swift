import Foundation

/// Turns `AppState` into `SyncRecord`s and applies records back.
///
/// What syncs (see docs/ICLOUD.md):
/// - servers (name, kind, address; never logins or API keys),
/// - profiles (name, symbol, color),
/// - per profile: per-server settings (library selection, progress sync
///   toggle), favorites, reading progress, default reader settings and
///   per-series reader settings, and browse preferences (Home rows, poster
///   size, per-library sort and reading style), whether the profile
///   finished the first-run welcome, bookmarks, ratings, book reader settings, the
///   Favorites sort and the webtoon auto-scroll speed, the reading log
///   (day totals and per-series sittings) and History choices (Collection tab),
///   the profile's own lists of series (Collection > Lists) and their default sort,
/// - whether the built-in Free Library was removed.
///
/// Secrets stay in the device's Keychain, and a server whose address holds
/// one stays on the device (`serversKeptOnThisDevice`). New features add a `Domain` to
/// `domains` with their own kind; nothing else in sync has to change.
public enum SyncMapper {
    /// A kind of record: how to read it from state and write it back.
    struct Domain {
        let kind: SyncKind
        /// Apply order: servers and profiles before what refers to them.
        let order: Int
        /// id → canonical payload, for everything of this kind in the state.
        let values: (AppState) -> [String: Data]
        /// Whether two payloads mean the same value.
        let same: (Data, Data) -> Bool
        /// Whether this build can read the payload.
        let readable: (Data) -> Bool
        /// The payload with only what this build reads of it.
        let known: (Data) -> Data?
        /// A timestamp the value carries itself, used for records this device
        /// never synced before (so a device joining sync doesn't stamp
        /// everything "now" and overwrite the cloud).
        let natural: (Data) -> Date?
        /// Writes the value (nil = delete). Returns side effects.
        let apply: (inout AppState, String, Data?, inout SyncApplyEffects) -> Void
    }

    // MARK: Encoding

    static func encode<V: Encodable>(_ value: V) -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return (try? e.encode(value)) ?? Data()
    }

    static func decode<V: Decodable>(_ type: V.Type, _ data: Data) -> V? {
        try? JSONDecoder().decode(type, from: data)
    }

    static func domain<V: Codable & Equatable>(
        _ kind: SyncKind, order: Int, _ type: V.Type,
        natural: @escaping (V) -> Date? = { _ in nil },
        values: @escaping (AppState) -> [String: V],
        apply: @escaping (inout AppState, String, V?, inout SyncApplyEffects) -> Void
    ) -> Domain {
        Domain(kind: kind, order: order,
               values: { values($0).mapValues { encode($0) } },
               same: { a, b in a == b || (decode(V.self, a).map { $0 == decode(V.self, b) } ?? false) },
               readable: { decode(V.self, $0) != nil },
               known: { decode(V.self, $0).map { encode($0) } },
               natural: { decode(V.self, $0).flatMap(natural) },
               apply: { state, id, data, effects in
                   if let data {
                       guard let value = decode(V.self, data) else { return }
                       apply(&state, id, value, &effects)
                   } else {
                       apply(&state, id, nil, &effects)
                   }
               })
    }

    // MARK: Payloads that need a canonical form

    /// `ProfileServerSettings` with the selection as a sorted list, so the
    /// same selection always encodes the same way.
    struct SyncedServerSettings: Codable, Equatable {
        var syncProgressToServer: Bool
        var selectedCategoryIDs: [String]?
        /// Whether the record says which libraries: `null` is all of them,
        /// a missing field no choice, which leaves the device's own alone.
        var saysLibraries = true
        /// Whether the profile turned the server off. Optional, so records
        /// from older builds still read.
        var turnedOff: Bool?

        init(_ s: ProfileServerSettings) {
            syncProgressToServer = s.syncProgressToServer
            selectedCategoryIDs = s.selectedCategoryIDs.map { $0.sorted() }
            turnedOff = s.turnedOff
        }

        private enum CodingKeys: String, CodingKey { case syncProgressToServer, selectedCategoryIDs, turnedOff }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            syncProgressToServer = try c.decode(Bool.self, forKey: .syncProgressToServer)
            selectedCategoryIDs = try c.decodeIfPresent([String].self, forKey: .selectedCategoryIDs)
            saysLibraries = c.contains(.selectedCategoryIDs)
            turnedOff = try c.decodeIfPresent(Bool.self, forKey: .turnedOff)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(syncProgressToServer, forKey: .syncProgressToServer)
            if saysLibraries { try c.encode(selectedCategoryIDs, forKey: .selectedCategoryIDs) }
            try c.encodeIfPresent(turnedOff, forKey: .turnedOff)
        }

        /// Records from before `null` was written count as unchanged.
        static func == (a: Self, b: Self) -> Bool {
            a.syncProgressToServer == b.syncProgressToServer && a.selectedCategoryIDs == b.selectedCategoryIDs
                && a.turnedOff == b.turnedOff
        }

        func apply(to s: inout ProfileServerSettings) {
            s.syncProgressToServer = syncProgressToServer
            if saysLibraries { s.selectedCategoryIDs = selectedCategoryIDs.map(Set.init) }
            s.turnedOff = turnedOff
        }
    }

    /// A `ReadingSession` that names its series by key, not by a
    /// device's own index.
    struct SyncedSession: Codable, Equatable {
        /// `SeriesRef.storageKey`; "" when the series was forgotten.
        var series: String
        var start: Int
        var end: Int
        var seconds: Int
        var pages: Int
        var chapters: Int
        /// Centimetres scrolled in the vertical reader; absent when none.
        var centimetres: Int?
        /// Text read in a book; absent when none.
        var words: Int?
        var characters: Int?

        init(series: String, session: ReadingSession) {
            self.series = series
            start = session.start
            end = session.end
            seconds = Int(session.seconds.rounded())
            pages = session.pages
            chapters = session.chapters
            let scrolled = Int((session.metres * 100).rounded())
            centimetres = scrolled > 0 ? scrolled : nil
            words = session.text.words > 0 ? session.text.words : nil
            characters = session.text.characters > 0 ? session.text.characters : nil
        }

        /// The sitting for this device's log, adding the series to its list.
        func session(in activity: inout ReadingActivity) -> ReadingSession {
            let s = min(max(start, 0), 1439)
            return ReadingSession(series: activity.index(forSeries: series), start: s,
                                  end: min(max(end, s), 1439), seconds: Double(max(seconds, 0)),
                                  pages: max(pages, 0), chapters: max(chapters, 0),
                                  metres: Double(max(centimetres ?? 0, 0)) / 100,
                                  text: BookText(words: max(words ?? 0, 0), characters: max(characters ?? 0, 0)))
        }
    }

    // MARK: Ids

    /// "<profile>/<rest>" → (profile, rest).
    static func split(_ id: String) -> (UUID, String)? {
        guard let slash = id.firstIndex(of: "/"), let profile = UUID(uuidString: String(id[..<slash])) else { return nil }
        return (profile, String(id[id.index(after: slash)...]))
    }

    static func perProfile<V>(_ state: AppState, _ body: (ProfileData) -> [String: V]) -> [String: V] {
        var out: [String: V] = [:]
        for (profile, data) in state.profileData {
            for (id, v) in body(data) { out["\(profile)/\(id)"] = v }
        }
        return out
    }

    static func data(_ state: inout AppState, _ profile: UUID, _ body: (inout ProfileData) -> Void) {
        var d = state.profileData[profile.uuidString] ?? ProfileData()
        body(&d)
        state.profileData[profile.uuidString] = d
    }

    // MARK: Domains

    static let domains: [Domain] = [
        // Books stays on the device its books were opened on: its files
        // aren't in iCloud, so another device would show it empty
        // (`BooksLibrary`).
        domain(.server, order: 0, ServerConfig.self,
               values: { state in
                   Dictionary(state.servers.filter { !BooksLibrary.isBooks($0) }.map { ($0.id.uuidString, $0) },
                              uniquingKeysWith: { a, _ in a })
               },
               apply: { state, id, value, effects in
                   guard let uuid = UUID(uuidString: id), !BooksLibrary.isBooks(uuid) else { return }
                   if var value {
                       value.id = uuid
                       if state.server(uuid) != nil { state.updateServer(value) } else { state.addServer(value) }
                   } else if state.server(uuid) != nil {
                       state.removeServer(uuid)
                       effects.removedServerIDs.insert(uuid)
                       // Otherwise the next launch adds it back and the
                       // re-added copy wins over the removal everywhere.
                       if uuid == FreeLibrary.serverID { state.freeLibraryRemoved = true }
                   }
               }),
        domain(.profile, order: 1, Profile.self,
               values: { Dictionary($0.profiles.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { a, _ in a }) },
               apply: { state, id, value, effects in
                   guard let uuid = UUID(uuidString: id) else { return }
                   if var value {
                       value.id = uuid
                       if state.profiles.contains(where: { $0.id == uuid }) {
                           state.updateProfile(value)
                       } else {
                           state.profiles.append(value)
                           if state.profileData[id] == nil { state.profileData[id] = ProfileData() }
                       }
                   } else if state.removeProfile(uuid) {
                       effects.removedProfileIDs.insert(uuid)
                   }
               }),
        domain(.serverSettings, order: 2, SyncedServerSettings.self,
               values: { perProfile($0) { $0.serverSettings.mapValues(SyncedServerSettings.init) } },
               apply: { state, id, value, _ in
                   guard let (profile, server) = split(id) else { return }
                   data(&state, profile) { d in
                       if let value {
                           var s = d.serverSettings[server] ?? ProfileServerSettings()
                           value.apply(to: &s)
                           d.serverSettings[server] = s
                       } else {
                           d.serverSettings[server] = nil
                       }
                   }
               }),
        domain(.favorite, order: 3, Favorite.self, natural: { $0.addedAt },
               values: { perProfile($0) { d in
                   Dictionary(d.favorites.map { ($0.series.ref.storageKey, $0) }, uniquingKeysWith: { a, _ in a })
               } },
               apply: { state, id, value, _ in
                   guard let (profile, key) = split(id) else { return }
                   data(&state, profile) { d in
                       d.favorites.removeAll { $0.series.ref.storageKey == key }
                       if let value { d.favorites.append(value) }
                   }
               }),
        domain(.progress, order: 4, SyncedProgress.self, natural: { $0.positionAt },
               values: { perProfile($0) { d in
                   d.progress.mapValues { p in
                       var marks: [String: ReadMark] = [:]
                       for c in p.unreadChapterIDs {
                           // Past page 0 the reader went on after marking it unread.
                           marks[c] = ReadMark(read: false, at: c == p.chapterID && p.page > 0 ? p.lastAtPlace : p.updatedAt)
                       }
                       for c in p.readChapterIDs { marks[c] = ReadMark(read: true, at: p.updatedAt) }
                       return SyncedProgress(chapterID: p.chapterID, page: p.page, positionAt: p.lastAtPlace, marks: marks,
                                             ignoresServerProgress: p.ignoresServerProgress ? true : nil)
                   }
               } },
               apply: { state, id, value, _ in
                   guard let (profile, key) = split(id) else { return }
                   data(&state, profile) { d in
                       guard let value else { d.progress[key] = nil; return }
                       // Keep fields this device stores beside the position.
                       var p = d.progress[key] ?? SeriesProgress(chapterID: value.chapterID, page: value.page,
                                                                  updatedAt: value.positionAt)
                       p.chapterID = value.chapterID
                       p.page = value.page
                       p.updatedAt = value.marks.values.map(\.at).reduce(value.positionAt, max)
                       p.placeAt = value.hasPlace && value.positionAt != p.updatedAt ? value.positionAt : nil
                       p.readChapterIDs = value.readChapterIDs
                       // Every unread mark means "marked unread somewhere";
                       // keep it so the server's read state doesn't win.
                       p.unreadChapterIDs = value.unreadChapterIDs
                       p.ignoresServerProgress = value.ignoresServerProgress ?? false
                       // Another device's later mark replaced the one made here.
                       if let old = d.progress[key], !old.markTimes.isEmpty {
                           p.markTimes = old.markTimes.filter { chapter, _ in
                               old.readChapterIDs.contains(chapter) == p.readChapterIDs.contains(chapter)
                                   && old.unreadChapterIDs.contains(chapter) == p.unreadChapterIDs.contains(chapter)
                           }
                       }
                       d.progress[key] = p
                   }
               }),
        domain(.readerDefaults, order: 5, ReaderSettings.self,
               values: { state in
                   Dictionary(uniqueKeysWithValues: state.profileData.map { ($0.key, $0.value.defaultReaderSettings) })
               },
               apply: { state, id, value, _ in
                   guard let profile = UUID(uuidString: id) else { return }
                   data(&state, profile) { $0.defaultReaderSettings = value ?? .default }
               }),
        domain(.pdfReaderDefaults, order: 23, ReaderSettings.self,
               values: { state in state.profileData.compactMapValues { $0.pdfReaderSettings } },
               apply: { state, id, value, _ in
                   guard let profile = UUID(uuidString: id) else { return }
                   data(&state, profile) { $0.pdfReaderSettings = value }
               }),
        domain(.readerOverride, order: 6, ReaderSettingsOverride.self,
               values: { perProfile($0) { $0.readerOverrides } },
               apply: { state, id, value, _ in
                   guard let (profile, key) = split(id) else { return }
                   data(&state, profile) { $0.readerOverrides[key] = value }
               }),
        domain(.browse, order: 7, BrowsePreferences.self,
               values: { state in
                   state.profileData.compactMapValues { $0.browse }
               },
               apply: { state, id, value, _ in
                   guard let profile = UUID(uuidString: id) else { return }
                   data(&state, profile) { $0.browse = value }
               }),
        // Only "done" travels: another Apple TV that finished the welcome
        // for this profile shouldn't show it again here.
        domain(.welcome, order: 8, Bool.self,
               values: { state in
                   state.profileData.compactMapValues { $0.welcomeCompleted == true ? true : nil }
               },
               apply: { state, id, value, _ in
                   guard let profile = UUID(uuidString: id) else { return }
                   data(&state, profile) { $0.welcomeCompleted = value == true ? true : nil }
               }),
        // One record per bookmarked page. `needsUpload` is about this
        // device's server and stays out of the payload: a bookmark that
        // arrives from iCloud is offered to this device's server too (the
        // server calls are idempotent) until the server confirms it.
        domain(.bookmark, order: 9, Bookmark.self, natural: { $0.createdAt },
               values: { perProfile($0) { d in
                   Dictionary(d.bookmarks.map { b -> (String, Bookmark) in
                       var b = b
                       b.needsUpload = false
                       return (b.id, b)
                   }, uniquingKeysWith: { a, _ in a })
               } },
               apply: { state, id, value, _ in
                   guard let (profile, key) = split(id) else { return }
                   data(&state, profile) { d in
                       let local = d.bookmarks.first { $0.id == key }
                       d.bookmarks.removeAll { $0.id == key }
                       guard var value, value.id == key else { return }
                       value.needsUpload = local?.needsUpload ?? true
                       d.bookmarks.append(value)
                   }
               }),
        domain(.rating, order: 24, SeriesRating.self, natural: { $0.ratedAt },
               values: { perProfile($0) { d in
                   Dictionary(d.ratings.map { ($0.series.ref.storageKey, $0) }, uniquingKeysWith: { a, _ in a })
               } },
               apply: { state, id, value, _ in
                   guard let (profile, key) = split(id) else { return }
                   data(&state, profile) { d in
                       d.ratings.removeAll { $0.series.ref.storageKey == key }
                       if let value { d.ratings.append(value) }
                   }
               }),
        domain(.bookSettings, order: 10, BookSettings.self,
               values: { state in state.profileData.compactMapValues { $0.bookSettings } },
               apply: { state, id, value, _ in
                   guard let profile = UUID(uuidString: id) else { return }
                   data(&state, profile) { $0.bookSettings = value }
               }),
        // Only a changed sort travels, like reader defaults' "custom" values:
        // a fresh install's default doesn't overwrite another device's choice.
        domain(.favoritesSort, order: 11, FavoritesSort.self,
               values: { state in
                   state.profileData.compactMapValues { $0.favoritesSort == .default ? nil : $0.favoritesSort }
               },
               apply: { state, id, value, _ in
                   guard let profile = UUID(uuidString: id) else { return }
                   data(&state, profile) { $0.favoritesSort = value ?? .default }
               }),
        domain(.autoScroll, order: 12, Int.self,
               values: { state in state.profileData.compactMapValues { $0.webtoonAutoScrollLevel } },
               apply: { state, id, value, _ in
                   guard let profile = UUID(uuidString: id) else { return }
                   data(&state, profile) { $0.webtoonAutoScrollLevel = value }
               }),
        domain(.freeLibrary, order: 13, Bool.self,
               values: { state in state.freeLibraryRemoved == true ? ["removed": true] : [:] },
               apply: { state, id, value, _ in
                   guard id == "removed" else { return }
                   state.freeLibraryRemoved = value == true ? true : nil
               }),
        // Reading log: one record per profile, day and device ("<day>|<device>"),
        // so two devices reading on the same day add up instead of one
        // overwriting the other.
        domain(.readingDay, order: 14, ReadingDay.self,
               values: { perProfile($0) { d in
                   var out: [String: ReadingDay] = [:]
                   for (day, devices) in d.activity?.days ?? [:] {
                       for (device, reading) in devices where !reading.isEmpty { out["\(day)|\(device)"] = reading }
                   }
                   return out
               } },
               apply: { state, id, value, _ in
                   guard let (profile, key) = split(id), let bar = key.firstIndex(of: "|") else { return }
                   let day = String(key[..<bar]), device = String(key[key.index(after: bar)...])
                   guard ReadingActivity.date(fromDayKey: day) != nil, !device.isEmpty else { return }
                   data(&state, profile) { d in
                       var a = d.activity ?? ReadingActivity()
                       a.days[day, default: [:]][device] = value
                       if a.days[day]?.isEmpty == true { a.days[day] = nil }
                       d.activity = a
                   }
               }),
        // Sittings: one record per profile, day and device, like `readingDay`.
        // A sitting names its series by key here, because each device keeps
        // its own `seriesKeys` order.
        domain(.readingSessions, order: 17, [SyncedSession].self,
               values: { perProfile($0) { d in
                   guard let a = d.activity else { return [:] }
                   var out: [String: [SyncedSession]] = [:]
                   for (day, devices) in a.sessions {
                       for (device, list) in devices {
                           let named = list.map { SyncedSession(series: a.seriesKey(of: $0) ?? "", session: $0) }
                           if !named.isEmpty { out["\(day)|\(device)"] = named }
                       }
                   }
                   return out
               } },
               apply: { state, id, value, _ in
                   guard let (profile, key) = split(id), let bar = key.firstIndex(of: "|") else { return }
                   let day = String(key[..<bar]), device = String(key[key.index(after: bar)...])
                   guard ReadingActivity.date(fromDayKey: day) != nil, !device.isEmpty else { return }
                   data(&state, profile) { d in
                       var a = d.activity ?? ReadingActivity()
                       if let value, !value.isEmpty {
                           var list: [ReadingSession] = []
                           for synced in value { list.append(synced.session(in: &a)) }
                           a.sessions[day, default: [:]][device] = list
                       } else {
                           a.sessions[day]?[device] = nil
                           if a.sessions[day]?.isEmpty == true { a.sessions[day] = nil }
                       }
                       d.activity = a
                   }
               }),
        domain(.historyHidden, order: 15, Date.self, natural: { $0 },
               values: { perProfile($0) { $0.activity?.hiddenFromHistory ?? [:] } },
               apply: { state, id, value, _ in
                   guard let (profile, key) = split(id) else { return }
                   data(&state, profile) { d in
                       var a = d.activity ?? ReadingActivity()
                       a.hiddenFromHistory[key] = value
                       d.activity = a
                   }
               }),
        domain(.historyCleared, order: 16, Date.self, natural: { $0 },
               values: { state in state.profileData.compactMapValues { $0.activity?.historyClearedAt } },
               apply: { state, id, value, _ in
                   guard let profile = UUID(uuidString: id) else { return }
                   data(&state, profile) { d in
                       var a = d.activity ?? ReadingActivity()
                       a.historyClearedAt = value
                       d.activity = a
                   }
               }),
        // One record per list, carrying its series' titles and covers so
        // it draws on a device that never opened them. A change on two
        // devices at once keeps the later list whole.
        domain(.readingList, order: 18, SyncedReadingList.self, natural: { $0.modifiedAt ?? $0.createdAt },
               values: { perProfile($0) { d in
                   guard let lists = d.readingLists else { return [:] }
                   return Dictionary(lists.lists.map { ($0.id.uuidString, SyncedReadingList($0, series: lists.series)) },
                                     uniquingKeysWith: { a, _ in a })
               } },
               apply: { state, id, value, _ in
                   guard let (profile, key) = split(id), let listID = UUID(uuidString: key) else { return }
                   data(&state, profile) { d in
                       var lists = d.readingLists ?? ReadingLists()
                       lists.lists.removeAll { $0.id == listID }
                       if let value {
                           lists.lists.append(value.list(id: listID))
                           for item in value.items { lists.series[item.series.ref.storageKey] = item.series }
                       }
                       lists.normalize(renumber: false)
                       d.readingLists = lists.isEmpty ? nil : lists
                   }
               }),
        domain(.readingListSort, order: 19, ReadingListSort.self,
               values: { state in state.profileData.compactMapValues { $0.readingLists?.defaultSort } },
               apply: { state, id, value, _ in
                   guard let profile = UUID(uuidString: id) else { return }
                   data(&state, profile) { d in
                       var lists = d.readingLists ?? ReadingLists()
                       lists.defaultSort = value
                       d.readingLists = lists.isEmpty ? nil : lists
                   }
               }),
        domain(.readingListSkipsFinished, order: 20, Bool.self,
               values: { state in state.profileData.compactMapValues { $0.readingLists?.skipsFinished } },
               apply: { state, id, value, _ in
                   guard let profile = UUID(uuidString: id) else { return }
                   data(&state, profile) { d in
                       var lists = d.readingLists ?? ReadingLists()
                       lists.skipsFinished = value
                       d.readingLists = lists.isEmpty ? nil : lists
                   }
               }),
        domain(.readingListMoveOnAfter, order: 21, Int.self,
               values: { state in state.profileData.compactMapValues { $0.readingLists?.moveOnAfter } },
               apply: { state, id, value, _ in
                   guard let profile = UUID(uuidString: id) else { return }
                   data(&state, profile) { d in
                       var lists = d.readingLists ?? ReadingLists()
                       lists.moveOnAfter = value.map(ListMoveOn.clamped)
                       d.readingLists = lists.isEmpty ? nil : lists
                   }
               }),
        domain(.readingListOffersFavorites, order: 22, Bool.self,
               values: { state in state.profileData.compactMapValues { $0.readingLists?.offersFavorites } },
               apply: { state, id, value, _ in
                   guard let profile = UUID(uuidString: id) else { return }
                   data(&state, profile) { d in
                       var lists = d.readingLists ?? ReadingLists()
                       lists.offersFavorites = value
                       d.readingLists = lists.isEmpty ? nil : lists
                   }
               }),
    ]

    static let byKind: [SyncKind: Domain] = Dictionary(uniqueKeysWithValues: domains.map { ($0.kind, $0) })

    public static var knownKinds: Set<SyncKind> { Set(byKind.keys) }

    // MARK: Public API

    /// key → (kind, payload) for everything in the state that syncs.
    /// `keptHere`: also what never leaves this device, to compare with.
    /// `synced`: what the cloud already has (`AppState.toSync`).
    public static func payloads(from state: AppState, keptHere: Bool = false,
                                synced: [String: SyncRecord] = [:]) -> [String: (kind: SyncKind, payload: Data)] {
        let state = keptHere ? state : state.toSync(alreadyIn: synced).withoutLoginsInCovers
        var out: [String: (kind: SyncKind, payload: Data)] = [:]
        for d in domains {
            for (id, payload) in d.values(state) { out[SyncRecord.key(d.kind, id)] = (d.kind, payload) }
        }
        return out
    }

    /// `payload`, made from this device's state, with the fields of the version
    /// it replaces that this build doesn't know. Only the outermost ones.
    static func keepingUnknownFields(of old: Data, in payload: Data, kind: SyncKind) -> Data {
        func fields(_ data: Data?) -> [String: Any]? { data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] }
        guard let before = fields(old), let known = fields(byKind[kind]?.known(old)), var now = fields(payload) else { return payload }
        var kept = payload
        for (key, value) in before where known[key] == nil && now[key] == nil {
            now[key] = value
            // An old field that is read but not written anymore isn't unknown: it would undo the change.
            if let more = try? JSONSerialization.data(withJSONObject: now, options: .sortedKeys), samePayload(kind, more, payload) {
                kept = more
            } else {
                now[key] = nil
            }
        }
        return kept
    }

    /// Whether two payloads (nil = deleted) mean the same thing.
    public static func samePayload(_ kind: SyncKind, _ a: Data?, _ b: Data?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (a?, b?): return byKind[kind]?.same(a, b) ?? (a == b)
        default: return false
        }
    }

    /// Whether this build understands the record. Records it doesn't are
    /// kept in the cloud untouched.
    public static func canRead(_ record: SyncRecord) -> Bool {
        guard let d = byKind[record.kind] else { return false }
        return record.payload.map(d.readable) ?? true
    }

    static func naturalDate(_ kind: SyncKind, _ payload: Data) -> Date? {
        byKind[kind]?.natural(payload)
    }

    /// Applies remapped ids, then records, in dependency order.
    @discardableResult
    public static func apply(_ patch: SyncPatch, to state: inout AppState) -> SyncApplyEffects {
        var effects = SyncApplyEffects()
        if !patch.remap.isEmpty {
            effects.credentialMoves = patch.remap.credentialMoves(in: state)
            patch.remap.apply(to: &state)
        }
        // Only records can overwrite what stays here, and looking for it takes
        // a while in a big library.
        let kept = patch.records.isEmpty ? [] : state.serversKeptOnThisDevice
        let before = kept.isEmpty ? nil : state
        let sorted = patch.records.compactMap { r in byKind[r.kind].map { (r, $0) } }
            .sorted { $0.1.order < $1.1.order }
        for (record, domain) in sorted {
            domain.apply(&state, record.id, record.payload, &effects)
            effects.appliedCount[record.kind, default: 0] += 1
        }
        if let before { state.putBack(keptServers: kept, from: before, oldWins: true) }
        if let keeps = patch.keepsMarkTimes { state.keepMarkTimes(keeps) }
        state.forgetMarkTimes(patch.sentMarkTimes)
        if patch.renewsReadingLog {
            for profile in state.profileData.keys { state.profileData[profile]?.activity?.deviceID = UUID().uuidString }
        }
        return effects
    }
}

/// A list as it syncs: self-contained, with each series' title and cover.
struct SyncedReadingList: Codable, Equatable {
    struct Item: Codable, Equatable {
        var series: SeriesSummary
        var addedAt: Date
    }

    var name: String
    var items: [Item]
    var sort: ReadingListSort?
    /// Nil: no place of its own, so it goes last.
    var order: Int?
    var createdAt: Date
    var modifiedAt: Date?
    /// A smart list's rules (it has no items).
    var rules: SmartListRules?
    /// Start Reading passes over finished series (nil: the default).
    var skipsFinished: Bool?
    /// When reading moves on to the next series (nil: the default).
    var moveOnAfter: Int?

    init(_ list: ReadingList, series: [String: SeriesSummary]) {
        name = list.name
        // A series whose title was lost can't be drawn anywhere; it stays
        // on this device's list only.
        items = list.items.compactMap { item in
            series[item.ref.storageKey].map { Item(series: $0, addedAt: item.addedAt) }
        }
        sort = list.sort
        order = list.order >= ReadingList.lastOrder ? nil : list.order
        createdAt = list.createdAt
        modifiedAt = list.modifiedAt
        rules = list.rules
        skipsFinished = list.skipsFinished
        moveOnAfter = list.moveOnAfter
    }

    func list(id: UUID) -> ReadingList {
        var seen = Set<SeriesRef>()
        let unique = items.filter { seen.insert($0.series.ref).inserted }
        return ReadingList(id: id, name: ReadingList.cleanName(name) ?? ReadingList.untitledName,
                           items: unique.map { ReadingListItem(ref: $0.series.ref, addedAt: $0.addedAt) },
                           sort: sort, order: min(order ?? ReadingList.lastOrder, ReadingList.lastOrder), createdAt: createdAt, modifiedAt: modifiedAt, rules: rules,
                           skipsFinished: skipsFinished, moveOnAfter: moveOnAfter)
    }
}

/// Changes to make to local state: first id remaps, then records.
public struct SyncPatch: Sendable {
    public var remap: SyncRemap
    public var records: [SyncRecord]

    /// From now on this device's reading time counts under a new id.
    public var renewsReadingLog: Bool

    /// Sync went on (or off): this device keeps when marks are made (or not).
    public var keepsMarkTimes: Bool?
    /// The times of marks a sync has sent (`AppState.markTimes`).
    public var sentMarkTimes: [String: [String: Date]]

    public init(remap: SyncRemap = SyncRemap(), records: [SyncRecord] = [], renewsReadingLog: Bool = false,
                keepsMarkTimes: Bool? = nil, sentMarkTimes: [String: [String: Date]] = [:]) {
        self.remap = remap
        self.records = records
        self.renewsReadingLog = renewsReadingLog
        self.keepsMarkTimes = keepsMarkTimes
        self.sentMarkTimes = sentMarkTimes
    }

    public var isEmpty: Bool { changesNothingShown && keepsMarkTimes == nil && sentMarkTimes.isEmpty }
    /// At most `markTimes` change, which no screen shows.
    public var changesNothingShown: Bool { remap.isEmpty && records.isEmpty && !renewsReadingLog }
}

/// What applying a patch did that the app must follow up on outside
/// `AppState`: Keychain logins to move or delete.
public struct SyncApplyEffects: Sendable, Equatable {
    public struct CredentialMove: Sendable, Equatable {
        public var fromProfile: UUID, fromServer: UUID, toProfile: UUID, toServer: UUID
    }

    public var credentialMoves: [CredentialMove] = []
    public var removedServerIDs: Set<UUID> = []
    public var removedProfileIDs: Set<UUID> = []
    public var appliedCount: [SyncKind: Int] = [:]

    public init() {}

    public var totalApplied: Int { appliedCount.values.reduce(0, +) }

    /// Moves and deletes Keychain logins to match.
    public func applyCredentials(to secrets: SecretStore, servers: [UUID], profiles: [UUID]) {
        for m in credentialMoves {
            guard let c = secrets.credential(profile: m.fromProfile, server: m.fromServer) else { continue }
            secrets.setCredential(nil, profile: m.fromProfile, server: m.fromServer)
            if secrets.credential(profile: m.toProfile, server: m.toServer) == nil {
                secrets.setCredential(c, profile: m.toProfile, server: m.toServer)
            }
        }
        for s in removedServerIDs { secrets.removeCredentials(server: s, profiles: profiles + Array(removedProfileIDs)) }
        for p in removedProfileIDs {
            for s in servers + Array(removedServerIDs) { secrets.setCredential(nil, profile: p, server: s) }
        }
    }
}
