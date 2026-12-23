import Foundation

/// Merge rules, shared by sync and backup restore. The cases in
/// `Tests/MangaCoreTests/Fixtures/AtoSync` pin them down for every platform.
///
/// - Most records: the newest change wins (ties: larger device id).
/// - Progress: the newest place wins (ties: the later chapter and page), never
///   one without a chapter over one with, and
///   every chapter's read mark merges on its own, so reading chapter 3 on
///   one device and chapter 5 on another keeps both.
/// - A deletion is a record like any other: it wins if it's newer. For
///   progress it also clears: no place or mark dated then or before counts,
///   and the value that follows remembers it (`SyncedProgress.clearedAt`).
///
/// Times are compared in whole milliseconds and text by UTF-16 code unit,
/// so other platforms get the same answer.
public enum SyncMerge {
    /// The merged value of every version of one record, in any order.
    public static func merge(_ versions: [SyncRecord]) -> SyncRecord? {
        let newestFirst = versions.sorted { isNewer($0, $1) }
        guard var newest = newestFirst.first else { return nil }
        guard newest.kind == .progress else { return newest }
        let values = newestFirst.compactMap { record in
            record.payload.flatMap { data in
                SyncMapper.decode(SyncedProgress.self, data).map { (data: data, value: $0, device: record.deviceID) }
            }
        }
        // A newest version this build can't read is kept as it is.
        guard newest.isDeleted || values.first?.data == newest.payload else { return newest }

        // The latest clear, and who made it.
        let clears = newestFirst.filter(\.isDeleted).map { (at: $0.modifiedAt, device: $0.deviceID) }
            + values.compactMap { one in one.value.clearedAt.map { (at: $0, device: one.device) } }
        let clear = clears.max { a, b in
            a.at.milliseconds != b.at.milliseconds ? a.at.milliseconds < b.at.milliseconds : isLarger(b.device, a.device)
        }
        func counts(_ date: Date) -> Bool { clear.map { date.milliseconds > $0.at.milliseconds } ?? true }

        let places = values.filter { counts($0.value.positionAt) }
        let place = places.dropFirst().reduce(places.first) { best, one in best.map { isLaterPlace(one.value, $0.value) ? one : $0 } }
        let marks = values.map { $0.value.marks.filter { counts($0.value.at) } }
            .reduce([:]) { $0.merging($1, uniquingKeysWith: laterMark) }
        if let place {
            // Marked unread since: it starts over, also when another file has the old page.
            let startsOver = place.value.page != 0 && isUnreadSince(place.value.positionAt, marks[place.value.chapterID])
            newest.payload = marks == place.value.marks && clear?.at.milliseconds == place.value.clearedAt?.milliseconds && !startsOver
                ? place.data : replacing(marks, clearedAt: clear?.at, startsOver: startsOver, in: place.data)
        } else if let clear {
            guard !marks.isEmpty else {
                return SyncRecord(key: newest.key, kind: .progress, payload: nil, modifiedAt: clear.at, deviceID: clear.device)
            }
            newest.payload = SyncMapper.encode(SyncedProgress(chapterID: "", page: 0, positionAt: clear.at, marks: marks, clearedAt: clear.at))
        }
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
        if a.hasPlace != b.hasPlace { return a.hasPlace }
        if a.positionAt.milliseconds != b.positionAt.milliseconds { return a.positionAt.milliseconds > b.positionAt.milliseconds }
        if a.chapterID != b.chapterID { return isLarger(a.chapterID, b.chapterID) }
        if a.page != b.page { return a.page > b.page }
        return a.ignoresServerProgress == true && b.ignoresServerProgress != true
    }

    private static func isUnreadSince(_ positionAt: Date, _ mark: ReadMark?) -> Bool {
        mark.map { !$0.read && $0.at.milliseconds > positionAt.milliseconds } ?? false
    }

    /// Ties: read wins over unread.
    private static func laterMark(_ a: ReadMark, _ b: ReadMark) -> ReadMark {
        if a.at.milliseconds != b.at.milliseconds { return a.at.milliseconds > b.at.milliseconds ? a : b }
        return a.read ? a : b
    }

    private static func isLarger(_ a: String, _ b: String) -> Bool {
        b.utf16.lexicographicallyPrecedes(a.utf16)
    }

    private static func jsonText(_ payload: Data?) -> String {
        payload.flatMap { try? JSONDecoder().decode(JSONText.self, from: $0) }?.text ?? ""
    }

