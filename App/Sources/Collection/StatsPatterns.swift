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
        VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.l)) {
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
            StatsHourGrid(patterns: patterns)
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

/// Weekday by Hour: a row per weekday, a cell per hour, shaded in the
/// calendar's steps against the busiest hour (`ReadingPatterns.hours`).
/// Draws nothing with no sittings. Plain: nothing takes focus on Apple TV.
struct StatsHourGrid: View {
    let patterns: ReadingPatterns

    var body: some View {
        let busiest = patterns.hours.joined().max() ?? 0
        if busiest > 0, patterns.hours.count == patterns.weekdays.count {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Weekday by Hour")
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                // Apple TV: the card takes focus, so Down from the range
                // tabs scrolls it (and the tiles under it) into view.
                TVFocusLift { grid(busiest: busiest) }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("stats.weekdayHours.grid")
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("stats.weekdayHours")
        }
    }

    private func grid(busiest: Double) -> some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            ForEach(Array(patterns.weekdays.enumerated()), id: \.element.id) { row, day in
                HStack(spacing: Self.gap) {
                    Text(Self.shortName(day))
                        .font(AppFont.ui(.caption))
                        .foregroundStyle(.secondary)
                        .frame(width: Self.labelWidth, alignment: .leading)
                    ForEach(0..<24, id: \.self) { hour in
                        RoundedRectangle(cornerRadius: Radius.small)
                            .fill(Self.fill(patterns.hours[row][hour], busiest: busiest))
                            .frame(maxWidth: .infinity)
                            .frame(height: Self.cellHeight)
                    }
                }
            }
            HStack(spacing: Self.gap) {
                Color.clear.frame(width: Self.labelWidth, height: 1)
                // A label overlays its column so it can't widen it:
                // every column stays as wide as the cells above.
                ForEach(0..<24, id: \.self) { hour in
                    Text(" ")
                        .font(AppFont.ui(.caption2))
                        .hidden()
                        .frame(maxWidth: .infinity)
                        .overlay(alignment: .topLeading) {
                            if hour % 6 == 0 {
                                Text(Self.hourName(hour))
                                    .font(AppFont.ui(.caption2))
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                        }
                }
            }
        }
        .padding(StatsMetrics.tilePadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary(busiest: busiest))
    }

    private static let gap: CGFloat = platformValue(tv: 4, touch: 2)
    private static let cellHeight: CGFloat = platformValue(tv: 22, touch: 14)
    private static let labelWidth: CGFloat = platformValue(tv: 64, touch: 34)

    private static func fill(_ seconds: Double, busiest: Double) -> Color {
        guard seconds > 0 else { return Color.primary.opacity(0.06) }
        let level = Int((seconds / busiest * Double(ReadingCalendar.levels)).rounded(.up))
        return Color.accentColor.opacity(StatsShade.opacity(level))
    }

    /// "Mon" for "weekday.2", in the device's language.
    private static func shortName(_ day: PatternBar) -> String {
        let symbols = Calendar.current.shortStandaloneWeekdaySymbols
        guard let n = Int(day.id.split(separator: ".").last ?? ""), symbols.indices.contains(n - 1) else { return "" }
        return symbols[n - 1]
    }

    private static func hourName(_ hour: Int) -> String {
        guard let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) else { return "" }
        return date.formatted(.dateTime.hour())
    }

    private func accessibilitySummary(busiest: Double) -> String {
        for (row, day) in patterns.weekdays.enumerated() {
            if let hour = patterns.hours[row].firstIndex(of: busiest) {
                return "Weekday by Hour. Most reading: \(day.name), \(Self.hourName(hour))"
            }
        }
        return "Weekday by Hour"
    }
}

/// One titled card of bars, each against the longest, or against its own
/// `total` when it has one. Draws nothing
/// when no bar has time. Shared by Reading Patterns, What You Read and Words.
struct StatsBarList: View {
    let title: String
    let bars: [PatternBar]
    let identifier: String
    var rowPrefix = "stats.pattern"
    /// The bars are numbers of things, not times.
    var isCount = false

    var body: some View {
        let longest = bars.map(\.seconds).max() ?? 0
        if longest > 0 {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title)
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                // Apple TV: takes focus, so the page scrolls to it.
                TVFocusLift {
                    VStack(alignment: .leading, spacing: StatsMetrics.facetRowGap) {
                        ForEach(bars) { bar in
                            StatsBarRow(name: bar.name, seconds: bar.seconds, isCount: isCount, total: bar.total,
                                        share: bar.seconds / (bar.total.map(Double.init) ?? longest),
                                        identifier: "\(rowPrefix).\(bar.id)")
                        }
                    }
                    .padding(StatsMetrics.tilePadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardBackground()
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(identifier)
        }
    }
}

/// What You Read on Collection > Stats: the range's time by format (with
/// more than one), paged or vertical (manga and comics, when both were
/// read), by server, library, language, publication status and decade of
/// release (each with more than one) and by author, the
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
                VStack(alignment: .leading, spacing: Space.xs) {
                    StatsBarList(title: "Libraries", bars: splits.libraries, identifier: "stats.libraries",
                                 rowPrefix: "stats.split")
                    Text("A series in more than one category counts in each.")
                        .font(AppFont.ui(.caption))
                        .foregroundStyle(.secondary)
                }
            }
            if splits.languages.count > 1 {
                StatsBarList(title: "Languages", bars: splits.languages, identifier: "stats.languages",
                             rowPrefix: "stats.split")
            }
            if splits.statuses.count > 1 {
                StatsBarList(title: "Status", bars: splits.statuses, identifier: "stats.statuses", rowPrefix: "stats.split")
            }
            if splits.decades.count > 1 {
                StatsBarList(title: "Release Years", bars: splits.decades, identifier: "stats.decades",
                             rowPrefix: "stats.split")
            }
            StatsBarList(title: "Authors", bars: Array(splits.authors.prefix(StatsMetrics.mostReadCount)),
                         identifier: "stats.authors", rowPrefix: "stats.split")
        }
    }
}
