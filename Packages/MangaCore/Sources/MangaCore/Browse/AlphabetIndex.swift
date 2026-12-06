import Foundation

/// The quick index beside a title-sorted grid: one column for Latin,
/// Korean and Japanese titles together (John 2026-12-02: categories mix
/// all three).
///
/// Top to bottom: `#` (digits, symbols, other scripts), A–Z, the 14
/// Korean initial consonants ㄱ–ㅎ (ㄲ files under ㄱ, as Korean
/// dictionaries and Contacts do), the 10 kana rows あ か さ た な は ま や
/// ら わ, and 漢 for kanji titles with no reading. Kanji titles file
/// under the row of their reading (Apple's Japanese tokenizer), so
/// 「夜の港」 (よるのみなと) is under や. This is also the order Kavita and the Unicode
/// collation put scripts in (Latin, Hangul, kana, Han), and the order
/// client-sorted servers sort titles in (`areInIncreasingOrder`), so the
/// list and the index agree.
///
/// The column lists only the letters a category's titles start with
/// (`letters(present:)`, John 2026-12-03) when the server can tell
/// (`MangaServer.titleIndexLetters`); otherwise every letter of the scripts
/// seen so far (`letters(for:)`).
public enum AlphabetIndex {
    /// A run of index letters for one script.
    public enum Group: Int, CaseIterable, Comparable, Sendable {
        case latin, hangul, kana, kanji

        public static func < (a: Group, b: Group) -> Bool { a.rawValue < b.rawValue }

        public var letters: [String] {
            switch self {
            case .latin: return AlphabetIndex.latinLetters
            case .hangul: return AlphabetIndex.hangulLetters
            case .kana: return AlphabetIndex.kanaLetters
            case .kanji: return [AlphabetIndex.kanjiLetter]
            }
        }
    }

    public static let otherLetter = "#"
    static let latinLetters: [String] = (65...90).map { String(UnicodeScalar(UInt8($0))) }
    static let hangulLetters = ["ㄱ", "ㄴ", "ㄷ", "ㄹ", "ㅁ", "ㅂ", "ㅅ", "ㅇ", "ㅈ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ"]
    static let kanaLetters = ["あ", "か", "さ", "た", "な", "は", "ま", "や", "ら", "わ"]
    static let kanjiLetter = "漢"

    /// The plain index: `#` then A–Z. Shown until a category's titles say
    /// otherwise.
    public static let letters: [String] = [otherLetter] + latinLetters

    /// Every letter the index can show, in order.
    public static let allLetters: [String] = [otherLetter] + Group.allCases.flatMap(\.letters)

    private static let ranks: [String: Int] = Dictionary(uniqueKeysWithValues: allLetters.enumerated().map { ($1, $0) })

    /// The column for a category whose titles fall in `groups`: `#`, then
    /// each group's letters. Latin alone when there are none.
    public static func letters(for groups: Set<Group>) -> [String] {
        let shown = groups.isEmpty ? [.latin] : groups.sorted()
        return [otherLetter] + shown.flatMap(\.letters)
    }

    /// The index letters `titles` start with.
    public static func lettersPresent<S: Sequence>(in titles: S) -> Set<String> where S.Element == String {
        Set(titles.map { letter(for: $0) })
    }

    /// The column for a category whose titles start with `present`: only
    /// those letters, in index order.
    public static func letters(present: Set<String>) -> [String] {
        allLetters.filter(present.contains)
    }

    /// The groups `titles` fall in (titles under `#` add none).
    public static func groups<S: Sequence>(in titles: S) -> Set<Group> where S.Element == String {
        var out = Set<Group>()
        for title in titles {
            if let group = group(of: letter(for: title)) { out.insert(group) }
            if out.count == Group.allCases.count { break }
        }
        return out
    }

    /// The group a letter belongs to; nil for `#`.
    public static func group(of letter: String) -> Group? {
        guard let rank = ranks[letter], rank > 0 else { return nil }
        return Group.allCases.first { $0.letters.contains(letter) }
    }

    /// The index letter for a title. Leading quotes, brackets and spaces
    /// are skipped; Latin letters lose accents and width.
    public static func letter(for title: String) -> String {
        key(for: title).letter
    }

    /// VoiceOver's name for an index letter.
    public static func spokenName(_ letter: String) -> String {
        switch letter {
        case otherLetter: return "Numbers and symbols"
        case kanjiLetter: return "Kanji"
        default: return letter
        }
    }

    static func rank(_ letter: String) -> Int { ranks[letter] ?? 0 }

    // MARK: Sorting

    /// Title order matching the index: by index letter, then within a
    /// letter by the title (kana and kanji by their reading), using the
    /// system's localized standard compare.
    public static func areInIncreasingOrder(_ a: String, _ b: String) -> Bool {
        compare(key(for: a), key(for: b))
    }

