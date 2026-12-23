import Foundation

/// The writing system a book is set in. Fonts are chosen per script: a
/// Latin serif has no Japanese, Korean or Chinese characters, so a
/// Japanese book set in "Serif" used to fall back to the system's gothic
/// (John, 2026-12-04: "serif, sans serif only works on english").
public enum BookScript: String, Codable, CaseIterable, Sendable, Identifiable {
    /// English and other alphabetic languages (Latin, Greek, Cyrillic),
    /// shown as "Western" like the system's font menus.
    case latin
    case japanese
    case korean
    case chineseSimplified
    case chineseTraditional

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .latin: return "Western"
        case .japanese: return "Japanese"
        case .korean: return "Korean"
        case .chineseSimplified: return "Simplified Chinese"
        case .chineseTraditional: return "Traditional Chinese"
        }
    }

    /// BCP 47 tag set on the text, so characters shared by Chinese,
    /// Japanese and Korean are drawn in the right regional form.
    public var languageTag: String {
        switch self {
        case .latin: return "en"
        case .japanese: return "ja"
        case .korean: return "ko"
        case .chineseSimplified: return "zh-Hans"
        case .chineseTraditional: return "zh-Hant"
        }
    }

    public var isCJK: Bool { self != .latin }

    /// Words are set apart by spaces (Western languages and Korean), so
    /// Word Spacing does something. Japanese and Chinese run words together.
    public var spacesWords: Bool { self == .latin || self == .korean }

    /// From a book's declared language (EPUB `dc:language`): "ja",
    /// "ko-KR", "zh-TW", "zh-Hant", "en-US". Nil when empty.
    public init?(languageTag tag: String) {
        let t = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "_", with: "-")
        guard !t.isEmpty, t != "und" else { return nil }
        let parts = t.split(separator: "-").map(String.init)
        switch parts[0] {
        case "ja", "jpn": self = .japanese
        case "ko", "kor": self = .korean
        case "zh", "zho", "chi", "cmn", "yue":
            let rest = Set(parts.dropFirst())
            if parts[0] == "yue" || !rest.isDisjoint(with: ["hant", "tw", "hk", "mo"]) {
                self = .chineseTraditional
            } else {
                self = .chineseSimplified
            }
        default: self = .latin
        }
    }

    /// Guesses the script from a sample of the book's text. Nil when there
    /// is too little text to tell (a cover page).
    ///
    /// Japanese mixes kana with kanji; Korean is mostly hangul; Chinese is
    /// all Han, told apart as Simplified or Traditional by common
    /// characters that differ between the two.
    public static func detect(in text: String, sampleLimit: Int = 20_000) -> BookScript? {
        var kana = 0, hangul = 0, han = 0, alphabetic = 0
        var simplified = 0, traditional = 0
        var seen = 0
        for scalar in text.unicodeScalars {
            guard seen < sampleLimit else { break }
            let v = scalar.value
            switch v {
            case 0x3040...0x309F, 0x30A0...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9D:
                kana += 1
            case 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F:
                hangul += 1
            case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF:
                han += 1
                if simplifiedOnly.contains(scalar) { simplified += 1 }
                if traditionalOnly.contains(scalar) { traditional += 1 }
            default:
                guard scalar.properties.isAlphabetic else { continue }
                if v < 0x0250 || (0x0370...0x052F).contains(v) { alphabetic += 1 } else { continue }
            }
            seen += 1
        }
        let cjk = kana + hangul + han
        guard cjk + alphabetic >= 20 else { return nil }
        // Mostly letters with the odd quoted name in CJK: still Latin.
        if Double(cjk) < Double(cjk + alphabetic) * 0.3 { return .latin }
        if hangul >= max(1, cjk / 3) { return .korean }
        // Japanese prose is a third or more kana; Chinese has none.
        if Double(kana) >= Double(kana + han) * 0.05 { return .japanese }
        return traditional > simplified ? .chineseTraditional : .chineseSimplified
    }

    private static let simplifiedOnly = Set("们这说个时国会为对还过发学没现经开见问关长东车门马书让认话请爱听头从动样".unicodeScalars)
    private static let traditionalOnly = Set("們這說個時國會為對還過發學沒現經開見問關長東車門馬書讓認話請愛聽頭從動樣".unicodeScalars)
}

