import Foundation

// The Korean dictionary, for reading Korean (docs/LOOKUP.md, "Korean
// dictionary"): built by tools/learner-dict (korean.py) from KRDict, the
// Basic Korean Dictionary (한국어기초사전, CC BY-SA 2.0 KR). Every file is a
// download; none is bundled with the app.
//
// - learner-ko.sqlite: every word with its part of speech, level, origin,
//   pronunciation and Korean definitions; `form` maps printed forms
//   (headword, KRDict's conjugated forms) to entries.
// - learner-ko-<code>.sqlite: one per language, each entry's senses in
//   that language, in sense order.

public enum KoreanDictionarySchema {
    /// `KO_SCHEMA` in tools/learner-dict/korean.py.
    public static let version = "ko1"

    static let create = """
    CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
    CREATE TABLE entry(id INTEGER PRIMARY KEY, json TEXT NOT NULL);
    CREATE TABLE form(text TEXT NOT NULL, entry INTEGER NOT NULL, PRIMARY KEY(text, entry)) WITHOUT ROWID;
    """
}

public enum KoreanGlossSchema {
    /// `KO_GLOSS_SCHEMA` in tools/learner-dict/korean.py.
    public static let version = "kg1"

    static let create = """
    CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
    CREATE TABLE gloss(entry INTEGER PRIMARY KEY, json TEXT NOT NULL);
    """
}

public enum KoreanDictionaryRelease {
    /// "learner-ko.json": the Korean dictionary's manifest.
    public static let manifestName = "learner-ko.json"
    /// "learner-ko-eng.json": one language's meanings.
    public static func manifestName(_ code: String) -> String { "learner-ko-\(code).json" }
    public static var manifestURL: URL { LookupDictionaryRelease.base.appendingPathComponent(manifestName) }
    public static func manifestURL(_ code: String) -> URL {
        LookupDictionaryRelease.base.appendingPathComponent(manifestName(code))
    }
    /// KRDict's meaning languages, by the codes the files use.
    public static let languages = ["eng", "jpn", "zho", "fre", "spa", "rus", "mon", "vie", "tha", "ind", "ara"]
}

/// KRDict's word levels.
public enum KoreanLevel: Int, Codable, Sendable {
    case beginner = 0, intermediate = 1, advanced = 2
}

public struct KoreanSense: Codable, Sendable, Equatable {
    /// KRDict's Korean definition.
    public var definition: String
    /// Up to two example phrases or sentences.
    public var examples: [String]?

    public init(definition: String, examples: [String]? = nil) {
        self.definition = definition; self.examples = examples
    }

    enum CodingKeys: String, CodingKey { case definition = "d", examples = "x" }
}

public struct KoreanEntry: Codable, Sendable, Equatable, Identifiable {
    /// KRDict's entry number.
    public var id: Int
    public var word: String
    /// KRDict's homonym number (먹다¹, 먹다²), 0 when it has none.
    public var homonym: Int
    /// KRDict's part of speech, in Korean (동사, 명사, 형용사, ...).
    public var partOfSpeech: String?
    public var level: KoreanLevel?
    /// Hanja (學校) or a loanword's source (computer).
    public var origin: String?
    /// How it sounds, in Hangul (학꾜).
    public var pronunciation: String?
    public var senses: [KoreanSense]

    public init(id: Int, word: String, homonym: Int = 0, partOfSpeech: String? = nil, level: KoreanLevel? = nil,
                origin: String? = nil, pronunciation: String? = nil, senses: [KoreanSense]) {
        self.id = id; self.word = word; self.homonym = homonym; self.partOfSpeech = partOfSpeech
        self.level = level; self.origin = origin; self.pronunciation = pronunciation; self.senses = senses
    }

    /// The row's JSON, without the id (that is the row's key).
    struct Row: Codable {
        var w: String
        var h: Int?
        var p: String?
        var l: KoreanLevel?
        var o: String?
        var r: String?
        var s: [KoreanSense]
    }

    init(id: Int, row: Row) {
        self.init(id: id, word: row.w, homonym: row.h ?? 0, partOfSpeech: row.p, level: row.l,
                  origin: row.o, pronunciation: row.r, senses: row.s)
    }

    var row: Row {
        Row(w: word, h: homonym == 0 ? nil : homonym, p: partOfSpeech, l: level, o: origin, r: pronunciation, s: senses)
    }
}

/// One sense's meaning in another language.
public struct KoreanGloss: Codable, Sendable, Equatable {
    public var glosses: [String]
    /// KRDict's definition, in that language.
    public var explanation: String?

    public init(glosses: [String], explanation: String? = nil) {
        self.glosses = glosses; self.explanation = explanation
    }

    enum CodingKeys: String, CodingKey { case glosses = "g", explanation = "d" }
}

public final class KoreanDictionary: @unchecked Sendable {
    private let lock = NSLock()
    private let db: SQLiteDatabase
    private let byForm: SQLiteStatement
    private let byID: SQLiteStatement
    private let decoder = JSONDecoder()

