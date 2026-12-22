import SwiftUI
import WidgetKit

/// The Home Screen widget (docs/COLLECTION.md, "Home Screen widget"):
/// today's minutes in the 。 ring against the daily goal, or on their own
/// without one, and the streak. Numbers only, never a series or a cover.
/// Looks like the Live Activity: the logo's midnight, ivory and ring.
struct ReadingTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: StatsWidgetSnapshot.kind, provider: ReadingTodayProvider()) { entry in
            ReadingTodayView(day: entry.day)
                .containerBackground(Brand.midnight, for: .widget)
                .widgetURL(StatsWidgetSnapshot.link)
        }
        .configurationDisplayName("Reading Today")
        .description("Minutes read today, your daily goal and your streak.")
        .supportedFamilies([.systemSmall])
    }
}

struct ReadingTodayEntry: TimelineEntry {
    var date: Date
    /// Nil when there is nothing to show.
    var day: StatsWidgetSnapshot.Day?

    /// Made-up numbers for the widget gallery.
    static var sample: ReadingTodayEntry {
        ReadingTodayEntry(date: .now, day: .init(start: .now, minutes: 18, goal: 30, streak: 5))
    }
}

/// One entry a day from the app's snapshot. The app reloads the widget when
/// the numbers change, so the timeline never asks for more.
struct ReadingTodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> ReadingTodayEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (ReadingTodayEntry) -> Void) {
        completion(context.isPreview ? .sample : entries().last { $0.date <= .now } ?? entries()[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ReadingTodayEntry>) -> Void) {
        completion(Timeline(entries: entries(), policy: .never))
    }

    private func entries() -> [ReadingTodayEntry] {
        let days = StatsWidgetSnapshot.load()?.days ?? []
        return days.isEmpty ? [ReadingTodayEntry(date: .now)]
            : days.map { ReadingTodayEntry(date: $0.start, day: $0) }
    }
}

private struct ReadingTodayView: View {
    let day: StatsWidgetSnapshot.Day?

    var body: some View {
        Group {
            if let day {
                VStack(alignment: .leading, spacing: 2) {
                    if let goal = day.goal {
                        ring(minutes: day.minutes, goal: goal)
                        Spacer(minLength: 6)
                        line("of \(goal) min today")
                    } else {
                        Text(verbatim: "\(day.minutes)")
                            .font(Brand.font("Pretendard-SemiBold", 44, relativeTo: .largeTitle).monospacedDigit())
                        Spacer(minLength: 6)
                        line("min today")
                    }
                    // From two days, as on Home.
                    if day.streak > 1 {
                        Text("\(day.streak)-day streak")
                            .font(Brand.font("Pretendard-Regular", 13, relativeTo: .footnote))
                            .opacity(0.75)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label(day))
            } else {
                VStack(alignment: .leading) {
                    AtoRing(progress: 0).frame(width: 44, height: 44).widgetAccentable()
                    Spacer(minLength: 6)
                    Text("No reading to show")
                        .font(Brand.font("Pretendard-Regular", 13, relativeTo: .footnote))
                        .opacity(0.75)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(Brand.ivory)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func ring(minutes: Int, goal: Int) -> some View {
        ZStack {
            AtoRing(progress: Double(minutes) / Double(max(goal, 1)))
                .widgetAccentable()
            Text(verbatim: "\(minutes)")
                .font(Brand.font("Pretendard-SemiBold", 24, relativeTo: .title2).monospacedDigit())
                .padding(18)
        }
        .frame(width: 80, height: 80)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(Brand.font("Pretendard-SemiBold", 15, relativeTo: .subheadline))
    }

    private func label(_ day: StatsWidgetSnapshot.Day) -> String {
        let today = day.goal.map { "\(day.minutes) of \($0) min today" } ?? "\(day.minutes) min today"
        return day.streak > 1 ? "\(today), \(day.streak)-day streak" : today
    }
}
