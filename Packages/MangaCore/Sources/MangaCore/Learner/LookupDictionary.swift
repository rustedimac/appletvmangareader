import Foundation
import SQLite3

// The Look Up dictionary: one SQLite file built by tools/learner-dict from
// JMdict, KANJIDIC2, Kanjium pitch accents and JLPT word lists (all CC BY-SA
// 4.0, docs/LOOKUP.md). It is downloaded by the app, never bundled.

public enum LookupDictionaryError: Error, Equatable {
    case sqlite(String)
    /// The file was built for another version of the app.
    case wrongSchema(found: String?)
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// A thin SQLite wrapper, enough for the dictionary.
final class SQLiteDatabase {
    private(set) var handle: OpaquePointer?

    init(path: String, readOnly: Bool) throws {
        let flags = readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        guard sqlite3_open_v2(path, &handle, flags | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            let message = String(cString: sqlite3_errmsg(handle))
            sqlite3_close(handle)
            throw LookupDictionaryError.sqlite(message)
        }
        // The file is downloaded: functions named in its schema (views,
        // triggers) never run with the app's rights.
        try? exec("PRAGMA trusted_schema=OFF")
    }

    deinit { sqlite3_close(handle) }

    func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(handle, sql, nil, nil, &err) == SQLITE_OK else {
            let message = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            throw LookupDictionaryError.sqlite(message)
        }
    }

    func prepare(_ sql: String) throws -> SQLiteStatement { try SQLiteStatement(db: self, sql: sql) }
}

final class SQLiteStatement {
    private var stmt: OpaquePointer?

    init(db: SQLiteDatabase, sql: String) throws {
        guard sqlite3_prepare_v2(db.handle, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw LookupDictionaryError.sqlite(String(cString: sqlite3_errmsg(db.handle)))
        }
    }

    deinit { sqlite3_finalize(stmt) }

    func bind(_ index: Int32, _ value: String) { sqlite3_bind_text(stmt, index, value, -1, sqliteTransient) }
    func bind(_ index: Int32, _ value: Int) { sqlite3_bind_int64(stmt, index, Int64(value)) }
    func step() -> Bool { sqlite3_step(stmt) == SQLITE_ROW }
    func reset() { sqlite3_reset(stmt); sqlite3_clear_bindings(stmt) }
    func text(_ column: Int32) -> String { sqlite3_column_text(stmt, column).map { String(cString: $0) } ?? "" }
    func int(_ column: Int32) -> Int { Int(sqlite3_column_int64(stmt, column)) }
}

// MARK: - Model

/// One written form or reading of an entry. The JSON keys are short because
/// 200,000 entries are stored as JSON rows.
public struct LookupForm: Codable, Sendable, Equatable {
    public var text: String
    public var common: Bool
    /// JMdict tags, e.g. sK (search-only kanji), rK (rare kanji).
    public var tags: [String]?
    /// Readings only: the kanji forms this reading belongs to (nil = all).
    public var appliesTo: [String]?

    public init(text: String, common: Bool = false, tags: [String]? = nil, appliesTo: [String]? = nil) {
        self.text = text; self.common = common; self.tags = tags; self.appliesTo = appliesTo
    }

    enum CodingKeys: String, CodingKey { case text = "t", common = "c", tags = "g", appliesTo = "a" }
}

public struct LookupSense: Codable, Sendable, Equatable {
    public var partsOfSpeech: [String]
    public var glosses: [String]
    /// uk (usually kana), col, sl, arch, …
    public var misc: [String]?
    public var fields: [String]?
    public var info: [String]?
    /// A dictionary's own explanation of the meaning (KRDict's, in the
    /// meaning's language), shown under it.
    public var explanations: [String]?
    /// The Korean word a meaning came through ("via Korean"), for languages
    /// JMdict lacks.
    public var via: String?

    public init(partsOfSpeech: [String], glosses: [String], misc: [String]? = nil,
                fields: [String]? = nil, info: [String]? = nil, explanations: [String]? = nil, via: String? = nil) {
        self.partsOfSpeech = partsOfSpeech; self.glosses = glosses
        self.misc = misc; self.fields = fields; self.info = info
        self.explanations = explanations; self.via = via
    }

    enum CodingKeys: String, CodingKey {
        case partsOfSpeech = "p", glosses = "g", misc = "m", fields = "f", info = "i", explanations = "e", via = "v"
    }
}

