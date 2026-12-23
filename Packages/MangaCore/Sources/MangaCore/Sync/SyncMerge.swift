import Foundation

/// Merge rules, shared by sync and backup restore. The cases in
/// `Tests/MangaCoreTests/Fixtures/AtoSync` pin them down for every platform.
///
/// - Most records: the newest change wins (ties: larger device id).
/// - Progress: the newest place wins (ties: the later chapter and page), and
///   every chapter's read mark merges on its own, so reading chapter 3 on
///   one device and chapter 5 on another keeps both.
/// - A deletion is a record like any other: it wins if it's newer, and
///   nothing older than it counts.
///
/// Times are compared in whole milliseconds and text by UTF-16 code unit,
/// so other platforms get the same answer.
public enum SyncMerge {
    /// The merged value of every version of one record, in any order. Give
    /// it all of them at once: merging in pairs can lose a deletion between
    /// two versions.
    public static func merge(_ versions: [SyncRecord]) -> SyncRecord? {
        let newestFirst = versions.sorted { isNewer($0, $1) }
        guard var newest = newestFirst.first else { return nil }
        guard newest.kind == .progress else { return newest }
        let places = newestFirst.prefix { !$0.isDeleted }.compactMap { record in
            record.payload.flatMap { data in
                SyncMapper.decode(SyncedProgress.self, data).map { (data: data, value: $0) }
            }
        }
        // A newest version this build can't read is kept as it is.
        guard places.count > 1, places[0].data == newest.payload else { return newest }
        let place = places.dropFirst().reduce(places[0]) { isLaterPlace($1.value, $0.value) ? $1 : $0 }
        let marks = places.map(\.value.marks).reduce([:]) { $0.merging($1, uniquingKeysWith: laterMark) }
        newest.payload = marks == place.value.marks ? place.data : replacingMarks(in: place.data, with: marks)
        return newest
    }

    public static func merge(_ a: SyncRecord, _ b: SyncRecord) -> SyncRecord {
        merge([a, b]) ?? a
    }

    /// A strict order, so every device sorts the same versions the same way.
    /// The last two steps only matter for one device's own versions with one
    /// time: a value goes before its deletion, then the larger JSON text. (A
    /// cover address with `apiKey=` is smaller than the one without it.)
    static func isNewer(_ a: SyncRecord, _ b: SyncRecord) -> Bool {
        if a.modifiedAt.milliseconds != b.modifiedAt.milliseconds { return a.modifiedAt.milliseconds > b.modifiedAt.milliseconds }
        if a.deviceID != b.deviceID { return isLarger(a.deviceID, b.deviceID) }
        if a.isDeleted != b.isDeleted { return b.isDeleted }
        return a.payload != b.payload && isLarger(jsonText(a.payload), jsonText(b.payload))
    }

    private static func isLaterPlace(_ a: SyncedProgress, _ b: SyncedProgress) -> Bool {
        if a.positionAt.milliseconds != b.positionAt.milliseconds { return a.positionAt.milliseconds > b.positionAt.milliseconds }
        if a.chapterID != b.chapterID { return isLarger(a.chapterID, b.chapterID) }
        if a.page != b.page { return a.page > b.page }
        return a.ignoresServerProgress == true && b.ignoresServerProgress != true
    }

    /// Ties: read wins over unread.
    private static func laterMark(_ a: ReadMark, _ b: ReadMark) -> ReadMark {
        if a.at.milliseconds != b.at.milliseconds { return a.at.milliseconds > b.at.milliseconds ? a : b }
        return a.read ? a : b
    }

    private static func isLarger(_ a: String, _ b: String) -> Bool {
        b.utf16.lexicographicallyPrecedes(a.utf16)
    }

