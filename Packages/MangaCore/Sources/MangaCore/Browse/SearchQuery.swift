import Foundation

/// A search box query with operators (iPhone and iPad Search, John
/// 2026-12-07): plain words (all must match), `"phrases"`, `OR`, `NOT` or a
/// leading `-`, parentheses, `field:value` filters, `is:` and `has:`
/// states, `no:` for what a series lacks, `list:`, `collection:`, ages and
/// dates for `added:`/`updated:`/`lastread:` (`30d`, `2w`, `6m`, `>1y`,
/// `<2026-03-01`) and numbers for `progress:`/`pages:`/`chapters:`/
/// `volumes:` (`>50`, `<=10`, `3`). Gmail's `before:`, `after:`,
/// `older_than:` and `newer_than:` are about Last Updated.
///
/// Parsing never fails: anything it can't read stays plain words. `AND`,
/// `OR` and `NOT` count only in capitals, so "Pride and Prejudice" is three
/// words. A `field:` the app doesn't know stays a word (`Re:Zero`). `-`
/// negates only at the start of a word (`sci-fi` is one word). NOT binds
/// tightest, then AND (also the default between words), then OR.
public struct SearchQuery: Equatable, Sendable {
    public indirect enum Node: Equatable, Sendable {
        /// A word or a quoted phrase, looked for in titles and people.
        case term(String, quoted: Bool)
        case filter(Field, String, quoted: Bool)
        case format(ContentFormat)
        case state(State)
        /// `added:30d`, `lastread:2w`: the date is within `days`.
        case since(DateField, days: Int)
        /// `lastread:>6m`, `older_than:1y`: longer ago than that.
        case older(DateField, days: Int)
        /// `added:2026-03-01`, `before:2026-03-01`: the date is in here.
        case dated(DateField, Range<Date>)
        /// `chapters:<50`, `progress:>=80`.
        case number(NumberField, Comparison, Int)
        /// `no:genre`, `no:tag`: the server lists none for the series.
        case missing(LibraryFilter.NameKind)
        case not(Node)
        case and([Node])
        case or([Node])
    }

    public enum Field: String, CaseIterable, Sendable {
        /// `author:` is either role; `writer:` and `artist:` one each
        /// (John 2026-12-21), where the server says who did what.
        case title, author, writer, artist, series, genre, tag, server, list
        /// A server's own collection (Kavita) or category (Suwayomi).
        case collection

        /// Other names typed for a field.
        static let aliases: [String: Field] = [
            "by": .author, "story": .writer, "art": .artist, "label": .tag, "shelf": .list,
        ]
    }

    /// `added:` (to the server), `updated:` (last new chapter) and
    /// `lastread:` (by this profile, in the app).
    public enum DateField: String, CaseIterable, Sendable {
        case added, updated, lastread
    }

    /// `progress:` is the percentage read; the others count the series.
    public enum NumberField: String, CaseIterable, Sendable {
        case progress, pages, chapters, volumes

        /// The series' number, from its listing or its fetched count. Books
        /// count as volumes. Nil when neither says.
        func value(_ s: SeriesSummary, _ count: SeriesCount?) -> Double? {
            switch self {
            case .progress:
                if let read = PosterBadges.readFraction(s) { return read * 100 }
                guard let count, count.count > 0, let unread = count.unread else { return nil }
                return Double(count.count - unread) / Double(count.count) * 100
            case .pages: return (s.pageCount ?? count?.pages).map(Double.init)
            case .chapters: return (s.chapterCount ?? count?.count).map(Double.init)
            case .volumes:
                if let unit = s.countUnit, unit != .chapter { return s.chapterCount.map(Double.init) }
                return count?.volumes.map(Double.init)
            }
        }
    }

    public enum Comparison: String, CaseIterable, Sendable {
        // Two-character signs first: `>=` also starts with `>`.
        case atLeast = ">=", atMost = "<=", more = ">", less = "<", equal = "="

