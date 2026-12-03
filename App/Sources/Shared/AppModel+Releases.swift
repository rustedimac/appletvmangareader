import Foundation
import MangaCore

/// Release groups for the active profile (`ReleasePreferences`,
/// docs/RELEASE_GROUPS.md): which group each series reads, and whether
/// another group's chapters fill the picked one's gaps.
extension AppModel {
    func releaseChoice(for ref: SeriesRef) -> ReleaseChoice {
        state.releaseChoice(for: ref, profile: activeProfile.id)
    }

    /// Nil: All Releases.
    func setReleaseGroup(_ group: String?, for ref: SeriesRef) {
        let profile = activeProfile.id
        update { $0.setReleaseGroup(group, for: ref, profile: profile) }
    }

    var fillsReleaseGapsDefault: Bool { state.fillsReleaseGapsDefault(profile: activeProfile.id) }

    func setFillsReleaseGapsDefault(_ value: Bool) {
        let profile = activeProfile.id
        update { $0.setFillsReleaseGapsDefault(value, profile: profile) }
    }

    func fillsReleaseGaps(for ref: SeriesRef) -> FillGapsChoice {
        state.fillsReleaseGaps(for: ref, profile: activeProfile.id)
    }

    /// Nil: back to the default.
    func setFillsReleaseGaps(_ value: Bool?, for ref: SeriesRef) {
        let profile = activeProfile.id
        update { $0.setFillsReleaseGaps(value, for: ref, profile: profile) }
    }

    /// Series with their own release or Fill Gaps choice.
    var seriesReleaseChoiceCount: Int {
        let prefs = state.profileData[activeProfile.id.uuidString]?.releases
        return Set((prefs?.groups.keys).map(Array.init) ?? []).union((prefs?.fillsGapsOverrides.keys).map(Array.init) ?? []).count
    }

    func resetSeriesReleases() {
        let profile = activeProfile.id
        update { $0.resetSeriesReleases(profile: profile) }
    }
}
