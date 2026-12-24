import Foundation

/// How much one device read on one day: time with a page on screen,
/// pages turned past and chapters finished.
public struct ReadingDay: Codable, Hashable, Sendable {
    /// Seconds reading. Gaps longer than `ReadingClock.idleLimit` between
    /// page turns count as that limit, so a reader left open doesn't pile
    /// up hours.
    public var seconds: Double
    public var pages: Int
    public var chapters: Int

    public static let zero = ReadingDay()

    public init(seconds: Double = 0, pages: Int = 0, chapters: Int = 0) {
        self.seconds = seconds
        self.pages = pages
        self.chapters = chapters
    }

    public var isEmpty: Bool { seconds <= 0 && pages == 0 && chapters == 0 }

    public static func + (a: ReadingDay, b: ReadingDay) -> ReadingDay {
        ReadingDay(seconds: a.seconds + b.seconds, pages: a.pages + b.pages, chapters: a.chapters + b.chapters)
    }

    private enum CodingKeys: String, CodingKey { case seconds, pages, chapters }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seconds = c.tolerant(.seconds, default: 0)
        pages = c.tolerant(.pages, default: 0)
        chapters = c.tolerant(.chapters, default: 0)
    }
}

/// One sitting with one series on one device: reading with no gap longer
/// than `ReadingActivity.sessionGap`. Saved as a short list of numbers
/// (`[series, start, end, seconds, pages, chapters]`) because the log lives
/// in UserDefaults, which is small on Apple TV.
public struct ReadingSession: Codable, Hashable, Sendable {
    /// Index into `ReadingActivity.seriesKeys`.
    public var series: Int
    /// Minute of the local day the sitting began (0..<1440).
    public var start: Int
    /// Minute of the local day of its last page turn.
    public var end: Int
    /// Time with a page on screen, with `ReadingClock`'s per-page limit.
    public var seconds: Double
    public var pages: Int
    public var chapters: Int
    /// Metres scrolled in the vertical (webtoon) reader. Saved as a 7th
    /// element, in whole centimetres, only when there is some; older
    /// builds read the first six and ignore it.
    public var metres: Double
    /// The first day (a `ReadingActivity.dayKey`) whose sittings can have
    /// `metres`: the build that began keeping them came out the evening
    /// before. Earlier sittings decode with none, scrolled or not.
    public static let metresSince = "2026-12-20"
    /// Text read in a book. Saved as an 8th and a 9th element (words, then
    /// characters) only when there is some.
    public var text: BookText

    public init(series: Int, start: Int, end: Int, seconds: Double = 0, pages: Int = 0, chapters: Int = 0,
                metres: Double = 0, text: BookText = .zero) {
        self.series = series
        self.start = start
        self.end = end
        self.seconds = seconds
        self.pages = pages
        self.chapters = chapters
        self.metres = metres
        self.text = text
    }

    public var reading: ReadingDay { ReadingDay(seconds: seconds, pages: pages, chapters: chapters) }

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        series = try c.decode(Int.self)
        start = try c.decode(Int.self)
        end = try c.decode(Int.self)
        seconds = try c.decode(Double.self)
        pages = try c.decode(Int.self)
        chapters = try c.decode(Int.self)
        metres = c.isAtEnd ? 0 : Double(max(try c.decode(Int.self), 0)) / 100
        text = BookText(words: c.isAtEnd ? 0 : max(try c.decode(Int.self), 0),
                        characters: c.isAtEnd ? 0 : max(try c.decode(Int.self), 0))
        guard series >= 0, (0..<1440).contains(start), (start..<1440).contains(end), seconds >= 0 else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "bad session"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(series)
        try c.encode(start)
        try c.encode(end)
        // Whole seconds keep the saved log short.
        try c.encode(Int(seconds.rounded()))
        try c.encode(pages)
        try c.encode(chapters)
        let centimetres = Int((metres * 100).rounded())
        if centimetres > 0 || !text.isEmpty { try c.encode(centimetres) }
        if !text.isEmpty {
            try c.encode(text.words)
            try c.encode(text.characters)
        }
    }
}