/// One font the book reader offers for a script. MangaCore only names
/// them; the app checks which are on the device (`BookFontLibrary`).
public struct BookTypeface: Hashable, Sendable, Identifiable {
    public enum Source: Hashable, Sendable {
        /// The system font (San Francisco), or its serif design (New York).
        case system(serif: Bool)
        /// An installed font family, by family name.
        case family(String)
        /// A font iOS downloads on request (Apple's downloadable system
        /// fonts). `postScriptNames` are the faces to fetch.
        case downloadable(family: String, postScriptNames: [String])
        /// A font that ships inside the app (`App/Resources/Fonts`, each
        /// with its OFL licence text there), registered on first use.
        case bundled(family: String, files: [String])
    }

    public let id: String
    public let title: String
    public let source: Source

    public init(_ id: String, _ title: String, _ source: Source) {
        self.id = id
        self.title = title
        self.source = source
    }

    public var familyName: String? {
        switch source {
        case .system: return nil
        case .family(let name), .downloadable(let name, _), .bundled(let name, _): return name
        }
    }

    public var bundledFiles: [String] {
        if case .bundled(_, let files) = source { return files }
        return []
    }

    public var isDownloadable: Bool {
        if case .downloadable = source { return true }
        return false
    }

    /// The fonts offered for a script, in menu order. The first one the
    /// device has is the default when nothing was picked. Japanese and
    /// Korean lead with the fonts the app ships (John's picks, 2026-12-06),
    /// then the system's own.
    public static func choices(for script: BookScript) -> [BookTypeface] {
        switch script {
        case .latin:
            return [
                BookTypeface("serif", "Serif", .system(serif: true)),
                BookTypeface("sans", "Sans Serif", .system(serif: false)),
                BookTypeface("georgia", "Georgia", .family("Georgia")),
                BookTypeface("charter", "Charter", .family("Charter")),
                BookTypeface("baskerville", "Baskerville", .family("Baskerville")),
                BookTypeface("avenir", "Avenir Next", .family("Avenir Next")),
            ]
        case .japanese:
            return [
                BookTypeface("ja.koburi", "Koburi Mincho",
                             .bundled(family: "GenEi Koburi Mincho v6", files: ["GenEiKoburiMin6-R.ttf"])),
                BookTypeface("ja.shippori", "Shippori Mincho",
                             .bundled(family: "Shippori Mincho B1",
                                      files: ["ShipporiMinchoB1-Regular.ttf", "ShipporiMinchoB1-Bold.ttf"])),
                BookTypeface("ja.zenOld", "Zen Old Mincho",
                             .bundled(family: "Zen Old Mincho", files: ["ZenOldMincho-Regular.ttf", "ZenOldMincho-Bold.ttf"])),
                // The app's UI fonts (App/Fonts, iPhone and iPad only):
                // listed where the device has them (John, 2026-12-08).
                BookTypeface("ja.zenKaku", "Zen Kaku Gothic", .family("Zen Kaku Gothic New")),
                BookTypeface("ja.mincho", "Hiragino Mincho", .family("Hiragino Mincho ProN")),
                BookTypeface("ja.gothic", "Gothic", .family("Hiragino Sans")),
                BookTypeface("ja.maru", "Maru Gothic", .family("Hiragino Maru Gothic ProN")),
                BookTypeface("ja.klee", "Klee", .downloadable(family: "Klee", postScriptNames: ["Klee-Medium", "Klee-Demibold"])),
            ]
        case .korean:
            return [
                BookTypeface("ko.nanumMyeongjo", "Nanum Myeongjo",
                             .bundled(family: "NanumMyeongjo", files: ["NanumMyeongjo-Regular.ttf", "NanumMyeongjo-Bold.ttf"])),
                BookTypeface("ko.maruBuri", "MaruBuri",
                             .bundled(family: "MaruBuri", files: ["MaruBuri-Regular.ttf", "MaruBuri-Bold.ttf"])),
                BookTypeface("ko.ridiBatang", "RIDIBatang", .bundled(family: "RIDIBatang", files: ["RIDIBatang.otf"])),
                BookTypeface("ko.pretendard", "Pretendard", .family("Pretendard")),
                BookTypeface("ko.gothic", "Gothic", .family("Apple SD Gothic Neo")),
                BookTypeface("ko.myeongjo", "AppleMyungjo", .downloadable(family: "AppleMyungjo", postScriptNames: ["AppleMyungjo"])),
                BookTypeface("ko.nanumGothic", "Nanum Gothic",
                             .downloadable(family: "Nanum Gothic", postScriptNames: ["NanumGothic", "NanumGothicBold"])),
            ]
        case .chineseSimplified:
            return [
                BookTypeface("zhs.hei", "Hei", .family("PingFang SC")),
                BookTypeface("zhs.song", "Song", .downloadable(family: "Songti SC",
                                                               postScriptNames: ["STSongti-SC-Regular", "STSongti-SC-Bold"])),
                BookTypeface("zhs.kai", "Kai", .downloadable(family: "Kaiti SC",
                                                             postScriptNames: ["STKaitiSC-Regular", "STKaitiSC-Bold"])),
            ]
        case .chineseTraditional:
            return [
                BookTypeface("zht.hei", "Hei", .family("PingFang TC")),
                BookTypeface("zht.song", "Song", .downloadable(family: "Songti TC",
                                                               postScriptNames: ["STSongti-TC-Regular", "STSongti-TC-Bold"])),
                BookTypeface("zht.kai", "Kai", .downloadable(family: "Kaiti TC",
                                                             postScriptNames: ["STKaitiTC-Regular", "STKaitiTC-Bold"])),
            ]
        }
    }

