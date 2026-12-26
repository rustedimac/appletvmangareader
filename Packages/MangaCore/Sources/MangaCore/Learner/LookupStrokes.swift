import Foundation

// Stroke order on the kanji page (docs/LOOKUP.md, "Kanji page"). The
// drawings are KanjiVG's (© Ulrich Apel, CC BY-SA 3.0): one stroke per SVG
// path, in writing order, on a 109 × 109 grid. They are never part of the
// app: tools/learner-dict/build.py turns KanjiVG's file into a small
// database (`learner-strokes.sqlite.gz`) published next to the dictionary,
// and the app downloads it the first time a kanji page opens. The data
// keeps its own licence (share-alike applies to it, not to the app's code).

public enum LookupStrokeSchema {
    /// Bumped when the table or its rows change shape (`STROKE_SCHEMA` in tools/learner-dict/build.py).
    public static let version = "k1"
    /// KanjiVG draws every character on this square.
    public static let gridSize = 109.0

    static let create = """
    CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
    CREATE TABLE stroke(literal TEXT PRIMARY KEY, json TEXT NOT NULL) WITHOUT ROWID;
    """
}

public enum LookupStrokeRelease {
    public static let manifestName = "learner-strokes.json"
    public static var manifestURL: URL { LookupDictionaryRelease.base.appendingPathComponent(manifestName) }
}

/// Every kanji's strokes as SVG path data, in writing order.
public final class LookupStrokeDictionary: @unchecked Sendable {
    private let lock = NSLock()
    private let db: SQLiteDatabase
    private let statement: SQLiteStatement
    private let decoder = JSONDecoder()

    public init(path: String) throws {
        db = try SQLiteDatabase(path: path, readOnly: true)
        let meta = try db.prepare("SELECT value FROM meta WHERE key = ?")
        meta.bind(1, "schema")
        let found = meta.step() ? meta.text(0) : nil
        guard found == LookupStrokeSchema.version else { throw LookupDictionaryError.wrongSchema(found: found) }
        statement = try db.prepare("SELECT json FROM stroke WHERE literal = ?")
    }

    /// The character's strokes in writing order (SVG path data), or nil when KanjiVG has none.
    public func strokes(_ character: Character) -> [String]? {
        lock.lock(); defer { lock.unlock() }
        statement.reset(); statement.bind(1, String(character))
        guard statement.step() else { return nil }
        return try? decoder.decode([String].self, from: Data(statement.text(0).utf8))
    }
}

/// Writes a strokes file in the app's schema: the tests' small ones; the
/// real one comes from tools/learner-dict/build.py.
public final class LookupStrokeWriter {
    private let db: SQLiteDatabase

    public init(path: String) throws {
        try? FileManager.default.removeItem(atPath: path)
        db = try SQLiteDatabase(path: path, readOnly: false)
        try db.exec(LookupStrokeSchema.create + "BEGIN;")
        let s = try db.prepare("INSERT OR REPLACE INTO meta VALUES (?,?)")
        s.bind(1, "schema"); s.bind(2, LookupStrokeSchema.version); _ = s.step()
    }

    public func add(_ literal: String, strokes: [String]) throws {
        let s = try db.prepare("INSERT OR REPLACE INTO stroke VALUES (?,?)")
        s.bind(1, literal); s.bind(2, String(decoding: try JSONEncoder().encode(strokes), as: UTF8.self))
        _ = s.step()
    }

    public func finish() throws { try db.exec("COMMIT;") }
}

/// One stroke's SVG path data as absolute moves, lines and cubic curves, so
/// the app can draw it with any path API. Covers what KanjiVG uses (M, L,
/// H, V, C, S and Z, absolute and relative); anything else ends the stroke.
public enum StrokePath {
    public struct Point: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    }

    public enum Segment: Equatable, Sendable {
        case move(Point)
        case line(Point)
        case curve(Point, Point, Point)
        case close
    }

    public static func parse(_ data: String) -> [Segment] {
        var numbers = Scanner(data)
        var out: [Segment] = []
        var current = Point(0, 0), start = Point(0, 0)
        var lastControl: Point?
        var command: Character = "M"
        while let next = numbers.command() ?? (numbers.hasNumber ? command : nil) {
            command = next
            let relative = next.isLowercase
            func point() -> Point? {
                guard let x = numbers.number(), let y = numbers.number() else { return nil }
                return relative ? Point(current.x + x, current.y + y) : Point(x, y)
            }
            switch next.uppercased() {
            case "M":
                guard let p = point() else { return out }
                out.append(.move(p)); current = p; start = p; lastControl = nil
                command = relative ? "l" : "L" // further pairs are lines
            case "L":
                guard let p = point() else { return out }
                out.append(.line(p)); current = p; lastControl = nil
            case "H":
                guard let x = numbers.number() else { return out }
                current = Point(relative ? current.x + x : x, current.y); out.append(.line(current)); lastControl = nil
            case "V":
                guard let y = numbers.number() else { return out }
                current = Point(current.x, relative ? current.y + y : y); out.append(.line(current)); lastControl = nil
            case "C":
                guard let c1 = point(), let c2 = point(), let p = point() else { return out }
                out.append(.curve(c1, c2, p)); current = p; lastControl = c2
            case "S":
                // The first control mirrors the last curve's second one.
                let c1 = lastControl.map { Point(2 * current.x - $0.x, 2 * current.y - $0.y) } ?? current
                guard let c2 = point(), let p = point() else { return out }
                out.append(.curve(c1, c2, p)); current = p; lastControl = c2
            case "Z":
                out.append(.close); current = start; lastControl = nil
            default:
                return out
            }
        }
        return out
    }

    /// Where the stroke starts: its number goes there.
    public static func start(_ data: String) -> Point? {
        if case .move(let p) = parse(data).first { return p }
        return nil
    }

    /// Reads SVG path data: command letters and numbers ("-1.5-2" is two numbers, ".5.5" too).
    private struct Scanner {
        private let chars: [Character]
        private var i = 0

        init(_ text: String) { chars = Array(text) }

        private mutating func skipSeparators() {
            while i < chars.count, chars[i] == " " || chars[i] == "," || chars[i] == "\n" || chars[i] == "\t" || chars[i] == "\r" { i += 1 }
        }

        mutating func command() -> Character? {
            skipSeparators()
            guard i < chars.count, chars[i].isLetter, chars[i] != "e", chars[i] != "E" else { return nil }
            defer { i += 1 }
            return chars[i]
        }

        var hasNumber: Bool {
            var j = i
            while j < chars.count, chars[j] == " " || chars[j] == "," || chars[j] == "\n" || chars[j] == "\t" || chars[j] == "\r" { j += 1 }
            return j < chars.count && (chars[j].isNumber || chars[j] == "-" || chars[j] == "+" || chars[j] == ".")
        }

        mutating func number() -> Double? {
            skipSeparators()
            var text = ""
            if i < chars.count, chars[i] == "-" || chars[i] == "+" { text.append(chars[i]); i += 1 }
            var seenDot = false, seenExponent = false
            while i < chars.count {
                let c = chars[i]
                if c.isNumber { text.append(c) }
                else if c == ".", !seenDot, !seenExponent { seenDot = true; text.append(c) }
                else if (c == "e" || c == "E"), !seenExponent, !text.isEmpty {
                    seenExponent = true; text.append(c)
                    if i + 1 < chars.count, chars[i + 1] == "-" || chars[i + 1] == "+" { i += 1; text.append(chars[i]) }
                } else { break }
                i += 1
            }
            return Double(text)
        }
    }
}
