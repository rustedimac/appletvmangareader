import SwiftUI
import MangaCore

/// Under Stats' range tabs: the week, month or year on screen, with ‹ ›
/// to step to the one before or after (visual elements sheet, "Moving
/// between months", John 2026-12-20). › stops at the current period and ‹
/// at the first with reading. On iPhone and iPad a tap on a month's title
/// opens the year's months as a grid; on Apple TV the period is one
/// capsule that Left and Right step while it has focus, and Select comes
/// back to the current period. All has no period, so no bar.
struct StatsPeriodBar: View {
    let range: ReadingRange
    /// The day the period is picked by; nil = the current period.
    @Binding var anchor: Date?
    /// The first day of the reading log.
    let firstDay: Date?
    /// "2026-12" for each month with reading (the grid's dots).
    let monthsRead: Set<String>
    #if os(iOS)
    /// The month grid opened under the title.
    let monthsOpened: () -> Void
    @State private var showsMonths = false
    #endif

    private var date: Date { anchor ?? Date() }
    private var isCurrent: Bool { range.samePeriod(date, Date()) }
    private var canGoBack: Bool {
        guard let firstDay, let start = range.period(containing: date)?.start,
              let first = range.period(containing: firstDay)?.start else { return false }
        return start > first
    }

    private func step(_ by: Int) {
        let next = range.step(date, by: by)
        anchor = range.samePeriod(next, Date()) || next > Date() ? nil : next
    }

    /// "Dec 14 – 20", "December 2026", "2026" (the year added to a week
    /// of another year).
    private var title: String {
        guard let period = range.period(containing: date) else { return range.title }
        let last = period.end.addingTimeInterval(-1)
        switch range {
        case .week:
            let sameYear = Calendar.current.isDate(period.start, equalTo: Date(), toGranularity: .year)
            let days: Date.IntervalFormatStyle = .interval.month(.abbreviated).day()
            return (period.start..<last).formatted(sameYear ? days : days.year())
        case .month: return period.start.formatted(.dateTime.month(.wide).year())
        default: return period.start.formatted(.dateTime.year())
        }
    }

    /// The current period's days so far: "Dec 1 – 21, so far".
    private var soFar: String {
        let start = range.period(containing: Date())?.start ?? Date()
        let days = Calendar.current.isDateInToday(start) ? start.formatted(.dateTime.month(.abbreviated).day())
            : (start..<Date()).formatted(.interval.month(.abbreviated).day())
        return "\(days), so far"
    }

    private var backToNow: String { "This \(range.title)" }

    var body: some View {
        #if os(tvOS)
        HStack(spacing: Space.l) {
            Button { anchor = nil } label: {
                HStack(spacing: Space.m) {
                    Image(panelName: "chevron.left").foregroundStyle(canGoBack ? .primary : .tertiary)
                    Text(title).monospacedDigit()
                    Image(panelName: "chevron.right").foregroundStyle(isCurrent ? .tertiary : .primary) // row-ok: the next-period arrow, not a row
                }
            }
            .borderedButtonStyle()
            .onMoveCommand { direction in
                if direction == .left, canGoBack { step(-1) }
                if direction == .right, !isCurrent { step(1) }
            }
            .accessibilityLabel(title)
            .accessibilityIdentifier("stats.period")
            Text(isCurrent ? soFar : "Select for \(backToNow)")
                .font(AppFont.ui(.callout))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tvFocusSection()
        #else
        VStack(spacing: Space.m) {
            HStack {
                arrow("chevron.left", id: "back", enabled: canGoBack) { step(-1) }
                if !Platform.isMac { Spacer(minLength: Space.s) } // the Mac's stand beside the name
                VStack(spacing: Space.xxs) {
                    titleButton
                    if isCurrent {
                        Text(soFar)
                            .font(AppFont.ui(.footnote))
                            .foregroundStyle(.secondary)
                    } else {
                        Button(backToNow) { anchor = nil; showsMonths = false }
                            .font(AppFont.ui(.footnote, weight: .semibold))
                            .accessibilityIdentifier("stats.period.current")
                    }
                }
                if !Platform.isMac { Spacer(minLength: Space.s) }
                arrow("chevron.right", id: "next", enabled: !isCurrent) { step(1) } // row-ok: the next-period arrow, not a row
            }
            .frame(maxWidth: .infinity)
            if showsMonths, range == .month {
                StatsMonthGrid(anchor: $anchor, firstDay: firstDay, monthsRead: monthsRead) { showsMonths = false }
            }
        }
        .onChange(of: range) { showsMonths = false }
        #endif
    }

    #if os(iOS)
    /// A month's title opens the grid; a week's or year's is plain text.
    @ViewBuilder
    private var titleButton: some View {
        let text = Text(title)
            .font(AppFont.ui(.body, weight: .semibold))
            .monospacedDigit()
            .rowLines()
            .multilineTextAlignment(.center)
        if range == .month {
            Button {
                withMotion(.snappy) { showsMonths.toggle() }
                if showsMonths { monthsOpened() }
            } label: {
                HStack(spacing: Space.xs) {
                    text
                    Image(panelName: "chevron.down")
                        .font(AppFont.ui(.caption, weight: .semibold))
                        .rotationEffect(.degrees(showsMonths ? 180 : 0))
                }
                .hoverFill(edge: EdgeInsets(top: -Space.xs, leading: -Space.s, bottom: -Space.xxs, trailing: -Space.s))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityHint("Shows the year's months")
            .accessibilityIdentifier("stats.period")
        } else {
            text.accessibilityIdentifier("stats.period")
        }
    }

    private func arrow(_ glyph: String, id: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        StatsPeriodArrow(glyph: glyph, enabled: enabled, action: action)
            // One that can't be used is gone; its room stays, so the name doesn't move.
            .opacity(Platform.isMac && !enabled ? 0 : 1)
            .accessibilityHidden(Platform.isMac && !enabled)
            .accessibilityLabel(id == "back" ? "Previous \(range.title)" : "Next \(range.title)")
            .accessibilityIdentifier("stats.period.\(id)")
    }
    #endif
}

#if os(iOS)
/// ‹ or ›: a 32 pt filled circle inside a 44 pt target, grey when it
/// can't step.
struct StatsPeriodArrow: View {
    let glyph: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(panelName: glyph)
                .font(AppFont.ui(.callout, weight: .semibold))
                .foregroundStyle(enabled ? Color.accentColor : Color(uiColor: .tertiaryLabel))
                .frame(width: StatsPeriodMetrics.arrow, height: StatsPeriodMetrics.arrow)
                .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                .hoverFill(Circle())
                .frame(width: Size.minTarget, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The circle, not the target, sits on the page's (or card's) edge.
        .padding(.horizontal, (StatsPeriodMetrics.arrow - Size.minTarget) / 2)
        .disabled(!enabled)
    }
}

/// The months of one year, four across: an orange dot under each month
/// with reading, the month on screen filled. Months before the first
/// reading or after this one can't be picked.
struct StatsMonthGrid: View {
    @Binding var anchor: Date?
    let firstDay: Date?
    let monthsRead: Set<String>
    let close: () -> Void
    @State private var year: Int