        func holds(_ a: Double, _ b: Double) -> Bool {
            switch self {
            case .atLeast: return a >= b
            case .atMost: return a <= b
            case .more: return a > b
            case .less: return a < b
            case .equal: return a.rounded() == b
            }
        }
    }

    /// `is:` values (the profile's own data, and a series' publication
    /// status) and `has:` values (the profile's bookmarks, notes and
    /// highlights).
    public enum State: String, CaseIterable, Sendable {
        case favorite, downloaded, unread, reading, finished, ongoing, completed, hiatus, cancelled
        case bookmarks, notes, highlights

        static let aliases: [String: State] = [
            "favourite": .favorite, "fav": .favorite, "offline": .downloaded,
            "started": .reading, "inprogress": .reading, "read": .finished, "done": .finished,
            "complete": .completed, "ended": .completed, "canceled": .cancelled, "paused": .hiatus,
            "bookmark": .bookmarks, "note": .notes, "highlight": .highlights,
        ]

        /// Whether it's typed `has:` rather than `is:`.
        public var isHas: Bool { [.bookmarks, .notes, .highlights].contains(self) }

        /// How it's typed: `is:favorite`, `has:notes`.
        public var typed: String { "\(isHas ? "has" : "is"):\(rawValue)" }

        /// The publication status it stands for, if any.
        public var status: PublicationStatus? {
            switch self {
            case .ongoing: return .ongoing
            case .completed: return .completed
            case .hiatus: return .hiatus
            case .cancelled: return .cancelled
            default: return nil
            }
        }
    }

    /// `format:` values (`ext:` and `type:` too).
    static let formats: [String: ContentFormat] = [
        "cbz": .images, "cbr": .images, "zip": .images, "images": .images, "image": .images,
        "folder": .images, "comic": .images, "pdf": .pdf, "epub": .epub, "txt": .text, "text": .text,
    ]

    public let text: String
    /// Nil when nothing is left to search.
    public let root: Node?

    public init(_ text: String) {
        self.text = text
        var parser = Parser(tokens: Self.tokens(text))
        root = parser.parse()
    }

    /// Whether the query uses anything beyond plain words: without
    /// operators Search sends the text to the servers as it always has.
    public var usesOperators: Bool {
        guard let root else { return false }
        return !Self.isPlain(root)
    }

    private static func isPlain(_ node: Node) -> Bool {
        switch node {
        case .term(_, let quoted): return !quoted
        case .and(let nodes): return nodes.allSatisfy(isPlain)
        default: return false
        }
    }

    // MARK: No results

    /// The query again without each filter in turn, offered when nothing
    /// matched. Empty with `OR` or parentheses, where taking a word out can
    /// change what the rest means.
    public var withoutEachFilter: [(filter: String, query: String)] {
        var words: [String] = []
        var rest = text
        while case let (head, word) = OperatorSuggestions.lastWord(of: rest), !(head.isEmpty && word.isEmpty) {
            if !word.isEmpty { words.insert(word, at: 0) }
            rest = head.trimmingCharacters(in: .whitespaces)
        }
        guard !words.contains(where: { ["OR", "||"].contains($0) || $0.contains("(") || $0.contains(")") }) else { return [] }
        return words.indices.compactMap { i in
            guard case .field? = Self.tokens(words[i]).last else { return nil }
            let start = i > 0 && words[i - 1] == "NOT" ? i - 1 : i
            let left = words[..<start] + words[(i + 1)...]
            return left.isEmpty ? nil : (words[start...i].joined(separator: " "), left.joined(separator: " "))
        }
    }

    // MARK: What to ask the servers

    /// Text to send to each server's search: the words of each run of
    /// plain words, each phrase, and each title, author or series value,
    /// outside NOT. At most `searchLimit`.
    public var textSearches: [String] {
        guard let root else { return [] }
        var out: [String] = []
        Self.collectText(root, into: &out)
        var seen = Set<String>()
        return Array(out.filter { seen.insert(SearchMatch.fold($0)).inserted }.prefix(Self.searchLimit))
    }

