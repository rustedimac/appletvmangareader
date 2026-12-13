import SwiftUI
import MangaCore

/// The feature gate (`FeatureAccess`), read from the environment so views
/// never decide access themselves. Every build is `AlwaysUnlocked`; UI tests
/// pass `-featureGate locked` to see the locked state.
enum AppFeatureAccess {
    static let current: any FeatureAccess = FeatureAccessChoice.make()
}

extension EnvironmentValues {
    @Entry var featureAccess: any FeatureAccess = AppFeatureAccess.current
}