public struct LookupEntry: Codable, Sendable, Equatable, Identifiable {
    /// The JMdict sequence number.
    public var id: Int
    public var kanji: [LookupForm]
    public var readings: [LookupForm]
    public var senses: [LookupSense]

    public init(id: Int, kanji: [LookupForm], readings: [LookupForm], senses: [LookupSense]) {
        self.id = id; self.kanji = kanji; self.readings = readings; self.senses = senses
    }

    enum CodingKeys: String, CodingKey { case id, kanji = "k", readings = "r", senses = "s" }

    public var isCommon: Bool { kanji.contains { $0.common } || readings.contains { $0.common } }
    public var allPartsOfSpeech: Set<String> { Set(senses.flatMap(\.partsOfSpeech)) }
    public var usuallyKana: Bool { senses.first?.misc?.contains("uk") ?? false }

    /// The reading to show for one written form.
    public func reading(for form: String) -> String {
        if readings.contains(where: { $0.text == form }) { return form }
        return readings.first(where: { $0.appliesTo == nil || $0.appliesTo!.contains(form) })?.text
            ?? readings.first?.text ?? form
    }

    /// The form a dictionary prints first.
    public var headword: String {
        kanji.first(where: { !($0.tags ?? []).contains("sK") })?.text ?? readings.first?.text ?? ""
    }
}

public struct KanjiInfo: Codable, Sendable, Equatable {
    public var literal: String
    public var meanings: [String]
    public var on: [String]
    public var kun: [String]
    /// Japanese school grade (1–6, 8 = secondary school).
    public var grade: Int?
    public var strokes: Int?
    /// KANJIDIC2's meanings in other languages, by ISO 639-1 code ("fr",
    /// "es", "pt"): only for some kanji, mostly the ones taught in school.
    public var otherMeanings: [String: [String]]?

    public init(literal: String, meanings: [String], on: [String], kun: [String], grade: Int? = nil, strokes: Int? = nil,
                otherMeanings: [String: [String]]? = nil) {
        self.literal = literal; self.meanings = meanings; self.on = on; self.kun = kun
        self.grade = grade; self.strokes = strokes; self.otherMeanings = otherMeanings
    }

    enum CodingKeys: String, CodingKey { case literal, meanings, on, kun, grade, strokes, otherMeanings = "m" }

    /// Whether KANJIDIC2 has this kanji's meanings in `language` ("fr-CA" counts as "fr").
    public func hasMeanings(in language: String) -> Bool {
        let code = LookupLanguage.normalized(language)
        return code == "en" || !(otherMeanings?[code] ?? []).isEmpty
    }

    /// The meanings in `language` when KANJIDIC2 has them, else English.
    public func meanings(in language: String) -> [String] {
        let own = otherMeanings?[LookupLanguage.normalized(language)] ?? []
        return own.isEmpty ? meanings : own
    }
}

// MARK: - Schema

public enum LookupDictionarySchema {
    /// Bumped when the tables or the JSON rows change shape. The builder in
    /// tools/learner-dict writes the same number (`SCHEMA` there).
    public static let version = "1"

    static let create = """
    CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
    CREATE TABLE entry(id INTEGER PRIMARY KEY, common INTEGER NOT NULL, json TEXT NOT NULL);
    CREATE TABLE form(text TEXT NOT NULL, entry INTEGER NOT NULL, kana INTEGER NOT NULL,
                      common INTEGER NOT NULL, tags TEXT NOT NULL,
                      PRIMARY KEY(text, entry, kana)) WITHOUT ROWID;
    CREATE TABLE kanji(literal TEXT PRIMARY KEY, json TEXT NOT NULL) WITHOUT ROWID;
    CREATE TABLE pitch(text TEXT NOT NULL, reading TEXT NOT NULL, accents TEXT NOT NULL,
                       PRIMARY KEY(text, reading)) WITHOUT ROWID;
    CREATE TABLE jlpt(entry INTEGER PRIMARY KEY, level INTEGER NOT NULL);
    """
}

// MARK: - Reader

/// Read access to a dictionary file. Safe to use from any thread.
public final class LookupDictionary: @unchecked Sendable {
    public struct FormHit: Sendable, Equatable {
        public var entry: Int
        public var isKana: Bool
        public var common: Bool
        public var tags: [String]
    }