/// A profile's reading log and History choices, for the Collection tab's
/// History and Stats (docs/COLLECTION.md). App-only: never sent to a server.
///
/// Days are split by device so iCloud sync and backups merge without
/// conflicts: each device only ever writes its own entries, and a day's
/// total is the sum over devices.
public struct ReadingActivity: Codable, Hashable, Sendable {
    /// This device's key in `days`. Made once per profile on this device;
    /// never synced.
    public var deviceID: String
    /// Day (`ReadingActivity.dayKey`, the local calendar day) → device id →
    /// what that device read that day.
    public var days: [String: [String: ReadingDay]]
    /// Series removed from History (`SeriesRef.storageKey` → when). Reading
    /// the series again afterwards brings it back. Progress is never touched.
    public var hiddenFromHistory: [String: Date]
    /// When History & Stats were last cleared: History leaves out series
    /// last read before it.
    public var historyClearedAt: Date?
    /// The series the sessions name (`SeriesRef.storageKey`), in the order
    /// this device first logged them. Sessions hold an index into it, so a
    /// long key is saved once. Only ever appended to; a removed server's
    /// entries become "" (their time stays in the totals, unnamed).
    public var seriesKeys: [String]
    /// Day → device id → that device's sittings that day, oldest first.
    /// The per-series side of `days`: which series the time went to, and
    /// when in the day. Recorded from the build that added it on.
    public var sessions: [String: [String: [ReadingSession]]]

    /// A pause longer than this starts a new sitting.
    public static let sessionGap: TimeInterval = 10 * 60

    public init(deviceID: String = UUID().uuidString, days: [String: [String: ReadingDay]] = [:],
                hiddenFromHistory: [String: Date] = [:], historyClearedAt: Date? = nil,
                seriesKeys: [String] = [], sessions: [String: [String: [ReadingSession]]] = [:]) {
        self.deviceID = deviceID
        self.days = days
        self.hiddenFromHistory = hiddenFromHistory
        self.historyClearedAt = historyClearedAt
        self.seriesKeys = seriesKeys
        self.sessions = sessions
    }

    private enum CodingKeys: String, CodingKey {
        case deviceID, days, hiddenFromHistory, historyClearedAt, seriesKeys, sessions, archive
    }

    /// One finished year of `days` and `sessions`, saved compressed under
    /// `archive` (docs/COLLECTION.md, "Finished years are saved
    /// compressed"). Every sitting is kept; it's only smaller (about 5x).
    private struct ArchivedYear: Encodable {
        var days: [String: [String: ReadingDay]]
        var sessions: [String: [String: [ReadingSession]]]
    }

