import Foundation

/// The volume and chapter numbers a Folder server's file or folder name
/// gives, and a tidy title for the chapter list (docs/FOLDERS.md,
/// "Chapter numbers").
///
/// The markers are Kavita's scanner rules plus the Korean naming rules of
/// mdownloader, which writes the folders this app reads from John's
/// library (`01화`, `01.1화`, `08-09화`, `6권 04화`, `07화 번외편`,
/// `02화 (중복 2)`):
///
/// - Volume: `Vol 1`, `Vol. 1`, `Volume 01`, `v01`, `Tome 2`, `t2`, `1권`,
///   `第1巻`.
/// - Chapter: `Ch 1`, `Ch.1`, `Chapter 1`, `c001`, `Episode 3`, `Ep 3`,
///   `#3`, `1화`, `제1화`, `1話`, `第1話`, `第三話`, `1회`, `1편`; a number
///   alone at the end of the name once the series title is taken off
///   (`Beta 001`, `Beelzebub_53`). Decimals (`10.5`) stay decimals.
/// - Ranges and lists: `c001-006`, `08-09화`, `01,02화` (first number, and
///   the last in `chapterEnd`). mdownloader's split rule: a hyphen whose
///   right side is 1 to 5 and no bigger than the left is a part, so
///   `1-2화` is chapter 1.2, as is `1화 중편` (상/전 1, 중 2, 하/후 3).
/// - Specials: `SP01`, or a special word (`Extra`, `Omake`, `Special`,
///   `Bonus`, `번외`, `외전`, `특별편`, `番外`, `おまけ`). A special has no
///   release number (`releaseNumber`), so it's never taken for another
///   release of a chapter; a number written with a marker ("07화 번외편")
///   still places it after that chapter.
/// - Four-digit years in brackets (`(2019)`), tags without digits
///   (`[Digital]`) and a copy marker (`(중복 2)`) never give numbers.
public struct FolderChapterName: Equatable, Sendable {
    public var volume: Double?
    public var chapter: Double?
    /// The last chapter of a range or list ("08-09화" → 9).
    public var chapterEnd: Double?
    public var isSpecial = false
    /// With no chapter found: the other numbers outside brackets, one of
    /// which may be the chapter's ("v2 012 - The Pier").
    var otherNumbers: [Double] = []
    /// The name with the series title and digit-free tags taken off, or,
    /// when only Latin markers and numbers are left, "Volume 1 · Chapter 3".
    public var title = ""

    public var hasNumbers: Bool { volume != nil || chapter != nil }

    /// The chapter's own number for release matching and trackers: none
    /// for a special.
    public var releaseNumber: Double? { isSpecial ? nil : chapter }

