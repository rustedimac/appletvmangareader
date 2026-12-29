import Foundation

/// Full stops that don't end a sentence, where a tokenizer cuts one in two:
/// "Mr. | Darcy", "No. | 7" and "Chapter II. | The Pool of Tears". Few on
/// purpose: two sentences read as one are as wrong as one read as two.
public enum SentenceEnd {
    /// Always followed by the name or words they belong to.
    private static let titles: Set<String> = ["Mr", "Mrs", "Ms", "Dr", "Prof", "Capt", "Col", "Gen", "Lt", "Sgt", "Rev",
                                              "e.g", "i.e", "cf", "vs"]
    private static let beforeNumber: Set<String> = ["No", "Nos", "Vol", "Ch", "Fig", "p", "pp"]
    private static let numbered: Set<String> = ["chapter", "book", "part", "volume", "act", "scene", "canto"]

    /// Whether the sentence `words` (as far as it goes, its last word with its
    /// full stop) goes on with `next`. `opensBlock`: nothing is before it.
    static func goesOn(_ words: [Substring], next: Substring, opensBlock: Bool) -> Bool {
        guard let last = words.last, last.hasSuffix(".") else { return false }
        let word = String(last.dropLast().drop { !$0.isLetter && !$0.isNumber })
        let before = words.dropLast().last
        if titles.contains(word) { return true }
        // "in St. Louis" and "In St. Louis", but "met on Main St. Then".
        if word == "St" { return words.count <= 2 || before?.first?.isUppercase != true }
        if beforeNumber.contains(word) { return next.first?.isNumber == true }
        // "Chapter II." or "II." opening its paragraph is a heading's number.
        // Anywhere else it may well end a sentence: "It was I."
        guard opensBlock, isRoman(word) else { return false }
        return words.count == 1 || words.count == 2 && numbered.contains(words[0].lowercased())
    }

    /// What a tokenizer cut, put together again where a sentence goes on.
    public static func joined(_ pieces: [String]) -> [String] {
        var sentences: [String] = []
        for piece in pieces {
            if let last = sentences.last, let next = piece.split(whereSeparator: \.isWhitespace).first,
               goesOn(last.split(whereSeparator: \.isWhitespace), next: next, opensBlock: sentences.count == 1) {
                sentences[sentences.count - 1] = last + piece
            } else {
                sentences.append(piece)
            }
        }
        return sentences
    }

    private static func isRoman(_ word: String) -> Bool { !word.isEmpty && word.allSatisfy { "IVXLC".contains($0) } }
}