    /// A damaged piece costs only that piece: a day this build can't read
    /// is dropped, the rest of the log stays.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deviceID = c.tolerant(.deviceID, default: UUID().uuidString)
        let raw: [String: [String: ReadingDay]] = c.tolerantDictionary(.days)
        days = raw.filter { Self.date(fromDayKey: $0.key) != nil }
        hiddenFromHistory = c.tolerantDictionary(.hiddenFromHistory)
        historyClearedAt = c.tolerant(.historyClearedAt)
        var keys: [String] = c.tolerantArray(.seriesKeys)
        // A sitting this build can't read is dropped; the day totals in
        // `days` stay. One that names a series the list doesn't have (the
        // list was lost, or cut short) keeps its time as a forgotten
        // series, so losing the list never loses the reading.
        let rawSessions: [String: [String: [Lossy<ReadingSession>]]] = c.tolerantDictionary(.sessions)
        var highest = keys.count - 1
        sessions = rawSessions.filter { Self.date(fromDayKey: $0.key) != nil }.compactMapValues { devices in
            let kept = devices.compactMapValues { list -> [ReadingSession]? in
                let good = list.compactMap(\.value).filter { $0.series < Self.seriesLimit }
                highest = max(highest, good.map(\.series).max() ?? -1)
                return good.isEmpty ? nil : good
            }
            return kept.isEmpty ? nil : kept
        }
        // Finished years, saved compressed. Each is read like the plain log
        // (a damaged day or sitting is dropped); a year that can't be
        // unpacked at all costs only that year.
        // Base64 strings, not `Data`: the tolerant decoder would skip the
        // encoder's base64 handling and drop every year.
        let archive: [String: String] = c.tolerantDictionary(.archive)
        for packed in archive.values {
            guard let blob = Data(base64Encoded: packed),
                  let json = try? (blob as NSData).decompressed(using: .lzfse) as Data,
                  let year = try? JSONDecoder().decode(ReadingActivity.self, from: json) else { continue }
            days.merge(year.days) { plain, _ in plain }
            sessions.merge(year.sessions) { plain, _ in plain }
            highest = max(highest, year.sessions.values.flatMap(\.values).flatMap { $0 }.map(\.series).max() ?? -1)
        }
        if highest >= keys.count { keys += Array(repeating: "", count: highest + 1 - keys.count) }
        seriesKeys = keys
    }

    /// Whether saving packs finished years into `archive`. Off until every
    /// device runs a build that reads it: an older build doesn't see the
    /// packed years, and its sync would delete them on every device. Loading
    /// reads `archive` either way. Turning it on is its own change.
    nonisolated(unsafe) static var writesArchive = false

    /// More series than any log holds; a sitting numbered past it is damage.
    static let seriesLimit = 100_000

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(deviceID, forKey: .deviceID)
        // Years before the newest one in the log are finished: saved
        // compressed, one block a year. The newest stays plain.
        func year(_ key: String) -> Substring { key.prefix(4) }
        let years = Set(days.keys.map(year)).union(sessions.keys.map(year))
        var days = days, sessions = sessions
        var archive: [String: String] = [:]
        if Self.writesArchive, let newest = years.max() {
            let finished = years.filter { $0 < newest }
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys // The same log saves the same bytes.
            for y in finished {
                let packed = ArchivedYear(days: days.filter { year($0.key) == y }, sessions: sessions.filter { year($0.key) == y })
                archive[String(y)] = try ((encoder.encode(packed) as NSData).compressed(using: .lzfse) as Data).base64EncodedString()
                days = days.filter { year($0.key) != y }
                sessions = sessions.filter { year($0.key) != y }
            }
        }
        try c.encode(days, forKey: .days)
        if !hiddenFromHistory.isEmpty { try c.encode(hiddenFromHistory, forKey: .hiddenFromHistory) }
        try c.encodeIfPresent(historyClearedAt, forKey: .historyClearedAt)
        if !seriesKeys.isEmpty { try c.encode(seriesKeys, forKey: .seriesKeys) }
        // Written with the list even when empty, so a log that lost its
        // last sitting saves the same shape as before.
        if !sessions.isEmpty || !seriesKeys.isEmpty { try c.encode(sessions, forKey: .sessions) }
        if !archive.isEmpty { try c.encode(archive, forKey: .archive) }
    }

    /// Two profiles' logs combined (when sync finds they're the same
    /// profile): `a`'s device id, every day entry (the larger where both
    /// hold the same device's day), the later hide and clear dates.
    public static func merged(_ a: ReadingActivity?, _ b: ReadingActivity?) -> ReadingActivity? {
        guard var out = a else { return b }
        guard let b else { return out }
        for (day, devices) in b.days {
            out.days[day, default: [:]].merge(devices) { $0.seconds >= $1.seconds ? $0 : $1 }
        }
        out.hiddenFromHistory.merge(b.hiddenFromHistory) { max($0, $1) }
        out.historyClearedAt = [out.historyClearedAt, b.historyClearedAt].compactMap { $0 }.max()
        for (day, devices) in b.sessions {
            for (device, list) in devices {
                let theirs = list.compactMap { s -> ReadingSession? in
                    guard b.seriesKeys.indices.contains(s.series) else { return nil }
                    var s = s
                    s.series = out.index(forSeries: b.seriesKeys[s.series])
                    return s
                }
                // The same device's day held by both: the longer list is the newer copy.
                let mine = out.sessions[day]?[device] ?? []
                if Self.seconds(theirs) > Self.seconds(mine) { out.sessions[day, default: [:]][device] = theirs }
            }
        }
        return out
    }

    private static func seconds(_ list: [ReadingSession]) -> Double { list.reduce(0) { $0 + $1.seconds } }

    // MARK: Days

    /// "yyyy-MM-dd" in `calendar`'s time zone.
    public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let d = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", d.year ?? 0, d.month ?? 0, d.day ?? 0)
    }

    /// The start of the day a key names, in `calendar`'s time zone.
    public static func date(fromDayKey key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Adds to this device's entry for the day `at` falls on, and, when
    /// the series is known, to its sitting (`sessions`). `metres`:
    /// distance scrolled in the vertical reader; `text`: read in a book.
    /// Both are kept on the sitting only.
    public mutating func add(_ reading: ReadingDay, series: String? = nil, at date: Date,
                             calendar: Calendar = .current, metres: Double = 0, text: BookText = .zero) {
        guard !reading.isEmpty || metres > 0 else { return }
        let key = Self.dayKey(for: date, calendar: calendar)
        if !reading.isEmpty {
            let current = days[key]?[deviceID] ?? .zero
            days[key, default: [:]][deviceID] = current + reading
        }
        guard let series, !series.isEmpty else { return }
        let index = index(forSeries: series)
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = min(max((parts.hour ?? 0) * 60 + (parts.minute ?? 0), 0), 1439)
        var list = sessions[key]?[deviceID] ?? []
        // The time just counted ended at `date`, so the sitting began that
        // much earlier (never before midnight: a day's sittings stay in it).
        let began = max(minute - Int((reading.seconds / 60).rounded(.down)), 0)
        if let last = list.indices.last, list[last].series == index, minute >= list[last].end,
           Double(began - list[last].end) * 60 <= Self.sessionGap {
            list[last].end = minute
            list[last].seconds += reading.seconds
            list[last].pages += reading.pages
            list[last].chapters += reading.chapters
            list[last].metres += metres
            list[last].text = list[last].text + text
        } else {
            list.append(ReadingSession(series: index, start: min(began, minute), end: minute, seconds: reading.seconds,
                                       pages: reading.pages, chapters: reading.chapters, metres: metres, text: text))
        }
        sessions[key, default: [:]][deviceID] = list
    }

    // MARK: Series

    /// The index of a series in `seriesKeys`, added if new.
    public mutating func index(forSeries key: String) -> Int {
        if let found = seriesKeys.firstIndex(of: key) { return found }
        seriesKeys.append(key)
        return seriesKeys.count - 1
    }

    /// The series a sitting names; nil once its server was removed.
    public func seriesKey(of session: ReadingSession) -> String? {
        guard seriesKeys.indices.contains(session.series), !seriesKeys[session.series].isEmpty else { return nil }
        return seriesKeys[session.series]
    }

    /// Rewrites the series keys (a server changed id in sync).
    public mutating func remapSeriesKeys(_ transform: (String) -> String) {
        seriesKeys = seriesKeys.map { $0.isEmpty ? $0 : transform($0) }
    }

    /// Forgets which series the sittings with this key prefix were for (a
    /// removed server). Their time stays, unnamed.
    public mutating func forgetSeries(withPrefix prefix: String) {
        seriesKeys = seriesKeys.map { $0.hasPrefix(prefix) ? "" : $0 }
    }

    /// Every device's sittings on one day, oldest first.
    public func sessions(on dayKey: String) -> [ReadingSession] {
        (sessions[dayKey] ?? [:]).values.flatMap { $0 }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    /// What was read per series over the days from `first` through `last`
    /// (day keys; nil = no bound). Sittings whose series is forgotten are
    /// under "".
    public func readingBySeries(from first: String? = nil, through last: String? = nil) -> [String: ReadingDay] {
        var out: [String: ReadingDay] = [:]
        for (day, devices) in sessions {
            if let first, day < first { continue }
            if let last, day > last { continue }
            for session in devices.values.joined() {
                out[seriesKey(of: session) ?? "", default: .zero] = out[seriesKey(of: session) ?? "", default: .zero] + session.reading
            }
        }
        return out
    }

    /// The sitting with the most reading time, with its day.
    public var longestSession: (day: String, session: ReadingSession)? {
        var best: (day: String, session: ReadingSession)?
        for (day, devices) in sessions {
            for session in devices.values.joined() {
                if let b = best, (b.session.seconds, day) >= (session.seconds, b.day) { continue }
                best = (day, session)
            }
        }
        return best
    }

    /// Every device's reading on one day.
    public func day(_ key: String) -> ReadingDay {
        days[key]?.values.reduce(.zero, +) ?? .zero
    }

    /// Everything recorded.
    public var total: ReadingDay {
        days.values.reduce(.zero) { sum, devices in devices.values.reduce(sum, +) }
    }

    /// Days in a row with any reading, ending today (or yesterday, so a
    /// streak isn't broken until a whole day passes without reading). Up to
    /// `restDays` days a calendar week without reading don't end it, and
    /// don't count.
    public func streak(today: Date = Date(), restDays: Int = 0, calendar: Calendar = .current) -> Int {
        var date = calendar.startOfDay(for: today)
        if day(Self.dayKey(for: date, calendar: calendar)).isEmpty {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: date) else { return 0 }
            date = yesterday
        }
        var count = 0
        var rested: [Date] = []
        while true {
            if !day(Self.dayKey(for: date, calendar: calendar)).isEmpty {
                count += 1
            } else {
                rested.append(date)
                if Self.lastWeek(of: rested, upTo: restDays + 1, calendar: calendar).count > restDays { break }
            }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: date) else { break }
            date = previous
        }
        return count
    }

    /// Of the last `limit` of `days`, those in the last one's calendar week.
    static func lastWeek(of days: [Date], upTo limit: Int, calendar: Calendar) -> [Date] {
        guard let last = days.last else { return [] }
        return days.suffix(limit).filter { calendar.isDate($0, equalTo: last, toGranularity: .weekOfYear) }
    }

    /// The last `count` days ending with `today`, oldest first, with what was
    /// read each day (zero for days without reading).
    public func recentDays(_ count: Int, today: Date = Date(),
                           calendar: Calendar = .current) -> [(day: Date, reading: ReadingDay)] {
        let start = calendar.startOfDay(for: today)
        return (0..<max(count, 0)).reversed().compactMap { back in
            guard let date = calendar.date(byAdding: .day, value: -back, to: start) else { return nil }
            return (date, day(Self.dayKey(for: date, calendar: calendar)))
        }
    }
}