    /// Title order matching the index, with `within` ordering two titles
    /// under the same Latin letter or "#" (kana and kanji still go by
    /// reading).
    public static func areInIncreasingOrder(_ a: String, _ b: String,
                                            within: (String, String) -> Bool) -> Bool {
        let ka = key(for: a), kb = key(for: b)
        if ka.rank != kb.rank { return ka.rank < kb.rank }
        if group(of: ka.letter).map({ $0 == .kana || $0 == .hangul }) == true { return compare(ka, kb) }
        return within(a, b)
    }

    /// `items` in title order. Works out each title's key once.
    public static func sortedByTitle<T>(_ items: [T], title: (T) -> String) -> [T] {
        items.map { (key(for: title($0)), $0) }
            .sorted { compare($0.0, $1.0) }
            .map(\.1)
    }

    static func compare(_ a: Key, _ b: Key) -> Bool {
        if a.rank != b.rank { return a.rank < b.rank }
        let byText = a.text.localizedStandardCompare(b.text)
        if byText != .orderedSame { return byText == .orderedAscending }
        return a.title.localizedStandardCompare(b.title) == .orderedAscending
    }

    /// What a title sorts and indexes by.
    struct Key: Sendable {
        let title: String
        let letter: String
        let rank: Int
        /// Compared within a letter: the reading (in hiragana) for kana and
        /// kanji titles, else the title.
        let text: String
    }

    static func key(for title: String) -> Key {
        if let cached = cache.get(title) { return cached }
        let key = makeKey(title)
        cache.set(key, for: title)
        return key
    }

