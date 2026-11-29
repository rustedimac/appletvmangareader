import Foundation
import SQLite3

// Minimal SQLite wrapper and the dictionary schema used by the learner-mode spike.
// Written from scratch for this spike; no code from GPL/AGPL projects.

let SQLITE_TRANSIENT_ = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class SQLiteDB {
    public private(set) var handle: OpaquePointer?
    public init(path: String, readOnly: Bool = false) throws {
        let flags = readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK else { throw DictError.sqlite(String(cString: sqlite3_errmsg(handle))) }
    }
    deinit { sqlite3_close(handle) }
    public func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(handle, sql, nil, nil, &err) == SQLITE_OK else {
            let m = err.map { String(cString: $0) } ?? "?"; sqlite3_free(err); throw DictError.sqlite(m)
        }
    }
    public func prepare(_ sql: String) throws -> Statement { try Statement(db: self, sql: sql) }
}

public enum DictError: Error { case sqlite(String), format(String) }

public final class Statement {
    var stmt: OpaquePointer?
    init(db: SQLiteDB, sql: String) throws {
        guard sqlite3_prepare_v2(db.handle, sql, -1, &stmt, nil) == SQLITE_OK else { throw DictError.sqlite(String(cString: sqlite3_errmsg(db.handle))) }
    }
    deinit { sqlite3_finalize(stmt) }
    public func bind(_ i: Int32, _ s: String) { sqlite3_bind_text(stmt, i, s, -1, SQLITE_TRANSIENT_) }
    public func bind(_ i: Int32, _ v: Int) { sqlite3_bind_int64(stmt, i, Int64(v)) }
    public func step() -> Bool { sqlite3_step(stmt) == SQLITE_ROW }
    public func reset() { sqlite3_reset(stmt); sqlite3_clear_bindings(stmt) }
    public func text(_ i: Int32) -> String { sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" }
    public func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(stmt, i)) }
}

// MARK: - Model

public struct DictForm: Codable, Sendable {
    public var t: String          // text
    public var c: Bool            // common
    public var g: [String]?       // tags (e.g. sK = search-only kanji, rK = rare kanji)
    public var a: [String]?       // kana only: kanji forms this reading applies to (nil = all)
    public init(t: String, c: Bool, g: [String]?, a: [String]?) { self.t = t; self.c = c; self.g = g; self.a = a }
}

public struct DictSense: Codable, Sendable {
    public var p: [String]        // part of speech tags
    public var g: [String]        // English glosses
    public var m: [String]?       // misc (uk = usually kana, col, sl, ...)
    public var f: [String]?       // field
    public var i: [String]?       // info notes
    public init(p: [String], g: [String], m: [String]?, f: [String]?, i: [String]?) { self.p = p; self.g = g; self.m = m; self.f = f; self.i = i }
}

public struct DictEntry: Codable, Sendable {
    public var id: Int
    public var k: [DictForm]      // kanji forms
    public var r: [DictForm]      // readings
    public var s: [DictSense]
    public init(id: Int, k: [DictForm], r: [DictForm], s: [DictSense]) { self.id = id; self.k = k; self.r = r; self.s = s }
    public var isCommon: Bool { k.contains { $0.c } || r.contains { $0.c } }
    public var allPOS: Set<String> { Set(s.flatMap { $0.p }) }
    public var usuallyKana: Bool { s.first?.m?.contains("uk") ?? false }
    /// Reading to show for a given written form.
    public func reading(for form: String) -> String {
        if r.contains(where: { $0.t == form }) { return form }
        return r.first(where: { $0.a == nil || $0.a!.contains(form) })?.t ?? r.first?.t ?? form
    }
    public var headword: String { k.first(where: { !($0.g ?? []).contains("sK") })?.t ?? r.first?.t ?? "" }
}

public struct KanjiInfo: Codable, Sendable {
    public var literal: String
    public var meanings: [String]
    public var on: [String]
    public var kun: [String]
    public var grade: Int?
    public var strokes: Int?
    public var jlpt: Int?         // old 4-level JLPT (KANJIDIC2), not N1-N5
    public var freq: Int?
    public init(literal: String, meanings: [String], on: [String], kun: [String], grade: Int?, strokes: Int?, jlpt: Int?, freq: Int?) {
        self.literal = literal; self.meanings = meanings; self.on = on; self.kun = kun; self.grade = grade; self.strokes = strokes; self.jlpt = jlpt; self.freq = freq
    }
}

