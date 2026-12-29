import SwiftUI
import Charts
import MangaCore

extension AppModel {
    /// The profile's reading goals; none until it sets one.
    var readingGoals: ReadingGoals {
        get { state.goals(profile: activeProfile.id) }
        set {
            let profile = activeProfile.id
            update { $0.setGoals(newValue, profile: profile) }
        }
    }

    /// Today's Japanese pages (as on Stats > Words) and the goal for them;
    /// nil without one.
    var japaneseGoal: (pages: Int, goal: Int)? {
        guard let goal = readingGoals.japanesePages else { return nil }
        let now = Date()
        return (state.japanesePages(profile: activeProfile.id, gates: contentGates, from: now, through: now).words, goal)
    }
}

/// Reading goals on Collection > Stats: today's minutes and Japanese pages
/// as rings and the year's chapters as a bar with a mark where an even pace
/// would be. Each card shows only when its goal is set (Settings > History
/// and Stats > Reading Goals); with none there is nothing here. Plain:
/// nothing takes focus on Apple TV.
struct StatsGoals<Tiles: View>: View {
    let daily: DailyGoalProgress?
    let yearly: YearlyGoalPace?
    let japanese: (pages: Int, goal: Int)?
    /// The Mac's one row of cards: after today's, before the others.
    var tileCount = 0
    @ViewBuilder let tiles: Tiles
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    private var sideBySide: Bool {
        #if os(iOS)
        return sizeClass == .regular
        #else
        return true
        #endif
    }

    var body: some View {
        if Tiles.self != EmptyView.self || daily != nil || yearly != nil || japanese != nil {
            Group {
                #if targetEnvironment(macCatalyst)
                StatsTileGrid(count: tileCount + [daily != nil, japanese != nil, yearly != nil].filter { $0 }.count) { cards }
                #else
                // Side by side where there is room, one over the other on iPhone.
                let layout = sideBySide ? AnyLayout(HStackLayout(alignment: .top, spacing: StatsMetrics.gap))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: StatsMetrics.gap))
                layout { cards }
                #endif
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("stats.goals")
        }
    }

    @ViewBuilder
    private var cards: some View {
        if let daily {
            ringCard(daily.fraction, value: "\(daily.minutes) of \(daily.goal) min", label: "Today's Goal", id: "daily")
        }
        tiles
        if let japanese {
            ringCard(min(1, Double(japanese.pages) / Double(japanese.goal)),
                     value: "\(japanese.pages) of \(japanese.goal)", label: "Japanese Pages Today", id: "japanese")
        }
        if let yearly { yearlyCard(yearly) }
    }

    private func ringCard(_ fraction: Double, value: String, label: String, id: String) -> some View {
        // The Mac's text is shorter than the ring: from the top, so the figures line up.
        HStack(alignment: Platform.isMac ? .top : .center, spacing: StatsMetrics.tilePadding) {
            ProgressRing(fraction: fraction, diameter: GoalMetrics.ring,
                         lineWidth: GoalMetrics.ringWidth, closesWithDot: true)
            text(value: value, label: fraction >= 1 ? "\(label), Reached" : label)
        }
        .card(identifier: "stats.goals.\(id)")
    }

    private func yearlyCard(_ year: YearlyGoalPace) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            let pace = Self.paceLabel(year), parts = pace.components(separatedBy: ", ")
            text(value: "\(year.chapters.formatted()) of \(year.goal.formatted())", label: Platform.isMac ? parts[0] : pace)
            if Platform.isMac, parts.count > 1 { // under the figure, which stands level with its neighbours'
                Text(parts[1]).font(AppFont.ui(.callout)).foregroundStyle(.secondary).rowLines()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    TitleProgressBar(fraction: year.fraction)
                    // Where reading the same every day would be today.
                    Rectangle().fill(Color.primary)
                        .frame(width: GoalMetrics.paceMark, height: GoalMetrics.paceHeight)
                        .offset(x: (geo.size.width - GoalMetrics.paceMark) * year.paceFraction)
                }
                .frame(height: geo.size.height)
            }
            .frame(height: GoalMetrics.paceHeight)
            .accessibilityHidden(true)
        }
        .card(identifier: "stats.goals.yearly")
    }

    /// "Chapters This Year, On Pace", or what a week needs from here while
    /// that is within reach, else how far behind the pace it is.
    static func paceLabel(_ year: YearlyGoalPace) -> String {
        if year.isMet { return "Chapters This Year, Reached" }
        if year.behind == 0 { return "Chapters This Year, On Pace" }
        guard let week = year.perWeekToReach else { return "Chapters This Year" }
        guard year.isWithinReach else { return "Chapters This Year, \(year.behind.formatted()) Behind Pace" }
        return "Chapters This Year, \(week.formatted()) a Week to Reach"
    }

    private func text(value: String, label: String) -> some View {
        let name = Text(label)
            .font(AppFont.ui(.callout))
            .foregroundStyle(.secondary)
            .rowLines(2)
        return VStack(alignment: .leading, spacing: Space.xxs) {
            if Platform.isMac { name } // as on the tiles beside it
            Text(value)
                .font(AppFont.numbers(.title2, weight: .semibold))
                .lineLimit(1) // full-text: fixed label
                .minimumScaleFactor(platformValue(tv: 1, touch: 0.7))
            if !Platform.isMac { name }
        }
        .accessibilityElement(children: .combine)
    }
}

