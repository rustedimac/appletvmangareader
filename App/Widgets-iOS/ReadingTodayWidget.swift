import SwiftUI
import WidgetKit

/// The Home and Lock Screen widget (docs/COLLECTION.md, "Reading Today
/// widget"): today's minutes in the 。 ring against the daily goal, or on
/// their own without one, and the streak. Numbers only, never a series or a
/// cover. On the Home Screen it looks like the Live Activity: the logo's
/// midnight, ivory and ring; the Lock Screen draws it in its own colour.
struct ReadingTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: StatsWidgetSnapshot.kind, provider: ReadingTodayProvider()) { entry in
            ReadingTodayView(day: entry.day)
                .containerBackground(Brand.midnight, for: .widget)
                .widgetURL(StatsWidgetSnapshot.link)
        }
        .configurationDisplayName("Reading Today")
        .description("Minutes read today, your daily goal and your streak.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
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
    @Environment(\.widgetFamily) private var family
    let day: StatsWidgetSnapshot.Day?

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        default: small
        }
    }

    /// Beside the clock: the minutes in the ring, "min" under them without
    /// a goal.
    private var circular: some View {
        ZStack {
            if let day, day.goal == nil {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    minutes(day, size: 20)
                    Text("min").font(Brand.font("Pretendard-Regular", 11, relativeTo: .caption2))
                }
                .padding(6)
            } else {
                AtoRing(progress: day.map { progress($0) } ?? 0).widgetAccentable()
                if let day { minutes(day, size: 16).padding(14) }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.map(label) ?? Self.nothing)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let day {
                line(today(day)).widgetAccentable()
                if day.streak > 1 { footnote("\(day.streak)-day streak") }
            } else {
                footnote(Self.nothing)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The line over the clock, beside the date; the system sets its font.
    private var inline: some View {
        ViewThatFits {
            Text(day.map(today) ?? Self.nothing)
            Text(day.map { "\($0.minutes) min" } ?? "No reading")
        }
    }

    private var small: some View {
        Group {
            if let day {
                VStack(alignment: .leading, spacing: 2) {
                    if let goal = day.goal {
                        ring(day)
                        Spacer(minLength: 6)
                        line("of \(goal) min today")
                    } else {
                        minutes(day, size: 44, style: .largeTitle)
                        Spacer(minLength: 6)
                        line("min today")
                    }
                    // From two days, as on Home.
                    if day.streak > 1 {
                        footnote("\(day.streak)-day streak")
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label(day))
            } else {
                VStack(alignment: .leading) {
                    AtoRing(progress: 0).frame(width: 44, height: 44).widgetAccentable()
                    Spacer(minLength: 6)
                    footnote(Self.nothing)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(Brand.ivory)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private static let nothing = "No reading to show"

    private func ring(_ day: StatsWidgetSnapshot.Day) -> some View {
        ZStack {
            AtoRing(progress: progress(day)).widgetAccentable()
            minutes(day, size: 24).padding(18)
        }
        .frame(width: 80, height: 80)
    }

    private func progress(_ day: StatsWidgetSnapshot.Day) -> Double {
        Double(day.minutes) / Double(max(day.goal ?? 1, 1))
    }

    private func minutes(_ day: StatsWidgetSnapshot.Day, size: CGFloat, style: Font.TextStyle = .title2) -> some View {
        Text(verbatim: "\(day.minutes)")
            .font(Brand.font("Pretendard-SemiBold", size, relativeTo: style).monospacedDigit())
    }

    private func line(_ text: String) -> some View {
        Text(text).font(Brand.font("Pretendard-SemiBold", 15, relativeTo: .subheadline))
    }

    /// Full strength on the Lock Screen, where a light wallpaper already
    /// pales it.
    private func footnote(_ text: String) -> some View {
        Text(text).font(Brand.font("Pretendard-Regular", 13, relativeTo: .footnote))
            .opacity(family == .systemSmall ? 0.75 : 1)
    }

    private func today(_ day: StatsWidgetSnapshot.Day) -> String {
        day.goal.map { "\(day.minutes) of \($0) min today" } ?? "\(day.minutes) min today"
    }

    private func label(_ day: StatsWidgetSnapshot.Day) -> String {
        day.streak > 1 ? "\(today(day)), \(day.streak)-day streak" : today(day)
    }
}
