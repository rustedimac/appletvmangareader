import Foundation

/// Features that ask a gate before they show. Every build answers the
/// gate with `AlwaysUnlocked`, so every feature here is available to
/// everyone; `AlwaysLocked` exists only so UI tests can see the locked state.
public enum PaidFeature: String, CaseIterable, Sendable {
    case statsBreakdowns, statsPatterns, statsGoals, statsRecaps, statsWidgets, hiddenStats, shareCovers
    case studyReview, aiMeaningPick, aiTranslation, aiSearch, cameraLookUp
    /// Look Up's Share Panel: a crop of the page around a bubble, on a card.
    case sharePanel
    case smartLists, annotationExport, appIcons, accentColors, picturePresets
}

/// Answers whether a gated feature can be used. Views get it from their
/// environment and never check purchases themselves.
public protocol FeatureAccess: Sendable {
    func isUnlocked(_ feature: PaidFeature) -> Bool
}

/// Every feature unlocked: the access every build uses.
public struct AlwaysUnlocked: FeatureAccess {
    public init() {}
    public func isUnlocked(_ feature: PaidFeature) -> Bool { true }
}

/// Every feature locked. Only for UI tests (`-paidTier locked`), so the
/// locked state can be seen and checked.
public struct AlwaysLocked: FeatureAccess {
    public init() {}
    public func isUnlocked(_ feature: PaidFeature) -> Bool { false }
}

public enum FeatureAccessChoice {
    /// What a locked feature shows in its place: one quiet line, no button.
    public static let lockedLabel = "Part of Ato Plus"

    /// The access a build uses: always unlocked, unless a UI test passes
    /// `-paidTier locked`.
    public static func make(arguments: [String] = ProcessInfo.processInfo.arguments) -> any FeatureAccess {
        if let flag = arguments.firstIndex(of: "-paidTier"), arguments.indices.contains(flag + 1),
           arguments[flag + 1] == "locked" {
            return AlwaysLocked()
        }
        return AlwaysUnlocked()
    }
}
