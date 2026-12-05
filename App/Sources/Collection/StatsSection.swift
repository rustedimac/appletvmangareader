import SwiftUI
import Charts
import MangaCore

extension AppModel {
    /// Collection > Stats for the active profile.
    var readingStats: ReadingStats {
        state.readingStats(profile: activeProfile.id, gates: contentGates,
                           favorites: favorites.count, bookmarks: visibleBookmarks.count)
    }

    /// The first day in the profile's reading log, if any.
    var readingLogStart: Date? {
        state.profileData[activeProfile.id.uuidString]?.activity?.days.keys
            .compactMap { ReadingActivity.date(fromDayKey: $0) }.min()
    }
}

/// Collection > Stats: tiles for reading time, streak and counts, then the
/// last 30 days as a bar chart. Nothing here takes focus on Apple TV, so it
/// fits under the section tabs without scrolling on a 1080p screen.
struct StatsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let stats = model.readingStats
        VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.l)) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: StatsMetrics.tileMinWidth), spacing: StatsMetrics.gap,
                                         alignment: .leading)],
                      alignment: .leading, spacing: StatsMetrics.gap) {
                ForEach(tiles(stats), id: \.id) { tile in
                    StatTile(value: tile.value, label: tile.label)
                        .accessibilityIdentifier("stats.\(tile.id)")
                }
            }
            chart(stats.recentDays)
            Text(footnote)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("stats.footnote")
        }
        // On the screen margin line with the section tabs and Favorites.
        .padding(.top, Space.l)
        .padding(.bottom, platformValue(tv: 30, touch: Space.l))
    }

    private struct Tile { let id: String; let value: String; let label: String }

    private struct ChartPoint: Identifiable {
        let day: Date
        let minutes: Double
        var id: Date { day }
    }

    private func tiles(_ s: ReadingStats) -> [Tile] {
        [
            Tile(id: "today", value: Self.duration(s.today.seconds), label: "Today"),
            Tile(id: "week", value: Self.duration(s.lastSevenDays.seconds), label: "Last 7 Days"),
            Tile(id: "streak", value: s.streak == 1 ? "1 day" : "\(s.streak) days", label: "Streak"),
            Tile(id: "pages", value: s.logged.pages.formatted(), label: "Pages Read"),
            Tile(id: "chapters", value: s.chaptersRead.formatted(), label: "Chapters Read"),
            Tile(id: "series", value: s.seriesStarted.formatted(), label: "Series Read"),
            Tile(id: "caughtUp", value: s.seriesCaughtUp.formatted(), label: "Up to Date"),
            Tile(id: "favorites", value: s.favorites.formatted(), label: "Favorites"),
            Tile(id: "bookmarks", value: s.bookmarks.formatted(), label: "Bookmarks"),
        ]
    }

    private func chart(_ days: [ReadingDay]) -> some View {
        let today = Calendar.current.startOfDay(for: Date())
        let points: [ChartPoint] = days.enumerated().compactMap { i, d in
            Calendar.current.date(byAdding: .day, value: i - (days.count - 1), to: today)
                .map { ChartPoint(day: $0, minutes: d.seconds / 60) }
        }
        return VStack(alignment: .leading, spacing: Space.xs) {
            Text("Minutes Read, Last 30 Days")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
            Chart(points) { point in
                BarMark(x: .value("Day", point.day, unit: .day), y: .value("Minutes", point.minutes))
            }
            .chartXAxis {
                // A label every week from the oldest day, each starting at
                // its tick, so none runs past the chart's trailing edge.
                AxisMarks(values: weekTicks(points)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day(), anchor: .topLeading)
                }
            }
            .frame(height: StatsMetrics.chartHeight)
            .accessibilityIdentifier("stats.chart")
        }
    }

    /// The oldest day and every seventh day after it, leaving out the last
    /// week so the newest label has room before the trailing edge.
    private func weekTicks(_ points: [ChartPoint]) -> [Date] {
        let days = points.map(\.day)
        return stride(from: 0, to: max(days.count - 7, 1), by: 7).map { days[$0] }
    }

    private var footnote: String {
        let counts = "Chapters, series and Up to Date come from each series' read state."
        guard let start = model.readingLogStart else {
            return "Reading time and pages start counting the next time you read. " + counts
        }
        return "Reading time and pages are counted since \(start.formatted(date: .long, time: .omitted)). " + counts
    }

    /// "1h 5m", "12m", "0m": short enough for the narrowest tile.
    static func duration(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded(.down))
        return Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .narrow, zeroValueUnits: .hide))
            .ifEmpty("0 min")
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}

/// One number on Collection > Stats: the value large, its label under it.
private struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(platformValue(tv: 1, touch: 0.7))
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(StatsMetrics.tilePadding)
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.card))
        .accessibilityElement(children: .combine)
    }
}

enum StatsMetrics {
    static let tileMinWidth: CGFloat = platformValue(tv: 300, touch: 150)
    static let gap: CGFloat = platformValue(tv: Space.m, touch: Space.s)
    static let tilePadding: CGFloat = platformValue(tv: Space.m, touch: Space.s)
    static let chartHeight: CGFloat = platformValue(tv: 210, touch: 180)
}
