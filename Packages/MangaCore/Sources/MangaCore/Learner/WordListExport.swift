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

    /// A header row, then one row per entry, in the order given.
    public static func table(_ entries: [WordListEntry], format: Format) -> String {
        let rows = [columns] + entries.map(fields)
        return rows.map { $0.map { cell($0, format) }.joined(separator: format == .csv ? "," : "\t") }
            .joined(separator: "\n") + "\n"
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
            guard s.contains(where: { ",\"\n\r".contains($0) }) else { return s }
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
