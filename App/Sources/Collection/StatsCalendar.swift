import SwiftUI
import MangaCore

/// The calendar on Collection > Stats: the week or month on screen, seven
/// days across. A day with reading is shaded by how long, in four steps
/// (`ReadingCalendar.fullShade`), and opens that day (`StatsDayView`). A
/// day without reading is a plain number, fainter when it is still to
/// come: not a button, and it takes no focus on Apple TV.
struct StatsCalendar: View {
    let days: [LoggedDay]
    let open: (LoggedDay) -> Void
    /// The Mac: the day under the pointer.
    @State private var pointed: LoggedDay?

    /// Rows of equal cells. Each week is its own focus area on Apple TV,
    /// so Down from a day reaches the next week even when that week has no
    /// day straight below (a month's last week is often one or two days).
    var body: some View {
        let full = ReadingCalendar.fullShade(days)
        let letters = ReadingCalendar.weekdaySymbols()
        let weeks = ReadingCalendar.weeks(days)
        VStack(alignment: .leading, spacing: StatsMetrics.calendarTitleGap) {
            HStack(spacing: Space.s) {
                Text("Time Read by Day")
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rowLines()
                    .accessibilityAddTraits(.isHeader)
                if Platform.isMac, let pointed {
                    Spacer(minLength: 0)
                    Text("\(pointed.day.formatted(.dateTime.month(.abbreviated).day())): \(StatsSection.duration(pointed.reading.seconds))")
                        .font(AppFont.ui(.callout))
                        .monospacedDigit()
                        .lineLimit(1) // full-text: fixed label
                        .accessibilityHidden(true)
                }
            }
            VStack(spacing: StatsMetrics.cellGap) {
                HStack(spacing: StatsMetrics.cellGap) {
                    ForEach(letters.indices, id: \.self) { index in
                        Text(letters[index])
                            .font(TextStyle.detail)
                            .foregroundStyle(.secondary)
                            .lineLimit(1) // full-text: fixed label
                            .frame(maxWidth: .infinity)
                            .accessibilityHidden(true)
                    }
                }
                ForEach(weeks.indices, id: \.self) { week in
                    HStack(spacing: StatsMetrics.cellGap) {
                        ForEach(weeks[week].indices, id: \.self) { index in
                            if let day = weeks[week][index] {
                                cell(day, full: full)
                                    #if targetEnvironment(macCatalyst)
                                    .onHover { inside in
                                        if inside { pointed = day.day > Date() ? nil : day } else if pointed?.key == day.key { pointed = nil }
                                    }
                                    #endif
                            } else {
                                // Keeps the place of a day outside the range.
                                Color.clear.aspectRatio(1, contentMode: .fit).frame(maxWidth: .infinity)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    .tvFocusSection()
                }
            }
            // Seven days across have no room to grow further.
            .dynamicTypeSize(...DynamicTypeSize.tightFit)
        }
        .frame(maxWidth: StatsMetrics.blockMaxWidth, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .tvFocusSection()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats.calendar")
    }

    @ViewBuilder
    private func cell(_ day: LoggedDay, full: Double) -> some View {
        let level = ReadingCalendar.level(day.reading, full: full)
        let number = Text(day.day.formatted(.dateTime.day()))
            .font(AppFont.ui(.callout))
            .monospacedDigit()
            .lineLimit(1) // full-text: fixed label
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .aspectRatio(1, contentMode: .fit)
        if day.day > Date() {
            number
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        } else if level == 0 {
            number
                .foregroundStyle(.secondary)
                .accessibilityLabel(day.day.formatted(date: .long, time: .omitted))
                .accessibilityValue("Nothing read")
                .accessibilityIdentifier("stats.day.\(day.key)")
        } else {
            Button { open(day) } label: { number }
                .buttonStyle(StatsDayStyle(level: level))
                #if os(iOS)
                // A 44 pt touch on the narrowest iPhones, where a day is
                // a little under that; the look is unchanged.
                .contentShape(MinTargetShape(minWidth: Size.minTarget))
                #endif
                .accessibilityLabel(day.day.formatted(date: .long, time: .omitted))
                .accessibilityValue(StatsSection.spokenDuration(day.reading.seconds))
                .accessibilityIdentifier("stats.day.\(day.key)")
        }
    }
}

/// A day with reading: a rounded square in the tint, stronger the more was
/// read. The number stays in the text color at every step, so it reads in
/// Light and Dark. Focused on Apple TV it is the white focus plate the
/// section tabs use.
private struct StatsDayStyle: ButtonStyle {
    let level: Int

    func makeBody(configuration: Configuration) -> some View {
        StatsDayLabel(configuration: configuration, level: level)
    }
}

private struct StatsDayLabel: View {
    let configuration: ButtonStyleConfiguration
    let level: Int
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(isFocused ? Color.black : Color.primary)
            .background(RoundedRectangle(cornerRadius: Radius.small).fill(fill))
            .hoverFill()
            .shadow(color: .black.opacity(isFocused ? 0.25 : 0), radius: 12, y: 6)
            .scaleEffect(configuration.isPressed ? 0.94 : (isFocused ? 1.1 : 1))
            .animation(.easeOut(duration: 0.15), value: isFocused)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .contentShape(Rectangle())
    }

    private var fill: Color {
        if isFocused { return .white }
        return Color.accentColor.opacity(StatsShade.opacity(level))
    }
}

/// The calendar's shading steps, shared with Weekday by Hour.
enum StatsShade {
    /// iPhone and iPad: 0.15, 0.3, 0.45, 0.6 of the tint; the strongest
    /// still leaves the number 4.5:1 against it in Light and Dark. Apple
    /// TV's tint is white, so its steps stop at 0.34 to keep the white
    /// number readable on the strongest.
    static func opacity(_ level: Int) -> Double {
        let step = Double(min(max(level, 1), ReadingCalendar.levels))
        #if os(tvOS)
        return 0.02 + 0.08 * step
        #else
        return 0.15 * step
        #endif
    }
}