    public init(path: String) throws {
        db = try SQLiteDatabase(path: path, readOnly: true)
        let meta = try db.prepare("SELECT value FROM meta WHERE key = 'schema'")
        let found = meta.step() ? meta.text(0) : nil
        guard found == KoreanDictionarySchema.version else { throw LookupDictionaryError.wrongSchema(found: found) }
        byForm = try db.prepare("SELECT entry.id, entry.json FROM form JOIN entry ON entry.id = form.entry WHERE form.text = ? ORDER BY entry.id")
        byID = try db.prepare("SELECT json FROM entry WHERE id = ?")
    }

    /// The entries `text` is a form of, exactly as written.
    public func entries(form text: String) -> [KoreanEntry] {
        lock.lock(); defer { lock.unlock() }
        byForm.reset(); byForm.bind(1, text)
        var out: [KoreanEntry] = []
        while byForm.step() {
            if let row = try? decoder.decode(KoreanEntry.Row.self, from: Data(byForm.text(1).utf8)) {
                out.append(KoreanEntry(id: byForm.int(0), row: row))
            }
        }
        return out
    }

    public func entry(_ id: Int) -> KoreanEntry? {
        lock.lock(); defer { lock.unlock() }
        byID.reset(); byID.bind(1, id)
        guard byID.step(), let row = try? decoder.decode(KoreanEntry.Row.self, from: Data(byID.text(0).utf8)) else { return nil }
        return KoreanEntry(id: id, row: row)
    }
}

/// One language's meanings for the Korean dictionary.
public final class KoreanGlossDictionary: @unchecked Sendable {
    /// The language code ("eng").
    public let language: String
    private let lock = NSLock()
    private let db: SQLiteDatabase
    private let statement: SQLiteStatement
    private let decoder = JSONDecoder()

    public init(path: String) throws {
        db = try SQLiteDatabase(path: path, readOnly: true)
        let meta = try db.prepare("SELECT value FROM meta WHERE key = ?")
        meta.bind(1, "schema")
        let found = meta.step() ? meta.text(0) : nil
        guard found == KoreanGlossSchema.version else { throw LookupDictionaryError.wrongSchema(found: found) }
        meta.reset(); meta.bind(1, "lang")
        language = meta.step() ? meta.text(0) : ""
        statement = try db.prepare("SELECT json FROM gloss WHERE entry = ?")
    }

    /// The entry's senses in this language, in the entry's sense order; nil
    /// where KRDict has no meaning for that sense.
    public func senses(_ entry: Int) -> [KoreanGloss?]? {
        lock.lock(); defer { lock.unlock() }
        statement.reset(); statement.bind(1, entry)
        guard statement.step() else { return nil }
        return try? decoder.decode([KoreanGloss?].self, from: Data(statement.text(0).utf8))
    }
}

/// A word found on a Korean page.
public struct KoreanMatch: Sendable, Equatable {
    /// The text as printed that was matched (학교에서는).
    public var surface: String
    /// What it was looked up as (학교).
    public var lemma: String
    /// Endings taken off, from the dictionary form outwards.
    public var steps: [String]
    public var entry: KoreanEntry
    /// The whole printed word when the match is only its start (학교 of
    /// 학교생활, a compound written as one word); nil for a whole word.
    public var partOf: String? = nil
}

/// Hangul in text.
public enum KoreanText {
    /// A Hangul syllable or jamo.
    public static func isHangul(_ c: Character) -> Bool {
        guard let v = c.unicodeScalars.first?.value else { return false }
        return (0xAC00...0xD7A3).contains(v) || (0x1100...0x11FF).contains(v) || (0x3130...0x318F).contains(v)
    }

    public static func hasHangul(_ text: String) -> Bool { text.contains(where: isHangul) }
}

/// Finds Korean words: the printed word, its dictionary forms
/// (KoreanDeinflector), and, failing those, shorter starts of it (a
/// compound written as one word).
public struct KoreanWordFinder: Sendable {
    public let dictionary: KoreanDictionary
    public init(dictionary: KoreanDictionary) { self.dictionary = dictionary }

    /// The shortest start of a longer word that is looked up on its own: a
    /// single syllable is too often a stray piece of a name.
    static let shortestPart = 2

    /// Matches for the word at the start of `text`, best first (`rank`).
    /// A word the dictionary doesn't know whole is tried shorter, down to
    /// two syllables; those matches carry `partOf`.
    public func lookup(_ text: String) -> [KoreanMatch] {
        let word = String(text.prefix { Hangul.split($0) != nil })
        guard !word.isEmpty else { return [] }
        let whole = matches(word)
        if !whole.isEmpty { return whole }
        var length = word.count - 1
        while length >= Self.shortestPart {
            let found = matches(String(word.prefix(length)))
            if !found.isEmpty { return found.map { var m = $0; m.partOf = word; return m } }
            length -= 1
        }
        return []
    }

