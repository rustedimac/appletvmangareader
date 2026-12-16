import Foundation

// Meanings in other languages (docs/LOOKUP.md, "Target language"). JMdict
// carries meanings in Dutch, French, German, Hungarian, Russian, Slovenian,
// Spanish and Swedish next to English, for fewer words; Korean comes from
// the Basic Korean Dictionary (KRDict) read the other way round: one sense
// per Korean word, KRDict's Korean explanations under it; Vietnamese, Thai,
// Indonesian, Mongolian and Arabic come through those Korean words (`via`). Each language is a
// small optional download of its own (`learner-gloss-<code>.sqlite.gz`,
// built by tools/learner-dict/build.py --gloss-langs), so nobody downloads
// languages they don't read.

public enum LookupGlossSchema {
    /// Bumped when the table or its rows change shape (`GLOSS_SCHEMA` in tools/learner-dict/build.py).
    public static let version = "g1"

    static let create = """
    CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
    CREATE TABLE gloss(entry INTEGER PRIMARY KEY, json TEXT NOT NULL);
    """
}

public enum LookupGlossRelease {
    /// "learner-gloss-ger.json": a language's manifest in the dictionary's release.
    public static func manifestName(_ code: String) -> String { "learner-gloss-\(code).json" }

    public static func manifestURL(_ code: String) -> URL {
        LookupDictionaryRelease.base.appendingPathComponent(manifestName(code))
    }
}

/// One language's meanings: for each JMdict entry, its senses in that language.
public final class LookupGlossDictionary: @unchecked Sendable {
    /// JMdict code ("ger").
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
        guard found == LookupGlossSchema.version else { throw LookupDictionaryError.wrongSchema(found: found) }
        meta.reset(); meta.bind(1, "lang")
        language = meta.step() ? meta.text(0) : ""
        statement = try db.prepare("SELECT json FROM gloss WHERE entry = ?")
    }

    /// The entry's senses in this language (parts of speech may be empty:
    /// JMdict often gives them only with the English senses).
    public func senses(_ entry: Int) -> [LookupSense]? {
        lock.lock(); defer { lock.unlock() }
        statement.reset(); statement.bind(1, entry)
        guard statement.step() else { return nil }
        return try? decoder.decode([LookupSense].self, from: Data(statement.text(0).utf8))
    }
}

/// Writes a meanings file in the app's schema: the tests' small ones; the
/// real ones come from tools/learner-dict/build.py.
public final class LookupGlossWriter {
    private let db: SQLiteDatabase
    private let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]; return e
    }()

    public init(path: String, language: String) throws {
        try? FileManager.default.removeItem(atPath: path)
        db = try SQLiteDatabase(path: path, readOnly: false)
        try db.exec(LookupGlossSchema.create + "BEGIN;")
        for (key, value) in [("schema", LookupGlossSchema.version), ("lang", language)] {
            let s = try db.prepare("INSERT OR REPLACE INTO meta VALUES (?,?)")
            s.bind(1, key); s.bind(2, value); _ = s.step()
        }
    }

    public func add(entry: Int, senses: [LookupSense]) throws {
        let s = try db.prepare("INSERT OR REPLACE INTO gloss VALUES (?,?)")
        s.bind(1, entry); s.bind(2, String(decoding: try encoder.encode(senses), as: UTF8.self))
        _ = s.step()
    }

    public func finish() throws { try db.exec("COMMIT;") }
}
