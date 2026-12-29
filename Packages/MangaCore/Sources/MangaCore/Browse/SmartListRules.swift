import Foundation

/// What a smart list can ask about a series: the details the app keeps for
/// each favorite once its series page has loaded. Everything is optional or
/// may be empty, because servers differ in what they know.
public struct SeriesFacts: Codable, Hashable, Sendable {
    public var authors: [String]
    public var genres: [String]
    public var tags: [String]
    /// The language as the server names it ("English", "ja").
    public var language: String?
    /// Publication status as the server words it ("Ongoing").
    public var status: String?
    /// The server's rating on a 0 to 5 scale.
    public var rating: Double?
    /// The age rating as the server words it ("Teen").
    public var ageRating: String?
    /// How many chapters the series page lists. Kavita's listings leave
    /// the count out, so a favorite keeps it here.
    public var chapterCount: Int?

    public init(authors: [String] = [], genres: [String] = [], tags: [String] = [], language: String? = nil,
                status: String? = nil, rating: Double? = nil, ageRating: String? = nil, chapterCount: Int? = nil) {
        self.authors = authors
        self.genres = genres
        self.tags = tags
        self.language = language
        self.status = status
        self.rating = rating
        self.ageRating = ageRating
        self.chapterCount = chapterCount
    }

    private enum CodingKeys: String, CodingKey { case authors, genres, tags, language, status, rating, ageRating, chapterCount }

    /// A language's name for a server's code: "en" and "en-US" are both
    /// "English", "pt-BR" is "Portuguese". Text that isn't a code a
    /// language is known for ("English", "Klingonese") is kept as written;
    /// nil for nothing.
    public static func languageName(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let code = text.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map { $0.lowercased() } ?? ""
        guard (2...3).contains(code.count), code.allSatisfy({ $0.isASCII && $0.isLetter }),
              let name = Locale(identifier: "en_US").localizedString(forLanguageCode: code),
              name.lowercased() != code else { return text }
        return name
    }

    /// Every field may be missing (saved by an older build, or the server
    /// doesn't say).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        authors = (try? c.decodeIfPresent([String].self, forKey: .authors)) ?? []
        genres = (try? c.decodeIfPresent([String].self, forKey: .genres)) ?? []
        tags = (try? c.decodeIfPresent([String].self, forKey: .tags)) ?? []
        language = try? c.decodeIfPresent(String.self, forKey: .language)
        status = try? c.decodeIfPresent(String.self, forKey: .status)
        rating = try? c.decodeIfPresent(Double.self, forKey: .rating)
        ageRating = try? c.decodeIfPresent(String.self, forKey: .ageRating)
        chapterCount = try? c.decodeIfPresent(Int.self, forKey: .chapterCount)
    }
}

/// What a rule can ask about a series beyond `SeriesFacts`: how much is
/// read, its size, format, server and dates. Nil where nothing is known.
public struct SmartListContext: Sendable {
    /// Percent read, as the poster measures it, in whole percents: 0 is
    /// not started and 100 is all read, so a first page counts as 1.
    public var progress: Double?
    public var chapters: Int?
    public var format: ContentFormat?
    public var server: String?
    /// Added to the server, and its newest chapter.
    public var added: Date?
    public var updated: Date?
    /// By this profile, in the app.
    public var lastRead: Date?
    public var now = Date()

    public init() {}

    public init(_ series: SeriesSummary, count: SeriesCount? = nil, server: String?, lastRead: Date?) {
        progress = SearchQuery.NumberField.progress.value(series, count)
            .map { $0 <= 0 ? 0 : $0 >= 100 ? 100 : min(99, max(1, $0.rounded())) }
        chapters = SearchQuery.NumberField.chapters.value(series, count).map { Int($0) }
        // No format means page images, but a listing of books that doesn't
        // say (Komga) could hold any.
        format = series.format ?? (series.countUnit == .book ? nil : .images)
        self.server = server
        added = series.serverAddedAt
        updated = series.latestChapterAt
        self.lastRead = lastRead
    }
}

