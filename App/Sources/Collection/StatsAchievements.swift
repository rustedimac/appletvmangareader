import SwiftUI
import MangaCore

/// Collection > Stats > More Stats > Achievements: a card per ladder with
/// where the reading log stands, a bar toward the next step and each step
/// reached with its day, then Firsts: the first day with each format and
/// language. On Apple TV each card takes focus (and lifts),
/// since a tvOS page scrolls only by moving focus.
struct StatsAchievements: View {
    let ladders: [AchievementProgress]
    let firsts: [ReadingFirst]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: AchievementMetrics.cardMinWidth), spacing: StatsMetrics.gap,
                                     alignment: .top)],
                  alignment: .leading, spacing: StatsMetrics.gap) {
            ForEach(ladders) { ladder in
                TVFocusLift { card(ladder) }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("stats.achievement.\(ladder.id)")
            }
            if !firsts.isEmpty {
                TVFocusLift { firstsCard }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("stats.firsts")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats.achievements")
    }

    private func card(_ ladder: AchievementProgress) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(Self.value(ladder.value, of: ladder.achievement))
                    .font(AppFont.numbers(.title2, weight: .semibold))
                    .lineLimit(1) // full-text: fixed label
                    .minimumScaleFactor(platformValue(tv: 1, touch: 0.7))
                Text(ladder.achievement.title)
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: fixed label
            }
            if let next = ladder.next {
                TitleProgressBar(fraction: ladder.value / next)
                    .accessibilityHidden(true)
                Text("Next: \(Self.step(next, of: ladder.achievement))")
                    .font(AppFont.ui(.footnote))
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: fixed label
            } else {
                Text("Every step reached")
                    .font(AppFont.ui(.footnote))
                    .foregroundStyle(.secondary)
            }
            ForEach(ladder.reached.reversed(), id: \.self) { step in
                row(Self.step(step, of: ladder.achievement), day: ladder.reachedOn[step])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(StatsMetrics.tilePadding)
        .cardBackground(radius: Radius.inner)
    }

    private var firstsCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Firsts")
                    .font(AppFont.ui(.title2, weight: .semibold))
                    .lineLimit(1) // full-text: fixed label
                Text("First day with each")
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: fixed label
            }
            ForEach(firsts.reversed()) { row($0.name, day: $0.date) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(StatsMetrics.tilePadding)
        .cardBackground(radius: Radius.inner)
    }

    /// Something reached, with its day when that's known.
    private func row(_ name: String, day: Date?) -> some View {
        HStack(spacing: Space.xs) {
            Image(panelName: "checkmark.circle.fill")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(name)
                .lineLimit(1) // full-text: fixed label
            Spacer(minLength: Space.xs)
            if let day {
                Text(day.formatted(.dateTime.month(.abbreviated).day().year()))
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: fixed label
                    .fixedSize()
            }
        }
        .font(AppFont.ui(.footnote))
    }

    /// Where the ladder stands: a duration, days or a count.
    static func value(_ value: Double, of achievement: Achievement) -> String {
        switch achievement {
        case .timeRead: return StatsSection.duration(value)
        case .streak: return StatsSection.days(Int(value))
        default: return Int(value).formatted()
        }
    }

    /// A step's name: "10 h", "30 days", "1,000".
    static func step(_ step: Double, of achievement: Achievement) -> String {
        switch achievement {
        case .timeRead: return "\(Int(step / 3600).formatted()) h"
        case .streak: return StatsSection.days(Int(step))
        default: return Int(step).formatted()
        }
    }
}

/// Read-only content that Apple TV's focus can reach, so the page scrolls
/// to it: focusable there, a little larger while focused. On iPhone and
/// iPad it is the content as is.
struct TVFocusLift<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        #if os(tvOS)
        Lifted(content: content)
            .focusable() // focus-ok: read-only cards on a page that scrolls only by focus
        #else
        content
        #endif
    }

    #if os(tvOS)
    private struct Lifted: View {
        let content: Content
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            content
                .scaleEffect(isFocused ? 1.04 : 1)
                .shadow(color: .black.opacity(isFocused ? 0.3 : 0), radius: 12, y: 6)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
    #endif
}

private enum AchievementMetrics {
    static let cardMinWidth: CGFloat = platformValue(tv: 420, touch: 260)
}