    /// `trailingNumber: false` reads a server's chapter title: a number at
    /// the end after other words ("Level 99") isn't the chapter, but a
    /// title that is only a number ("12") is.
    public init(_ name: String, seriesTitle: String? = nil, trailingNumber: Bool = true) {
        var text = Self.collapse(NaturalSort.droppingTags(name))
        // Copies (mdownloader's "(중복 2)") read like the chapter they copy.
        var copyMark = ""
        if let r = text.range(of: #"\s*\(\s*중복\s*\d+\s*\)\s*$"#, options: .regularExpression) {
            copyMark = " " + text[r].trimmingCharacters(in: .whitespaces)
            text = String(text[..<r.lowerBound])
        }
        // A name that is only the series title ("Mob Psycho 100.cbz") has
        // no chapter number in it, whatever digits the title holds.
        let isJustTheTitle = seriesTitle.map { Self.collapse(NaturalSort.droppingTags($0))
            .compare(text, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame } ?? false
        text = Self.droppingSeriesTitle(text, seriesTitle)
        let cleaned = text
        // Years and other bracketed numbers that aren't volumes or chapters.
        var work = text.replacingOccurrences(of: #"[\(\[\{]\s*(19|20)\d{2}\s*[\)\]\}]"#, with: " ",
                                             options: .regularExpression)
        work = Self.applyingPartWords(work)

        if let m = Self.firstMatch(Self.volumeLatin, in: work) ?? Self.firstMatch(Self.volumeCJK, in: work) {
            volume = Self.number(m.groups[0])
            work.replaceSubrange(m.range, with: " ")
        }
        let special = Self.firstMatch(Self.spMarker, in: work) != nil
            || work.range(of: Self.specialWords, options: [.regularExpression, .caseInsensitive]) != nil
        if let m = Self.firstMatch(Self.chapterCJK, in: work) ?? Self.firstMatch(Self.chapterLatin, in: work) {
            let korean = m.groups.count > 2
            setChapter(m.groups[0] ?? "", end: m.groups[1], list: korean ? m.groups[2] : nil, splitsParts: korean)
            work.replaceSubrange(m.range, with: " ")
        } else if let m = Self.firstMatch(Self.chapterKanji, in: work), let kanji = m.groups[0],
                  let n = NaturalSort.kanjiNumber(Array(kanji)) {
            chapter = Double(n)
        } else if !special, !isJustTheTitle, trailingNumber || Self.number(work) != nil,
                  let m = Self.firstMatch(Self.bareNumber, in: Self.droppingBrackets(work)) {
            setChapter(m.groups[0] ?? "", end: m.groups[1], list: nil, splitsParts: false)
        }
        if chapter == nil {
            otherNumbers = Self.droppingBrackets(work).split { !$0.isNumber && $0 != "." }.compactMap { Self.number(String($0)) }
        }
        // A special keeps a number it's written with ("07화 번외편", the
        // extra of chapter 7) for ordering, but never as a release number.
        isSpecial = special
        title = Self.title(cleaned: cleaned, volume: volume, chapter: chapter, chapterEnd: chapterEnd) + copyMark
    }

    private mutating func setChapter(_ first: String, end: String?, list: String?, splitsParts: Bool) {
        guard let a = Self.number(first) else { return }
        chapter = a
        if let end, let b = Self.number(end) {
            // mdownloader: "1-2화" is part 2 of chapter 1 (a right side of 1
            // to 5), "08-09화" a range; its own folders are already written
            // "01.2화" and "08-09화", zero-padded.
            if splitsParts, b >= 1, b <= 5, b == b.rounded(), a == a.rounded(), !first.hasPrefix("0") {
                chapter = Double("\(Int(a)).\(Int(b))")
            } else if b > a {
                chapterEnd = b
            }
        }
        if let list, let last = list.split(separator: ",").last.flatMap({ Self.number(String($0)) }), last > a {
            chapterEnd = last
        }
    }

    // MARK: Patterns

    private static let num = #"(\d+(?:\.\d+)?)"#
    static let volumeLatin = #"(?i)(?:^|[^a-z0-9])(?:volume|vol|tome|v|t)\.?\s*"# + num + #"(?![a-z0-9])"#
    static let volumeCJK = #"(?:第\s*)?"# + num + #"\s*(?:권|巻|卷)"#
    static let chapterLatin = #"(?i)(?:^|[^a-z0-9])(?:chapter|chap|ch|episode|ep|c|e|#)\.?\s*"# + num
        + #"(?:\s*[-~]\s*"# + num + #")?(?![a-z0-9])"#
    static let chapterCJK = #"(?:제|第)?\s*"# + num + #"(?:\s*[-~]\s*"# + num + #")?((?:\s*,\s*\d+(?:\.\d+)?)*)\s*(?:화|話|话|회|回|편|章)"#
    static let chapterKanji = #"第\s*([〇零一二三四五六七八九十百千]+)\s*[話话回章]"#
    static let spMarker = #"(?i)(?:^|[^a-z0-9])sp\s*\d+"#
    static let specialWords = #"(?:^|[^a-z])(?:omake|extras?|specials?|bonus|side\s*story)(?![a-z])|번외|외전|특별편|番外|おまけ|特別編"#
    /// A number (or range) alone at the end: "001", "Beta 001", "53".
    static let bareNumber = #"(?:^|[^\d.])"# + num + #"(?:\s*[-~]\s*"# + num + #")?\s*(?:end|fin|final|完)?\s*$"#

    struct Match {
        var range: Range<String.Index>
        var groups: [String?]
    }

    static func firstMatch(_ pattern: String, in text: String) -> Match? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(m.range, in: text) else { return nil }
        let groups: [String?] = (1..<max(1, m.numberOfRanges)).map { i in
            Range(m.range(at: i), in: text).map { String(text[$0]) }
        }
        return Match(range: range, groups: groups.isEmpty ? [nil] : groups)
    }

