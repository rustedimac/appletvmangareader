import Foundation

/// Where the series a profile has read stand now (Collection > Stats).
public struct SeriesStates: Hashable, Sendable {
    /// Read within `pausedAfterDays`, with something left.
    public var reading = 0
    /// Not finished and not read for `pausedAfterDays`.
    public var paused = 0
    /// Every chapter read, as far as the app knows.
    /// A caught-up series that still
    /// publishes counts here until a new chapter arrives: the listings
    /// don't say whether a series has ended.
    public var finished = 0

    /// John, 2026-12-05: a series counts as paused after 90 days.
    public static let pausedAfterDays = 90

    public var total: Int { reading + paused + finished }

    public init(reading: Int = 0, paused: Int = 0, finished: Int = 0) {
        self.reading = reading
        self.paused = paused
        self.finished = finished
    }
}

/// One of the three `SeriesStates` counts.
public enum SeriesState: String, CaseIterable, Hashable, Sendable {
    case reading, paused, finished

    public var title: String {
        switch self {
        case .reading: return "Reading"
        case .paused: return "Paused"
        case .finished: return "Finished"
        }
    }
}

public extension HistoryEntry {
    /// How much of the series is read (0...1), as its poster measures it
    /// (`PosterBadges.readFraction`), or by the chapters this profile has
    /// read when that is more: the saved listing can be older than the
    /// last reading. Nil when the series' length isn't known.
    var readFraction: Double? {
        var known = PosterBadges.readFraction(series)
        if let chapters = series.chapterCount, chapters > 0, (series.countUnit ?? .chapter) == .chapter {
            known = max(known ?? 0, min(1, Double(chaptersRead) / Double(chapters)))
        }
        return known
    }
}

/// A range's reading split three ways, most time first. Built from the
/// series the profile can be shown by name, like Most Read.
public struct ReadingSplits: Hashable, Sendable {
    public var formats: [PatternBar]
    public var servers: [PatternBar]
    /// A series counts in full toward each of its authors.
    public var authors: [PatternBar]
    /// Manga and comics only: Paged, and Vertical for sittings that
    /// scrolled the vertical (webtoon) reader (`ReadingSession.metres`).
    public var modes: [PatternBar]
    /// By the series' language as its server gives it (Kavita, Komga);
    /// series whose language isn't known count in no bar.
    public var languages: [PatternBar]
    /// By library (Kavita) or category (Suwayomi); a series in several
    /// categories counts in full toward each. Libraries whose names aren't
    /// loaded yet count in no bar.
    public var libraries: [PatternBar]
    /// By publication status ("Ongoing") and by the decade the series came
    /// out in ("1990s"), as its server says; series without one count in
    /// no bar.
    public var statuses: [PatternBar]
    public var decades: [PatternBar]

    public init(formats: [PatternBar], servers: [PatternBar], authors: [PatternBar], modes: [PatternBar] = [],
                languages: [PatternBar] = [], libraries: [PatternBar] = [],
                statuses: [PatternBar] = [], decades: [PatternBar] = []) {
        self.formats = formats
        self.servers = servers
        self.authors = authors
        self.modes = modes
        self.languages = languages
        self.libraries = libraries
        self.statuses = statuses
        self.decades = decades
    }

    public var isEmpty: Bool {
        formats.isEmpty && servers.isEmpty && authors.isEmpty && modes.isEmpty && languages.isEmpty && libraries.isEmpty
            && statuses.isEmpty && decades.isEmpty
    }
}

public extension ContentFormat {
    /// The format's name in Stats.
    var statsTitle: String {
        switch self {
        case .images: return "Manga and Comics"
        case .pdf: return "PDF"
        case .epub: return "EPUB"
        case .text: return "Text"
        }
    }
}

public extension AppState {
    /// Reading, paused and finished series among those the profile has
    /// read and can see (`readSeries`).
    func seriesStates(profile: UUID, gates: [UUID: SeriesGate], now: Date = Date(),
                      calendar: Calendar = .current) -> SeriesStates {
        let lists = seriesByState(profile: profile, gates: gates, now: now, calendar: calendar)
        return SeriesStates(reading: lists[.reading]?.count ?? 0, paused: lists[.paused]?.count ?? 0,
                            finished: lists[.finished]?.count ?? 0)
    }

    /// The series behind `seriesStates`, each list last read first.
    func seriesByState(profile: UUID, gates: [UUID: SeriesGate], now: Date = Date(),
                       calendar: Calendar = .current) -> [SeriesState: [HistoryEntry]] {
        let caughtUp = Set(browse(profile: profile).caughtUp.map(\.series.ref))
        let pausedBefore = calendar.date(byAdding: .day, value: -SeriesStates.pausedAfterDays, to: now) ?? .distantPast
        var lists: [SeriesState: [HistoryEntry]] = [:]
        for entry in readSeries(profile: profile, gates: gates, calendar: calendar) {
            let state: SeriesState
            if entry.series.isFinished || caughtUp.contains(entry.series.ref)
                || (entry.chaptersRead > 0 && entry.series.unreadChapters == 0) {
                state = .finished
            } else if entry.readAt <= pausedBefore {
                state = .paused
            } else {
                state = .reading
            }
            lists[state, default: []].append(entry)
        }
        return lists.mapValues { $0.sorted { $0.readAt > $1.readAt } }
    }

