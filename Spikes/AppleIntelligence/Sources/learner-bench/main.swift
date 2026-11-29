import Foundation
import LearnerKit
import SpikeKit

// learner-bench: word finding / furigana over bubble texts, for hand judging and latency numbers.
//   learner-bench --dict dict.sqlite --in items.json --out result.json     (items: [{"id","text"}])
//   learner-bench --dict dict.sqlite --text "当ててみせるわ"

struct Item: Codable { var id: String; var text: String }
struct OutToken: Codable {
    var surface: String
    var lemma: String? = nil, reading: String? = nil, surfaceReading: String? = nil, gloss: String? = nil, pos: String? = nil
    var reasons: [String]? = nil, common: Bool? = nil, pitch: [Int]? = nil, name: Bool? = nil
}
struct OutItem: Codable {
    var id: String, text: String
    var dict: [OutToken]            // greedy longest match + deinflection
    var hybrid: [OutToken]          // same, but word ends restricted to NLTokenizer boundaries
    var nl: [String]                // NLTokenizer tokens
    var cf: [[String]]              // CFStringTokenizer tokens [surface, reading]
    var furiganaDict: String        // 漢字(かんじ) notation
    var furiganaCF: String
    var segmentMs: Double           // hybrid route
    var greedyMs: Double
}

let args = Args()
let dict = try JapaneseDictionary(path: args["dict"]!)
let finder = WordFinder(dict: dict)
func conv(_ t: Token) -> OutToken {
    guard let m = t.match else { return OutToken(surface: t.surface) }
    let p = dict.pitch(m.entry.headword, reading: m.entry.r.first?.t ?? m.reading)
    return OutToken(surface: t.surface, lemma: m.lemma, reading: m.reading, surfaceReading: t.surfaceReading, gloss: m.glossSummary,
                    pos: m.entry.s.first?.p.joined(separator: ","), reasons: m.reasons.isEmpty ? nil : m.reasons, common: m.entry.isCommon, pitch: p.isEmpty ? nil : p, name: m.isName ? true : nil)
}
func rubyString(_ spans: [RubySpan]) -> String { spans.map { $0.ruby == nil ? $0.text : "\($0.text)(\($0.ruby!))" }.joined() }
func cfFurigana(_ text: String) -> String {
    var out = ""; var pos = 0; let chars = Array(text)
    for (r, s, reading) in AppleTokenizer.cfTokens(text) {
        if r.lowerBound > pos { out += String(chars[pos..<r.lowerBound]) }
        if Kana.hasKanji(s), let reading { out += rubyString(WordFinder.ruby(word: s, reading: reading)) } else { out += s }
        pos = r.upperBound
    }
    if pos < chars.count { out += String(chars[pos...]) }
    return out
}
func run(_ it: Item) -> OutItem {
    let t0 = nowMs()
    let d = finder.segment(it.text, useTokenizer: false)
    let ms = nowMs() - t0
    let nl = AppleTokenizer.nlTokens(it.text)
    let t1 = nowMs()
    let h = finder.segment(it.text)
    let hms = nowMs() - t1
    return OutItem(id: it.id, text: it.text, dict: d.map(conv), hybrid: h.map(conv), nl: nl.map { $0.1 },
                   cf: AppleTokenizer.cfTokens(it.text).map { [$0.1, $0.2 ?? ""] }, furiganaDict: rubyString(finder.furigana(it.text)), furiganaCF: cfFurigana(it.text), segmentMs: hms, greedyMs: ms)
}
if let text = args["card"] {
    // learner-bench --dict d --card "<sentence>" --word <surface> : entry card + Anki export for one word
    let toks = finder.segment(text)
    let want = args["word"] ?? ""
    guard let tok = toks.first(where: { $0.surface == want }) ?? toks.first(where: { $0.match != nil && Kana.hasKanji($0.surface) }), let card = finder.card(for: tok, in: text) else { print("no word"); exit(1) }
    let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
    print(String(data: try enc.encode(card), encoding: .utf8)!)
    let fields = AnkiExport.fields(for: card, source: args["source"] ?? "Pepper&Carrot ep. 3, p. 2")
    let url = AnkiExport.addNoteURL(noteType: "Manga Vocab", deck: "Manga::Mined", fields: fields, tags: ["manga", "mangareader"], xSuccess: "mangareader://anki-added")!
    print("ANKI URL (\(url.absoluteString.utf8.count) bytes):\n\(url.absoluteString)")
    // round trip: decode the query back and compare
    let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)!
    let back = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    print("round trip ok:", fields.allSatisfy { back["fld" + $0.0] == $0.1 }, "| items:", comps.queryItems?.count ?? 0)
    // with a cropped panel image as data URI (size check only)
    if let img = args["image"], let data = FileManager.default.contents(atPath: img) {
        let f2 = AnkiExport.fields(for: card, source: "x", imageDataURI: "data:image/jpeg;base64," + data.base64EncodedString())
        let u2 = AnkiExport.addNoteURL(noteType: "Manga Vocab", deck: "Manga::Mined", fields: f2)
        print("with \(data.count)-byte image: URL \(u2?.absoluteString.utf8.count ?? -1) bytes")
    }
    print("TSV:\n" + AnkiExport.tsvFile([fields], tags: ["manga"], deck: "Manga::Mined", noteType: "Manga Vocab"))
    print("ANKI FURIGANA:", AnkiExport.ankiFurigana(finder.furigana(text)))
    let saved = SavedWord(card: card, seriesTitle: "Pepper&Carrot", chapter: "Episode 3", page: 2, serverID: "kavita-1", bubbleBox: [0.30, 0.82, 0.47, 0.91])
    let e2 = JSONEncoder(); e2.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]; e2.dateEncodingStrategy = .iso8601
    print("SAVED WORD:", String(data: try e2.encode(saved), encoding: .utf8)!)
} else if let text = args["text"] {
    let o = run(Item(id: "cli", text: text))
    for t in o.dict { print("  \(t.surface)\t\(t.lemma ?? "-")\t\(t.reading ?? "")\t\(t.reasons?.joined(separator: " < ") ?? "")\t\(t.gloss ?? "")".prefix(160)) }
    print("hybrid:", o.hybrid.map(\.surface).joined(separator: "|")); print("nl:    ", o.nl.joined(separator: "|"))
    print("furigana dict:", o.furiganaDict); print("furigana cf:  ", o.furiganaCF); print(String(format: "%.1f ms", o.segmentMs))
} else {
    let items = readJSON([Item].self, args["in"]!)
    // lookup latency: cold (first lookups after opening) and warm
    let t0 = nowMs()
    let out = items.map(run)
    let total = nowMs() - t0
    writeJSON(out, to: args["out"]!)
    let ms = out.map(\.segmentMs)
    print(String(format: "%d items, total %.0f ms, segment median %.2f ms, max %.1f ms, peak memory %.0f MB", items.count, total, median(ms), ms.max() ?? 0, peakFootprintMB()))
}
