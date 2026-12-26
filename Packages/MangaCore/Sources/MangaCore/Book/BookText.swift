import Foundation

/// How much text there is to read, for Stats: words, or characters in
/// Japanese and Chinese, which don't put spaces between words.
public struct BookText: Hashable, Sendable {
    public var words: Int
    public var characters: Int

    public static let zero = BookText()

    public init(words: Int = 0, characters: Int = 0) {
        self.words = words
        self.characters = characters
    }

    /// Counts a screen of a book in `script`. Punctuation alone is no word,
    /// and no character.
    public init(_ text: String, script: BookScript) {
        switch script {
        case .latin, .korean:
            self.init(words: text.split { $0.isWhitespace || $0 == "—" }
                .filter { $0.contains { $0.isLetter || $0.isNumber } }.count)
        case .japanese, .chineseSimplified, .chineseTraditional:
            self.init(characters: text.filter { $0.isLetter || $0.isNumber }.count)
        }
    }

    public var isEmpty: Bool { words == 0 && characters == 0 }

    /// What counts as read after `seconds` with it on screen: nothing when
    /// it went by faster than anyone reads (leafing through, or looking for
    /// a place). Just past Word by Word's top speed.
    public func read(in seconds: Double) -> BookText {
        Double(words) <= seconds * 1_200 / 60 && Double(characters) <= seconds * 2_400 / 60 ? self : .zero
    }

    /// Seconds a slow reader, such as a learner, takes for it: 60 words or
    /// 100 characters a minute.
    var slowReadingTime: Double {
        Double(words) + Double(characters) * 60 / 100
    }

    public static func + (a: BookText, b: BookText) -> BookText {
        BookText(words: a.words + b.words, characters: a.characters + b.characters)
    }
}