    /// A Korean bubble's words: each run of Hangul looked up (`lookup`); a
    /// run known only by its start is split there and the rest looked up
    /// again. Offsets are characters in `text`.
    public func segment(_ text: String) -> [(range: Range<Int>, matches: [KoreanMatch])] {
        let chars = Array(text)
        var out: [(range: Range<Int>, matches: [KoreanMatch])] = []
        var i = 0
        while i < chars.count {
            guard Hangul.split(chars[i]) != nil else { i += 1; continue }
            var end = i
            while end < chars.count, Hangul.split(chars[end]) != nil { end += 1 }
            var start = i
            while start < end {
                let rest = String(chars[start..<end])
                let found = lookup(rest)
                let length = found.first.map { $0.surface.count } ?? (end - start)
                let matches = found.map { m -> KoreanMatch in
                    var m = m
                    // A split run: the piece is its own word on the page.
                    if start != i || length != end - i { m.partOf = String(chars[i..<end]) }
                    return m
                }
                out.append((start..<(start + length), matches))
                start += length
            }
            i = end
        }
        return out
    }

    private func matches(_ surface: String) -> [KoreanMatch] {
        var out: [(match: KoreanMatch, rank: Rank)] = []
        var seen = Set<Int>()
        for (index, candidate) in KoreanDeinflector.candidates(surface).enumerated() {
            for entry in dictionary.entries(form: candidate.text) where seen.insert(entry.id).inserted {
                out.append((KoreanMatch(surface: surface, lemma: candidate.text, steps: candidate.steps, entry: entry),
                            Self.rank(entry, candidate, index: index, order: out.count)))
            }
        }
        return out.sorted { $0.rank < $1.rank }.map(\.match)
    }

    /// How a match ranks, smallest first.
    struct Rank: Comparable {
        /// Cross-references (나-: "see 낫다") and affixes (-가) go last.
        var minor: Int
        /// Endings taken off; a conjugated form KRDict lists (가는 for
        /// 가다) counts as one, like the ending the rules would take off.
        var steps: Int
        /// KRDict's level, easiest first; no level after advanced.
        var level: Int
        /// At an even level, a pronoun first: 나는 is far more often 나 +
        /// 는 ("I") than 나다 + 는.
        var pronoun: Int
        var candidate: Int
        var order: Int

        static func < (a: Rank, b: Rank) -> Bool {
            (a.minor, a.steps, a.level, a.pronoun, a.candidate, a.order)
                < (b.minor, b.steps, b.level, b.pronoun, b.candidate, b.order)
        }
    }

    static func rank(_ entry: KoreanEntry, _ candidate: KoreanDeinflection, index: Int, order: Int) -> Rank {
        let minor = entry.word.hasPrefix("-") || entry.word.hasSuffix("-") || entry.partOfSpeech == "품사 없음"
        let listedForm = entry.word != candidate.text
        return Rank(minor: minor ? 1 : 0, steps: candidate.steps.count + (listedForm ? 1 : 0),
                    level: entry.level?.rawValue ?? 3, pronoun: entry.partOfSpeech == "대명사" ? 0 : 1,
                    candidate: index, order: order)
    }
}

/// Writes Korean dictionary files in the app's schema: the tests' small
/// ones; the real ones come from tools/learner-dict/korean.py.
public final class KoreanDictionaryWriter {
    private let db: SQLiteDatabase
    private let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]; return e
    }()

    public init(path: String) throws {
        try? FileManager.default.removeItem(atPath: path)
        db = try SQLiteDatabase(path: path, readOnly: false)
        try db.exec(KoreanDictionarySchema.create + "BEGIN;")
        let s = try db.prepare("INSERT INTO meta VALUES ('schema', ?)")
        s.bind(1, KoreanDictionarySchema.version); _ = s.step()
    }

    /// Adds the entry; its word is always one of its forms.
    public func add(_ entry: KoreanEntry, forms: [String] = []) throws {
        let s = try db.prepare("INSERT OR REPLACE INTO entry VALUES (?,?)")
        s.bind(1, entry.id); s.bind(2, String(decoding: try encoder.encode(entry.row), as: UTF8.self))
        _ = s.step()
        for form in [entry.word] + forms {
            let f = try db.prepare("INSERT OR IGNORE INTO form VALUES (?,?)")
            f.bind(1, form); f.bind(2, entry.id); _ = f.step()
        }
    }

    public func finish() throws { try db.exec("COMMIT;") }
}

public final class KoreanGlossWriter {
    private let db: SQLiteDatabase
    private let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]; return e
    }()

    public init(path: String, language: String) throws {
        try? FileManager.default.removeItem(atPath: path)
        db = try SQLiteDatabase(path: path, readOnly: false)
        try db.exec(KoreanGlossSchema.create + "BEGIN;")
        for (key, value) in [("schema", KoreanGlossSchema.version), ("lang", language)] {
            let s = try db.prepare("INSERT OR REPLACE INTO meta VALUES (?,?)")
            s.bind(1, key); s.bind(2, value); _ = s.step()
        }
    }

    public func add(entry: Int, senses: [KoreanGloss?]) throws {
        let s = try db.prepare("INSERT OR REPLACE INTO gloss VALUES (?,?)")
        s.bind(1, entry); s.bind(2, String(decoding: try encoder.encode(senses), as: UTF8.self))
        _ = s.step()
    }

    public func finish() throws { try db.exec("COMMIT;") }
}