    init(anchor: Binding<Date?>, firstDay: Date?, monthsRead: Set<String>, close: @escaping () -> Void) {
        _anchor = anchor
        self.firstDay = firstDay
        self.monthsRead = monthsRead
        self.close = close
        _year = State(initialValue: Calendar.current.component(.year, from: anchor.wrappedValue ?? Date()))
    }

    private var calendar: Calendar { .current }
    private var thisYear: Int { calendar.component(.year, from: Date()) }
    private var firstYear: Int { firstDay.map { calendar.component(.year, from: $0) } ?? thisYear }

    private func start(_ month: Int) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: 1))
    }

    private func canPick(_ month: Int) -> Bool {
        guard let start = start(month) else { return false }
        let first = ReadingRange.month.period(containing: firstDay ?? Date())?.start ?? Date()
        return start >= first && start <= Date()
    }

    var body: some View {
        VStack(spacing: Space.m) {
            HStack {
                StatsPeriodArrow(glyph: "chevron.left", enabled: year > firstYear) { year -= 1 }
                    .accessibilityLabel("Previous Year")
                Spacer()
                Text(String(year))
                    .font(AppFont.ui(.body, weight: .semibold))
                    .monospacedDigit()
                Spacer()
                StatsPeriodArrow(glyph: "chevron.right", enabled: year < thisYear) { year += 1 } // row-ok: the next-year arrow, not a row
                    .accessibilityLabel("Next Year")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: StatsPeriodMetrics.cellGap), count: 4),
                      spacing: StatsPeriodMetrics.cellGap) {
                ForEach(1...12, id: \.self) { month in cell(month) }
            }
            HStack {
                Text("Dot: you read that month")
                    .font(AppFont.ui(.footnote))
                    .foregroundStyle(.secondary)
                Spacer(minLength: Space.s)
                Button("This Month") { anchor = nil; close() }
                    .font(AppFont.ui(.footnote, weight: .semibold))
                    .accessibilityIdentifier("stats.months.current")
            }
        }
        .padding(StatsMetrics.tilePadding)
        .cardBackground()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats.months")
    }

    private func cell(_ month: Int) -> some View {
        let start = start(month)
        let picked = start.map { ReadingRange.month.samePeriod($0, anchor ?? Date()) } ?? false
        let read = monthsRead.contains(String(format: "%04d-%02d", year, month))
        let open = canPick(month)
        return Button {
            guard let start else { return }
            anchor = ReadingRange.month.samePeriod(start, Date()) ? nil : start
            close()
        } label: {
            VStack(spacing: Space.xs) {
                Text(calendar.shortMonthSymbols[month - 1])
                    .font(AppFont.ui(.subheadline, weight: picked ? .semibold : .regular))
                Circle()
                    .fill(read ? (picked ? AppColor.onTintFill : AppColor.progressOnPage) : .clear)
                    .frame(width: StatsPeriodMetrics.dot, height: StatsPeriodMetrics.dot)
            }
            .foregroundStyle(picked ? AppColor.onTintFill : (open ? Color(uiColor: .label) : Color(uiColor: .tertiaryLabel)))
            .frame(maxWidth: .infinity, minHeight: StatsPeriodMetrics.cellHeight)
            .background(picked ? AppColor.tintFill : .clear,
                        in: RoundedRectangle(cornerRadius: StatsPeriodMetrics.cellRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!open)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityValue(read ? "Read" : "")
        .accessibilityIdentifier(String(format: "stats.month.%04d-%02d", year, month))
    }
}

enum StatsPeriodMetrics {
    /// The visible circle of ‹ and › (visual elements sheet).
    static let arrow: CGFloat = 32
    static let cellHeight: CGFloat = 52
    /// Inner shapes are 14 (ui-shapes: cards 22, inner 14).
    static let cellRadius: CGFloat = 14
    static let cellGap: CGFloat = 6
    static let dot: CGFloat = 5
}
#endif
