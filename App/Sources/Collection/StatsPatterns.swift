import SwiftUI
import MangaCore

/// Reading Patterns on Collection > Stats: the range's time by day of the
/// week and by part of the day, each a list of bars against its longest.
/// Side by side where there is room, one over the other on iPhone. Names
/// no series, so it counts all of the range's reading.
struct StatsPatterns: View {
    let patterns: ReadingPatterns
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var body: some View {
        Group {
            if sideBySide {
                HStack(alignment: .top, spacing: StatsMetrics.gap) {
                    list("Days of the Week", patterns.weekdays, identifier: "stats.weekdays")
                    list("Time of Day", patterns.dayParts, identifier: "stats.dayParts")
                }
            } else {
                VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.l)) {
                    list("Days of the Week", patterns.weekdays, identifier: "stats.weekdays")
                    list("Time of Day", patterns.dayParts, identifier: "stats.dayParts")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats.patterns")
    }

    private var sideBySide: Bool {
        #if os(iOS)
        return sizeClass == .regular
        #else
        return true
        #endif
    }

    @ViewBuilder
    private func list(_ title: String, _ bars: [PatternBar], identifier: String) -> some View {
        let longest = bars.map(\.seconds).max() ?? 0
        if longest > 0 {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: StatsMetrics.facetRowGap) {
                    ForEach(bars) { bar in
                        StatsBarRow(name: bar.name, seconds: bar.seconds, share: bar.seconds / longest,
                                    identifier: "stats.pattern.\(bar.id)")
                    }
                }
                .padding(StatsMetrics.tilePadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.card))
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(identifier)
        }
    }
}
