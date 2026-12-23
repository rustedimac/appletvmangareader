import Foundation

/// Features that ask a gate before they show. Every build answers the
/// gate with `AlwaysUnlocked`, so every feature here is available to
/// everyone; `AlwaysLocked` exists only so UI tests can see the locked state.
public enum GatedFeature: String, CaseIterable, Sendable {
    /// Look Up's Share Panel: a crop of the page around a bubble, on a card.
    case sharePanel
    /// Collection > Stats, Reading Patterns: weekdays, time of day,
    /// sittings and pace.
    case statsPatterns
    /// Camera Look Up: Look Up on a photo of a printed page.
    case cameraLookUp
    /// Making and editing smart lists (New Smart List, Edit Rules). Smart
    /// lists already made stay readable either way; plain lists aren't gated.
    case smartLists
    /// Collection > Stats, What You Read: Reading, Paused and Finished
    /// tiles and the time by format, server and author.
    case statsBreakdowns
    /// Reading goals: Settings > History and Stats > Reading Goals and
    /// their cards on Collection > Stats.
    case statsGoals
    /// Collection > Stats, Hidden Stats: tiles that stay locked until the
    /// reading log reaches their milestone.
    case statsHidden
    /// Read Aloud's Live Activity (Lock Screen and Dynamic Island). Read
    /// Aloud itself and its Now Playing controls aren't gated.
    case readAloudLiveActivity
    /// Collection > Stats, Share: a picture of the open range's numbers
    /// (iPhone and iPad).
    case statsShareCard
    /// The book reader's Bookmarks and Highlights list, Share: the book's
    /// highlights, bookmarks and notes as Markdown. The marks themselves
    /// aren't gated.
    case bookNotesExport
    /// Word List organizing: status, tags and the tag filter, sorts and
    /// lookup signals. Entries keep their status and tags either way.
    case studyOrganize
    /// Word List, Send to Anki: one entry to AnkiMobile as a note.
    case studyAnki
    /// Word List playlists: making, changing and opening them. Saved
    /// playlists stay in the file either way.
    case studyPlaylists
    /// Collection > Stats, Year in Review: one calendar year's numbers and
    /// most read series, offered in December and January.
    case statsYearInReview
    /// Collection > Stats, Monthly Recap: the month just ended, the same
    /// page as Year in Review, offered in the first week of the next month.
    case statsMonthlyRecap
    /// Collection > Stats > More Stats > Achievements: all-time ladders
    /// with the day each step was reached, and the hidden stats reached.
    case statsAchievements
    /// Collection > Stats > More Stats > Words: how many words were looked up
    /// and saved over the range (iPhone and iPad).
    case statsWords
    /// Picture Presets: applying, saving and deleting them (Default Reader
    /// Settings and the reader's Picture group). Built-in starters included.
    case picturePresets
}

/// Answers whether a gated feature can be used. Views get it from their
/// environment and never decide access themselves.
public protocol FeatureAccess: Sendable {
    func isUnlocked(_ feature: GatedFeature) -> Bool
}

/// Every feature unlocked: the access every build uses.
public struct AlwaysUnlocked: FeatureAccess {
    public init() {}
    public func isUnlocked(_ feature: GatedFeature) -> Bool { true }
}

/// Every feature locked. Only for UI tests (`-featureGate locked`), so the
/// locked state can be seen and checked.
public struct AlwaysLocked: FeatureAccess {
    public init() {}
    public func isUnlocked(_ feature: GatedFeature) -> Bool { false }
}

public enum FeatureAccessChoice {
    /// What a locked feature shows in its place: one quiet line, no button.
    public static let lockedLabel = "Not available"

    /// The access a build uses: always unlocked, unless a UI test passes
    /// `-featureGate locked`.
    public static func make(arguments: [String] = ProcessInfo.processInfo.arguments) -> any FeatureAccess {
        if let flag = arguments.firstIndex(of: "-featureGate"), arguments.indices.contains(flag + 1),
           arguments[flag + 1] == "locked" {
            return AlwaysLocked()
        }
        return AlwaysUnlocked()
    }
}
