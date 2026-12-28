import Foundation

/// The Mac's search in Settings: which rows a typed text finds.
public enum SettingsSearch {
    /// 0 when `name` begins with it, 1 when its words are in the name, 2 when
    /// `words` (other words for the row) are needed, nil when it doesn't fit.
    /// Each typed word must begin a word.
    public static func rank(_ typed: String, name: String, words: String = "") -> Int? {
        let asked = split(typed)
        guard !asked.isEmpty else { return nil }
        let own = split(name), all = own + split(words)
        func fits(_ among: [String]) -> Bool { asked.allSatisfy { ask in among.contains { $0.hasPrefix(ask) } } }
        if own.joined(separator: " ").hasPrefix(asked.joined(separator: " ")) { return 0 }
        return fits(own) ? 1 : fits(all) ? 2 : nil
    }

    private static func split(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