    public static let searchLimit = 4

    private static func collectText(_ node: Node, into out: inout [String]) {
        switch node {
        case .term(let text, _): out.append(text)
        case .filter(let field, let value, _) where [.title, .author, .writer, .artist, .series].contains(field): out.append(value)
        case .and(let nodes):
            var run: [String] = []
            for child in nodes {
                if case .term(let text, false) = child {
                    run.append(text)
                } else {
                    if !run.isEmpty { out.append(run.joined(separator: " ")); run = [] }
                    collectText(child, into: &out)
                }
            }
            if !run.isEmpty { out.append(run.joined(separator: " ")) }
        case .or(let nodes): nodes.forEach { collectText($0, into: &out) }
        default: break
        }
    }

    /// A server library filter a series has to be checked against: the
    /// servers' search results don't carry genres, tags, status or
    /// collections.
    public enum Facet: Hashable, Sendable {
        case genre(String)
        case status(PublicationStatus)
        case missing(LibraryFilter.NameKind)
        case collection(String)

        /// Nil for a collection, which isn't a library filter.
        public var filter: LibraryFilter? {
            switch self {
            case .genre(let name): return LibraryFilter(genres: [name])
            case .status(let status): return LibraryFilter(statuses: [status])
            case .missing(let kind):
                var filter = LibraryFilter()
                filter.missing = [kind]
                return filter
            case .collection: return nil
            }
        }
    }

    /// Every genre, tag, status and collection filter in the query (negated ones too:
    /// they need the same lists). At most `facetLimit`.
    public var facets: [Facet] {
        guard let root else { return [] }
        var out: [Facet] = []
        Self.collectFacets(root, into: &out)
        var seen = Set<Facet>()
        return Array(out.filter { seen.insert($0).inserted }.prefix(Self.facetLimit))
    }

    public static let facetLimit = 3

    private static func collectFacets(_ node: Node, into out: inout [Facet]) {
        switch node {
        case .filter(.genre, let value, _), .filter(.tag, let value, _): out.append(.genre(value))
        case .filter(.collection, let value, _): out.append(.collection(value))
        case .missing(let kind): out.append(.missing(kind))
        case .state(let state): if let status = state.status { out.append(.status(status)) }
        case .not(let child): collectFacets(child, into: &out)
        case .and(let nodes), .or(let nodes): nodes.forEach { collectFacets($0, into: &out) }
        default: break
        }
    }

    /// Whether some branch can only be answered from the app's own data
    /// (no text or facet in it): then favorites, series being read and
    /// downloads are searched too.
    public var needsLocalSeries: Bool {
        guard let root else { return false }
        return !Self.hasSource(root)
    }

    /// Whether every way to match `node` names text or a facet to fetch.
    private static func hasSource(_ node: Node) -> Bool {
        switch node {
        case .term, .missing: return true
        case .filter(let field, _, _): return field != .server && field != .list
        case .state(let state): return state.status != nil
        case .format, .since, .older, .dated, .number, .not: return false
        case .and(let nodes): return nodes.contains(where: hasSource)
        case .or(let nodes): return nodes.allSatisfy(hasSource)
        }
    }

    /// Every number filter's field: a series whose listing leaves one out
    /// has its count fetched before it is matched.
    var numberFields: Set<NumberField> { root.map(Self.numbers) ?? [] }

    private static func numbers(_ node: Node) -> Set<NumberField> {
        switch node {
        case .number(let field, _, _): return [field]
        case .not(let child): return numbers(child)
        case .and(let nodes), .or(let nodes): return nodes.reduce(into: []) { $0.formUnion(numbers($1)) }
        default: return []
        }
    }

    // MARK: Matching