    /// Sorted keys, no spaces, `/` not escaped.
    private static func jsonText(_ payload: Data?) -> String {
        guard let payload, let value = try? JSONSerialization.jsonObject(with: payload, options: .fragmentsAllowed),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes])
        else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Works on the JSON, so fields this build doesn't know stay.
    private static func replacingMarks(in payload: Data, with marks: [String: ReadMark]) -> Data {
        guard var value = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
              let new = try? JSONSerialization.jsonObject(with: SyncMapper.encode(marks)) else { return payload }
        value["marks"] = new
        return (try? JSONSerialization.data(withJSONObject: value, options: .sortedKeys)) ?? payload
    }

    /// When a change made now is dated: whole milliseconds, by the server's
    /// clock when this device's is more than two minutes off, and always
    /// after `previous`, the version it replaces.
    static func stamp(_ now: Date, after previous: Date? = nil) -> Date {
        let now = now.milliseconds
        return Date(milliseconds: max(now, previous.map { $0.milliseconds + 1 } ?? now))
    }

    /// What to add to this device's time.
    static func clockCorrection(device: Date, server: Date?) -> TimeInterval {
        guard let server, abs(server.timeIntervalSince(device)) > 120 else { return 0 }
        return server.timeIntervalSince(device)
    }

    /// Progress saved here since the last sync while the clock was off by
    /// `correction`, with its place dated right. `deviceNow`: this device's
    /// own time. A place dated later than that came from a server.
    static func correctedPlaces(state: AppState, reference: [String: SyncRecord], deviceID: String,
                                correction: TimeInterval, deviceNow: Date, joining: Bool) -> [SyncRecord] {
        SyncMapper.payloads(from: state).compactMap { key, item in
            guard item.kind == .progress, var place = SyncMapper.decode(SyncedProgress.self, item.payload),
                  place.positionAt != .distantPast, place.positionAt <= deviceNow else { return nil }
            let old = reference[key]?.payload.flatMap { SyncMapper.decode(SyncedProgress.self, $0) }
            if let old, old.positionAt >= place.positionAt, old.chapterID == place.chapterID, old.page == place.page { return nil }
            // A device that never synced may have read this when its clock was
            // right: only a place in the future is known to be wrong.
            let corrected = joining && old == nil ? min(place.positionAt, deviceNow + correction) : place.positionAt + correction
            guard corrected != place.positionAt else { return nil }
            place.positionAt = corrected
            return SyncRecord(key: key, kind: .progress, payload: SyncMapper.encode(place), modifiedAt: corrected, deviceID: deviceID)
        }
    }

    /// Gives a progress value from local state (where every read chapter is
    /// stamped with the position time) real per-chapter times, using the
    /// last value this device synced: unchanged chapters keep their old
    /// mark, newly read ones are stamped `now`, and chapters that were read
    /// but no longer are become unread marks at `now`.
    public static func stampProgress(_ local: SyncedProgress, previous: SyncedProgress?, now: Date) -> SyncedProgress {
        guard let previous else { return local }
        var out = local
        var marks: [String: ReadMark] = [:]
        for (chapter, mark) in local.marks {
            if let old = previous.marks[chapter], old.read == mark.read { marks[chapter] = old }
            else { marks[chapter] = ReadMark(read: mark.read, at: stamp(now, after: previous.marks[chapter]?.at)) }
        }
        for (chapter, old) in previous.marks where local.marks[chapter] == nil {
            marks[chapter] = old.read ? ReadMark(read: false, at: stamp(now, after: old.at)) : old
        }
        out.marks = marks
        if previous.chapterID == local.chapterID && previous.page == local.page {
            out.positionAt = max(previous.positionAt, local.positionAt)
        } else if local.positionAt <= previous.positionAt {
            // Read after `previous`, on a clock that is a little behind.
            out.positionAt = stamp(local.positionAt, after: previous.positionAt)
        }
        return out
    }

    /// Records for the current local state, compared with `reference` (what
    /// this device last synced, or queued but couldn't send).
    ///
    /// - Unchanged values return the reference record as is.
    /// - Changed values are stamped `now`. Values the device never synced
    ///   are stamped `now` too, unless `joining` (first sync or a restore):
    ///   then they get their own timestamp or the distant past, so what's
    ///   already in the cloud wins over a fresh install's defaults.
    /// - Values under `arriving` keys, news about a server that was kept on
    ///   this device, get their own timestamp too, or lose. The server's address
    ///   was changed here just now, so that wins.
    /// - Values in `reference` that are gone locally become deletions, except
    ///   those of a server that never leaves this device.
    public static func localRecords(state: AppState, reference: [String: SyncRecord], deviceID: String,
                                    now: Date, joining: Bool, arriving: Set<String> = [], keptHere: Bool = false) -> [String: SyncRecord] {
        var out: [String: SyncRecord] = [:]
        let payloads = SyncMapper.payloads(from: state, keptHere: keptHere, synced: reference)
        for (key, item) in payloads {
            let ref = reference[key]
            var payload = item.payload
            if item.kind == .progress, let local = SyncMapper.decode(SyncedProgress.self, payload) {
                let previous = ref?.payload.flatMap { SyncMapper.decode(SyncedProgress.self, $0) }
                payload = SyncMapper.encode(stampProgress(local, previous: previous, now: now))
            }
            if let ref, SyncMapper.samePayload(item.kind, ref.payload, payload) {
                out[key] = ref
                continue
            }
            let dated = ref == nil && (joining || arriving.contains(key) && item.kind != .server)
            let date = dated ? min(SyncMapper.naturalDate(item.kind, payload) ?? .distantPast, now) : now
            out[key] = SyncRecord(key: key, kind: item.kind, payload: payload,
                                  modifiedAt: stamp(date, after: ref?.modifiedAt), deviceID: deviceID)
        }
        let keptHere = state.serversKeptOnThisDevice.map(\.uuidString)
        for (key, ref) in reference where out[key] == nil {
            // Only delete what this build knows how to read; anything else
            // (a newer app's records) is left alone.
            guard SyncMapper.canRead(ref), !keptHere.contains(where: key.contains) else { continue }
            out[key] = ref.isDeleted ? ref
                : SyncRecord(key: key, kind: ref.kind, payload: nil,
                             modifiedAt: stamp(now, after: ref.modifiedAt), deviceID: deviceID)
        }
        return out
    }

    /// Same value and timestamp.
    public static func sameContent(_ a: SyncRecord, _ b: SyncRecord) -> Bool {
        a.modifiedAt.milliseconds == b.modifiedAt.milliseconds && SyncMapper.samePayload(a.kind, a.payload, b.payload)
    }
}

extension Date {
    /// Whole milliseconds since 1970, what a synced time is kept in.
    var milliseconds: Double { (timeIntervalSince1970 * 1000).rounded() }

    init(milliseconds: Double) { self.init(timeIntervalSince1970: milliseconds / 1000) }
}
