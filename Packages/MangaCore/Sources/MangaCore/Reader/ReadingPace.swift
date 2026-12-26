import Foundation

/// How fast someone reads, learned from their own page turns, so the reader
/// can say how much time is left in the chapter ("6 min left").
///
/// - A sample is the time a page stayed on screen before it was turned
///   forward. A two-page spread counts as two pages.
/// - Skimming (under `minSample` a page) and walking away (over
///   `maxSample`) are not reading, so those samples are dropped.
/// - The pace is the median of the last `samplesKept` samples: one long
///   pause or a few quick flips don't move it.
/// - Nothing is shown until there are `samplesNeeded` samples.
public struct ReadingPace: Codable, Equatable, Sendable {
    /// Seconds per page below which a turn is skimming, not reading.
    public static let minSample: Double = 1
    /// Seconds per page above which the reader was away.
    public static let maxSample: Double = 180
    public static let samplesKept = 30
    public static let samplesNeeded = 5

    /// Seconds per page, oldest first.
    public private(set) var samples: [Double]

    public init(samples: [Double] = []) {
        self.samples = Array(samples.filter(Self.isReading).suffix(Self.samplesKept))
    }

    private static func isReading(_ secondsPerPage: Double) -> Bool {
        secondsPerPage.isFinite && secondsPerPage >= minSample && secondsPerPage <= maxSample
    }

    /// Records `seconds` spent on `pages` pages. Returns whether it counted.
    @discardableResult
    public mutating func add(seconds: Double, pages: Int = 1) -> Bool {
        guard pages > 0 else { return false }
        let perPage = seconds / Double(pages)
        guard Self.isReading(perPage) else { return false }
        samples.append(perPage)
        if samples.count > Self.samplesKept { samples.removeFirst(samples.count - Self.samplesKept) }
        return true
    }

    public var hasEnoughSamples: Bool { samples.count >= Self.samplesNeeded }

    /// Median seconds per page; nil until there are enough samples.
    public var secondsPerPage: Double? {
        guard hasEnoughSamples else { return nil }
        let sorted = samples.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }
}

/// Time left in a chapter, as the reader shows it.
public enum TimeLeft {
    /// Screens left in a book after `page` of `section`: the rest of this
    /// section, then each later section's screens where it's laid out,
    /// else the average of the laid-out ones. nil before any layout.
    public static func bookScreensLeft(section: Int, page: Int, pageCounts: [Int: Int], sectionCount: Int) -> Int? {
        let known = pageCounts.values.filter { $0 > 0 }
        guard let here = pageCounts[section], !known.isEmpty else { return nil }
        let average = Double(known.reduce(0, +)) / Double(known.count)
        var left = Double(max(0, here - 1 - page))
        if section + 1 < sectionCount {
            for later in (section + 1)..<sectionCount { left += pageCounts[later].map(Double.init) ?? average }
        }
        return Int(left.rounded())
    }

    /// Whole minutes left for `pagesLeft` pages, rounded up; nil when there
    /// is nothing left to read or no pace yet.
    public static func minutes(pagesLeft: Int, secondsPerPage: Double?) -> Int? {
        guard pagesLeft > 0, let pace = secondsPerPage, pace > 0, pace.isFinite else { return nil }
        return max(1, Int((Double(pagesLeft) * pace / 60).rounded(.up)))
    }

    /// "1 min left", "6 min left", "1 hr 10 min left". Past an hour it is
    /// rounded to five minutes: nobody's pace is that exact.
    public static func label(minutes: Int) -> String {
        "\(duration(minutes: minutes)) left"
    }

    /// "About 6 minutes left in this chapter", for VoiceOver.
    public static func spokenLabel(minutes: Int) -> String {
        let m = rounded(minutes)
        let hours = m / 60, rest = m % 60
        var parts: [String] = []
        if hours > 0 { parts.append(hours == 1 ? "1 hour" : "\(hours) hours") }
        if rest > 0 || hours == 0 { parts.append(rest == 1 ? "1 minute" : "\(rest) minutes") }
        return "About \(parts.joined(separator: " ")) left in this chapter"
    }

    /// "6 min", "1 hr", "1 hr 10 min".
    public static func duration(minutes: Int) -> String {
        let m = rounded(minutes)
        let hours = m / 60, rest = m % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) hr" : "\(hours) hr \(rest) min"
    }

    private static func rounded(_ minutes: Int) -> Int {
        let m = max(1, minutes)
        return m < 60 ? m : Int((Double(m) / 5).rounded()) * 5
    }
}

/// Times how long the page on screen has been read. Times are seconds on
/// any one clock (the app uses `CACurrentMediaTime`).
///
/// The clock stops while the reader options, the page thumbnails or
/// another app are in front (`pause`), so they don't count as reading.
public struct PageDwell: Equatable, Sendable {
    private var isTiming = false
    private var startedAt: Double?
    private var banked: Double = 0
    private var pauses = 0

    public init() {}

    /// A page came on screen: time it from now.
    public mutating func start(at now: Double) {
        isTiming = true
        banked = 0
        startedAt = pauses == 0 ? now : nil
    }

    /// Forget the page on screen (a jump, a chapter change, reading
    /// backward): `take` returns nil until a page is timed again.
    public mutating func reset() {
        isTiming = false
        banked = 0
        startedAt = nil
    }

