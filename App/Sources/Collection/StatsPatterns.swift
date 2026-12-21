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
                    StatsBarList(title: "Days of the Week", bars: patterns.weekdays, identifier: "stats.weekdays")
                    StatsBarList(title: "Time of Day", bars: patterns.dayParts, identifier: "stats.dayParts")
                }
            } else {
                VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.l)) {
                    StatsBarList(title: "Days of the Week", bars: patterns.weekdays, identifier: "stats.weekdays")
                    StatsBarList(title: "Time of Day", bars: patterns.dayParts, identifier: "stats.dayParts")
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
}

/// One titled card of bars, each against the longest. Draws nothing
/// when no bar has time. Shared by Reading Patterns and What You Read.
struct StatsBarList: View {
    let title: String
    let bars: [PatternBar]
    let identifier: String
    var rowPrefix = "stats.pattern"

    var body: some View {
        let longest = bars.map(\.seconds).max() ?? 0
        if longest > 0 {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title)
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: StatsMetrics.facetRowGap) {
                    ForEach(bars) { bar in
                        StatsBarRow(name: bar.name, seconds: bar.seconds, share: bar.seconds / longest,
                                    identifier: "\(rowPrefix).\(bar.id)")
                    }
                }
                .padding(StatsMetrics.tilePadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardBackground()
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(identifier)
        }
    }
}

/// What You Read on Collection > Stats: the range's time by format (with
/// more than one), paged or vertical (manga and comics, when both were
/// read), by server, library and language (each with more than one) and by
/// author, the
/// `StatsMetrics.mostReadCount` read longest. Only series the profile can
/// be shown by name count (`AppState.readingSplits`).
struct StatsSplits: View {
    let splits: ReadingSplits

    var body: some View {
        VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.l)) {
            if splits.formats.count > 1 {
                StatsBarList(title: "Formats", bars: splits.formats, identifier: "stats.formats", rowPrefix: "stats.split")
            }
            if splits.modes.count > 1 {
                StatsBarList(title: "Paged or Vertical", bars: splits.modes, identifier: "stats.modes",
                             rowPrefix: "stats.split")
            }
            if splits.servers.count > 1 {
                StatsBarList(title: "Servers", bars: splits.servers, identifier: "stats.servers", rowPrefix: "stats.split")
            }
            if splits.libraries.count > 1 {
                StatsBarList(title: "Libraries", bars: splits.libraries, identifier: "stats.libraries",
                             rowPrefix: "stats.split")
            }
            if splits.languages.count > 1 {
                StatsBarList(title: "Languages", bars: splits.languages, identifier: "stats.languages",
                             rowPrefix: "stats.split")
            }
            StatsBarList(title: "Authors", bars: Array(splits.authors.prefix(StatsMetrics.mostReadCount)),
                         identifier: "stats.authors", rowPrefix: "stats.split")
        }
    }
}
