import Foundation
import LearnerKit
import SpikeKit

// dict-build: convert jmdict-simplified JSON (+ KANJIDIC2, Kanjium pitch accents, optional JMnedict)
// into one SQLite file for the learner mode.
//
//   dict-build --jmdict jmdict-eng.json --kanjidic kanjidic2-en.json --pitch accents.txt
//              [--names jmnedict-all.json] --out dict.sqlite
//
// Data licences: JMdict/JMnedict © EDRDG (CC BY-SA 4.0), KANJIDIC2 © EDRDG (CC BY-SA 4.0),
// Kanjium pitch accents (CC BY-SA 4.0). The database is a derived work and is share-alike.

let args = Args()
guard let jm = args["jmdict"], let out = args["out"] else { print("usage: see source"); exit(2) }
try? FileManager.default.removeItem(atPath: out)
let t0 = nowMs()
let db = try SQLiteDB(path: out)
try db.exec("""
PRAGMA journal_mode = OFF; PRAGMA synchronous = OFF; PRAGMA page_size = 4096;
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT) WITHOUT ROWID;
CREATE TABLE entry(id INTEGER PRIMARY KEY, common INTEGER NOT NULL, json TEXT NOT NULL);
CREATE TABLE form(text TEXT NOT NULL, entry INTEGER NOT NULL, kana INTEGER NOT NULL, common INTEGER NOT NULL, tags TEXT NOT NULL, PRIMARY KEY(text, entry, kana)) WITHOUT ROWID;
CREATE TABLE kanji(literal TEXT PRIMARY KEY, json TEXT NOT NULL) WITHOUT ROWID;
CREATE TABLE pitch(text TEXT NOT NULL, reading TEXT NOT NULL, accents TEXT NOT NULL, PRIMARY KEY(text, reading)) WITHOUT ROWID;
BEGIN;
""")
let enc = JSONEncoder(); enc.outputFormatting = [.withoutEscapingSlashes]
func strs(_ v: Any?) -> [String] { (v as? [Any])?.compactMap { $0 as? String } ?? [] }
func nonEmpty(_ a: [String]) -> [String]? { a.isEmpty ? nil : a }

// JMdict
let root = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: jm))) as! [String: Any]
let words = root["words"] as! [[String: Any]]
let insEntry = try db.prepare("INSERT INTO entry VALUES (?,?,?)")
let insForm = try db.prepare("INSERT OR IGNORE INTO form VALUES (?,?,?,?,?)")
var nForms = 0
for w in words {
    let id = Int(w["id"] as! String)!
    func forms(_ key: String, kana: Bool) -> [DictForm] {
        (w[key] as! [[String: Any]]).map {
            let applies = strs($0["appliesToKanji"])
            return DictForm(t: $0["text"] as! String, c: $0["common"] as! Bool, g: nonEmpty(strs($0["tags"])), a: kana && applies != ["*"] && !applies.isEmpty ? applies : nil)
        }
    }
    let k = forms("kanji", kana: false), r = forms("kana", kana: true)
    let senses = (w["sense"] as! [[String: Any]]).map { s in
        DictSense(p: strs(s["partOfSpeech"]), g: (s["gloss"] as! [[String: Any]]).map { $0["text"] as! String },
                  m: nonEmpty(strs(s["misc"])), f: nonEmpty(strs(s["field"])), i: nonEmpty(strs(s["info"])))
    }
    let e = DictEntry(id: id, k: k, r: r, s: senses)
    insEntry.reset(); insEntry.bind(1, id); insEntry.bind(2, e.isCommon ? 1 : 0); insEntry.bind(3, String(data: try enc.encode(e), encoding: .utf8)!); _ = insEntry.step()
    for (kana, list) in [(0, k), (1, r)] {
        for f in list {
            insForm.reset(); insForm.bind(1, f.t); insForm.bind(2, id); insForm.bind(3, kana); insForm.bind(4, f.c ? 1 : 0); insForm.bind(5, (f.g ?? []).joined(separator: " ")); _ = insForm.step(); nForms += 1
        }
    }
}
let meta = try db.prepare("INSERT OR REPLACE INTO meta VALUES (?,?)")
func setMeta(_ k: String, _ v: String) { meta.reset(); meta.bind(1, k); meta.bind(2, v); _ = meta.step() }
setMeta("jmdict.version", "\(root["version"] ?? "") dictDate \(root["dictDate"] ?? "") commonOnly \(root["commonOnly"] ?? "")")
setMeta("jmdict.licence", "JMdict © Electronic Dictionary Research and Development Group, used under CC BY-SA 4.0 (https://www.edrdg.org/edrdg/licence.html)")
setMeta("tags", String(data: try JSONSerialization.data(withJSONObject: root["tags"] ?? [:]), encoding: .utf8)!)
print("jmdict: \(words.count) entries, \(nForms) forms")

