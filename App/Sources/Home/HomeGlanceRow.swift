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
/// opens that recap page, with the same gates as on Stats. First on the
/// line, while favorites have new chapters, a chip with how many: it opens
/// Collection > Updates.
/// Nothing for a guest or with nothing to show; with Show Stats off, only
/// the new chapters.
struct HomeGlanceRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess

    var body: some View {
        let glance = glance, recap = recap
        // Not the blurred series: Home never shows those.
        let updates = model.newChapters.filter { model.showsOnHome($0.series) }
        if glance != nil || recap != nil || !updates.isEmpty {
            #if os(iOS)
            ScrollView(.horizontal, showsIndicators: false) {
                chips(glance, recap, updates).fixedSize()
            }
            .scrollClipDisabled()
            #else
            chips(glance, recap, updates)
                .frame(maxWidth: .infinity, alignment: .leading)
                .tvFocusSection()
            #endif
        }
    }

    private func chips(_ glance: HomeGlance?, _ recap: StatsYearRoute?, _ updates: [FavoriteUpdate]) -> some View {
        // The gap of the library's chip strip.
        HStack(spacing: platformValue(tv: 24, touch: Space.s)) {
            if !updates.isEmpty { updatesButton(updates) }
            if let glance { button(glance) }
            if let recap { recapButton(recap) }
        }
    }

    private func updatesButton(_ updates: [FavoriteUpdate]) -> some View {
        let count = updates.chapterCount
        return Button {
            ShortcutRouter.shared.send(.open(.updates))
        } label: {
            HStack(spacing: Space.xs) {
                Text(count == 1 ? "1 new chapter" : "\(count) new chapters").fontWeight(.semibold)
                Text("in \(updates.count) series")
            }
            .monospacedDigit()
            .lineLimit(1) // full-text: never cut: the iPhone line scrolls sideways
            #if os(iOS)
            .chipFace()
            #endif
        }
        #if os(iOS)
        .buttonStyle(.plain)
        .contentShape(MinTargetShape())
        #endif
        .accessibilityHint("Opens Updates")
        .accessibilityIdentifier("home.updates")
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