extension StatsGoals where Tiles == EmptyView {
    init(daily: DailyGoalProgress?, yearly: YearlyGoalPace?, japanese: (pages: Int, goal: Int)?) {
        self.init(daily: daily, yearly: yearly, japanese: japanese) {}
    }
}

private extension View {
    func card(identifier: String) -> some View {
        frame(maxWidth: .infinity, maxHeight: Platform.isMac ? .infinity : nil,
              alignment: Platform.isMac ? .topLeading : .leading)
            .padding(StatsMetrics.tilePadding)
            .cardBackground(radius: Platform.isMac ? Radius.inner : Radius.card)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifier)
    }
}

/// On the Mac a chart scrolled out of sight could keep its old size when the
/// window was resized: once the new width rests, it's a new chart.
struct ChartFollowsWindow: ViewModifier {
    @State private var width: CGFloat = 0
    @State private var settled: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .id(settled)
            .onGeometryChange(for: CGFloat.self) { Platform.isMac ? $0.size.width : 0 } action: { width = $0 }
            .task(id: width) {
                if settled != 0, (try? await Task.sleep(for: RemoteImage.settling)) == nil { return }
                settled = width
            }
    }
}

private enum GoalMetrics {
    static let ring: CGFloat = platformValue(tv: 72, touch: 44)
    static let ringWidth: CGFloat = platformValue(tv: 10, touch: 6)
    static let paceMark: CGFloat = platformValue(tv: 4, touch: 2)
    /// The pace mark stands out past the bar on both sides.
    static let paceHeight: CGFloat = ProgressBarStyle.height + paceMark * 3
}

/// Stats > More Stats > Goals, under the cards: this year's chapters as a
/// line against an even pace up to the goal, and how many days of each of
/// the last eight weeks reached the daily goal. Plain: nothing here takes
/// focus on Apple TV.
struct StatsGoalCharts: View {
    let path: YearlyGoalPath?
    let weeks: [DailyGoalWeek]?

    var body: some View {
        if let path { pathChart(path) }
        if let weeks { weekChart(weeks) }
    }

