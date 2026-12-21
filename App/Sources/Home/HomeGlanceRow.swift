import SwiftUI
import MangaCore

/// Home's At a Glance row (`HomeRowKind.atAGlance`, John 2026-12-20: "no more than a half a height of continue reading cards",
/// "keep the design consistent"): one line with today against the daily
/// goal as the 。 ring (`ProgressRing`), or today's minutes without a goal,
/// the streak, and how close the next Achievements step is ("12
/// chapters to 500", within 10%). A chip on iPhone and iPad, which
/// scrolls sideways rather than cut its text when the line is too long for
/// the screen, and a focus button on Apple TV, like the app's other
/// one-line controls. It opens Collection > Stats.
/// Nothing for a guest, while Show Stats is off, or with nothing to show.
struct HomeGlanceRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess

    var body: some View {
        if let glance {
            #if os(iOS)
            ScrollView(.horizontal, showsIndicators: false) {
                button(glance).fixedSize()
            }
            .scrollClipDisabled()
            #else
            button(glance)
            #endif
        }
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
        .frame(maxWidth: .infinity, alignment: .leading)
        #if os(tvOS)
        .tvFocusSection()
        #endif
    }

    /// Nil when the row shows nothing.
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