    /// Works on the JSON, so fields this build doesn't know stay.
    private static func replacing(_ marks: [String: ReadMark], clearedAt: Date?, startsOver: Bool, in payload: Data) -> Data {
        guard var value = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
              let new = try? JSONSerialization.jsonObject(with: SyncMapper.encode(marks)) else { return payload }
        value["marks"] = new
        if startsOver { value["page"] = 0 }
        if let clearedAt { value["clearedAt"] = clearedAt.timeIntervalSinceReferenceDate }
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
            // Marks without a time of their own have the series' last change.
            place.marks = place.marks.mapValues { ReadMark(read: $0.read, at: $0.at + corrected.timeIntervalSince(place.positionAt)) }
            place.positionAt = corrected
            return SyncRecord(key: key, kind: .progress, payload: SyncMapper.encode(place), modifiedAt: corrected, deviceID: deviceID)
        }
    }

    /// Gives a progress value from local state (where every read chapter is
    /// stamped with the position time) real per-chapter times, using the
    /// last value this device synced: unchanged chapters keep their old
    /// mark, and changed ones, with those that were read but no longer are,
    /// count from when they were made, never from the sync.
    ///
    /// `made`: when, where this device kept it. Without it the last time the
    /// series changed here counts, which can't be before the mark was made.
    ///
    /// `deletedAt`: the last value this device synced was a deletion. Whatever
    /// is here was added after it, so it's dated after it: a restored backup
    /// or an undo brings old dates, and this device's clock may be behind.
    public static func stampProgress(_ local: SyncedProgress, previous: SyncedProgress?, deletedAt: Date? = nil,
                                     made: [String: Date] = [:], now: Date) -> SyncedProgress {
        var local = local
        for (chapter, at) in made { local.marks[chapter]?.at = at }
        guard var previous else {
            guard let deletedAt else { return local }
            var out = local
            out.clearedAt = deletedAt
            func moved(_ date: Date) -> Date { date.milliseconds > deletedAt.milliseconds ? date : stamp(date, after: deletedAt) }
            out.positionAt = local.hasPlace ? moved(local.positionAt) : deletedAt
            out.marks = local.marks.mapValues { ReadMark(read: $0.read, at: moved($0.at)) }
            return out
        }
        // The place was taken back (Undo): the version that has it must not count.
        if previous.hasPlace, !local.hasPlace { previous.clearedAt = previous.positionAt }
        var out = local
        out.clearedAt = previous.clearedAt
        func after(_ dates: Date?...) -> Date? { (dates + [previous.clearedAt]).compactMap { $0 }.max() }
        var marks: [String: ReadMark] = [:]
        for (chapter, mark) in local.marks {
            // The same as before, unless it was changed and changed back.
            if let old = previous.marks[chapter], old.read == mark.read,
               (made[chapter] ?? old.at).milliseconds <= old.at.milliseconds { marks[chapter] = old }
            else { marks[chapter] = ReadMark(read: mark.read, at: stamp(min(mark.at, now), after: after(previous.marks[chapter]?.at))) }
        }
        for (chapter, old) in previous.marks where local.marks[chapter] == nil {
            marks[chapter] = old.read ? ReadMark(read: false, at: stamp(min(made[chapter] ?? local.positionAt, now), after: after(old.at))) : old
        }
        out.marks = marks
        // Page 0 since the open chapter was marked unread: the same place.
        let startsOver = local.page == 0 && isUnreadSince(previous.positionAt, marks[local.chapterID])
        if previous.chapterID == local.chapterID, previous.page == local.page || startsOver {
            out.positionAt = max(previous.positionAt, local.positionAt)
        } else if !local.hasPlace {
            out.positionAt = previous.clearedAt ?? .distantPast
        } else if let last = after(previous.positionAt, local.marks[local.chapterID]?.read == false ? nil : previous.marks[local.chapterID]?.at),
                  local.positionAt <= last {
            // Read after `previous`, and after the chapter was marked, on a
            // clock that is a little behind.
            out.positionAt = stamp(local.positionAt, after: last)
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
    ///
    /// `correction`: what `now` already has added to this device's own time.
    public static func localRecords(state: AppState, reference: [String: SyncRecord], deviceID: String,
                                    now: Date, correction: TimeInterval = 0, joining: Bool, arriving: Set<String> = [], keptHere: Bool = false) -> [String: SyncRecord] {
        var out: [String: SyncRecord] = [:]
        let payloads = SyncMapper.payloads(from: state, keptHere: keptHere, synced: reference)
        let made = state.markTimes
        for (key, item) in payloads {
            let ref = reference[key]
            var payload = item.payload
            if item.kind == .progress, let local = SyncMapper.decode(SyncedProgress.self, payload) {
                let previous = ref?.payload.flatMap { SyncMapper.decode(SyncedProgress.self, $0) }
                payload = SyncMapper.encode(stampProgress(local, previous: previous,
                                                          deletedAt: ref?.isDeleted == true ? ref?.modifiedAt : nil,
                                                          made: (made[String(key.dropFirst(item.kind.rawValue.count + 1))] ?? [:])
                                                              .mapValues { min($0 + correction, now) }, now: now))
            }
            if let ref, SyncMapper.samePayload(item.kind, ref.payload, payload) {
                out[key] = ref
                continue
            }
            if let old = ref?.payload { payload = SyncMapper.keepingUnknownFields(of: old, in: payload, kind: item.kind) }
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
            // A deletion clears everything this device knew, also what another
            // clock dated later.
            let known = ref.kind == .progress ? ref.payload.flatMap { SyncMapper.decode(SyncedProgress.self, $0) } : nil
            let last = known.map { ([ref.modifiedAt, $0.positionAt, $0.clearedAt] + $0.marks.values.map(\.at)).compactMap { $0 }.max()! }
            out[key] = ref.isDeleted ? ref
                : SyncRecord(key: key, kind: ref.kind, payload: nil,
                             modifiedAt: stamp(now, after: last ?? ref.modifiedAt), deviceID: deviceID)
        }
        return out
    }

    /// Same value and timestamp.
    public static func sameContent(_ a: SyncRecord, _ b: SyncRecord) -> Bool {
        a.modifiedAt.milliseconds == b.modifiedAt.milliseconds && SyncMapper.samePayload(a.kind, a.payload, b.payload)
    }
}

/// A value as the shared README writes JSON text, the same on every platform.
indirect enum JSONText: Decodable {
    case plain(String)
    case string(String)
    case array([JSONText])
    case object([String: JSONText])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .plain("null") }
        else if let v = try? c.decode(Bool.self) { self = .plain(v ? "true" : "false") }
        else if let v = try? c.decode(Double.self) { self = .plain(Self.digits(v)) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONText].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONText].self)) }
    }

    var text: String {
        switch self {
        case .plain(let text): return text
        case .string(let text): return Self.quoted(text)
        case .array(let list): return "[" + list.map(\.text).joined(separator: ",") + "]"
        case .object(let fields):
            return "{" + fields.sorted { $0.key.utf16.lexicographicallyPrecedes($1.key.utf16) }
                .map { Self.quoted($0.key) + ":" + $0.value.text }.joined(separator: ",") + "}"
        }
    }

    /// `description` has the fewest digits, but "1e-05" and "1.0" too.
    static func digits(_ number: Double) -> String {
        guard number != 0 else { return "0" }
        let parts = "\(abs(number))".split(separator: "e")
        let mantissa = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        var whole = String(mantissa[0]), fraction = mantissa.count > 1 && mantissa[1] != "0" ? String(mantissa[1]) : ""
        let exponent = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        if exponent > 0 {
            fraction += String(repeating: "0", count: max(0, exponent - fraction.count))
            whole += fraction.prefix(exponent)
            fraction = String(fraction.dropFirst(exponent))
        } else if exponent < 0 {
            whole = String(repeating: "0", count: max(0, 1 - exponent - whole.count)) + whole
            fraction = whole.suffix(-exponent) + fraction
            whole = String(whole.dropLast(-exponent))
        }
        return (number < 0 ? "-" : "") + whole + (fraction.isEmpty ? "" : "." + fraction)
    }

    private static func quoted(_ text: String) -> String {
        let short: [Unicode.Scalar: String] = ["\"": "\\\"", "\\": "\\\\", "\u{8}": "\\b", "\u{C}": "\\f", "\n": "\\n", "\r": "\\r", "\t": "\\t"]
        return "\"" + text.unicodeScalars.map { scalar in
            short[scalar] ?? (scalar.value < 0x20 ? "\\u" + String(format: "%04x", scalar.value) : String(scalar))
        }.joined() + "\""
    }
}

extension Date {
    /// Whole milliseconds since 1970, what a synced time is kept in.
    var milliseconds: Double { (timeIntervalSince1970 * 1000).rounded() }

    init(milliseconds: Double) { self.init(timeIntervalSince1970: milliseconds / 1000) }
}