// KANJIDIC2
if let kd = args["kanjidic"] {
    let kroot = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: kd))) as! [String: Any]
    let ins = try db.prepare("INSERT OR IGNORE INTO kanji VALUES (?,?)")
    var n = 0
    for c in kroot["characters"] as! [[String: Any]] {
        let misc = c["misc"] as? [String: Any] ?? [:]
        var meanings: [String] = [], on: [String] = [], kun: [String] = []
        if let rm = c["readingMeaning"] as? [String: Any] {
            for g in rm["groups"] as? [[String: Any]] ?? [] {
                for r in g["readings"] as? [[String: Any]] ?? [] {
                    if r["type"] as? String == "ja_on" { on.append(r["value"] as! String) }
                    if r["type"] as? String == "ja_kun" { kun.append(r["value"] as! String) }
                }
                for m in g["meanings"] as? [[String: Any]] ?? [] where m["lang"] as? String == "en" { meanings.append(m["value"] as! String) }
            }
        }
        let info = KanjiInfo(literal: c["literal"] as! String, meanings: meanings, on: on, kun: kun, grade: misc["grade"] as? Int,
                             strokes: (misc["strokeCounts"] as? [Int])?.first, jlpt: misc["jlptLevel"] as? Int, freq: misc["frequency"] as? Int)
        ins.reset(); ins.bind(1, info.literal); ins.bind(2, String(data: try enc.encode(info), encoding: .utf8)!); _ = ins.step(); n += 1
    }
    setMeta("kanjidic.licence", "KANJIDIC2 © Electronic Dictionary Research and Development Group, CC BY-SA 4.0")
    print("kanjidic: \(n) kanji")
}

// Kanjium pitch accents: text \t reading \t accent positions
if let pf = args["pitch"] {
    let ins = try db.prepare("INSERT OR IGNORE INTO pitch VALUES (?,?,?)")
    var n = 0
    for line in try String(contentsOfFile: pf, encoding: .utf8).split(separator: "\n") {
        let p = line.split(separator: "\t", omittingEmptySubsequences: false)
        guard p.count >= 3 else { continue }
        // strip part-of-speech markers such as "(名)2,(副)0" down to the numbers
        let nums = p[2].split(separator: ",").compactMap { s -> String? in
            let d = s.filter { $0.isNumber }; return d.isEmpty ? nil : String(d)
        }
        let reading = p[1].isEmpty ? String(p[0]) : String(p[1])
        ins.reset(); ins.bind(1, String(p[0])); ins.bind(2, reading); ins.bind(3, nums.joined(separator: ",")); _ = ins.step(); n += 1
    }
    setMeta("pitch.licence", "Pitch accent data from Kanjium by Uros O. (mifunetoshiro), CC BY-SA 4.0")
    print("pitch: \(n) rows")
}

// JMnedict (names), optional: big.
if let nf = args["names"] {
    try db.exec("CREATE TABLE name(text TEXT NOT NULL, json TEXT NOT NULL); ")
    let nroot = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: nf))) as! [String: Any]
    let ins = try db.prepare("INSERT INTO name VALUES (?,?)")
    var n = 0
    for w in nroot["words"] as! [[String: Any]] {
        let k = (w["kanji"] as! [[String: Any]]).map { $0["text"] as! String }
        let r = (w["kana"] as! [[String: Any]]).map { $0["text"] as! String }
        var type: [String] = [], g: [String] = []
        for t in w["translation"] as? [[String: Any]] ?? [] {
            type += strs(t["type"]); g += (t["translation"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
        }
        let js = String(data: try enc.encode(NameEntry(k: k, r: r, type: type, g: g)), encoding: .utf8)!
        for f in (k.isEmpty ? r : k) { ins.reset(); ins.bind(1, f); ins.bind(2, js); _ = ins.step(); n += 1 }
    }
    try db.exec("CREATE INDEX name_text ON name(text);")
    setMeta("jmnedict.licence", "JMnedict © Electronic Dictionary Research and Development Group, CC BY-SA 4.0")
    print("names: \(n) rows")
}
// JLPT levels keyed by JMdict entry id (stephenmk/yomitan-jlpt-vocab original_data/n1..n5.csv, from Jonathan Waller's lists)
if let jd = args["jlpt"] {
    try db.exec("CREATE TABLE jlpt(entry INTEGER PRIMARY KEY, level INTEGER NOT NULL);")
    let ins = try db.prepare("INSERT OR IGNORE INTO jlpt VALUES (?,?)")
    var n = 0
    for level in [5, 4, 3, 2, 1] {       // easiest first: a word on two lists keeps the easier level
        guard let text = try? String(contentsOfFile: "\(jd)/n\(level).csv", encoding: .utf8) else { continue }
        for line in text.split(separator: "\n").dropFirst() {
            if let id = Int(line.split(separator: ",").first ?? "") { ins.reset(); ins.bind(1, id); ins.bind(2, level); _ = ins.step(); n += 1 }
        }
    }
    setMeta("jlpt.licence", "JLPT levels from Jonathan Waller's JLPT Resources (tanos.co.uk, CC BY) via stephenmk/yomitan-jlpt-vocab (CC BY-SA 4.0). Unofficial lists.")
    print("jlpt: \(n) rows")
}
try db.exec("COMMIT; VACUUM;")
let size = (try FileManager.default.attributesOfItem(atPath: out)[.size] as? Int) ?? 0
print(String(format: "built %@ in %.1f s, %.1f MB, peak memory %.0f MB", out, (nowMs() - t0) / 1000, Double(size) / 1_048_576, peakFootprintMB()))
