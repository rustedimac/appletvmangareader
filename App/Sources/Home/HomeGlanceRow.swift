import SwiftUI
import MangaCore

/// Home's At a Glance row (`HomeRowKind.atAGlance`, John 2026-12-20: "no more than a half a height of continue reading cards",
/// "keep the design consistent"): one line with today against the daily
/// goal as the 。 ring (`ProgressRing`), or today's minutes without a goal,
/// the streak, and how close the next Achievements step is ("12
/// chapters to 500", within 10%). A chip on iPhone and iPad, which
/// scrolls sideways rather than cut its text when the line is too long for
/// the screen, and a focus button on Apple TV, like the app's other
/// one-line controls. It opens Collection > Stats. In a recap's season
/// a second chip beside it ("2026 in Review", `StatsYearRoute.homePick`)
/// opens that recap page, with the same gates as on Stats.
/// Nothing for a guest, while Show Stats is off, or with nothing to show.
struct HomeGlanceRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess

    var body: some View {
        let glance = glance, recap = recap
        if glance != nil || recap != nil {
            #if os(iOS)
            ScrollView(.horizontal, showsIndicators: false) {
                chips(glance, recap).fixedSize()
            }
            .scrollClipDisabled()
            #else
            chips(glance, recap)
                .frame(maxWidth: .infinity, alignment: .leading)
                .tvFocusSection()
            #endif
        }
    }

    private func chips(_ glance: HomeGlance?, _ recap: StatsYearRoute?) -> some View {
        // The gap of the library's chip strip.
        HStack(spacing: platformValue(tv: 24, touch: Space.s)) {
            if let glance { button(glance) }
            if let recap { recapButton(recap) }
        }
    }

    private func recapButton(_ route: StatsYearRoute) -> some View {
        Button {
            ShortcutRouter.shared.send(.recap(route))
        } label: {
            Label(route.title, panelImage: "calendar")
                .lineLimit(1) // full-text: a short title, and the iPhone line scrolls sideways
            #if os(iOS)
                .chipFace()
            #endif
        }
        #if os(iOS)
        .buttonStyle(.plain)
        .contentShape(MinTargetShape())
        #endif
        .accessibilityHint("Opens the recap")
        .accessibilityIdentifier("home.recap")
    }

    private func button(_ glance: HomeGlance) -> some View {
        Button {
            ShortcutRouter.shared.send(.open(.stats))
        } label: {
            HStack(spacing: Space.xs) {
                if let daily = glance.daily {
                    ProgressRing(fraction: daily.fraction, diameter: HomeGlanceMetrics.ring, color: .accentColor)
                }
                Text(glance.parts.joined(separator: " · "))
                    .monospacedDigit()
                    .lineLimit(1) // full-text: never cut: the iPhone line scrolls sideways
            }
            #if os(iOS)
            .chipFace()
            #endif
        }
        #if os(iOS)
        .buttonStyle(.plain)
        .contentShape(MinTargetShape())
        #endif
        .accessibilityLabel("At a Glance, \(glance.parts.joined(separator: ", "))")
        .accessibilityHint("Opens Stats")
        .accessibilityIdentifier("home.glance")
    }

    /// The recap in season, when Stats is shown to this profile.
    private var recap: StatsYearRoute? {
        guard !model.isGuest, !model.statsPreferences.hidesSection else { return nil }
        return StatsYearRoute.homePick(StatsYearRoute.offered(model: model, featureAccess: featureAccess))
    }

    /// Nil when the glance chip shows nothing.
    private var glance: HomeGlance? {
        guard !model.isGuest, !model.statsPreferences.hidesSection else { return nil }
        let glance = model.state.homeGlance(profile: model.activeProfile.id,
                                            includesGoal: featureAccess.isUnlocked(.statsGoals),
                                            includesNudge: featureAccess.isUnlocked(.statsAchievements))
        return glance.parts.isEmpty ? nil : glance
    }
}

enum HomeGlanceMetrics {
    /// The goal ring, sized to the line's text.
    static let ring: CGFloat = platformValue(tv: 28, touch: 16)
}
