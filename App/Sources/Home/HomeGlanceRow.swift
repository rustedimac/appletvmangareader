import SwiftUI
import MangaCore

/// Home's At a Glance row (`HomeRowKind.atAGlance`, John 2026-12-20: "no more than a half a height of continue reading cards",
/// "keep the design consistent"): one line with today against the daily
/// goal as the 。 ring (`ProgressRing`), or today's minutes without a goal,
/// the streak, and how close the next Achievements step is ("12
/// chapters to 500", within 10%). A chip on iPhone and iPad, which
/// scrolls sideways rather than cut its text when the line is too long for
/// the screen, and a focus button on Apple TV, like the app's other
/// one-line controls. From xxLarge text up on iPhone and iPad, chips that
/// don't fit beside each other go under each other and wrap instead of
/// scrolling. It opens Collection > Stats. In a recap's season
/// a second chip beside it ("2026 in Review", `StatsYearRoute.homePick`)
/// opens that recap page, with the same gates as on Stats. First on the
/// line, while favorites have new chapters, a chip with how many: it opens
/// Collection > Updates.
/// Nothing for a guest or with nothing to show; with Show Stats off, only
/// the new chapters.
struct HomeGlanceRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var textSize
    #endif

    var body: some View {
        let glance = glance, recap = recap
        // Not the blurred series: Home never shows those.
        let updates = model.newChapters.filter { model.showsOnHome($0.series) }
        if glance != nil || recap != nil || !updates.isEmpty {
            #if os(iOS)
            if textSize < .xxLarge {
                ScrollView(.horizontal, showsIndicators: false) {
                    chips(glance, recap, updates).fixedSize()
                }
                .scrollClipDisabled()
            } else {
                ViewThatFits(in: .horizontal) {
                    chips(glance, recap, updates).fixedSize()
                    chips(glance, recap, updates, wraps: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, Platform.isMac ? Space.s : 0) // to the next heading as far as from a row of covers
            }
            #else
            chips(glance, recap, updates)
                .frame(maxWidth: .infinity, alignment: .leading)
                .tvFocusSection()
            #endif
        }
    }

    private func chips(_ glance: HomeGlance?, _ recap: StatsYearRoute?, _ updates: [FavoriteUpdate],
                       wraps: Bool = false) -> some View {
        // The gap of the library's chip strip.
        let line = wraps ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
            : AnyLayout(HStackLayout(spacing: platformValue(tv: 24, touch: Space.s)))
        return line {
            if !updates.isEmpty { updatesButton(updates, wraps: wraps) }
            if let glance { button(glance, wraps: wraps) }
            if let recap { recapButton(recap, wraps: wraps) }
        }
    }

    private func updatesButton(_ updates: [FavoriteUpdate], wraps: Bool) -> some View {
        let count = updates.chapterCount
        let line = wraps ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: Space.xs))
        return Button {
            jump(.open(.updates))
        } label: {
            line {
                Text(count == 1 ? "1 new chapter" : "\(count.formatted()) new chapters").fontWeight(.semibold)
                Text("in \(updates.count.formatted()) series")
            }
            .monospacedDigit()
            .lineLimit(wraps ? nil : 1) // full-text: never cut: the iPhone line scrolls sideways or wraps
            #if os(iOS)
            .modifier(GlanceChipFace(wraps: wraps))
            #endif
        }
        #if os(iOS)
        .buttonStyle(.plain)
        .contentShape(MinTargetShape())
        #endif
        .accessibilityHint("Opens Updates")
        .accessibilityIdentifier("home.updates")
    }

    private func jump(_ to: ShortcutCommand.Action) {
        #if targetEnvironment(macCatalyst)
        MacPages.shared.cameFromHome = true
        #endif
        ShortcutRouter.shared.send(to)
    }

    private func recapButton(_ route: StatsYearRoute, wraps: Bool) -> some View {
        Button {
            jump(.recap(route))
        } label: {
            Label(route.title, panelImage: "calendar")
                .lineLimit(wraps ? nil : 1) // full-text: a short title, and the iPhone line scrolls sideways or wraps
            #if os(iOS)
                .modifier(GlanceChipFace(wraps: wraps))
            #endif
        }
        #if os(iOS)
        .buttonStyle(.plain)
        .contentShape(MinTargetShape())
        #endif
        .accessibilityHint("Opens the recap")
        .accessibilityIdentifier("home.recap")
    }

    private func button(_ glance: HomeGlance, wraps: Bool) -> some View {
        let line = glance.parts.joined(separator: " · ")
        return Button {
            jump(.open(.stats))
        } label: {
            HStack(spacing: Space.xs) {
                if let daily = glance.daily {
                    ProgressRing(fraction: daily.fraction, diameter: HomeGlanceMetrics.ring,
                                 // The track is the pill's own grey.
                                 track: Platform.isMac ? .primary.opacity(0.2) : AppColor.progressTrack)
                }
                // Wrapped, "3-day" stays on one line.
                Text(wraps ? line.replacingOccurrences(of: "-", with: "\u{2011}") : line)
                    .monospacedDigit()
                    .lineLimit(wraps ? nil : 1) // full-text: never cut: the iPhone line scrolls sideways or wraps
            }
            #if os(iOS)
            .modifier(GlanceChipFace(wraps: wraps))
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

#if os(iOS)
/// The chip's face; with wrapped text a rounded box in the same colours,
/// since a capsule's ends would cut the corners of several lines.
private struct GlanceChipFace: ViewModifier {
    let wraps: Bool

    func body(content: Content) -> some View {
        if wraps {
            content
                .font(AppFont.ui(.callout))
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, Space.l - Space.xxs)
                .padding(.vertical, Space.xs)
                .frame(minHeight: ChipMetrics.height)
                .background(RoundedRectangle(cornerRadius: ChipMetrics.height / 2)
                    .fill(Color(uiColor: .secondarySystemFill)))
                .hoverFill(RoundedRectangle(cornerRadius: ChipMetrics.height / 2))
        } else {
            content.chipFace().hoverFill(Capsule())
        }
    }
}
#endif

enum HomeGlanceMetrics {
    /// The goal ring, sized to the line's text.
    static let ring: CGFloat = platformValue(tv: 28, touch: 16)
}
