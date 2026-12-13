import Foundation

/// The app's own list of genres. Servers disagree on what is a genre and
/// what is a tag: Suwayomi has one `genre` list holding both ("Romance" next
/// to "Office Workers"), Kavita and Komga keep two lists that people fill in
/// differently. So the app decides: a name on this list (or one of its
/// aliases, in English, Japanese or Korean) is a Genre whichever field the
/// server put it in, and every other name is a Tag. John, 2026-12-05 (D1).
///
/// Names are matched with `LibraryFilter.fold` (case, accents and width
/// ignored) after dropping spaces, hyphens, underscores and dots, so
/// "Sci-Fi", "sci fi" and "SciFi" are one name.
public enum GenreVocabulary {
    /// What a name is in the app's model.
    public enum Kind: Int, Comparable, Sendable {
        case genre = 0
        case demographic = 1
        case tag = 2

        public static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public struct Entry: Hashable, Sendable {
        /// The name the app shows when it groups names itself.
        public let name: String
        public let kind: Kind
        /// Other spellings, translations and server variants.
        public let aliases: [String]
    }

    /// The standard manga genres (the ones MangaDex and AniList both treat as
    /// genres, plus a few common ones), then the four demographics. Themes
    /// such as "Time Travel" or "Office Workers" stay tags.
    public static let entries: [Entry] = [
        .init(name: "Action", kind: .genre, aliases: ["アクション", "액션"]),
        .init(name: "Adventure", kind: .genre, aliases: ["冒険", "アドベンチャー", "모험", "어드벤처"]),
        .init(name: "Comedy", kind: .genre, aliases: ["Humor", "Humour", "Gag", "コメディ", "ギャグ", "코미디", "개그"]),
        .init(name: "Drama", kind: .genre, aliases: ["ドラマ", "드라마"]),
        .init(name: "Fantasy", kind: .genre, aliases: ["ファンタジー", "판타지"]),
        .init(name: "Horror", kind: .genre, aliases: ["ホラー", "호러", "공포"]),
        .init(name: "Mystery", kind: .genre, aliases: ["ミステリー", "推理", "Detective", "探偵", "미스터리", "추리", "탐정"]),
        .init(name: "Romance", kind: .genre, aliases: ["Romantic", "恋愛", "ラブコメ", "로맨스", "연애"]),
        .init(name: "Sci-Fi", kind: .genre, aliases: ["Science Fiction", "SF", "Sci Fi", "SciFi", "공상과학"]),
        .init(name: "Slice of Life", kind: .genre, aliases: ["Everyday Life", "日常", "일상"]),
        .init(name: "Sports", kind: .genre, aliases: ["Sport", "スポーツ", "스포츠"]),
        .init(name: "Supernatural", kind: .genre, aliases: ["Paranormal", "超常", "초자연"]),
        .init(name: "Thriller", kind: .genre, aliases: ["Suspense", "サスペンス", "スリラー", "스릴러", "서스펜스"]),
        .init(name: "Historical", kind: .genre, aliases: ["History", "歴史", "時代劇", "역사", "사극"]),
        .init(name: "Isekai", kind: .genre, aliases: ["異世界", "이세계"]),
        .init(name: "Mecha", kind: .genre, aliases: ["Robots", "ロボット", "メカ", "메카"]),
        .init(name: "Psychological", kind: .genre, aliases: ["Psychology", "心理", "심리"]),
        .init(name: "School Life", kind: .genre, aliases: ["School", "学園", "学校", "학원", "학교"]),
        .init(name: "Martial Arts", kind: .genre, aliases: ["Wuxia", "Murim", "武術", "格闘", "무협", "무술"]),
        .init(name: "Music", kind: .genre, aliases: ["音楽", "음악"]),
        .init(name: "Cooking", kind: .genre, aliases: ["Gourmet", "Food", "グルメ", "料理", "요리"]),
        .init(name: "Crime", kind: .genre, aliases: ["犯罪", "범죄"]),
        .init(name: "Tragedy", kind: .genre, aliases: ["悲劇", "비극"]),
        .init(name: "Medical", kind: .genre, aliases: ["医療", "의료"]),
        .init(name: "Military", kind: .genre, aliases: ["War", "戦争", "ミリタリー", "전쟁", "밀리터리"]),
        .init(name: "Magical Girls", kind: .genre, aliases: ["Mahou Shoujo", "Magical Girl", "魔法少女", "마법소녀"]),
        .init(name: "Superhero", kind: .genre, aliases: ["Superheroes", "Super Hero", "ヒーロー", "슈퍼히어로"]),
        .init(name: "Philosophical", kind: .genre, aliases: ["Philosophy", "哲学", "철학"]),
        .init(name: "Boys' Love", kind: .genre, aliases: ["BL", "Yaoi", "Shounen Ai", "ボーイズラブ", "BL(보이즈러브)"]),
        .init(name: "Girls' Love", kind: .genre, aliases: ["GL", "Yuri", "Shoujo Ai", "百合", "백합"]),
        .init(name: "Shounen", kind: .demographic, aliases: ["Shonen", "Shōnen", "少年", "소년"]),
        .init(name: "Shoujo", kind: .demographic, aliases: ["Shojo", "Shōjo", "少女", "소녀"]),
        .init(name: "Seinen", kind: .demographic, aliases: ["青年", "청년"]),
        .init(name: "Josei", kind: .demographic, aliases: ["女性", "여성"]),
    ]

    private static let index: [String: Entry] = {
        var out: [String: Entry] = [:]
        for entry in entries {
            for name in [entry.name] + entry.aliases {
                let key = key(name)
                precondition(out[key] == nil || out[key] == entry, "\(name) is listed twice")
                out[key] = entry
            }
        }
        return out
    }()

    /// The matching key for a name: folded, with spaces, hyphens,
    /// underscores and dots removed.
    public static func key(_ name: String) -> String {
        let separators: Set<Character> = [" ", "-", "_", ".", "・", "　"]
        return String(LibraryFilter.fold(name).filter { !separators.contains($0) })
    }

    /// The vocabulary entry for a name, if it is a known genre or demographic.
    public static func entry(for name: String) -> Entry? {
        index[key(name)]
    }

    /// Genre, demographic or tag.
    public static func kind(of name: String) -> Kind {
        entry(for: name)?.kind ?? .tag
    }

    /// The app's name for a known genre ("SF" is "Sci-Fi"); other names
    /// trimmed but otherwise as the server spelled them.
    public static func displayName(_ name: String) -> String {
        entry(for: name)?.name ?? name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A series' genres and tags as one chip list: each name once (an alias
    /// of a name already listed is dropped), genres first, then
    /// demographics, then tags, each group in the server's order. Names keep
    /// the server's spelling so taps still match the server's filters.
    public static func chipOrder<S: Sequence>(_ names: S) -> [String] where S.Element == String {
        var seen = Set<String>()
        var picked: [(kind: Kind, offset: Int, name: String)] = []
        for (offset, raw) in names.enumerated() {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let entry = entry(for: name)
            guard seen.insert(entry.map { "=" + $0.name } ?? key(name)).inserted else { continue }
            picked.append((entry?.kind ?? .tag, offset, name))
        }
        return picked.sorted { ($0.kind, $0.offset) < ($1.kind, $1.offset) }.map(\.name)
    }
}
