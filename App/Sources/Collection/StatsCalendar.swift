import SwiftUI
import MangaCore

/// The calendar on Collection > Stats: one block per month (or one block
/// for a short range), seven days across. A day with reading is shaded by
/// how long, in four steps against the range's best day, and opens that
/// day (`StatsDayView`). A day without reading is a plain number: not a
/// button, and it takes no focus on Apple TV.
struct StatsCalendar: View {
    let blocks: [CalendarBlock]
    /// The most reading time on one day of the range, in seconds.
    let best: Double
    let open: (LoggedDay) -> Void

    var body: some View {
        // Not lazy: every day is there before it scrolls into view, so on
        // Apple TV Down from the range tabs finds the days even when the
        // calendar starts below the screen.
        StatsBlockColumns(minWidth: StatsMetrics.blockMinWidth, maxWidth: StatsMetrics.blockMaxWidth,
                          spacing: StatsMetrics.blockGap) {
            ForEach(blocks) { block in
                VStack(alignment: .leading, spacing: StatsMetrics.monthGap) {
                    if let month = block.month {
                        Text(month.formatted(.dateTime.month(.wide).year()))
                            .font(AppFont.ui(.callout, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1) // full-text: fixed label
                            .accessibilityAddTraits(.isHeader)
                    }
                    days(block)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("stats.calendar.\(block.id)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tvFocusSection()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats.calendar")
    }

    /// Rows of equal cells. Each week is its own focus area on Apple TV,
    /// so Down from a day reaches the next week even when that week has no
    /// day straight below (a month's last week is often one or two days).
    private func days(_ block: CalendarBlock) -> some View {
        VStack(spacing: StatsMetrics.cellGap) {
            HStack(spacing: StatsMetrics.cellGap) {
                ForEach(block.weekdays.indices, id: \.self) { index in
                    Text(block.weekdays[index])
                        .font(TextStyle.detail)
                        .foregroundStyle(.secondary)
                        .lineLimit(1) // full-text: fixed label
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
            }
            ForEach(block.weeks.indices, id: \.self) { week in
                HStack(spacing: StatsMetrics.cellGap) {
                    ForEach(block.weeks[week].indices, id: \.self) { index in
                        if let day = block.weeks[week][index] {
                            cell(day)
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
    }

    @ViewBuilder
    private func cell(_ day: LoggedDay) -> some View {
        let level = ReadingCalendar.level(day.reading, best: best)
        let number = Text(day.day.formatted(.dateTime.day()))
            .font(AppFont.ui(.callout))
            .monospacedDigit()
            .lineLimit(1) // full-text: fixed label
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .aspectRatio(1, contentMode: .fit)
        if level == 0 {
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

/// The calendar's blocks in as many equal columns as fit, each between
/// `minWidth` and `maxWidth` wide, rows from the top, from the leading edge.
private struct StatsBlockColumns: SwiftUI.Layout {
    let minWidth: CGFloat
    let maxWidth: CGFloat
    let spacing: CGFloat

    private func columns(_ width: CGFloat) -> (count: Int, width: CGFloat) {
        let count = max(Int((width + spacing) / (minWidth + spacing)), 1)
        let each = (width - spacing * CGFloat(count - 1)) / CGFloat(count)
        return (count, min(each, maxWidth))
    }

    private func rowHeights(_ subviews: Subviews, _ grid: (count: Int, width: CGFloat)) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: grid.count).map { start in
            subviews[start..<min(start + grid.count, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: grid.width, height: nil)).height }
                .max() ?? 0
        }
    }

    private func width(_ proposal: ProposedViewSize) -> CGFloat {
        guard let width = proposal.width, width.isFinite, width > 0 else { return minWidth }
        return width
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let grid = columns(width(proposal))
        let heights = rowHeights(subviews, grid)
        let used = min(grid.count, max(subviews.count, 1))
        return CGSize(width: grid.width * CGFloat(used) + spacing * CGFloat(used - 1),
                      height: heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // The same columns `sizeThatFits` chose for the width it was offered.
        let grid = columns(width(proposal))
        let heights = rowHeights(subviews, grid)
        var y = bounds.minY
        for (row, height) in heights.enumerated() {
            for column in 0..<grid.count {
                let index = row * grid.count + column
                guard index < subviews.count else { break }
                subviews[index].place(at: CGPoint(x: bounds.minX + CGFloat(column) * (grid.width + spacing), y: y),
                                      anchor: .topLeading,
                                      proposal: ProposedViewSize(width: grid.width, height: nil))
            }
            y += height + spacing
        }
    }
}