/// The attribute a smart list rule looks at. A string underneath, so a rule
/// saved by a newer build (a field this build doesn't know) is kept as it
/// is instead of being dropped; such a rule matches nothing here.
public struct SmartListField: RawRepresentable, Codable, Hashable, Sendable, Identifiable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(from decoder: Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }

    public var id: String { rawValue }

    public static let author = SmartListField(rawValue: "author")
    public static let genre = SmartListField(rawValue: "genre")
    public static let tag = SmartListField(rawValue: "tag")
    public static let language = SmartListField(rawValue: "language")
    public static let status = SmartListField(rawValue: "status")
    public static let ageRating = SmartListField(rawValue: "ageRating")
    public static let rating = SmartListField(rawValue: "rating")
    public static let unread = SmartListField(rawValue: "unread")
    /// These match Search's operators of the same names.
    public static let progress = SmartListField(rawValue: "progress")
    public static let chapters = SmartListField(rawValue: "chapters")
    public static let lastRead = SmartListField(rawValue: "lastRead")
    public static let dateAdded = SmartListField(rawValue: "dateAdded")
    public static let lastUpdated = SmartListField(rawValue: "lastUpdated")
    public static let format = SmartListField(rawValue: "format")
    public static let server = SmartListField(rawValue: "server")

    /// The fields this build offers, in the order the rule editor lists them.
    public static let known: [SmartListField] = [.author, .genre, .tag, .language, .status, .ageRating, .rating, .unread,
                                                 .progress, .chapters, .lastRead, .lastUpdated, .dateAdded, .format, .server]

    public var isKnown: Bool { Self.known.contains(self) }

    /// The fields servers can answer for their whole library (Only
    /// Favorites off). Ratings come only from a favorite's saved details.
    public static let library = known.filter { $0 != .ageRating && $0 != .rating }

    /// Names with a small set: the value picker lists them without a
    /// search field.
    public var isPickList: Bool { [.status, .ageRating, .format, .server].contains(self) }

    /// Compares how long ago something was; the rule's number is days.
    public var isDate: Bool { [.lastRead, .dateAdded, .lastUpdated].contains(self) }

    /// The numbers the rule editor offers for a number field: ratings in
    /// halves up to 5, spreads of chapter counts, percents and days.
    public var numberChoices: [Double] {
        switch self {
        case .rating: return stride(from: 0.5, through: 5, by: 0.5).map { $0 }
        case .unread: return [1, 2, 3, 5, 10, 20, 50, 100]
        case .chapters: return [1, 5, 10, 20, 50, 100, 200, 500]
        case .progress: return [0, 1, 10, 25, 50, 75, 90, 99, 100]
        case _ where isDate: return [1, 7, 14, 30, 60, 90, 180, 365, 730]
        default: return []
        }
    }

    /// What a new rule starts at.
    var defaultNumber: Double? { self == .progress ? 50 : isDate ? 30 : numberChoices.first }

    /// A number as the field shows it: "50%", "30 days", "4.5".
    public func label(_ n: Double) -> String {
        let text = OnDeckLabel.format(n)
        if self == .progress { return text + "%" }
        guard isDate else { return text }
        let years = n / 365
        let (count, unit) = years >= 1 && years == years.rounded() ? (OnDeckLabel.format(years), "year") : (text, "day")
        return count == "1" ? "1 \(unit)" : "\(count) \(unit)s"
    }

    /// These compare numbers; the rest pick from names.
    public var isNumeric: Bool { [.rating, .unread, .progress, .chapters].contains(self) || isDate }

    public var title: String {
        switch self {
        case .author: "Author"
        case .genre: "Genre"
        case .tag: "Tag"
        case .language: "Language"
        case .status: "Status"
        case .ageRating: "Age Rating"
        case .rating: "Rating"
        case .unread: "Unread Chapters"
        case .progress: "Progress"
        case .chapters: "Chapters"
        case .lastRead: "Last Read"
        case .dateAdded: "Date Added"
        case .lastUpdated: "Last Updated"
        case .format: "Format"
        case .server: "Server"
        default: rawValue
        }
    }

    /// What the value picker's search field searches: "Search Genres".
    public var searchPrompt: String {
        switch self {
        case .author: "Search Authors"
        case .genre: "Search Genres"
        case .tag: "Search Tags"
        case .language: "Search Languages"
        default: "Search"
        }
    }

    /// The numbers the rule editor offers, with `current` among them when
    /// it is a number saved elsewhere (4.2 stays pickable).
    public func numberChoices(keeping current: Double?) -> [Double] {
        guard let current, !numberChoices.contains(current) else { return numberChoices }
        return (numberChoices + [current]).sorted()
    }

    /// The comparisons a rule on this field may use, the default first.
    public var comparisons: [SmartListComparison] {
        isDate ? [.inLast, .notInLast] : isNumeric ? [.atLeast, .atMost] : [.isAny, .isNone]
    }
}