    static func number(_ s: String?) -> Double? {
        // Full-width digits ("第３巻") read as their ASCII digits.
        let ascii = s?.map { $0.wholeNumberValue.map(String.init) ?? String($0) }.joined()
        guard let ascii, let d = Double(ascii.trimmingCharacters(in: .whitespaces)), d.isFinite, d >= 0, d < 100_000 else { return nil }
        return d
    }

    // MARK: Text

    static func collapse(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    static func droppingBrackets(_ s: String) -> String {
        s.replacingOccurrences(of: #"[\(\[\{【（][^\)\]\}】）]*[\)\]\}】）]"#, with: " ", options: .regularExpression)
    }

    /// "Alpha Saga v01" in "Alpha Saga" → "v01". Kept whole when nothing
    /// would be left, or when the title runs on into a longer word
    /// ("Alphabet" in "Alpha").
    static func droppingSeriesTitle(_ text: String, _ series: String?) -> String {
        guard let series else { return text }
        let title = collapse(NaturalSort.droppingTags(series))
        guard !title.isEmpty, let r = text.range(of: title, options: [.anchored, .caseInsensitive, .diacriticInsensitive])
        else { return text }
        if r.upperBound < text.endIndex {
            let next = text[r.upperBound]
            if next.isLetter || next.isNumber { return text }
        }
        let rest = text[r.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " -_.:–—·,"))
        return rest.isEmpty ? text : rest
    }

    /// mdownloader's part words: "1화 상편" → "1-1화", "1화 (하)" → "1-3화".
    static func applyingPartWords(_ s: String) -> String {
        let parts: [String: Int] = ["전": 1, "전편": 1, "상": 1, "상편": 1, "중": 2, "중편": 2,
                                    "후": 3, "후편": 3, "하": 3, "하편": 3]
        guard let m = firstMatch(#"(\d+)\s*화?\s*[\(\[]?\s*(전편|상편|중편|후편|하편|전|상|중|후|하)\s*[\)\]]?\s*$"#, in: s),
              let base = m.groups[0], let word = m.groups[1], let part = parts[word] else { return s }
        var out = s
        out.replaceSubrange(m.range, with: "\(base)-\(part)화")
        return out
    }

    static func format(_ d: Double) -> String { String(format: "%g", d) }

    /// "Volume 1 · Chapter 3" when the name is only Latin markers and
    /// numbers ("v01 c003", "Ch.12", "001"), else the cleaned name.
    static func title(cleaned: String, volume: Double?, chapter: Double?, chapterEnd: Double?) -> String {
        guard volume != nil || chapter != nil else { return cleaned.isEmpty ? "" : cleaned }
        let markerless = droppingBrackets(cleaned)
            .replacingOccurrences(of: #"(?i)\b(volume|vol|tome|chapter|chap|ch|episode|ep|v|t|c|e)\b\.?"#, with: " ",
                                  options: .regularExpression)
            .replacingOccurrences(of: #"(?i)(?<![a-z])(v|t|c|e)(?=\d)"#, with: " ", options: .regularExpression)
        guard !markerless.contains(where: { $0.isLetter }) else { return cleaned }
        var parts: [String] = []
        if let volume { parts.append("Volume \(format(volume))") }
        if let chapter {
            parts.append("Chapter " + format(chapter) + (chapterEnd.map { "–" + format($0) } ?? ""))
        }
        return parts.joined(separator: " · ")
    }
}