    /// Something is in front of the page. Calls nest.
    public mutating func pause(at now: Double) {
        if pauses == 0, let started = startedAt {
            banked += max(0, now - started)
            startedAt = nil
        }
        pauses += 1
    }

    public mutating func resume(at now: Double) {
        guard pauses > 0 else { return }
        pauses -= 1
        if pauses == 0, isTiming { startedAt = now }
    }

    /// Seconds the page has been read so far.
    public func elapsed(at now: Double) -> Double {
        banked + (startedAt.map { max(0, now - $0) } ?? 0)
    }

    /// The page was turned forward: its reading time, or nil when it wasn't
    /// being timed. Either way the next page is timed from now.
    public mutating func take(at now: Double) -> Double? {
        let seconds = isTiming ? elapsed(at: now) : nil
        start(at: now)
        return seconds
    }
}

/// Everyone's pace for one profile: per series, and overall per reading
/// mode for series that have no pace of their own yet.
public struct ReadingPaceBook: Codable, Equatable, Sendable {
    /// Series remembered; the least recently read drop off.
    public static let seriesKept = 300
    /// Samples the overall pace needs before it stands in for a series.
    public static let overallSamplesNeeded = 10

    struct Entry: Codable, Equatable, Sendable {
        var pace: ReadingPace
        var updated: Double
    }

    var series: [String: Entry]
    var overall: [String: ReadingPace]

    public init() {
        series = [:]
        overall = [:]
    }

    private enum CodingKeys: String, CodingKey { case series, overall }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        series = ((try? c.decodeIfPresent([String: Entry].self, forKey: .series)) ?? nil) ?? [:]
        overall = ((try? c.decodeIfPresent([String: ReadingPace].self, forKey: .overall)) ?? nil) ?? [:]
    }

    public static func key(serverID: UUID, seriesID: String) -> String {
        "\(serverID.uuidString)|\(seriesID)"
    }

    /// Records a page turn. `now` is seconds since 1970 (for dropping the
    /// least recently read series). Returns whether it counted.
    @discardableResult
    public mutating func add(seconds: Double, pages: Int, series key: String, mode: ReadingMode,
                             now: Double) -> Bool {
        add(seconds: seconds, pages: pages, series: key, bucket: mode.rawValue, now: now)
    }

    /// The overall pace of EPUB and text books, where a page is a screen
    /// of text (`bookKey`).
    public static let bookBucket = "book"

    /// A book's series key, apart from the same series read as pictures.
    public static func bookKey(serverID: UUID, seriesID: String) -> String {
        "book|" + key(serverID: serverID, seriesID: seriesID)
    }

    /// `add` for a reading mode's or the books' overall `bucket`.
    @discardableResult
    public mutating func add(seconds: Double, pages: Int, series key: String, bucket: String,
                             now: Double) -> Bool {
        var entry = series[key] ?? Entry(pace: ReadingPace(), updated: now)
        guard entry.pace.add(seconds: seconds, pages: pages) else { return false }
        entry.updated = now
        series[key] = entry
        var all = overall[bucket] ?? ReadingPace()
        all.add(seconds: seconds, pages: pages)
        overall[bucket] = all
        if series.count > Self.seriesKept {
            let oldest = series.sorted { $0.value.updated < $1.value.updated }
                .prefix(series.count - Self.seriesKept)
            for (k, _) in oldest { series[k] = nil }
        }
        return true
    }

    /// Seconds per page for a series: its own pace once it has enough
    /// samples, otherwise this profile's pace in that reading mode.
    public func secondsPerPage(series key: String, mode: ReadingMode) -> Double? {
        secondsPerPage(series: key, bucket: mode.rawValue)
    }

    public func secondsPerPage(series key: String, bucket: String) -> Double? {
        if let own = series[key]?.pace.secondsPerPage { return own }
        guard let all = overall[bucket], all.samples.count >= Self.overallSamplesNeeded else { return nil }
        return all.secondsPerPage
    }
}

/// Keeps each profile's `ReadingPaceBook` on this device (UserDefaults).
/// It is not part of the synced app state and is never sent to a server.
public struct ReadingPaceStore {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func key(_ profile: UUID) -> String { "readingPace.v1.\(profile.uuidString)" }

    public func book(profile: UUID) -> ReadingPaceBook {
        guard let data = defaults.data(forKey: key(profile)),
              let book = try? JSONDecoder().decode(ReadingPaceBook.self, from: data) else {
            return ReadingPaceBook()
        }
        return book
    }

    public func save(_ book: ReadingPaceBook, profile: UUID) {
        guard let data = try? JSONEncoder().encode(book) else { return }
        defaults.set(data, forKey: key(profile))
    }

    /// A server was removed: the pace of each of its series goes. A profile's
    /// overall pace stays.
    public func removeServer(_ id: UUID, profiles: [UUID]) {
        let keys = [ReadingPaceBook.key(serverID: id, seriesID: ""), ReadingPaceBook.bookKey(serverID: id, seriesID: "")]
        for profile in profiles {
            var book = self.book(profile: profile)
            let before = book.series.count
            book.series = book.series.filter { entry in !keys.contains { entry.key.hasPrefix($0) } }
            if book.series.count < before { save(book, profile: profile) }
        }
    }

    public func remove(profile: UUID) {
        defaults.removeObject(forKey: key(profile))
    }
}
