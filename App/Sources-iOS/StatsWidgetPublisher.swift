import MangaCore
import WidgetKit

extension AppModel {
    /// Hands the Reading Today widget its numbers (docs/COLLECTION.md,
    /// "Reading Today widget"). Called when the app leaves the screen, after the
    /// reading clock stops: the widget isn't seen before that. On the Mac also
    /// when another app comes to the front, with the clock still running. The same
    /// rules as Home's At a Glance row: nothing for a guest or while Show
    /// Stats is off. Not in UI tests: the test app shares the App Group.
    func publishStatsWidget(includesGoal: Bool) {
        guard !UITestingSeed.isUITesting else { return }
        let snapshot = isGuest || statsPreferences.hidesSection
            ? StatsWidgetSnapshot()
            : state.statsWidget(profile: activeProfile.id, includesGoal: includesGoal)
        if snapshot.save() { WidgetCenter.shared.reloadTimelines(ofKind: StatsWidgetSnapshot.kind) }
    }
}