    private let lock = NSLock()
    private let db: SQLiteDatabase
    private let formStatement: SQLiteStatement
    private let entryStatement: SQLiteStatement
    private let kanjiStatement: SQLiteStatement
    private let pitchStatement: SQLiteStatement
    private let jlptStatement: SQLiteStatement
    private let metaStatement: SQLiteStatement
    private let decoder = JSONDecoder()
    private var entryCache: [Int: LookupEntry] = [:]

    public init(path: String) throws {
        db = try SQLiteDatabase(path: path, readOnly: true)
        metaStatement = try db.prepare("SELECT value FROM meta WHERE key = ?")
        metaStatement.bind(1, "schema")
        let found = metaStatement.step() ? metaStatement.text(0) : nil
        guard found == LookupDictionarySchema.version else { throw LookupDictionaryError.wrongSchema(found: found) }
        formStatement = try db.prepare("SELECT entry, kana, common, tags FROM form WHERE text = ?")
        entryStatement = try db.prepare("SELECT json FROM entry WHERE id = ?")
        kanjiStatement = try db.prepare("SELECT json FROM kanji WHERE literal = ?")
        pitchStatement = try db.prepare("SELECT accents FROM pitch WHERE text = ? AND reading = ?")
        jlptStatement = try db.prepare("SELECT level FROM jlpt WHERE entry = ?")
    }

    /// A value the builder stored: "schema", "built", "jmdict.version", "entries", …
    public func meta(_ key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        metaStatement.reset(); metaStatement.bind(1, key)
        return metaStatement.step() ? metaStatement.text(0) : nil
    }

    /// Entries with exactly this written form or reading.
    public func hits(_ text: String) -> [FormHit] {
        lock.lock(); defer { lock.unlock() }
        formStatement.reset(); formStatement.bind(1, text)
        var out: [FormHit] = []
        while formStatement.step() {
            let tags = formStatement.text(3)
            out.append(FormHit(entry: formStatement.int(0), isKana: formStatement.int(1) == 1,
                               common: formStatement.int(2) == 1,
                               tags: tags.isEmpty ? [] : tags.split(separator: " ").map(String.init)))
        }
        return out
    }

    public func entry(_ id: Int) -> LookupEntry? {
        lock.lock(); defer { lock.unlock() }
        if let cached = entryCache[id] { return cached }
        entryStatement.reset(); entryStatement.bind(1, id)
        guard entryStatement.step(),
              let entry = try? decoder.decode(LookupEntry.self, from: Data(entryStatement.text(0).utf8))
        else { return nil }
        if entryCache.count > 4000 { entryCache.removeAll(keepingCapacity: true) }
        entryCache[id] = entry
        return entry
    }

    public func kanji(_ character: Character) -> KanjiInfo? {
        lock.lock(); defer { lock.unlock() }
        kanjiStatement.reset(); kanjiStatement.bind(1, String(character))
        guard kanjiStatement.step() else { return nil }
        return try? decoder.decode(KanjiInfo.self, from: Data(kanjiStatement.text(0).utf8))
    }

    /// A common word written with a kanji, for the kanji's own page.
    public struct KanjiWord: Sendable, Equatable {
        public var text: String
        public var entry: Int
    }

    /// Common words written with a kanji, shortest first, one per entry
    /// (the kanji detail page's "words using it"). The form table has no
    /// index on characters, so this scans it: call it off the main thread.
    public func words(containing character: Character, limit: Int = 12) -> [KanjiWord] {
        lock.lock(); defer { lock.unlock() }
        let literal = String(character)
        let sql = "SELECT text, entry FROM form WHERE kana = 0 AND common = 1 AND text LIKE ? AND text != ? "
            + "ORDER BY length(text), text LIMIT ?"
        guard let statement = try? db.prepare(sql) else { return [] }
        statement.bind(1, "%\(literal)%")
        statement.bind(2, literal)
        statement.bind(3, limit * 2)
        var seen: Set<Int> = []
        var out: [KanjiWord] = []
        while out.count < limit, statement.step() {
            let word = KanjiWord(text: statement.text(0), entry: statement.int(1))
            if seen.insert(word.entry).inserted { out.append(word) }
        }
        return out
    }

    /// Downstep positions for a word and its reading (0 = flat), from Kanjium.
    public func pitch(_ text: String, reading: String) -> [Int] {
        lock.lock(); defer { lock.unlock() }
        pitchStatement.reset(); pitchStatement.bind(1, text); pitchStatement.bind(2, reading)
        guard pitchStatement.step() else { return [] }
        return pitchStatement.text(0).split(separator: ",").compactMap { Int($0) }
    }

