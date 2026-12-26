import Foundation

/// Release groups (scanlation teams) of a series' chapters, and the
/// chapter list for the one the person picks (docs/RELEASE_GROUPS.md).
///
/// A series fetched from MangaDex through Suwayomi often has chapters from
/// several teams, and the same chapter number from more than one. Picking a
/// team shows and reads only its chapters; where it has no release of a
/// chapter number, another team's fills the gap (unless Fill Gaps is off),
/// so reading carries on instead of skipping the chapter.
public struct ReleaseGroup: Hashable, Identifiable, Sendable {
    public var name: String
    /// Chapters this group released in the series.
    public var count: Int
    public var id: String { name }

    public init(name: String, count: Int) {
        self.name = name
        self.count = count
    }

    /// "Kizen Manga (87)"
    public var menuTitle: String { "\(name) (\(count))" }
}

/// Which release a series reads: every chapter (`group` nil, the default),
/// or one group's, with gaps filled from others or not.
public struct ReleaseChoice: Hashable, Sendable {
    /// Nil: All Releases.
    public var group: String?
    public var fillsGaps: Bool

    public init(group: String? = nil, fillsGaps: Bool = true) {
        self.group = group
        self.fillsGaps = fillsGaps
    }

    public static let all = ReleaseChoice()
}

public enum ReleaseGroups {
    /// MangaDex names a chapter with no credited team after its uploader
    /// ("Uploaded by somebody"). Shown on the row, but not offered as a
    /// release to pick: it's one person's one-off, not a team.
    public static func isUploaderLabel(_ name: String) -> Bool {
        name.lowercased().hasPrefix("uploaded by ")
    }

    /// The chapter's group, trimmed; nil when the server gives none.
    public static func name(of chapter: Chapter) -> String? {
        guard let raw = chapter.group?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        return raw
    }

    /// Where two chapters are the same chapter from different groups:
    /// the server's chapter number. Nil (unknown, or a negative "no
    /// number" from Suwayomi) never matches another chapter.
    static func key(of chapter: Chapter) -> Double? {
        guard let n = chapter.chapterNumber, n >= 0, n.isFinite else { return nil }
        return n
    }
}