    public static func choice(id: String, for script: BookScript) -> BookTypeface? {
        choices(for: script).first { $0.id == id }
    }

    /// The face block quotes are set in, when the script has one: Korean
    /// quotes in Gowun Batang (John, 2026-12-06: for quotes only).
    public static func quoteTypeface(for script: BookScript) -> BookTypeface? {
        switch script {
        case .korean:
            return BookTypeface("ko.gowunBatang", "Gowun Batang",
                                .bundled(family: "Gowun Batang", files: ["GowunBatang-Regular.ttf", "GowunBatang-Bold.ttf"]))
        default:
            return nil
        }
    }

    /// Every font file the app ships, once each, for registering them.
    public static var allBundledFiles: [String] {
        let faces = BookScript.allCases.flatMap { choices(for: $0) + [quoteTypeface(for: $0)].compactMap { $0 } }
        var seen = Set<String>()
        return faces.flatMap(\.bundledFiles).filter { seen.insert($0).inserted }
    }
}

/// Text colors a reader can pick instead of the theme's own. Each is
/// offered only on the themes it reads well on (at least 7:1, the AAA
/// level for body text, so long reading stays comfortable).
public struct BookTextColor: Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    /// sRGB components, 0...1.
    public let red: Double, green: Double, blue: Double

    public init(_ id: String, _ title: String, _ red: Double, _ green: Double, _ blue: Double) {
        self.id = id
        self.title = title
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// "Theme": the theme's own text color.
    public static let themeID = "theme"

    public static let all: [BookTextColor] = [
        BookTextColor("black", "Black", 0, 0, 0),
        BookTextColor("charcoal", "Charcoal", 0.2, 0.2, 0.2),
        BookTextColor("brown", "Brown", 0.33, 0.21, 0.11),
        BookTextColor("navy", "Navy", 0.1, 0.16, 0.36),
        BookTextColor("forest", "Forest", 0.09, 0.27, 0.17),
        BookTextColor("white", "White", 1, 1, 1),
        BookTextColor("silver", "Silver", 0.72, 0.72, 0.72),
        // The brand's Warm Ivory (#FFF1E1), so the app has one ivory.
        BookTextColor("cream", "Cream", 1, 0.945, 0.882),
        BookTextColor("amber", "Amber", 0.98, 0.75, 0.42),
        BookTextColor("mint", "Mint", 0.66, 0.86, 0.74),
    ]

    public static func color(id: String) -> BookTextColor? { all.first { $0.id == id } }

    /// The colors that read well on a theme's page, in menu order.
    public static func choices(for theme: BookTheme) -> [BookTextColor] {
        all.filter { contrast($0.rgb, theme.backgroundRGB) >= 7 }
    }

    public var rgb: (Double, Double, Double) { (red, green, blue) }

    /// WCAG 2 contrast ratio between two sRGB colors.
    public static func contrast(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
        func channel(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        func luminance(_ c: (Double, Double, Double)) -> Double {
            0.2126 * channel(c.0) + 0.7152 * channel(c.1) + 0.0722 * channel(c.2)
        }
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}

extension BookTheme {
    /// The page color (sRGB). The app's `backgroundColor` is built from it.
    public var backgroundRGB: (Double, Double, Double) {
        switch self {
        case .black: return (0, 0, 0)
        case .dark: return (0.07, 0.07, 0.07)
        case .gray: return (0.22, 0.22, 0.22)
        case .sepia: return (0.96, 0.92, 0.83)
        case .light: return (0.98, 0.98, 0.98)
        }
    }

    /// The theme's own text color (sRGB).
    public var textRGB: (Double, Double, Double) {
        switch self {
        case .black: return (0.8, 0.8, 0.8)
        case .dark: return (0.86, 0.86, 0.86)
        case .gray: return (0.92, 0.92, 0.92)
        case .sepia: return (0.27, 0.2, 0.13)
        case .light: return (0.1, 0.1, 0.1)
        }
    }
}