    private func pathChart(_ path: YearlyGoalPath) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Chapters This Year")
                .font(AppFont.ui(.callout, weight: .semibold))
                .foregroundStyle(.secondary)
            Chart {
                // The even pace: nothing on the first day, the goal on the last.
                ForEach([(path.year.start, 0), (path.year.end, path.goal)], id: \.0) { pace in
                    LineMark(x: .value("Day", pace.0), y: .value("Chapters", pace.1),
                             series: .value("Line", "Even Pace"))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }
                ForEach(path.points, id: \.day) { point in
                    LineMark(x: .value("Day", point.day), y: .value("Chapters", point.chapters),
                             series: .value("Line", "Read"))
                        .foregroundStyle(.tint)
                }
            }
            .chartXScale(domain: path.year.start...path.year.end)
            .chartXAxis {
                AxisMarks(values: .stride(by: .month, count: 2)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.month(.abbreviated), anchor: .topLeading).font(TextStyle.badge)
                }
            }
            .frame(height: StatsMetrics.chartHeight)
            // The marks' names run into each other above this.
            .dynamicTypeSize(...DynamicTypeSize.tightFit)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Chapters this year: \(path.points.last?.chapters ?? 0) of \(path.goal)")
            .accessibilityIdentifier("stats.goals.path")
            .modifier(ChartFollowsWindow())
        }
    }

    private func weekChart(_ weeks: [DailyGoalWeek]) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Days at Your Daily Goal, by Week")
                .font(AppFont.ui(.callout, weight: .semibold))
                .foregroundStyle(.secondary)
            Chart(weeks, id: \.start) { week in
                BarMark(x: .value("Week", week.start, unit: .weekOfYear), y: .value("Days", week.daysMet))
            }
            .chartYScale(domain: 0...7)
            .chartYAxis {
                AxisMarks(values: [0, 7]) { _ in
                    AxisGridLine()
                    AxisValueLabel().font(TextStyle.badge)
                }
            }
            .chartXAxis {
                AxisMarks(values: weeks.map(\.start)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day(), anchor: .topLeading).font(TextStyle.badge)
                }
            }
            .frame(height: StatsMetrics.chartHeight * 0.7)
            // The marks' names run into each other above this.
            .dynamicTypeSize(...DynamicTypeSize.tightFit)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Days at your daily goal this week: \(weeks.last?.daysMet ?? 0) of 7")
            .accessibilityIdentifier("stats.goals.weeks")
            .modifier(ChartFollowsWindow())
        }
    }
}

/// Settings > History and Stats > Reading Goals: minutes a day, chapters a
/// year, Japanese pages a day and a streak's rest days, each Off until
/// picked. A change applies as picked.
struct ReadingGoalsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                SettingsPicker("Daily Goal", selection: $model.readingGoals.dailyMinutes,
                               options: [nil] + ReadingGoals.dailyChoices.map(Optional.some),
                               systemImage: "timer") { $0.map { "\($0) Minutes" } ?? "Off" }
                    .accessibilityIdentifier("goals.daily")
                SettingsPicker("Yearly Goal", selection: $model.readingGoals.yearlyChapters,
                               options: [nil] + ReadingGoals.yearlyChoices.map(Optional.some),
                               systemImage: "calendar") { $0.map { "\($0.formatted()) Chapters" } ?? "Off" }
                    .accessibilityIdentifier("goals.yearly")
            } footer: {
                SettingsFooter("Goals show in Collection > Stats, for this profile only.")
            }
            #if os(iOS)
            if model.readingGoals.dailyMinutes != nil { GoalReminderSection() }
            #endif
            Section {
                SettingsPicker("Daily Japanese", selection: $model.readingGoals.japanesePages,
                               options: [nil] + ReadingGoals.japaneseChoices.map(Optional.some),
                               systemImage: "character.book.closed") { $0.map { "\($0) Pages" } ?? "Off" }
                    .accessibilityIdentifier("goals.japanese")
            } footer: {
                SettingsFooter("Counts series your server marks as Japanese.")
            }
            Section {
                SettingsPicker("Rest Days", selection: $model.readingGoals.restDays,
                               options: [nil] + ReadingGoals.restChoices.map(Optional.some),
                               systemImage: "moon.zzz") { $0.map { "\($0) a Week" } ?? "Off" }
                    .accessibilityIdentifier("goals.restDays")
            } footer: {
                SettingsFooter("Days without reading that don't end your streak.")
            }
        }
        .settingsPage("Reading Goals", systemImage: "target")
    }
}