    /// What the app knows about a series beyond its summary. A nil answer
    /// means it can't tell (a server that can't filter by genre): that
    /// part is skipped, never counted against the series.
    public struct Context {
        /// Whether a server's own search for some text returned the series
        /// (servers also match genres and alternative titles).
        public var serverFound: (String, SeriesSummary) -> Bool
        public var facet: (Facet, SeriesSummary) -> Bool?
        public var state: (State, SeriesSummary) -> Bool?
        public var serverName: (SeriesSummary) -> String?
        /// Whether the series is in the profile's list of that name.
        public var inList: (String, SeriesSummary) -> Bool?
        /// When the profile last read the series in the app.
        public var lastRead: (SeriesSummary) -> Date?
        /// The series' fetched count, for what its listing leaves out.
        public var count: (SeriesSummary) -> SeriesCount?
        public var now: Date

        public init(serverFound: @escaping (String, SeriesSummary) -> Bool = { _, _ in false },
                    facet: @escaping (Facet, SeriesSummary) -> Bool? = { _, _ in nil },
                    state: @escaping (State, SeriesSummary) -> Bool? = { _, _ in nil },
                    serverName: @escaping (SeriesSummary) -> String? = { _ in nil },
                    inList: @escaping (String, SeriesSummary) -> Bool? = { _, _ in nil },
                    lastRead: @escaping (SeriesSummary) -> Date? = { _ in nil },
                    count: @escaping (SeriesSummary) -> SeriesCount? = { _ in nil },
                    now: Date = Date()) {
            self.serverFound = serverFound
            self.facet = facet
            self.state = state
            self.serverName = serverName
            self.inList = inList
            self.lastRead = lastRead
            self.count = count
            self.now = now
        }
    }

    public func matches(_ series: SeriesSummary, context: Context) -> Bool {
        guard let root else { return false }
        return Self.evaluate(root, series, context) ?? true
    }

    /// False when a part of the query without numbers already rules the
    /// series out, so its count needn't be fetched.
    func mayMatch(_ series: SeriesSummary, context: Context) -> Bool {
        guard case .and(let parts) = root else { return true }
        return parts.allSatisfy { !Self.numbers($0).isEmpty || Self.evaluate($0, series, context) != false }
    }

    /// True, false, or nil when the app can't tell.
    private static func evaluate(_ node: Node, _ s: SeriesSummary, _ c: Context) -> Bool? {
        switch node {
        case .term(let text, let quoted):
            if quoted { return SearchMatch.containsPhrase(s.title, text) || (s.authors ?? []).contains { SearchMatch.containsPhrase($0, text) } }
            return SearchMatch.titleRank(s.title, query: text) != nil
                || (s.authors ?? []).contains { SearchMatch.nameMatches($0, query: text) }
                || c.serverFound(text, s)
        case .filter(let field, let value, let quoted):
            switch field {
            case .title, .series:
                return quoted ? SearchMatch.containsPhrase(s.title, value) : SearchMatch.titleRank(s.title, query: value) != nil
            case .author, .writer, .artist:
                // Unknown people (Kavita search results): the server's own
                // search for the name found it, or not.
                guard let names = s.people(field) else { return c.serverFound(value, s) }
                return names.contains { personMatches($0, value, whole: quoted) }
            case .genre, .tag:
                return c.facet(.genre(value), s)
            case .server:
                return c.serverName(s).map { SearchMatch.fold($0).contains(SearchMatch.fold(value)) }
            case .list:
                return c.inList(value, s)
            case .collection:
                return c.facet(.collection(value), s)
            }
        case .format(let format):
            return s.format.map { $0 == format }
        case .state(let state):
            if let status = state.status { return c.facet(.status(status), s) }
            return c.state(state, s)
        case .since(let field, let days):
            // No date: not known to be recent (or old), so it's left out.
            return date(field, s, c).map { c.now.timeIntervalSince($0) <= Double(days) * 86_400 } ?? false
        case .older(let field, let days):
            return date(field, s, c).map { c.now.timeIntervalSince($0) > Double(days) * 86_400 } ?? false
        case .dated(let field, let range):
            return date(field, s, c).map(range.contains) ?? false
        case .number(let field, let comparison, let wanted):
            // Unknown: left out, like a series without a date.
            return field.value(s, c.count(s)).map { comparison.holds($0, Double(wanted)) } ?? false
        case .missing(let kind):
            return c.facet(.missing(kind), s)
        case .not(let child):
            return evaluate(child, s, c).map { !$0 }
        case .and(let nodes):
            var result: Bool? = nil
            for child in nodes {
                guard let value = evaluate(child, s, c) else { continue }
                if !value { return false }
                result = true
            }
            return result
        case .or(let nodes):
            var known = false
            for child in nodes {
                guard let value = evaluate(child, s, c) else { continue }
                if value { return true }
                known = true
            }
            return known ? false : nil
        }
    }

