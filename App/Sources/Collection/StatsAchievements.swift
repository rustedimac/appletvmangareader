import SwiftUI
import MangaCore

/// Collection > Stats > More Stats > Achievements: a card per ladder with
/// where the reading log stands, a bar toward the next step and each step
/// reached with its day. Plain: nothing takes focus on Apple TV.
struct StatsAchievements: View {
    let ladders: [AchievementProgress]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: AchievementMetrics.cardMinWidth), spacing: StatsMetrics.gap,
                                     alignment: .top)],
                  alignment: .leading, spacing: StatsMetrics.gap) {
            ForEach(ladders) { card($0) }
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
                ProgressView(value: min(ladder.value / next, 1))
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
                HStack(spacing: Space.xs) {
                    Image(panelName: "checkmark.circle.fill")
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text(Self.step(step, of: ladder.achievement))
                        .lineLimit(1) // full-text: fixed label
                    Spacer(minLength: Space.xs)
                    if let day = ladder.reachedOn[step] {
                        Text(day.formatted(.dateTime.month(.abbreviated).day().year()))
                            .foregroundStyle(.secondary)
                            .lineLimit(1) // full-text: fixed label
                            .fixedSize()
                    }
                }
                .font(AppFont.ui(.footnote))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(StatsMetrics.tilePadding)
        .cardBackground()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("stats.achievement.\(ladder.id)")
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

private enum AchievementMetrics {
    static let cardMinWidth: CGFloat = platformValue(tv: 420, touch: 260)
}