    /// Unofficial JLPT level (5 = easiest) of an entry, when the lists have it.
    public func jlpt(_ entry: Int) -> Int? {
        lock.lock(); defer { lock.unlock() }
        jlptStatement.reset(); jlptStatement.bind(1, entry)
        return jlptStatement.step() ? jlptStatement.int(0) : nil
    }
}

// MARK: - Writer

/// Writes a dictionary file in the app's schema. The real database comes from
/// tools/learner-dict; this writer builds the small ones the tests and UI
/// tests use, so both sides are checked against one schema.
public final class LookupDictionaryWriter {
    private let db: SQLiteDatabase
    private let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]; return e
    }()

    public init(path: String) throws {
        try? FileManager.default.removeItem(atPath: path)
        db = try SQLiteDatabase(path: path, readOnly: false)
        try db.exec(LookupDictionarySchema.create + "BEGIN;")
        try setMeta("schema", LookupDictionarySchema.version)
    }

    public func setMeta(_ key: String, _ value: String) throws {
        let s = try db.prepare("INSERT OR REPLACE INTO meta VALUES (?,?)")
        s.bind(1, key); s.bind(2, value); _ = s.step()
    }

    public func add(_ entry: LookupEntry) throws {
        let insert = try db.prepare("INSERT OR REPLACE INTO entry VALUES (?,?,?)")
        insert.bind(1, entry.id); insert.bind(2, entry.isCommon ? 1 : 0)
        insert.bind(3, String(decoding: try encoder.encode(entry), as: UTF8.self))
        _ = insert.step()
        let form = try db.prepare("INSERT OR IGNORE INTO form VALUES (?,?,?,?,?)")
        for (kana, list) in [(0, entry.kanji), (1, entry.readings)] {
            for f in list {
                form.reset()
                form.bind(1, f.text); form.bind(2, entry.id); form.bind(3, kana)
                form.bind(4, f.common ? 1 : 0); form.bind(5, (f.tags ?? []).joined(separator: " "))
                _ = form.step()
            }
        }
    }

    public func add(_ kanji: KanjiInfo) throws {
        let s = try db.prepare("INSERT OR REPLACE INTO kanji VALUES (?,?)")
        s.bind(1, kanji.literal); s.bind(2, String(decoding: try encoder.encode(kanji), as: UTF8.self))
        _ = s.step()
    }

    public func addPitch(text: String, reading: String, accents: [Int]) throws {
        let s = try db.prepare("INSERT OR REPLACE INTO pitch VALUES (?,?,?)")
        s.bind(1, text); s.bind(2, reading); s.bind(3, accents.map(String.init).joined(separator: ","))
        _ = s.step()
    }

    public func addJLPT(entry: Int, level: Int) throws {
        let s = try db.prepare("INSERT OR REPLACE INTO jlpt VALUES (?,?)")
        s.bind(1, entry); s.bind(2, level); _ = s.step()
    }

    public func finish() throws { try db.exec("COMMIT;") }

    /// The small test dictionary as JSON (`Fixtures/LookupDictionary/fixture.json`).
    private struct Fixture: Decodable {
        var source: String
        var entries: [LookupEntry]
        var kanji: [KanjiInfo]
        /// [word, reading, "0,2"]
        var pitch: [[String]]
        /// [entry id, level]
        var jlpt: [[Int]]
    }

    /// Writes a dictionary file from the test fixture's JSON. Unit tests and,
    /// in Debug builds, UI tests use this; the real dictionary is downloaded.
    public static func write(fixtureJSON: Data, to path: String) throws {
        let fixture = try JSONDecoder().decode(Fixture.self, from: fixtureJSON)
        let writer = try LookupDictionaryWriter(path: path)
        try writer.setMeta("jmdict.version", fixture.source)
        try writer.setMeta("built", "fixture")
        try writer.setMeta("entries", String(fixture.entries.count))
        for entry in fixture.entries { try writer.add(entry) }
        for kanji in fixture.kanji { try writer.add(kanji) }
        for row in fixture.pitch where row.count >= 3 {
            try writer.addPitch(text: row[0], reading: row[1], accents: row[2].split(separator: ",").compactMap { Int($0) })
        }
        for row in fixture.jlpt where row.count >= 2 { try writer.addJLPT(entry: row[0], level: row[1]) }
        try writer.finish()
    }
}