    private static func date(_ field: DateField, _ s: SeriesSummary, _ c: Context) -> Date? {
        switch field {
        case .added: return s.serverAddedAt
        case .updated: return s.latestChapterAt
        case .lastread: return c.lastRead(s)
        }
    }

    /// "Le Guin, Ursula" and "Ursula Le Guin" are the same person.
    static func personMatches(_ name: String, _ query: String, whole: Bool) -> Bool {
        let forms = [name] + reordered(name)
        return forms.contains { form in
            whole ? SearchMatch.fold(form) == SearchMatch.fold(query) : SearchMatch.nameMatches(form, query: query)
        }
    }

    private static func reordered(_ name: String) -> [String] {
        let parts = name.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return [] }
        return ["\(parts[1]) \(parts[0])"]
    }

    // MARK: Tokens

    enum Token: Equatable {
        case word(String)
        case quoted(String)
        case field(String, String, quoted: Bool)
        case and, or, not, open, close
    }

    static func tokens(_ input: String) -> [Token] {
        let text = input
            .replacingOccurrences(of: "“", with: "\"").replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "„", with: "\"").replacingOccurrences(of: "‟", with: "\"")
            .replacingOccurrences(of: "＂", with: "\"")
        var out: [Token] = []
        var i = text.startIndex

        func readQuoted() -> String {
            // `i` is just past the opening quote; an unclosed quote takes
            // the rest of the text.
            var value = ""
            while i < text.endIndex, text[i] != "\"" {
                value.append(text[i])
                i = text.index(after: i)
            }
            if i < text.endIndex { i = text.index(after: i) }
            return value
        }

        while i < text.endIndex {
            let ch = text[i]
            if ch.isWhitespace { i = text.index(after: i); continue }
            if ch == "(" { out.append(.open); i = text.index(after: i); continue }
            if ch == ")" { out.append(.close); i = text.index(after: i); continue }
            if ch == "\"" {
                i = text.index(after: i)
                let value = readQuoted().trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { out.append(.quoted(value)) }
                continue
            }
            // A minus starting a word negates it (not in "sci-fi").
            if ch == "-", text.index(after: i) < text.endIndex {
                let next = text[text.index(after: i)]
                if !next.isWhitespace, next != "-" {
                    out.append(.not)
                    i = text.index(after: i)
                    continue
                }
            }
            var word = ""
            var fieldValue: String?
            while i < text.endIndex {
                let c = text[i]
                if c.isWhitespace || c == "(" || c == ")" { break }
                if c == "\"" {
                    // `author:"le guin"`: a quoted value right after a field.
                    if word.hasSuffix(":"), fieldTarget(String(word.dropLast())) != nil {
                        i = text.index(after: i)
                        fieldValue = readQuoted().trimmingCharacters(in: .whitespaces)
                    }
                    break
                }
                word.append(c)
                i = text.index(after: i)
            }
            if let fieldValue {
                let name = String(word.dropLast())
                if fieldValue.isEmpty { continue }
                out.append(.field(name.lowercased(), fieldValue, quoted: true))
                continue
            }
            switch word {
            case "AND", "&&": out.append(.and)
            case "OR", "||": out.append(.or)
            case "NOT": out.append(.not)
            default:
                if let colon = word.firstIndex(of: ":"), colon != word.startIndex {
                    let name = String(word[..<colon]).lowercased()
                    let value = String(word[word.index(after: colon)...])
                    if !value.isEmpty, fieldTarget(name) != nil {
                        out.append(.field(name, value, quoted: false))
                        continue
                    }
                }
                // A lone minus or other mark on its own matches nothing useful.
                if word.contains(where: { $0.isLetter || $0.isNumber }) { out.append(.word(word)) }
            }
        }
        return out
    }

    /// Whether `name` is a field the parser knows.
    static func fieldTarget(_ name: String) -> String? {
        let n = name.lowercased()
        if ["is", "has", "no", "format", "ext", "type"].contains(n) || gmailDates[n] != nil { return n }
        if Field(rawValue: n) != nil || Field.aliases[n] != nil { return n }
        if DateField(rawValue: n) != nil || NumberField(rawValue: n) != nil { return n }
        return nil
    }

    /// The node for `name:value`, or nil when the value isn't one the
    /// field takes (then the whole thing is a word).
    static func leaf(field name: String, value: String, quoted: Bool) -> Node? {
        switch name {
        case "is", "has":
            let v = value.lowercased()
            guard let state = State(rawValue: v) ?? State.aliases[v], state.isHas == (name == "has") else { return nil }
            return .state(state)
        case "no":
            let v = value.lowercased()
            if let kind = LibraryFilter.NameKind(rawValue: v) { return .missing(kind) }
            // On no list at all.
            if v == "list" { return .not(.filter(.list, "", quoted: false)) }
            guard let state = State(rawValue: v) ?? State.aliases[v], state.isHas else { return nil }
            return .not(.state(state))
        case "format", "ext", "type":
            return formats[value.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))].map(Node.format)
        default:
            if let field = DateField(rawValue: name) { return dateNode(field, value) }
            if let gmail = gmailDates[name] {
                guard (gmail.takesAge ? days(value) != nil : day(value) != nil) else { return nil }
                return dateNode(.updated, gmail.sign + value)
            }
            if let field = NumberField(rawValue: name) {
                return number(value).map { .number(field, $0.0, $0.1) }
            }
            guard let field = Field(rawValue: name) ?? Field.aliases[name] else { return nil }
            return .filter(field, value, quoted: quoted)
        }
    }

    /// Gmail's date words, as the sign `updated:` takes for them. As there,
    /// `after:` takes in the day itself and `before:` doesn't.
    private static let gmailDates: [String: (sign: String, takesAge: Bool)] = [
        "before": ("<", false), "older": ("<", false), "after": (">=", false), "newer": (">=", false),
        "older_than": (">", true), "newer_than": ("<", true),
    ]

    /// `30d` or `<30d` (within), `>30d` (longer ago), `2026-03-01` (that
    /// day) or a day with a sign.
    private static func dateNode(_ field: DateField, _ value: String) -> Node? {
        let sign = Comparison.allCases.first { value.hasPrefix($0.rawValue) }
        let rest = String(value.dropFirst(sign?.rawValue.count ?? 0))
        if let days = days(rest) {
            switch sign {
            case nil, .less, .atMost: return .since(field, days: days)
            case .more, .atLeast: return .older(field, days: days)
            case .equal: return nil
            }
        }
        return day(rest).map { day in
            switch sign {
            case nil, .equal: return .dated(field, day)
            case .less: return .dated(field, .distantPast..<day.lowerBound)
            case .atMost: return .dated(field, .distantPast..<day.upperBound)
            case .more: return .dated(field, day.upperBound..<(.distantFuture))
            case .atLeast: return .dated(field, day.lowerBound..<(.distantFuture))
            }
        }
    }

    /// `2026-03-01`, `2026/3/1` or `3/1/2026`, as Gmail takes them: that
    /// day where the device is.
    static func day(_ value: String) -> Range<Date>? {
        let parts = value.split(omittingEmptySubsequences: false) { $0 == "-" || $0 == "/" }.map { Int($0) ?? 0 }
        guard parts.count == 3 else { return nil }
        let (y, m, d) = parts[0] > 999 ? (parts[0], parts[1], parts[2]) : (parts[2], parts[0], parts[1])
        let calendar = Calendar(identifier: .gregorian)
        let wanted = DateComponents(calendar: calendar, year: y, month: m, day: d)
        guard (1000...3999).contains(y), // `distantFuture` is the year 4001
              wanted.isValidDate, let start = wanted.date,
              let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        return start..<end
    }

    /// `30d`, `2w`, `6m`, `1y` or a bare number of days, up to 100,000 of
    /// the unit (more would overflow).
    static func days(_ value: String) -> Int? {
        let v = value.lowercased()
        let units: [Character: Int] = ["d": 1, "w": 7, "m": 30, "y": 365]
        let unit = v.last.flatMap { units[$0] }
        return Int(unit == nil ? Substring(v) : v.dropLast())
            .flatMap { (1...100_000).contains($0) ? $0 * (unit ?? 1) : nil }
    }

    /// `>50`, `>=50`, `<50`, `<=50`, `=50` or `50`, with or without a `%`.
    static func number(_ value: String) -> (Comparison, Int)? {
        let sign = Comparison.allCases.first { value.hasPrefix($0.rawValue) }
        var digits = value.dropFirst(sign?.rawValue.count ?? 0)
        if digits.last == "%" { digits = digits.dropLast() }
        return Int(digits).flatMap { $0 >= 0 ? (sign ?? .equal, $0) : nil }
    }

    // MARK: Parser

    struct Parser {
        let tokens: [Token]
        var index = 0

        init(tokens: [Token]) { self.tokens = tokens }

        mutating func parse() -> Node? {
            var nodes: [Node] = []
            while index < tokens.count {
                if let node = orExpression() { nodes.append(node) }
                // A stray `)` at the top level is skipped.
                if index < tokens.count, tokens[index] == .close { index += 1 }
            }
            return Self.combine(nodes, and: true)
        }

        private var current: Token? { index < tokens.count ? tokens[index] : nil }

        private mutating func orExpression() -> Node? {
            var branches: [Node] = []
            while let token = current, token != .close {
                if token == .or || token == .and { index += 1; continue } // stray operator
                if let branch = andExpression() { branches.append(branch) }
                if current == .or { index += 1 } else { break }
            }
            return Self.combine(branches, and: false)
        }

        private mutating func andExpression() -> Node? {
            var parts: [Node] = []
            while let token = current, token != .or, token != .close {
                if token == .and { index += 1; continue }
                if let part = unary() { parts.append(part) }
            }
            return Self.combine(parts, and: true)
        }

        private mutating func unary() -> Node? {
            guard let token = current else { return nil }
            if token == .not {
                index += 1
                guard let next = current, next != .or, next != .close, next != .and else { return nil }
                return unary().map(Node.not)
            }
            return primary()
        }

        private mutating func primary() -> Node? {
            guard let token = current else { return nil }
            index += 1
            switch token {
            case .open:
                let inner = orExpression()
                if current == .close { index += 1 } // an unclosed group ends with the text
                return inner
            case .word(let w): return .term(w, quoted: false)
            case .quoted(let q): return .term(q, quoted: true)
            case .field(let name, let value, let quoted):
                if let node = SearchQuery.leaf(field: name, value: value, quoted: quoted) { return node }
                return .term("\(name):\(value)", quoted: false)
            case .and, .or, .not, .close: return nil
            }
        }

        private static func combine(_ nodes: [Node], and: Bool) -> Node? {
            switch nodes.count {
            case 0: return nil
            case 1: return nodes[0]
            default: return and ? .and(nodes) : .or(nodes)
            }
        }
    }
}

extension SeriesSummary {
    /// The names a `field:` person filter looks in: the role's own list
    /// when the listing says who did what, else everyone credited.
    func people(_ field: SearchQuery.Field) -> [String]? {
        guard artists != nil, field != .author else { return authors }
        return field == .writer ? writers : artists
    }
}