/// How a rule compares. A string underneath for the same reason as
/// `SmartListField`.
public struct SmartListComparison: RawRepresentable, Codable, Hashable, Sendable, Identifiable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(from decoder: Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }

    public var id: String { rawValue }

    /// The series has at least one of the rule's values.
    public static let isAny = SmartListComparison(rawValue: "is")
    /// The series has none of the rule's values.
    public static let isNone = SmartListComparison(rawValue: "isNot")
    public static let atLeast = SmartListComparison(rawValue: "atLeast")
    public static let atMost = SmartListComparison(rawValue: "atMost")
    /// Within the rule's number of days.
    public static let inLast = SmartListComparison(rawValue: "inLast")
    /// Longer ago, or never as far as the app knows.
    public static let notInLast = SmartListComparison(rawValue: "notInLast")

    public var title: String {
        switch self {
        case .isAny: "Is"
        case .isNone: "Is Not"
        case .atLeast: "At Least"
        case .atMost: "At Most"
        case .inLast: "In the Last"
        case .notInLast: "Not in the Last"
        default: rawValue
        }
    }
}

/// One line of a smart list: "Genre is Mystery or Thriller", "Rating at
/// least 4".
public struct SmartListRule: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var field: SmartListField
    public var comparison: SmartListComparison
    /// The names picked for a name field (any of them counts).
    public var values: [String]
    /// The number of a number field (days for a date).
    public var number: Double?

    /// A new number rule starts at one of the field's choices, so what its
    /// picker shows is what the rule says.
    public init(id: UUID = UUID(), field: SmartListField, comparison: SmartListComparison? = nil,
                values: [String] = [], number: Double? = nil) {
        self.id = id
        self.field = field
        self.comparison = comparison ?? field.comparisons[0]
        self.values = values
        self.number = number ?? field.defaultNumber
    }

    private enum CodingKeys: String, CodingKey { case id, field, comparison, values, number }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        field = try c.decode(SmartListField.self, forKey: .field)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        comparison = (try? c.decodeIfPresent(SmartListComparison.self, forKey: .comparison)) ?? field.comparisons[0]
        values = (try? c.decodeIfPresent([String].self, forKey: .values)) ?? []
        number = try? c.decodeIfPresent(Double.self, forKey: .number)
    }

    /// Whether the rule says anything yet. A rule still being filled in (no
    /// name picked, no number) is left out of matching, so a half-made list
    /// doesn't go empty while it is edited.
    public var isComplete: Bool {
        field.isNumeric ? number != nil : !values.isEmpty
    }

    /// Whether a series passes this rule. A series the server says nothing
    /// about never "is" anything and always "is not" it; a missing rating
    /// passes neither At Least nor At Most. A field or comparison from a
    /// newer build matches nothing.
    public func matches(_ facts: SeriesFacts, unread: Int?, context: SmartListContext = .init()) -> Bool {
        guard field.isKnown else { return false }
        if field.isDate {
            guard let number else { return false }
            let recent = Self.date(of: field, in: context).map { context.now.timeIntervalSince($0) <= number * 86_400 } ?? false
            switch comparison {
            case .inLast: return recent
            case .notInLast: return !recent
            default: return false
            }
        }
        if field.isNumeric {
            guard let number else { return false }
            let have: Double?
            switch field {
            case .rating: have = facts.rating
            case .progress: have = context.progress
            case .chapters: have = context.chapters.map(Double.init)
            default: have = unread.map(Double.init)
            }
            guard let have else { return false }
            switch comparison {
            case .atLeast: return have >= number
            case .atMost: return have <= number
            default: return false
            }
        }
        // Some servers have only genres, or keep one name among their tags:
        // both are looked at, as Search and whole-library lists do.
        let names = [.genre, .tag].contains(field) ? facts.genres + facts.tags : Self.names(of: field, in: facts, context: context)
        let have = Set(names.map(folded))
        let hit = values.contains { have.contains(folded($0)) }
        switch comparison {
        case .isAny: return hit
        case .isNone: return !hit
        default: return false
        }
    }

    /// Servers word a status their own way ("Ended", "On_Hiatus").
    private func folded(_ name: String) -> String {
        (field == .status ? PublicationStatus(named: name)?.rawValue : nil) ?? SmartListText.folded(name)
    }

    /// The names a series has for a name field.
    public static func names(of field: SmartListField, in facts: SeriesFacts, context: SmartListContext = .init()) -> [String] {
        switch field {
        case .author: facts.authors
        case .genre: facts.genres
        case .tag: facts.tags
        case .language: [facts.language].compactMap { $0 }
        case .status: [facts.status].compactMap { $0 }
        case .ageRating: [facts.ageRating].compactMap { $0 }
        case .format: [context.format?.browseTitle].compactMap { $0 }
        case .server: [context.server].compactMap { $0 }
        default: []
        }
    }

    static func date(of field: SmartListField, in context: SmartListContext) -> Date? {
        switch field {
        case .lastRead: context.lastRead
        case .dateAdded: context.added
        case .lastUpdated: context.updated
        default: nil
        }
    }

    /// The rule switched to another field: its comparison goes back to
    /// that field's first and what was picked is cleared, since names and
    /// numbers don't carry over.
    public func switching(to newField: SmartListField) -> SmartListRule {
        guard newField != field else { return self }
        return SmartListRule(id: id, field: newField)
    }

    /// The value part alone, for a rule's row: "Mystery or Thriller", "4",
    /// or "None" while nothing is picked.
    public var valueSummary: String {
        if field.isNumeric { return number.map(field.label) ?? "None" }
        return values.isEmpty ? "None" : values.joined(separator: " or ")
    }

    /// "Genre is Mystery or Thriller", for the list's summary line.
    public var summary: String {
        if field.isNumeric {
            return "\(field.title) \(comparison.title.lowercased()) \(number.map(field.label) ?? "…")"
        }
        let names = values.isEmpty ? "…" : values.joined(separator: " or ")
        return "\(field.title) \(comparison.title.lowercased()) \(names)"
    }
}