public extension ReleaseGroups {
    /// The teams a person can pick in `chapters`, most chapters first
    /// (then by name). Empty unless there are two or more, so the Release
    /// menu only appears where there's a choice.
    static func groups(in chapters: [Chapter]) -> [ReleaseGroup] {
        var counts: [String: Int] = [:]
        for chapter in chapters {
            guard let name = name(of: chapter), !isUploaderLabel(name) else { continue }
            counts[name, default: 0] += 1
        }
        guard counts.count > 1 else { return [] }
        return counts.map { ReleaseGroup(name: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The choice as it applies to `chapters`: a group they no longer have
    /// (or chapters from one team) reads as All Releases.
    static func resolved(_ choice: ReleaseChoice, in chapters: [Chapter]) -> ReleaseChoice {
        guard let group = choice.group, groups(in: chapters).contains(where: { $0.name == group }) else {
            return ReleaseChoice(group: nil, fillsGaps: choice.fillsGaps)
        }
        return choice
    }

    /// The chapters to show and read for `choice`, in their reading order.
    ///
    /// All Releases: every chapter, duplicates included (each row names its
    /// group). One group: its chapters, plus, with `fillsGaps`, one
    /// chapter from another group for each chapter number the group never
    /// released (the group with the most chapters wins, then the earliest
    /// in reading order). Other groups' chapters with no number (specials,
    /// extras) fill in too, since there's no telling whether the group has
    /// them.
    static func chapters(_ chapters: [Chapter], for choice: ReleaseChoice) -> [Chapter] {
        guard let group = resolved(choice, in: chapters).group else { return chapters }
        let mine = chapters.filter { name(of: $0) == group }
        guard choice.fillsGaps else { return mine }
        let covered = Set(mine.compactMap(key(of:)))
        let rank = Dictionary(uniqueKeysWithValues: groups(in: chapters).enumerated().map { ($0.element.name, $0.offset) })
        // The best other release of each missing number.
        var fill: [Double: (id: String, rank: Int)] = [:]
        for chapter in chapters where name(of: chapter) != group {
            guard let key = key(of: chapter), !covered.contains(key) else { continue }
            let r = name(of: chapter).flatMap { rank[$0] } ?? Int.max
            if let best = fill[key], best.rank <= r { continue }
            fill[key] = (chapter.id, r)
        }
        let fillIDs = Set(fill.values.map(\.id))
        return chapters.filter { chapter in
            if name(of: chapter) == group { return true }
            guard key(of: chapter) != nil else { return true }
            return fillIDs.contains(chapter.id)
        }
    }
}

public extension SeriesDetail {
    /// Every group label on the chapters, uploader labels included.
    var groupLabels: Set<String> {
        Set(chapters.compactMap(ReleaseGroups.name(of:)))
    }

    /// Whether chapter rows name their group: only with two or more labels
    /// (a single-team series would repeat one name on every row).
    var showsChapterGroups: Bool { groupLabels.count > 1 }

    /// See `ReleaseGroups.groups(in:)`.
    var releaseGroups: [ReleaseGroup] { ReleaseGroups.groups(in: chapters) }

    /// The same detail showing only `choice`'s chapters: what the series
    /// page lists and Continue picks from.
    func filtered(by choice: ReleaseChoice) -> SeriesDetail {
        var d = self
        d.chapters = ReleaseGroups.chapters(chapters, for: choice)
        return d
    }
}

/// "Next chapter is from Anonymous Scanlations": the heads-up where reading
/// moves from one group's chapter to another's, while one release is picked.
public enum ReleaseHandoff {
    /// The note for going from `current` to `next`, or nil when they're
    /// from the same group, or no group is picked (All Releases mixes
    /// groups all the time, and every row already names its own).
    public static func note(from current: Chapter, to next: Chapter?, picked group: String?) -> String? {
        guard group != nil, let next, let nextGroup = ReleaseGroups.name(of: next),
              ReleaseGroups.name(of: current) != nextGroup else { return nil }
        return "Next chapter is from \(nextGroup)"
    }
}

/// A profile's release choices: Fill Gaps from Other Releases' default
/// (on), and each series' picked group and own Fill Gaps. Saved in
/// `ProfileData.releases`; there's no default group, since group names
/// belong to one series.
public struct ReleasePreferences: Codable, Hashable, Sendable {
    /// Nil: on.
    public var fillsGaps: Bool?
    /// Picked group per series, keyed by `SeriesRef.storageKey`. Missing:
    /// All Releases.
    public var groups: [String: String]
    /// Per-series Fill Gaps, keyed by `SeriesRef.storageKey`.
    public var fillsGapsOverrides: [String: Bool]

    public init(fillsGaps: Bool? = nil, groups: [String: String] = [:], fillsGapsOverrides: [String: Bool] = [:]) {
        self.fillsGaps = fillsGaps
        self.groups = groups
        self.fillsGapsOverrides = fillsGapsOverrides
    }

    enum CodingKeys: String, CodingKey { case fillsGaps, groups, fillsGapsOverrides }

    /// Tolerant (docs/UPGRADE_SAFETY.md): a bad entry costs that entry.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fillsGaps = c.tolerant(.fillsGaps)
        groups = c.tolerantDictionary(.groups)
        fillsGapsOverrides = c.tolerantDictionary(.fillsGapsOverrides)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(fillsGaps, forKey: .fillsGaps)
        if !groups.isEmpty { try c.encode(groups, forKey: .groups) }
        if !fillsGapsOverrides.isEmpty { try c.encode(fillsGapsOverrides, forKey: .fillsGapsOverrides) }
    }

    public var isEmpty: Bool { fillsGaps == nil && groups.isEmpty && fillsGapsOverrides.isEmpty }
}

/// Fill Gaps for one series: its own choice or the profile's default.
public struct FillGapsChoice: Equatable, Sendable {
    public var value: Bool
    public var isOverride: Bool
    public var profileDefault: Bool
}

public extension AppState {
    func fillsReleaseGapsDefault(profile: UUID) -> Bool {
        profileData[profile.uuidString]?.releases?.fillsGaps ?? true
    }

    func fillsReleaseGaps(for ref: SeriesRef, profile: UUID) -> FillGapsChoice {
        let prefs = profileData[profile.uuidString]?.releases
        let fallback = prefs?.fillsGaps ?? true
        if let own = prefs?.fillsGapsOverrides[ref.storageKey] {
            return FillGapsChoice(value: own, isOverride: true, profileDefault: fallback)
        }
        return FillGapsChoice(value: fallback, isOverride: false, profileDefault: fallback)
    }

    /// The series' release: its picked group (nil: All Releases) and Fill Gaps.
    func releaseChoice(for ref: SeriesRef, profile: UUID) -> ReleaseChoice {
        ReleaseChoice(group: profileData[profile.uuidString]?.releases?.groups[ref.storageKey],
                      fillsGaps: fillsReleaseGaps(for: ref, profile: profile).value)
    }

    mutating func setFillsReleaseGapsDefault(_ value: Bool, profile: UUID) {
        mutateReleases(profile) { $0.fillsGaps = value ? nil : false }
    }

    /// Nil resets the series to the profile default.
    mutating func setFillsReleaseGaps(_ value: Bool?, for ref: SeriesRef, profile: UUID) {
        mutateReleases(profile) { $0.fillsGapsOverrides[ref.storageKey] = value }
    }

    /// Nil: All Releases.
    mutating func setReleaseGroup(_ group: String?, for ref: SeriesRef, profile: UUID) {
        mutateReleases(profile) { $0.groups[ref.storageKey] = group }
    }

    /// Puts every series back on All Releases and the Fill Gaps default.
    mutating func resetSeriesReleases(profile: UUID) {
        mutateReleases(profile) {
            $0.groups = [:]
            $0.fillsGapsOverrides = [:]
        }
    }

    private mutating func mutateReleases(_ profile: UUID, _ change: (inout ReleasePreferences) -> Void) {
        var data = profileData[profile.uuidString] ?? ProfileData()
        var prefs = data.releases ?? ReleasePreferences()
        change(&prefs)
        data.releases = prefs.isEmpty ? nil : prefs
        profileData[profile.uuidString] = data
    }
}

/// Suwayomi and Mihon name downloaded chapters "<group>_<chapter name>"
/// ("Kizen Manga_Vol.1 Ch.1 - Enter the Hero.cbz"). A folder of their
/// downloads (Folder/NAS source) gets its groups back from the names.
public struct DownloadedChapterName: Equatable, Sendable {
    public var group: String?
    /// The chapter name without the group.
    public var title: String
    /// The number after "Ch." / "Chapter", when there is one.
    public var chapterNumber: Double?

    public init(group: String?, title: String, chapterNumber: Double? = nil) {
        self.group = group
        self.title = title
        self.chapterNumber = chapterNumber
    }

    /// Reads a file or folder name without its extension. The part before
    /// the first "_" counts as a group only when the rest starts like a
    /// chapter name ("Vol.", "Ch.", "Chapter", "Episode"), so a file
    /// named "My_Series_01" stays whole.
    public init(_ baseName: String) {
        title = baseName
        if let underscore = baseName.firstIndex(of: "_") {
            let head = baseName[..<underscore].trimmingCharacters(in: .whitespaces)
            let rest = String(baseName[baseName.index(after: underscore)...])
            if !head.isEmpty, Self.looksLikeChapterName(rest) {
                group = head
                title = rest
            }
        }
        chapterNumber = Self.number(in: title)
    }

    static func looksLikeChapterName(_ s: String) -> Bool {
        s.range(of: #"^\s*(vol\.?\s*\d|ch\.?\s*\d|chapter\s*\d|episode\s*\d|ep\.?\s*\d)"#,
                options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func number(in s: String) -> Double? {
        guard let r = s.range(of: #"(?:ch\.?|chapter)\s*(\d+(?:\.\d+)?)"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let digits = s[r].drop { !$0.isNumber }
        return Double(digits)
    }
}