public struct NameEntry: Codable, Sendable {
    public var k: [String]
    public var r: [String]
    public var type: [String]
    public var g: [String]
    public init(k: [String], r: [String], type: [String], g: [String]) { self.k = k; self.r = r; self.type = type; self.g = g }
}

// MARK: - Reader

public final class JapaneseDictionary {
    let db: SQLiteDB
    let formStmt: Statement
    let entryStmt: Statement
    let kanjiStmt: Statement
    let pitchStmt: Statement
    let nameStmt: Statement?
    let jlptStmt: Statement?
    let dec = JSONDecoder()
    var entryCache: [Int: DictEntry] = [:]
    public private(set) var hasNames = false

    public init(path: String) throws {
        db = try SQLiteDB(path: path, readOnly: true)
        formStmt = try db.prepare("SELECT entry, kana, common, tags FROM form WHERE text = ?")
        entryStmt = try db.prepare("SELECT json FROM entry WHERE id = ?")
        kanjiStmt = try db.prepare("SELECT json FROM kanji WHERE literal = ?")
        pitchStmt = try db.prepare("SELECT accents FROM pitch WHERE text = ? AND reading = ?")
        nameStmt = try? db.prepare("SELECT json FROM name WHERE text = ? LIMIT 8")
        jlptStmt = try? db.prepare("SELECT level FROM jlpt WHERE entry = ?")
        hasNames = nameStmt != nil
    }

    public struct FormHit: Sendable { public var entry: Int; public var isKana: Bool; public var common: Bool; public var tags: [String] }

    public func hits(_ text: String) -> [FormHit] {
        formStmt.reset(); formStmt.bind(1, text)
        var out: [FormHit] = []
        while formStmt.step() {
            let tags = formStmt.text(3)
            out.append(FormHit(entry: formStmt.int(0), isKana: formStmt.int(1) == 1, common: formStmt.int(2) == 1, tags: tags.isEmpty ? [] : tags.split(separator: " ").map(String.init)))
        }
        return out
    }

    public func entry(_ id: Int) -> DictEntry? {
        if let e = entryCache[id] { return e }
        entryStmt.reset(); entryStmt.bind(1, id)
        guard entryStmt.step(), let e = try? dec.decode(DictEntry.self, from: Data(entryStmt.text(0).utf8)) else { return nil }
        if entryCache.count > 4000 { entryCache.removeAll(keepingCapacity: true) }
        entryCache[id] = e
        return e
    }

    public func kanji(_ ch: Character) -> KanjiInfo? {
        kanjiStmt.reset(); kanjiStmt.bind(1, String(ch))
        guard kanjiStmt.step() else { return nil }
        return try? dec.decode(KanjiInfo.self, from: Data(kanjiStmt.text(0).utf8))
    }

    /// Pitch accent positions (mora index of the downstep; 0 = heiban) for a word + reading, from Kanjium.
    public func pitch(_ text: String, reading: String) -> [Int] {
        pitchStmt.reset(); pitchStmt.bind(1, text); pitchStmt.bind(2, reading)
        guard pitchStmt.step() else { return [] }
        return pitchStmt.text(0).split(separator: ",").compactMap { Int($0) }
    }

    /// Unofficial JLPT level (5 = easiest) for a JMdict entry, if the list has it.
    public func jlpt(_ entry: Int) -> Int? {
        guard let jlptStmt else { return nil }
        jlptStmt.reset(); jlptStmt.bind(1, entry)
        return jlptStmt.step() ? jlptStmt.int(0) : nil
    }

    public func names(_ text: String) -> [NameEntry] {
        guard let nameStmt else { return [] }
        nameStmt.reset(); nameStmt.bind(1, text)
        var out: [NameEntry] = []
        while nameStmt.step() { if let n = try? dec.decode(NameEntry.self, from: Data(nameStmt.text(0).utf8)) { out.append(n) } }
        return out
    }
}