/// A smart list's rules: which series belong, of the profile's Favorites or
/// of its whole library.
public struct SmartListRules: Codable, Hashable, Sendable {
    public enum Match: String, Codable, Sendable, CaseIterable, Identifiable {
        case all, any
        public var id: String { rawValue }
        public var title: String { self == .all ? "All Rules" : "Any Rule" }
    }

    public var match: Match
    public var rules: [SmartListRule]
    /// At most this many series (after the list's sort). Nil for no limit.
    public var limit: Int?
    /// Off: the list looks through every series on the profile's servers
    /// (`SmartListLibrary`), always with a limit.
    public private(set) var onlyFavorites: Bool

    public init(match: Match = .all, rules: [SmartListRule] = [], limit: Int? = nil, onlyFavorites: Bool = true) {
        self.match = match
        self.rules = rules
        self.limit = limit
        self.onlyFavorites = onlyFavorites
        setOnlyFavorites(onlyFavorites)
    }

    /// Turning Only Favorites off starts a list without a limit at 100.
    public mutating func setOnlyFavorites(_ on: Bool) {
        onlyFavorites = on
        if !on && limit == nil { limit = 100 }
    }

    private enum CodingKeys: String, CodingKey { case match, rules, limit, onlyFavorites }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        match = (try? c.decodeIfPresent(Match.self, forKey: .match)) ?? .all
        // A rule that can't be read costs that rule, never the others.
        rules = c.tolerantArray(.rules)
        if let n = try? c.decodeIfPresent(Int.self, forKey: .limit), n > 0 { limit = n } else { limit = nil }
        onlyFavorites = c.tolerant(.onlyFavorites, default: true)
        setOnlyFavorites(onlyFavorites)
    }

    /// Whether a series belongs. With no complete rule the list holds
    /// nothing: an empty smart list is a list still being made, not every
    /// favorite.
    public func matches(_ facts: SeriesFacts, unread: Int?, context: SmartListContext = .init()) -> Bool {
        let complete = rules.filter(\.isComplete)
        guard !complete.isEmpty else { return false }
        switch match {
        case .all: return complete.allSatisfy { $0.matches(facts, unread: unread, context: context) }
        case .any: return complete.contains { $0.matches(facts, unread: unread, context: context) }
        }
    }

    /// Whether a complete rule looks at a detail only the series page
    /// gives. A field from a newer build isn't one: it matches nothing.
    public var needsDetails: Bool {
        rules.contains { $0.isComplete && [.genre, .tag, .language, .status, .ageRating, .rating].contains($0.field) }
    }

    /// The rules in one line for the list's page: "From Favorites where
    /// Genre is Mystery and Rating at least 4", with "up to 25 series" when
    /// limited. Rules still being filled in are left out, as in matching.
    public var summary: String {
        let parts = rules.filter(\.isComplete).map(\.summary)
        guard !parts.isEmpty else { return "No rules yet" }
        let source = onlyFavorites ? "From Favorites where " : "From your library where "
        let text = source + (parts.count == 1 || match == .all
            ? parts.joined(separator: " and ")
            : "any of: " + parts.joined(separator: "; "))
        return limit.map { text + ", up to \($0.formatted()) series" } ?? text
    }

    /// Series with at least one of `including` and none of `excluding`, by
    /// genre (Search's genre filter saved as a smart list). Either side may
    /// be empty; names are kept as given.
    public static func genres(including: [String], excluding: [String] = [], limit: Int? = nil) -> SmartListRules {
        var rules: [SmartListRule] = []
        if !including.isEmpty { rules.append(SmartListRule(field: .genre, comparison: .isAny, values: including)) }
        if !excluding.isEmpty { rules.append(SmartListRule(field: .genre, comparison: .isNone, values: excluding)) }
        return SmartListRules(match: .all, rules: rules, limit: limit)
    }

    /// The fields the rule editor offers.
    public var fields: [SmartListField] { onlyFavorites ? SmartListField.known : SmartListField.library }

    /// The limits the rule editor offers (nil is no limit, only for
    /// Favorites: a library can hold tens of thousands of series).
    public var limitChoices: [Int?] {
        (onlyFavorites ? [nil] : []) + [10, 25, 50, 100, 200, 500, 1000]
    }

    /// The limit applied to an already sorted list.
    public func limited<T>(_ sorted: [T]) -> [T] {
        guard let limit, limit > 0, sorted.count > limit else { return sorted }
        return Array(sorted.prefix(limit))
    }
}

