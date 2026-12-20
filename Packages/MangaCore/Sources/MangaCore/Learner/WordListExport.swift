import Foundation

/// The Word List as a table (CSV or TSV) for Anki, spreadsheets and other
/// flashcard apps, and one entry as an AnkiMobile "add note" link
/// (docs/WORD_LIST.md, "Export").
public enum WordListExport {
    public enum Format: String, CaseIterable, Sendable {
        case csv, tsv

        public var title: String { rawValue.uppercased() }
    }

    public static let columns = ["Text", "Reading", "Meaning", "Sentence", "Source", "Note"]

    /// A header, then one row per entry, in the order given. CSV starts
    /// with a byte-order mark so spreadsheets read it as UTF-8; TSV uses
    /// Anki's header lines so the header isn't imported as a card.
    public static func table(_ entries: [WordListEntry], format: Format) -> String {
        let body = entries.map(fields)
        switch format {
        case .csv:
            return "\u{FEFF}" + ([columns] + body).map { $0.map { cell($0, .csv) }.joined(separator: ",") }
                .joined(separator: "\n") + "\n"
        case .tsv:
            return (["#separator:tab", "#html:false", "#columns:" + columns.joined(separator: "\t")]
                + body.map { $0.map { cell($0, .tsv) }.joined(separator: "\t") }).joined(separator: "\n") + "\n"
        }
    }

    /// AnkiMobile's add-note link: a Basic note in the Default deck, tagged
    /// ato-reader, with the word on the front and the rest on the back.
    public static func ankiURL(_ entry: WordListEntry) -> URL? {
        let f = fields(entry)
        let back = [f[1], f[2], f[3], f[4], f[5]].filter { !$0.isEmpty }.map(html).joined(separator: "<br>")
        let query = [("type", "Basic"), ("deck", "Default"), ("fldFront", html(f[0])), ("fldBack", back),
                     ("tags", "ato-reader")]
            .map { "\($0)=\(escape($1))" }.joined(separator: "&")
        return URL(string: "anki://x-callback-url/addnote?" + query)
    }

    /// "魚 (さかな): fish", for Shortcuts.
    public static func line(_ e: WordListEntry) -> String {
        let f = fields(e)
        return f[0] + (f[1].isEmpty ? "" : " (\(f[1]))") + (f[2].isEmpty ? "" : ": \(f[2])")
    }

    static func fields(_ e: WordListEntry) -> [String] {
        let meaning = e.kind == .phrase ? (e.translation ?? "") : e.meanings.joined(separator: "; ")
        let sentence = e.kind == .word ? (e.latest?.sentence ?? "") : ""
        let source = e.latest.map { seen in
            ([seen.series.title, seen.chapterTitle].filter { !$0.isEmpty } + [seen.pageLabel]).joined(separator: " · ")
        } ?? ""
        return [e.text, e.reading ?? "", meaning, sentence, source, e.note ?? ""]
    }

    static func cell(_ s: String, _ format: Format) -> String {
        switch format {
        case .tsv:
            return s.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
        case .csv:
            // A leading = + - @ would run as a spreadsheet formula.
            let formula = s.first.map { "=+-@\t\r".contains($0) } == true
            let s = formula ? "'" + s : s
            guard formula || s.contains(where: { ",\"\n\r".contains($0) }) else { return s }
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
    }

    static func html(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\n", with: "<br>")
    }

    static func escape(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")) ?? s
    }
}