    private static func makeKey(_ title: String) -> Key {
        let scalars = Array(title.precomposedStringWithCanonicalMapping.unicodeScalars)
        guard let start = scalars.firstIndex(where: { CharacterSet.alphanumerics.contains($0) }) else {
            return Key(title: title, letter: otherLetter, rank: 0, text: title)
        }
        let first = scalars[start]
        let rest = String(String.UnicodeScalarView(scalars[start...]))
        func make(_ letter: String, _ text: String) -> Key {
            Key(title: title, letter: letter, rank: rank(letter), text: text)
        }
        if let jamo = hangulInitial(first) { return make(jamo, title) }
        if let kana = hiragana(first) {
            return make(kanaRow(kana), toHiragana(String(rest.prefix(24))))
        }
        if isHan(first) {
            if let reading = reading(of: String(rest.prefix(16))),
               let firstKana = reading.unicodeScalars.first.flatMap(hiragana) {
                return make(kanaRow(firstKana), reading)
            }
            return make(kanjiLetter, title)
        }
        let folded = String(first).folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                                           locale: Locale(identifier: "en_US_POSIX")).uppercased()
        if folded.count == 1, let scalar = folded.unicodeScalars.first, (65...90).contains(scalar.value) {
            return make(folded, title)
        }
        return make(otherLetter, title)
    }

    // MARK: Korean

    /// The 19 initial consonants in syllable order, folded to the 14 the
    /// index shows (double consonants under their single one).
    private static let choseongFolded = ["ㄱ", "ㄱ", "ㄴ", "ㄷ", "ㄷ", "ㄹ", "ㅁ", "ㅂ", "ㅂ", "ㅅ", "ㅅ", "ㅇ", "ㅈ", "ㅈ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ"]

    /// Compatibility jamo ㄱ (U+3131) to ㅎ (U+314E), clusters under their
    /// first consonant.
    private static let compatibilityFolded = ["ㄱ", "ㄱ", "ㄱ", "ㄴ", "ㄴ", "ㄴ", "ㄷ", "ㄷ", "ㄹ", "ㄹ", "ㄹ", "ㄹ", "ㄹ", "ㄹ", "ㄹ", "ㄹ",
                                              "ㅁ", "ㅂ", "ㅂ", "ㅂ", "ㅅ", "ㅅ", "ㅇ", "ㅈ", "ㅈ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ"]

    static func hangulInitial(_ s: Unicode.Scalar) -> String? {
        switch s.value {
        case 0xAC00...0xD7A3: return choseongFolded[Int(s.value - 0xAC00) / 588]
        case 0x1100...0x1112: return choseongFolded[Int(s.value - 0x1100)]
        case 0x3131...0x314E: return compatibilityFolded[Int(s.value - 0x3131)]
        default: return nil
        }
    }

    // MARK: Japanese

    /// The hiragana for a kana scalar (katakana and half-width katakana
    /// fold to hiragana); nil for anything else.
    static func hiragana(_ s: Unicode.Scalar) -> Unicode.Scalar? {
        switch s.value {
        case 0x3041...0x3096: return s
        case 0x30A1...0x30F6: return Unicode.Scalar(s.value - 0x60)
        case 0xFF66...0xFF9D:
            let wide = String(s).folding(options: .widthInsensitive, locale: Locale(identifier: "ja_JP"))
            guard let w = wide.unicodeScalars.first, w != s else { return nil }
            return hiragana(w)
        default: return nil
        }
    }

    /// The row of a hiragana: あ い う え お → あ, が → か, っ → た, ん → わ.
    static func kanaRow(_ h: Unicode.Scalar) -> String {
        switch h.value {
        case ...0x304A, 0x3094: return "あ"
        case ...0x3054, 0x3095, 0x3096: return "か"
        case ...0x305E: return "さ"
        case ...0x3069: return "た"
        case ...0x306E: return "な"
        case ...0x307D: return "は"
        case ...0x3082: return "ま"
        case ...0x3088: return "や"
        case ...0x308D: return "ら"
        default: return "わ"
        }
    }

    static func toHiragana(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in s.unicodeScalars {
            if (0x30A1...0x30F6).contains(scalar.value), let h = Unicode.Scalar(scalar.value - 0x60) {
                out.append(h)
            } else {
                out.append(scalar)
            }
        }
        return String(out)
    }

    static func isHan(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x3005, 0x3007, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F: return true
        default: return false
        }
    }

    /// The reading of Japanese text in hiragana, from Apple's tokenizer
    /// (romaji transcription, then romaji to hiragana). Nil where the
    /// system has no tokenizer (Linux) or no reading.
    static func reading(of text: String) -> String? {
        #if canImport(Darwin)
        let string = text as CFString
        let range = CFRange(location: 0, length: CFStringGetLength(string))
        guard let tokenizer = CFStringTokenizerCreate(kCFAllocatorDefault, string, range, kCFStringTokenizerUnitWord,
                                                      Locale(identifier: "ja_JP") as CFLocale) else { return nil }
        var latin = ""
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            if let word = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String {
                latin += word
            }
        }
        guard !latin.isEmpty else { return nil }
        let kana = NSMutableString(string: latin.lowercased())
        guard CFStringTransform(kana as CFMutableString, nil, kCFStringTransformLatinHiragana, false) else { return nil }
        return kana as String
        #else
        return nil
        #endif
    }

    // MARK: Cache

    /// Keys by title: readings take the tokenizer, and the index works out
    /// letters for every loaded title on each touch.
    private final class KeyCache: @unchecked Sendable {
        private let lock = NSLock()
        private var keys: [String: Key] = [:]

        func get(_ title: String) -> Key? {
            lock.lock()
            defer { lock.unlock() }
            return keys[title]
        }

        func set(_ key: Key, for title: String) {
            lock.lock()
            defer { lock.unlock() }
            if keys.count > 20_000 { keys.removeAll(keepingCapacity: true) }
            keys[title] = key
        }
    }

    private static let cache = KeyCache()

    // MARK: Jumping

    public enum Jump: Equatable, Sendable {
        /// Scroll to this item.
        case index(Int)
        /// The letter may be on a page that isn't loaded yet.
        case needsMore
        /// Nothing is loaded.
        case none
    }

    /// Where to jump for `letter` in `titles`, which are sorted by title
    /// (`descending` for Z–A). The first title at or past the letter (in
    /// index order) wins, so a letter with no titles lands on the next one.
    /// "#" lands on the first title under "#".
    ///
    /// Titles under "#" never count as past a letter: servers put symbols
    /// and scripts the index doesn't cover before or after the rest, and
    /// otherwise every letter after the last indexed title fell through to
    /// the end of the list. Once the indexed run is over (a "#" title
    /// follows it), a missing letter lands just past it without loading
    /// more pages. When the loaded titles end before the letter and more
    /// pages exist, returns `.needsMore`; when everything is loaded, the
    /// last item.
    ///
    /// Kavita sorts on the server, where kanji titles stay in kanji order
    /// after the kana ones rather than under their reading; the first title
    /// at or past a row still lands in that row's kana titles.
    public static func jump(to letter: String, in titles: [String], descending: Bool = false, hasMore: Bool) -> Jump {
        let target = rank(letter)
        let ranks = titles.map { key(for: $0).rank }
        if target == 0 {
            // Ascending: digits and symbols sort first, so the top.
            if !descending, !ranks.isEmpty { return .index(0) }
            if let found = ranks.firstIndex(of: 0) { return .index(found) }
        } else {
            let found = ranks.firstIndex { r in r > 0 && (descending ? r <= target : r >= target) }
            if let found { return .index(found) }
            // The indexed run is over when a "#" title follows it.
            if let lastIndexed = ranks.lastIndex(where: { $0 > 0 }), lastIndexed < ranks.count - 1 {
                return .index(lastIndexed + 1)
            }
        }
        if hasMore { return .needsMore }
        return titles.isEmpty ? .none : .index(titles.count - 1)
    }
}