/// Decides which saves of one reader visit (the reader opened until it
/// closed) add a finished chapter to the reading log. A chapter counts once
/// a visit, rereads included, so turning back and forth at its end adds
/// nothing. One already marked read counts only when the visit had it open
/// before its end, so opening it on its last page adds nothing either.
public final class ReadingVisit {
    private var open: Set<String> = []
    private var counted: Set<String> = []

    public init() {}

    /// Call on every save. True when this save finishes the chapter and it
    /// should be counted; `alreadyRead`: it was marked read before the save.
    public func finishes(_ ref: SeriesRef, chapterID: String, completed: Bool, alreadyRead: Bool) -> Bool {
        let key = "\(ref.storageKey)/\(chapterID)"
        guard completed else { open.insert(key); return false }
        guard !counted.contains(key), !alreadyRead || open.contains(key) else { return false }
        counted.insert(key)
        return true
    }
}

/// Turns the reader's page changes into reading time and pages read. One
/// per open reader; `AppModel` feeds it every page change and stops it when
/// the reader closes or the app leaves the foreground.
public struct ReadingClock: Sendable {
    /// The most one page counts for, unless its text takes a slow reader
    /// longer (`showing`). Longer means the reader was left open.
    public static let idleLimit: TimeInterval = 120
    /// How long the last page must stay on screen to count as read when
    /// the reader closes on it.
    public static let lastPageMinimum: TimeInterval = 3