/// Name matching for smart lists and their value picker: case and accents
/// don't count, nor do spaces at the ends.
public enum SmartListText {
    public static func folded(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

/// One name the value picker offers, with how many series have it.
public struct SmartListSuggestion: Hashable, Sendable, Identifiable {
    public var value: String
    public var count: Int
    public var id: String { value }

    public init(value: String, count: Int) {
        self.value = value
        self.count = count
    }
}

/// The value picker's autocomplete: every name the profile's series have
/// for a field, most used first, narrowed as the reader types.
public enum SmartListSuggestions {
    /// Every name for the field across the given series, most used first,
    /// then by name. Names that differ only in case or accents are one
    /// entry, shown in the spelling most series use.
    public static func values(for field: SmartListField, in facts: [SeriesFacts]) -> [SmartListSuggestion] {
        values(facts.map { SmartListRule.names(of: field, in: $0) })
    }

    /// The same, from each series' names.
    static func values(_ series: [[String]]) -> [SmartListSuggestion] {
        var counts: [String: Int] = [:]
        var spellings: [String: [String: Int]] = [:]
        for names in series {
            // A series counts once per name, however the server repeats it.
            var seen = Set<String>()
            for name in names {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = SmartListText.folded(trimmed)
                guard !key.isEmpty, seen.insert(key).inserted else { continue }
                counts[key, default: 0] += 1
                spellings[key, default: [:]][trimmed, default: 0] += 1
            }
        }
        return counts.map { key, count in
            let spelling = spellings[key]!.max { ($0.value, $1.key) < ($1.value, $0.key) }!.key
            return SmartListSuggestion(value: spelling, count: count)
        }
        .sorted(by: inOrder)
    }

    /// The suggestions that fit what was typed: names that start with it
    /// first, then names with a word that starts with it, then names that
    /// contain it; each group keeps the most-used-first order. An empty
    /// query keeps them all.
    public static func filtered(_ suggestions: [SmartListSuggestion], by query: String) -> [SmartListSuggestion] {
        let q = SmartListText.folded(query)
        guard !q.isEmpty else { return suggestions }
        var starts: [SmartListSuggestion] = [], words: [SmartListSuggestion] = [], inside: [SmartListSuggestion] = []
        for s in suggestions {
            let name = SmartListText.folded(s.value)
            if name.hasPrefix(q) {
                starts.append(s)
            } else if name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(q) }) {
                words.append(s)
            } else if name.contains(q) {
                inside.append(s)
            }
        }
        return starts + words + inside
    }

    private static func inOrder(_ a: SmartListSuggestion, _ b: SmartListSuggestion) -> Bool {
        if a.count != b.count { return a.count > b.count }
        let order = a.value.localizedCaseInsensitiveCompare(b.value)
        return order == .orderedSame ? a.value < b.value : order == .orderedAscending
    }
}
