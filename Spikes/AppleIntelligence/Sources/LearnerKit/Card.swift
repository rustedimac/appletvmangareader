import Foundation

// Entry card content and saving words (Anki export, TSV, saved-word record). Spike code.

public struct EntryCard: Sendable, Codable {
    public var word: String              // dictionary form
    public var surface: String           // as printed in the bubble
    public var reading: String
    public var inflection: [String]      // deinflection chain, e.g. ["て-form", "in advance とく", "imperative"]
    public var senses: [Sense]
    public var isCommon: Bool
    public var jlpt: Int?
    public var pitch: [String]           // "たべ＼る" notation, one per known accent
    public var kanji: [KanjiInfo]
    public var sentence: String
    public var sentenceRuby: String      // 漢字(かんじ) notation of the whole sentence
    public struct Sense: Sendable, Codable { public var pos: [String]; public var glosses: [String]; public var notes: [String] }
}

public extension WordFinder {
    func card(for token: Token, in sentence: String, posNames: [String: String] = [:]) -> EntryCard? {
        guard let m = token.match else { return nil }
        let e = m.entry
        let head = e.k.contains(where: { $0.t == m.lemma }) ? m.lemma : (e.usuallyKana ? (e.r.first?.t ?? m.lemma) : e.headword)
        let accents = dict.pitch(head, reading: m.reading).isEmpty ? dict.pitch(e.headword, reading: e.r.first?.t ?? m.reading) : dict.pitch(head, reading: m.reading)
        let senses = e.s.map { EntryCard.Sense(pos: $0.p.map { posNames[$0] ?? $0 }, glosses: $0.g, notes: ($0.m ?? []) + ($0.f ?? []) + ($0.i ?? [])) }
        let ruby = furigana(sentence).map { $0.ruby == nil ? $0.text : "\($0.text)(\($0.ruby!))" }.joined()
        return EntryCard(word: head, surface: token.surface, reading: m.reading, inflection: m.reasons, senses: senses, isCommon: e.isCommon,
                         jlpt: e.id > 0 ? dict.jlpt(e.id) : nil, pitch: accents.map { Pitch.notation(reading: m.reading, accent: $0) },
                         kanji: head.filter(Kana.isKanji).compactMap { dict.kanji($0) }, sentence: sentence, sentenceRuby: ruby)
    }
}

/// A saved word as the app would store it.
public struct SavedWord: Codable, Sendable, Identifiable {
    public var id: UUID
    public var word: String, reading: String, meaning: String
    public var sentence: String
    public var seriesTitle: String, chapter: String, page: Int
    public var serverID: String?          // which Kavita/Suwayomi server the page came from
    public var bubbleBox: [Double]?       // normalised rect on the page, to re-open the exact spot
    public var savedAt: Date
    public var reviewCount: Int, lastReviewed: Date?, known: Bool
    public init(card: EntryCard, seriesTitle: String, chapter: String, page: Int, serverID: String? = nil, bubbleBox: [Double]? = nil) {
        id = UUID(); word = card.word; reading = card.reading
        meaning = card.senses.prefix(3).map { $0.glosses.prefix(3).joined(separator: "; ") }.joined(separator: " / ")
        sentence = card.sentence; self.seriesTitle = seriesTitle; self.chapter = chapter; self.page = page
        self.serverID = serverID; self.bubbleBox = bubbleBox; savedAt = Date(); reviewCount = 0; lastReviewed = nil; known = false
    }
}

public enum AnkiExport {
    /// Characters allowed unescaped in a query value. Everything else is percent-encoded
    /// (URLComponents alone leaves "+", "&", "=" and ";" in values, which breaks field parsing).
    static let allowed: CharacterSet = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    static func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }

    /// AnkiMobile "addnote" x-callback URL. Field names must match the note type exactly.
    /// anki://x-callback-url/addnote?profile=&type=&deck=&fld<Name>=...&tags=&dupes=1&x-success=
    public static func addNoteURL(noteType: String, deck: String, fields: [(String, String)], tags: [String] = [], profile: String? = nil,
                                  allowDuplicates: Bool = false, xSuccess: String? = nil) -> URL? {
        var q: [String] = []
        if let profile { q.append("profile=\(enc(profile))") }
        q.append("type=\(enc(noteType))"); q.append("deck=\(enc(deck))")
        for (name, value) in fields { q.append("fld\(enc(name))=\(enc(value))") }
        if !tags.isEmpty { q.append("tags=\(enc(tags.joined(separator: " ")))") }
        if allowDuplicates { q.append("dupes=1") }
        if let xSuccess { q.append("x-success=\(enc(xSuccess))") }
        return URL(string: "anki://x-callback-url/addnote?" + q.joined(separator: "&"))
    }

    public static func htmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    /// Anki ruby syntax for a field rendered with {{furigana:Field}}: " 漢字[かんじ]"
    public static func ankiFurigana(_ spans: [RubySpan]) -> String {
        spans.map { $0.ruby == nil ? $0.text : " \($0.text)[\($0.ruby!)]" }.joined().trimmingCharacters(in: .whitespaces)
    }

    /// Fields for a basic vocabulary note. The sentence has the word in bold.
    public static func fields(for c: EntryCard, source: String, imageDataURI: String? = nil) -> [(String, String)] {
        let meaning = c.senses.prefix(4).enumerated().map { "\($0.offset + 1). " + htmlEscape($0.element.glosses.joined(separator: "; ")) }.joined(separator: "<br>")
        let sentence = htmlEscape(c.sentence).replacingOccurrences(of: htmlEscape(c.surface), with: "<b>\(htmlEscape(c.surface))</b>")
        var back = "\(htmlEscape(c.reading))" + (c.pitch.first.map { " (\($0))" } ?? "") + "<br>" + meaning
        if let img = imageDataURI { back += "<br><img src=\"\(img)\">" }
        return [("Front", htmlEscape(c.word)), ("Back", back), ("Sentence", sentence), ("Source", htmlEscape(source))]
    }

    /// Tab-separated line for Anki's text import (File > Import). Tabs/newlines inside fields are replaced.
    public static func tsvLine(_ fields: [(String, String)], tags: [String]) -> String {
        (fields.map { $0.1.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: "<br>") } + [tags.joined(separator: " ")]).joined(separator: "\t")
    }

    public static func tsvFile(_ notes: [[(String, String)]], tags: [String], deck: String, noteType: String) -> String {
        // header lines understood by Anki 2.1.55+ text import
        var out = "#separator:tab\n#html:true\n#notetype:\(noteType)\n#deck:\(deck)\n#tags column:\((notes.first?.count ?? 4) + 1)\n"
        for n in notes { out += tsvLine(n, tags: tags) + "\n" }
        return out
    }
}