    private var last: (chapterID: String, page: Int, at: Date)?
    private var limit = idleLimit

    public init() {}

    public var isRunning: Bool { last != nil }

    /// A page is on screen. Returns the time since the previous change and
    /// whether the previous page was read past.
    public mutating func pageShown(chapterID: String, page: Int, at now: Date = Date()) -> ReadingDay {
        guard let previous = last else {
            last = (chapterID, page, now)
            return .zero
        }
        // The same page again (a re-save): keep timing from its first show.
        guard previous.chapterID != chapterID || previous.page != page else { return .zero }
        last = (chapterID, page, now)
        return ReadingDay(seconds: span(from: previous.at, to: now), pages: 1)
    }

    /// The page on screen is a book's, with this text.
    public mutating func showing(_ text: BookText) {
        limit = max(Self.idleLimit, text.slowReadingTime)
    }

    /// The reader closed or went to the background: counts the page that
    /// was on screen.
    public mutating func stop(at now: Date = Date()) -> ReadingDay {
        guard let previous = last else { return .zero }
        last = nil
        let seconds = span(from: previous.at, to: now)
        return ReadingDay(seconds: seconds, pages: seconds >= Self.lastPageMinimum ? 1 : 0)
    }

    /// The time a page counts for. The next page starts at `idleLimit`.
    private mutating func span(from start: Date, to end: Date) -> Double {
        defer { limit = Self.idleLimit }
        return min(max(end.timeIntervalSince(start), 0), limit)
    }
}

public extension AppState {
    /// Adds reading to the profile's log (see `ReadingActivity`).
    /// With `series`, the time also goes to that series' sitting, which is
    /// what per-series stats are made of. Nothing is added while the
    /// profile has Pause Stats on (`StatsPreferences`). `metres`: distance
    /// scrolled in the vertical reader (Webtoon Distance). `text`: read in
    /// a book.
    mutating func recordReading(_ reading: ReadingDay, series: SeriesRef? = nil, profile: UUID,
                                at date: Date = Date(), calendar: Calendar = .current, metres: Double = 0,
                                text: BookText = .zero) {
        guard !reading.isEmpty || metres > 0, !statsPreferences(profile: profile).pausesRecording else { return }
        mutateData(profile) { data in
            var activity = data.activity ?? ReadingActivity()
            activity.add(reading, series: series?.storageKey, at: date, calendar: calendar, metres: metres,
                         text: text)
            data.activity = activity
        }
    }

    /// Whether the profile already counts this chapter as read.
    func hasRead(_ ref: SeriesRef, chapterID: String, profile: UUID) -> Bool {
        progress(ref, profile: profile)?.readChapterIDs.contains(chapterID) ?? false
    }
}