    /// The finished series (`seriesByState`) of each library or category
    /// out of the `seriesCount(server, library id)` it holds, the largest
    /// part first. A series in several categories counts in each. A library
    /// with nothing finished, or whose name or count isn't known, is left
    /// out, and so is OPDS, whose sections count folders and books too.
    func finishedByLibrary(profile: UUID, gates: [UUID: SeriesGate], now: Date = Date(),
                           calendar: Calendar = .current, libraryName: (UUID, String) -> String?,
                           seriesCount: (UUID, String) -> Int?) -> [PatternBar] {
        var finished: [UUID: [String: Int]] = [:]
        for entry in seriesByState(profile: profile, gates: gates, now: now, calendar: calendar)[.finished] ?? [] {
            for id in Set(entry.series.memberCategoryIDs ?? []) {
                finished[entry.series.ref.serverID, default: [:]][id, default: 0] += 1
            }
        }
        var bars: [PatternBar] = []
        for (serverID, counts) in finished {
            guard let server = server(serverID), server.kind != .opds else { continue }
            let suffix = finished.count > 1 ? " · \(server.name)" : ""
            for (id, count) in counts {
                guard let name = libraryName(serverID, id), !name.isEmpty,
                      let total = seriesCount(serverID, id), total > 0 else { continue }
                // The count can be older than the last series finished.
                bars.append(PatternBar(id: "finished.\(serverID.uuidString).\(id)", name: name + suffix,
                                       seconds: Double(count), total: max(total, count)))
            }
        }
        func part(_ bar: PatternBar) -> Double { bar.seconds / Double(bar.total ?? 1) }
        return bars.sorted { (part($0), $1.name) > (part($1), $0.name) }
    }

    /// The reading from `first` through `last` (local days; nil = no
    /// bound) by format, by server, by author, by language, by library
    /// (named by `libraryName(server, library id)`, which the app answers
    /// from the server's library list), by publication status, by decade
    /// of release and, for manga and comics, by
    /// reading mode.
    func readingSplits(profile: UUID, gates: [UUID: SeriesGate], from first: Date? = nil,
                       through last: Date? = nil, calendar: Calendar = .current,
                       libraryName: (UUID, String) -> String? = { _, _ in nil }) -> ReadingSplits {
        var formats: [String: Double] = [:], servers: [String: Double] = [:], authors: [String: Double] = [:],
            languages: [String: Double] = [:], statuses: [String: Double] = [:], decades: [String: Double] = [:]
        // Library totals by server, so two servers' "Manga" stay apart.
        var libraries: [UUID: [String: Double]] = [:]
        for entry in readingBreakdown(profile: profile, gates: gates, from: first, through: last, calendar: calendar).series
        where entry.reading.seconds > 0 {
            // A removed server's reading stays in the totals, in no split.
            guard let server = server(entry.series.ref.serverID) else { continue }
            formats[(entry.series.format ?? .images).statsTitle, default: 0] += entry.reading.seconds
            servers[server.name, default: 0] += entry.reading.seconds
            for author in Set(entry.series.authors ?? []) where !author.isEmpty {
                authors[author, default: 0] += entry.reading.seconds
            }
            if let code = seriesLanguages?[entry.series.ref.storageKey], let name = SeriesFacts.languageName(code) {
                languages[name, default: 0] += entry.reading.seconds
            }
            if let release = seriesReleases?[entry.series.ref.storageKey] {
                if let status = release.status.flatMap(PublicationStatus.init(rawValue:)) {
                    statuses[status.title, default: 0] += entry.reading.seconds
                }
                if let year = release.year { decades["\(year / 10 * 10)s", default: 0] += entry.reading.seconds }
            }
            for id in Set(entry.series.memberCategoryIDs ?? []) {
                guard let name = libraryName(server.id, id), !name.isEmpty else { continue }
                libraries[server.id, default: [:]][name, default: 0] += entry.reading.seconds
            }
        }
        // Paged or vertical is known per sitting, not per series: a sitting
        // that scrolled the vertical reader was vertical. Sittings from
        // before metres were kept would all read as Paged, so they're left
        // out of both bars. shortcut: a vertical sitting that never
        // scrolled (one screen read) has no metres and counts as Paged.
        var modes: [String: Double] = [:]
        if let activity = profileData[profile.uuidString]?.activity {
            let names = nameableSeries(profile: profile, gates: gates)
            let firstKey = first.map { ReadingActivity.dayKey(for: $0, calendar: calendar) }
            let lastKey = last.map { ReadingActivity.dayKey(for: $0, calendar: calendar) }
            for (day, devices) in activity.sessions where day >= ReadingSession.metresSince {
                if let firstKey, day < firstKey { continue }
                if let lastKey, day > lastKey { continue }
                for sitting in devices.values.joined() where sitting.seconds > 0 {
                    guard let key = activity.seriesKey(of: sitting), let series = names[key],
                          server(series.ref.serverID) != nil, (series.format ?? .images) == .images else { continue }
                    modes[sitting.metres > 0 ? "Vertical" : "Paged", default: 0] += sitting.seconds
                }
            }
        }
        func bars(_ totals: [String: Double], _ prefix: String) -> [PatternBar] {
            totals.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
                .map { PatternBar(id: "\(prefix).\($0.key)", name: $0.key, seconds: $0.value) }
        }
        // With libraries from more than one server, each bar names its server.
        var libraryTotals: [String: Double] = [:]
        for (serverID, totals) in libraries {
            let suffix = libraries.count > 1 ? " · \(server(serverID)?.name ?? "")" : ""
            for (name, seconds) in totals { libraryTotals[name + suffix, default: 0] += seconds }
        }
        return ReadingSplits(formats: bars(formats, "format"), servers: bars(servers, "server"),
                             authors: bars(authors, "author"), modes: bars(modes, "mode"),
                             languages: bars(languages, "language"), libraries: bars(libraryTotals, "library"),
                             statuses: bars(statuses, "status"), decades: bars(decades, "decade"))
    }
}
