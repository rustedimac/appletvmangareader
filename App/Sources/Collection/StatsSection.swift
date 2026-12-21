import SwiftUI
import Charts
import MangaCore

extension AppModel {
    /// Collection > Stats for the active profile.
    var readingStats: ReadingStats {
        state.readingStats(profile: activeProfile.id, gates: contentGates,
                           favorites: favorites.count, bookmarks: visibleBookmarks.count)
    }

    /// The profile's reading log over the period of `range` holding `date`
    /// (nil = the current one).
    func readingSummary(_ range: ReadingRange, at date: Date? = nil) -> ReadingRangeSummary {
        state.readingSummary(profile: activeProfile.id, range: range, at: date)
    }

    /// What the profile read on one day; series it can't see are counted
    /// in the day's totals and not listed.
    func dayReading(_ day: Date) -> DayReading {
        state.dayReading(profile: activeProfile.id, gates: contentGates, on: day)
    }

    /// The series the profile read longest over the summary's days, at most
    /// `StatsMetrics.mostReadCount`; ones it can't see by name are left out.
    func mostRead(_ summary: ReadingRangeSummary) -> [SeriesReading] {
        guard let first = summary.days.first?.day, let last = summary.days.last?.day else { return [] }
        let breakdown = state.readingBreakdown(profile: activeProfile.id, gates: contentGates, from: first, through: last)
        return Array(breakdown.series.prefix(StatsMetrics.mostReadCount))
    }

    /// The series read more or less this week than last
    /// (`AppState.weekOverWeek`).
    var weekOverWeek: [SeriesChange] {
        state.weekOverWeek(profile: activeProfile.id, gates: contentGates, limit: StatsMetrics.mostReadCount)
    }

    /// The summary's reading by format, server, library, language and
    /// author. Asks each server for its library names once a session; the
    /// Libraries bars fill in when they arrive.
    func readingSplits(_ summary: ReadingRangeSummary) -> ReadingSplits {
        guard let first = summary.days.first?.day, let last = summary.days.last?.day else {
            return ReadingSplits(formats: [], servers: [], authors: [])
        }
        for server in state.servers { libraryNames.request(server: server.id, client: client(for: server)) }
        return state.readingSplits(profile: activeProfile.id, gates: contentGates, from: first, through: last) {
            self.libraryNames.name(server: $0, library: $1)
        }
    }

    /// The profile's reading in one calendar year (Year in Review), or one
    /// month of it (Monthly Recap).
    func yearInReview(_ year: Int, month: Int? = nil) -> YearInReview? {
        state.yearInReview(profile: activeProfile.id, gates: contentGates, year: year, month: month)
    }

    /// Reading, paused and finished series among those read.
    var seriesStates: SeriesStates {
        state.seriesStates(profile: activeProfile.id, gates: contentGates)
    }

    /// Pause Stats and Show Stats (Settings > History and Stats).
    var statsPreferences: StatsPreferences {
        get { state.statsPreferences(profile: activeProfile.id) }
        set {
            let profile = activeProfile.id
            update { $0.setStatsPreferences(newValue, profile: profile) }
        }
    }

    /// "2026-12" for each month the profile read in.
    var readingMonths: Set<String> {
        state.profileData[activeProfile.id.uuidString]?.activity?.monthsRead ?? []
    }

    /// The first day in the profile's reading log, if any.
    var readingLogStart: Date? {
        state.profileData[activeProfile.id.uuidString]?.activity?.days.keys
            .compactMap { ReadingActivity.date(fromDayKey: $0) }.min()
    }
}

/// Collection > Stats. From the top: tiles for now (today, streak, read
/// state), then one stretch of the reading log picked with the range tabs
/// and the period bar under them (a calendar week, month or year, stepped
/// with ‹ ›, `StatsPeriodBar`): its tiles, minutes per day (per month for Year and All), the series
/// read longest (Most Read), the genres and tags the reading went to
/// (`StatsFacets`), when the reading happened (`StatsPatterns`, behind the
/// `statsPatterns` gate), what kind of reading it was (`StatsSplits`, behind
/// `statsBreakdowns`, which also adds the Reading, Paused and Finished
/// tiles), the hidden stats (all time, behind the `statsHidden` gate), and
/// a calendar whose days open what was read that day
/// (`StatsDayView`).
///
/// On Apple TV the range tabs, the Most Read rows and the days with
/// reading take focus; days without reading and everything else are plain.
struct StatsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess
    @Binding var path: NavigationPath
    /// A page behind More Stats; nil for Collection > Stats itself.
    var page: StatsPage?
    @State private var range: ReadingRange = StatsSection.savedRange
    /// The day the period on screen is picked by; nil = the current one.
    @State private var anchor: Date? = StatsSection.periodAnchor
    @FocusState private var focus: String?
    /// Hide Titles, as shown; the rows are built from it.
    @State private var titlesHidden = StatsSection.hidesTitles
    #if os(iOS)
    /// The share card picked from the ⋯ menu.
    @State private var sharedCard: StatsShareFile?
    #endif

    var body: some View {
        let summary = model.readingSummary(range, at: anchor)
        VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.l)) {
            if let page {
                pageContent(page, summary: summary)
            } else {
                mainContent(summary)
            }
        }
        // A page may have changed the range or period: pick them up on the
        // way back.
        .onAppear { range = Self.savedRange; anchor = Self.periodAnchor }
        .onChange(of: anchor) { _, picked in Self.periodAnchor = picked }
        .task(id: "\(range.rawValue) \(anchor?.timeIntervalSinceReferenceDate ?? 0)") {
            if page == .whatYouRead, StatsPart.genres.isOpen { await model.fillReadingFacets(model.readingSummary(range, at: anchor)) }
        }
        // Apple TV: on the margin line with the section tabs and Favorites.
        .padding(.top, platformValue(tv: Space.l, touch: Space.s))
        .padding(.bottom, platformValue(tv: 30, touch: Space.l))
        #if os(iOS)
        // Stats itself: Share and Hide Titles in the page's ⋯ menu (John,
        // 2026-12-20).
        .toolbar {
            if page == nil {
                ToolbarItem(placement: .topBarTrailing) { moreMenu(summary) }
            }
        }
        .statsShareSheet($sharedCard)
        #endif
    }

    /// Collection > Stats itself: what matters at a glance, then More
    /// Stats for the rest (plan section 0a, John 2026-12-20).
    @ViewBuilder
    private func mainContent(_ summary: ReadingRangeSummary) -> some View {
        let stats = model.readingStats
        tileGrid(Array(tiles(stats).prefix(2)), prefix: "stats")
        if featureAccess.isUnlocked(.statsGoals) {
            StatsGoals(daily: model.state.dailyGoalProgress(profile: model.activeProfile.id),
                       yearly: model.state.yearlyGoalPace(profile: model.activeProfile.id))
        }
        Text(footnote)
            .font(AppFont.ui(.callout))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("stats.footnote")
        rangeTabs
        tileGrid(tiles(summary), prefix: "stats.range")
        #if os(tvOS)
        hideTitlesButton
            .tvFocusSection()
        #endif
        reviewButtons
        if summary.days.isEmpty {
            emptyPage
        } else {
            chart(summary)
            if StatsPart.mostRead.isOpen {
                mostRead(model.mostRead(summary))
            }
        }
        moreStats(chapters: stats.chaptersRead)
        // With Achievements open, the hidden stats reached live there.
        if !featureAccess.isUnlocked(.statsAchievements) {
            hiddenStats(title: "Hidden Stats")
        }
        // Last: under Year and All it is the longest part.
        if !summary.days.isEmpty, StatsPart.calendar.isOpen {
            StatsCalendar(blocks: ReadingCalendar.blocks(summary.days, byMonth: range.showsMonths),
                          best: summary.bestDay?.reading.seconds ?? 0) { day in
                path.append(StatsDayRoute(day: day.day))
            }
        }
    }

    /// A page behind More Stats: its own range tabs (starting on the range
    /// picked last), then its parts.
    @ViewBuilder
    private func pageContent(_ page: StatsPage, summary: ReadingRangeSummary) -> some View {
        switch page {
        case .patterns:
            rangeTabs
            let patterns = model.state.readingPatterns(profile: model.activeProfile.id, days: summary.days)
            if patterns.isEmpty {
                emptyPage
            } else {
                StatsPatterns(patterns: patterns)
                tileGrid(tiles(patterns), prefix: "stats.patterns", focusable: true)
            }
        case .whatYouRead:
            if featureAccess.isUnlocked(.statsBreakdowns) {
                stateTiles(model.seriesStates)
                weekCompare(model.weekOverWeek)
            }
            rangeTabs
            let tally = model.readingFacets(summary)
            if summary.activeDays == 0 {
                emptyPage
            } else {
                if StatsPart.genres.isOpen, !tally.isEmpty {
                    StatsFacets(tally: tally)
                }
                if featureAccess.isUnlocked(.statsBreakdowns) {
                    StatsSplits(splits: model.readingSplits(summary))
                }
            }
        case .goals:
            let profile = model.activeProfile.id
            StatsGoals(daily: model.state.dailyGoalProgress(profile: profile),
                       yearly: model.state.yearlyGoalPace(profile: profile))
            StatsGoalCharts(path: model.state.yearlyGoalPath(profile: profile),
                            weeks: model.state.dailyGoalWeeks(profile: profile))
            if model.readingGoals.isEmpty {
                Text("No goal set. A goal adds a ring for today and a line for the year here.")
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("stats.goals.none")
            }
            RowCard(tvSpacing: 12) {
                NavigationLink {
                    ReadingGoalsView()
                } label: {
                    Text(model.readingGoals.isEmpty ? "Set Goals" : "Change Goals")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, platformValue(tv: 0, touch: Space.xs))
                        .rowChevron()
                }
                .listRowButtonStyle()
                .accessibilityIdentifier("stats.goals.change")
            }
            .tvFocusSection()
        case .achievements:
            StatsAchievements(ladders: achievements)
            hiddenStats(title: "Secret", focusable: true)
        case .allTime:
            tileGrid(Array(tiles(model.readingStats).dropFirst(2)), prefix: "stats")
        }
    }

    private var emptyPage: some View {
        Text("Days you read show up here.")
            .font(AppFont.ui(.callout))
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("stats.empty")
    }

    /// The range tabs, and under them the period on screen with ‹ ›.
    private var rangeTabs: some View {
        VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.s)) {
            tabBar
            if range != .all {
                StatsPeriodBar(range: range, anchor: $anchor, firstDay: model.readingLogStart,
                               monthsRead: model.readingMonths)
            }
        }
    }

    private var tabBar: some View {
        SectionTabBar(tabs: ReadingRange.allCases, selection: $range, title: \.title,
                      identifier: { "stats.range.\($0.rawValue)" }, focus: $focus,
                      focusKey: { "range.\($0.rawValue)" }, trackIdentifier: "stats.ranges")
            .onChange(of: range) { _, picked in
                if UITestingSeed.isUITesting {
                    Self.uiTestingRange = picked
                } else {
                    UserDefaults.standard.set(picked.rawValue, forKey: Self.rangeKey)
                }
            }
            // The whole width is one focus area, so Down from the
            // section tabs and Up from any day lands on the range tabs.
            .frame(maxWidth: .infinity, alignment: .leading)
            .tvFocusSection()
    }

    /// More Stats: a row for each page, with one number where it is cheap.
    /// A page whose gate is locked has no row.
    private func moreStats(chapters: Int) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            RowCardHeader("More Stats")
            RowCard(tvSpacing: 12) {
                if featureAccess.isUnlocked(.statsPatterns) {
                    moreRow(.patterns, detail: nil)
                }
                moreRow(.whatYouRead, detail: nil)
                if featureAccess.isUnlocked(.statsGoals) {
                    moreRow(.goals, detail: nil)
                }
                if featureAccess.isUnlocked(.statsAchievements) {
                    let reached = achievements.reduce(0) { $0 + $1.reached.count }
                    moreRow(.achievements, detail: reached == 1 ? "1 step" : "\(reached.formatted()) steps")
                }
                moreRow(.allTime, detail: chapters == 1 ? "1 chapter" : "\(chapters.formatted()) chapters")
            }
            .tvFocusSection()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stats.more")
    }

    private func moreRow(_ page: StatsPage, detail: String?) -> some View {
        Button {
            path.append(StatsPageRoute(page: page))
        } label: {
            HStack(spacing: Space.m) {
                Text(page.title)
                    .lineLimit(1) // full-text: fixed label
                    .layoutPriority(1)
                Spacer(minLength: Space.s)
                if let detail {
                    Text(detail)
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1) // full-text: fixed label
                        .fixedSize()
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, platformValue(tv: 0, touch: Space.xs))
            .rowChevron()
        }
        .listRowButtonStyle()
        .accessibilityIdentifier("stats.more.\(page.rawValue)")
    }

    /// The series read longest in the range, most time first. Only series
    /// the profile can see by name (`AppState.readingBreakdown`); with none
    /// to name there is no section.
    @ViewBuilder
    private func mostRead(_ series: [SeriesReading]) -> some View {
        if !series.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Most Read")
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                RowCard(tvSpacing: 12, separatorLeading: HistoryMetrics.coverWidth + Space.m) {
                    ForEach(series) { entry in
                        StatsSeriesRow(series: entry.series, detail: detail(entry),
                                       trailing: Self.duration(entry.reading.seconds),
                                       identifier: "stats.mostRead.\(entry.series.ref.seriesID)",
                                       hidesTitle: titlesHidden) {
                            path.append(entry.series)
                        }
                    }
                }
                .tvFocusSection()
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("stats.mostRead")
        }
    }

    /// This Week vs Last Week: the series whose time changed most, the
    /// change on the right. Whatever range is open, so it sits above the
    /// range tabs with the other tiles that don't follow them.
    @ViewBuilder
    private func weekCompare(_ changes: [SeriesChange]) -> some View {
        if !changes.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("This Week vs Last Week")
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                RowCard(tvSpacing: 12, separatorLeading: HistoryMetrics.coverWidth + Space.m) {
                    ForEach(changes) { entry in
                        StatsSeriesRow(series: entry.series,
                                       detail: "\(Self.duration(entry.thisWeek)) this week · \(Self.duration(entry.lastWeek)) last week",
                                       trailing: (entry.change > 0 ? "+" : "−") + Self.duration(abs(entry.change)),
                                       identifier: "stats.weekCompare.\(entry.series.ref.seriesID)",
                                       hidesTitle: titlesHidden) {
                            path.append(entry.series)
                        }
                    }
                }
                .tvFocusSection()
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("stats.weekCompare")
        }
    }

    /// The ladders, from the whole log.
    private var achievements: [AchievementProgress] {
        model.state.achievements(profile: model.activeProfile.id, seriesFinished: model.seriesStates.finished)
    }

    /// Stats that unlock at milestones, over the whole log whatever range
    /// is open. A stat not reached yet leaves nothing on screen (John,
    /// 2026-12-15), and so does the section until the first one is.
    /// On the Achievements page they are the Secret group.
    @ViewBuilder
    private func hiddenStats(title: String, focusable: Bool = false) -> some View {
        let reached = featureAccess.isUnlocked(.statsHidden)
            ? model.state.hiddenStats(profile: model.activeProfile.id, gates: model.contentGates,
                                    onTV: Self.isTV).filter(\.isUnlocked) : []
        if !reached.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title)
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                tileGrid(reached.map(tile), prefix: "stats.hidden", focusable: focusable)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("stats.hiddenStats")
        }
    }

    static let rangeKey = "mangareader.statsRange"
    static let hidesTitlesKey = "mangareader.statsHidesTitles"

    /// Hide Titles: Stats and its day pages show no series titles or
    /// covers, only the numbers, for a screen others can see. Kept per
    /// device; UI tests always start with it off.
    static var hidesTitles: Bool {
        UITestingSeed.isUITesting ? uiTestingHidesTitles : UserDefaults.standard.bool(forKey: hidesTitlesKey)
    }

    /// UI tests: the switch lasts for the launch only.
    @MainActor private static var uiTestingHidesTitles = false
    /// The period stepped to: kept while the app runs, so a More Stats
    /// page and the way back show the same one; each launch starts on now.
    @MainActor private static var periodAnchor: Date?
    /// UI tests: the range picked lasts for the launch only, so each test
    /// starts on Month and a More Stats page still follows the pick.
    @MainActor private static var uiTestingRange = ReadingRange.month

    private func toggleTitles() {
        titlesHidden.toggle()
        if UITestingSeed.isUITesting {
            Self.uiTestingHidesTitles = titlesHidden
        } else {
            UserDefaults.standard.set(titlesHidden, forKey: Self.hidesTitlesKey)
        }
    }

    private var hideTitlesLabel: some View {
        Label(titlesHidden ? "Show Titles" : "Hide Titles", panelImage: titlesHidden ? "eye" : "eye.slash")
    }

    #if os(tvOS)
    private var hideTitlesButton: some View {
        Button(action: toggleTitles) { hideTitlesLabel }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("stats.hideTitles")
            .focused($focus, equals: "hideTitles")
    }
    #else
    /// The Stats page's ⋯ menu: Share (its gate open, with reading in the
    /// range) and Hide Titles.
    private func moreMenu(_ summary: ReadingRangeSummary) -> some View {
        Menu {
            if featureAccess.isUnlocked(.statsShareCard), let card = shareCard(summary) {
                Button {
                    sharedCard = card.file().map { StatsShareFile(url: $0) }
                } label: {
                    Label("Share", panelImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("stats.share")
            }
            Button(action: toggleTitles) { hideTitlesLabel }
                .accessibilityIdentifier("stats.hideTitles")
        } label: {
            Label("More", panelImage: "ellipsis")
        }
        .labelStyle(.iconOnly)
        .accessibilityIdentifier("stats.menu")
    }
    #endif

    /// The recaps on offer (`StatsYearRoute.offered`), each on its own
    /// line under the range's tiles (Apple TV: under Hide Titles), so Apple
    /// TV's Down from the range tabs still lands where it did.
    @ViewBuilder
    private var reviewButtons: some View {
        ForEach(StatsYearRoute.offered(model: model, featureAccess: featureAccess), id: \.self) { route in
            reviewButton(route, id: route.month == nil ? "yearInReview" : "monthlyRecap")
        }
    }

    private func reviewButton(_ route: StatsYearRoute, id: String) -> some View {
        Button {
            path.append(route)
        } label: {
            Label(route.title, panelImage: "calendar")
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("stats.\(id)")
        .focused($focus, equals: id)
        .tvFocusSection()
    }

    /// The range picked last on this device (Month at first). UI tests
    /// always start on Month, so one test's pick doesn't reach the next.
    private static var savedRange: ReadingRange {
        if UITestingSeed.isUITesting { return uiTestingRange }
        guard let raw = UserDefaults.standard.string(forKey: rangeKey),
              let picked = ReadingRange(rawValue: raw) else { return .month }
        return picked
    }

    private func tile(_ p: HiddenStatProgress) -> Tile {
        let value: String
        switch p.stat {
        case .bingeDay: value = Int(p.value).formatted()
        case .webtoonDistance:
            value = Measurement(value: p.value, unit: UnitLength.meters)
                .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0...1))))
        default: value = Self.duration(p.value)
        }
        return Tile(id: p.stat.rawValue, value: value, label: p.stat.title)
    }

    /// "120 pages", with the server when there are several.
    private func detail(_ entry: SeriesReading) -> String {
        var parts = [entry.reading.pages == 1 ? "1 page" : "\(entry.reading.pages.formatted()) pages"]
        if model.servers.count > 1, let server = model.state.server(entry.series.ref.serverID) {
            parts.append(server.name)
        }
        return parts.joined(separator: " · ")
    }

    private struct Tile {
        let id: String; let value: String; let label: String
        /// Drawn under the label: the streak's week of dots.
        var week: [ReadingDay?]? = nil
    }

    private struct ChartPoint: Identifiable {
        let day: Date
        let minutes: Double
        var id: Date { day }
    }

    /// `focusable`: each tile takes focus on Apple TV (`TVFocusLift`), for
    /// a page whose only other content can't (Achievements' Secret, Reading
    /// Patterns), so the page scrolls to them.
    private func tileGrid(_ tiles: [Tile], prefix: String, focusable: Bool = false) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: StatsMetrics.tileMinWidth), spacing: StatsMetrics.gap,
                                     alignment: .leading)],
                  alignment: .leading, spacing: StatsMetrics.gap) {
            ForEach(tiles, id: \.id) { tile in
                Group {
                    if focusable {
                        TVFocusLift { StatTile(value: tile.value, label: tile.label, week: tile.week) }
                    } else {
                        StatTile(value: tile.value, label: tile.label, week: tile.week)
                    }
                }
                .accessibilityIdentifier("\(prefix).\(tile.id)")
            }
        }
    }

    /// Reading, Paused and Finished, each only when it counts a series;
    /// picking one lists its series (`StatsStateView`).
    private func stateTiles(_ s: SeriesStates) -> some View {
        let counts: [(SeriesState, Int)] = [(.reading, s.reading), (.paused, s.paused), (.finished, s.finished)]
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: StatsMetrics.tileMinWidth), spacing: StatsMetrics.gap,
                                            alignment: .leading)],
                         alignment: .leading, spacing: StatsMetrics.gap) {
            ForEach(counts.filter { $0.1 > 0 }, id: \.0) { state, count in
                Button { path.append(StatsStateRoute(state: state)) } label: {
                    StatTile(value: count.formatted(), label: state.title)
                }
                .buttonStyle(StatsTileButtonStyle())
                .accessibilityIdentifier("stats.\(state.rawValue)")
            }
        }
        .tvFocusSection()
    }

    /// What is true now, whatever range is open.
    private func tiles(_ s: ReadingStats) -> [Tile] {
        [
            Tile(id: "today", value: Self.duration(s.today.seconds), label: "Today"),
            Tile(id: "streak", value: Self.days(s.streak), label: "Streak", week: s.thisWeek),
            Tile(id: "chapters", value: s.chaptersRead.formatted(), label: "Chapters Read"),
            Tile(id: "series", value: s.seriesStarted.formatted(), label: "Series Read"),
            Tile(id: "caughtUp", value: s.seriesCaughtUp.formatted(), label: "Up to Date"),
            Tile(id: "favorites", value: s.favorites.formatted(), label: "Favorites"),
            Tile(id: "bookmarks", value: s.bookmarks.formatted(), label: "Bookmarks"),
        ]
    }

    /// The open range of the reading log.
    private func tiles(_ s: ReadingRangeSummary) -> [Tile] {
        let daysRead = s.range == .all ? s.activeDays.formatted() : "\(s.activeDays) of \(s.days.count)"
        let best = s.bestDay.map { "Best Day, \($0.day.formatted(.dateTime.month(.abbreviated).day()))" } ?? "Best Day"
        return [
            Tile(id: "time", value: Self.duration(s.total.seconds), label: "Time Read"),
            Tile(id: "pages", value: s.total.pages.formatted(), label: "Pages Read"),
            Tile(id: "days", value: daysRead, label: "Days Read"),
            Tile(id: "best", value: Self.duration(s.bestDay?.reading.seconds ?? 0), label: best),
            Tile(id: "longestStreak", value: Self.days(s.longestStreak?.days ?? 0), label: "Longest Streak"),
        ]
    }

    #if os(iOS)
    /// The open range's tiles as a picture to share: its days and the same
    /// numbers the tiles show, no series. Nil when the range has no reading.
    private func shareCard(_ summary: ReadingRangeSummary) -> StatsShareCard? {
        guard summary.activeDays > 0, let first = summary.days.first?.day, let last = summary.days.last?.day else { return nil }
        let numbers = tiles(summary).map { StatsShareCard.Number(value: $0.value, label: $0.label) }
        let day = Date.FormatStyle(date: .abbreviated, time: .omitted)
        return StatsShareCard(span: first == last ? last.formatted(day) : "\(first.formatted(day)) – \(last.formatted(day))",
                              headline: numbers[0], numbers: Array(numbers.dropFirst()))
    }
    #endif

    private func chart(_ summary: ReadingRangeSummary) -> some View {
        let monthly = summary.range.showsMonths
        let points: [ChartPoint] = monthly
            ? ReadingCalendar.months(summary.days).map { ChartPoint(day: $0.month, minutes: $0.reading.seconds / 60) }
            : summary.days.map { ChartPoint(day: $0.day, minutes: $0.reading.seconds / 60) }
        let label: Date.FormatStyle = monthly ? .dateTime.month(.abbreviated)
            : (summary.range == .week ? .dateTime.weekday(.abbreviated) : .dateTime.month(.abbreviated).day())
        return VStack(alignment: .leading, spacing: Space.xs) {
            Text(monthly ? "Minutes Read per Month" : "Minutes Read per Day")
                .font(AppFont.ui(.callout, weight: .semibold))
                .foregroundStyle(.secondary)
            Chart(points) { point in
                BarMark(x: .value("Day", point.day, unit: monthly ? .month : .day),
                        y: .value("Minutes", point.minutes))
            }
            .chartXAxis {
                // Each label starts at its tick, so none runs past the
                // chart's trailing edge.
                AxisMarks(values: ticks(points, range: summary.range)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: label, anchor: .topLeading)
                }
            }
            .frame(height: StatsMetrics.chartHeight)
            .accessibilityIdentifier("stats.chart")
        }
    }

    /// Where the chart's labels go: every day of a week; every seventh day
    /// of a month, leaving out the last week so the newest label has room
    /// before the trailing edge; at most seven months of a longer range.
    private func ticks(_ points: [ChartPoint], range: ReadingRange) -> [Date] {
        let days = points.map(\.day)
        switch range {
        case .week: return days
        case .month: return stride(from: 0, to: max(days.count - 7, 1), by: 7).map { days[$0] }
        case .year, .all:
            let step = max(Int((Double(days.count) / 7).rounded(.up)), 1)
            return stride(from: 0, to: days.count, by: step).map { days[$0] }
        }
    }

    /// How the range's sittings went.
    private func tiles(_ p: ReadingPatterns) -> [Tile] {
        let longest = p.longestSittingDay.map { "Longest, \($0.formatted(.dateTime.month(.abbreviated).day()))" }
            ?? "Longest Sitting"
        var tiles = [
            Tile(id: "sittings", value: p.sittings.formatted(), label: "Sittings"),
            Tile(id: "average", value: Self.duration(p.averageSitting), label: "Average Sitting"),
            Tile(id: "longest", value: Self.duration(p.longestSitting), label: longest),
        ]
        if let pace = p.pagesPerMinute {
            tiles.append(Tile(id: "pace", value: pace.formatted(.number.precision(.fractionLength(1))), label: "Pages a Minute"))
        }
        return tiles
    }

    private var footnote: String {
        let counts = "Chapters, series and Up to Date come from each series' read state."
        if model.statsPreferences.pausesRecording {
            return "Stats are paused in Settings, so reading time and pages aren't being counted. " + counts
        }
        guard let start = model.readingLogStart else {
            return "Reading time and pages start counting the next time you read. " + counts
        }
        return "Reading time and pages are counted since \(start.formatted(date: .long, time: .omitted)). " + counts
    }

    #if os(tvOS)
    static let isTV = true
    #else
    static let isTV = false
    #endif

    static func days(_ count: Int) -> String { count == 1 ? "1 day" : "\(count) days" }

    /// "1h 5m", "12m", "0m": short enough for the narrowest tile.
    static func duration(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded(.down))
        return Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .narrow, zeroValueUnits: .hide))
            .ifEmpty("0 min")
    }
}

extension StatsSection {
    /// "1 hour, 5 minutes", for VoiceOver.
    static func spokenDuration(_ seconds: Double) -> String {
        let minutes = max(Int((seconds / 60).rounded(.down)), seconds > 0 ? 1 : 0)
        return Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .wide, zeroValueUnits: .hide))
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}

/// One number on Collection > Stats: its label, then the value large
/// under it. Label first so a longer translated label still reads before
/// the number; no info mark or note (John 2026-12-20).
struct StatTile: View {
    let value: String
    let label: String
    var week: [ReadingDay?]? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label)
                .font(AppFont.ui(.callout))
                .foregroundStyle(.secondary)
                .lineLimit(1) // full-text: fixed label
            Text(value)
                .font(AppFont.numbers(.title2, weight: .semibold))
                .lineLimit(1) // full-text: fixed label
                .minimumScaleFactor(platformValue(tv: 1, touch: 0.7))
            if let week {
                WeekDots(days: week).padding(.top, Space.xs)
            }
        }
        // Tiles in a row share the tallest one's height (the Streak tile with its dots).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(StatsMetrics.tilePadding)
        .cardBackground(radius: Radius.inner)
        .accessibilityElement(children: .combine)
    }
}

/// A tile that opens something: lifts while focused on Apple TV (like
/// `TVFocusLift`), dims while pressed on iPhone and iPad.
struct StatsTileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Lifted(configuration: configuration)
    }

    private struct Lifted: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .opacity(configuration.isPressed ? 0.6 : 1)
                .scaleEffect(isFocused ? 1.04 : 1)
                .shadow(color: .black.opacity(isFocused ? 0.3 : 0), radius: 12, y: 6)
                .animation(.easeOut(duration: 0.15), value: isFocused)
                .contentShape(Rectangle())
        }
    }
}

/// This week under the streak, one 。-shaped dot a day with its letter:
/// filled orange when read, grey when not, an outline for days to come,
/// and today ringed (visual elements sheet, John 2026-12-20). Flat, no
/// flame, no motion.
struct WeekDots: View {
    /// From the calendar's first weekday; nil for days still to come.
    let days: [ReadingDay?]

    var body: some View {
        let today = days.lastIndex { $0 != nil }
        let calendar = Calendar.current
        let letters = calendar.veryShortStandaloneWeekdaySymbols
        HStack(spacing: 0) {
            ForEach(days.indices, id: \.self) { index in
                VStack(spacing: Space.xxs) {
                    dot(days[index], isToday: index == today)
                    Text(letters[(calendar.firstWeekday - 1 + index) % letters.count])
                        .font(AppFont.ui(.caption2))
                        .foregroundStyle(.secondary)
                        .lineLimit(1) // full-text: fixed label
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: Self.size * 2.4 * 7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(days.filter { !($0?.isEmpty ?? true) }.count) of 7 days read this week")
    }

    @ViewBuilder
    private func dot(_ day: ReadingDay?, isToday: Bool) -> some View {
        let read = !(day?.isEmpty ?? true)
        Group {
            if day == nil {
                Circle().strokeBorder(AppColor.progressTrack, lineWidth: Self.line)
            } else {
                Circle().fill(read ? AppColor.progressOnPage : AppColor.progressTrack)
            }
        }
        .frame(width: Self.size, height: Self.size)
        .padding(Self.line + Self.ringGap)
        .overlay {
            if isToday { Circle().strokeBorder(AppColor.progressOnPage, lineWidth: Self.line) }
        }
    }

    static let size: CGFloat = platformValue(tv: 18, touch: 10)
    static let line: CGFloat = platformValue(tv: 2.5, touch: 1.5)
    static let ringGap: CGFloat = platformValue(tv: 3, touch: 2)
}

enum StatsMetrics {
    static let tileMinWidth: CGFloat = platformValue(tv: 300, touch: 150)
    static let gap: CGFloat = platformValue(tv: Space.m, touch: Space.s)
    static let tilePadding: CGFloat = platformValue(tv: Space.m, touch: Space.s)
    static let chartHeight: CGFloat = platformValue(tv: 210, touch: 180)
    /// One calendar block (a month, or a short range): seven day cells
    /// across. Apple TV cells stay at least `Size.minTarget` (66 pt) wide.
    static let blockMinWidth: CGFloat = platformValue(tv: 510, touch: 280)
    static let blockMaxWidth: CGFloat = platformValue(tv: 580, touch: 364)
    /// Between two blocks.
    static let blockGap: CGFloat = platformValue(tv: Space.l, touch: Space.xl)
    /// Between a month's name and its weekday letters (John, 2026-12-21:
    /// more air than between the rows of days, less than between months).
    static let monthGap: CGFloat = Space.m
    /// Series listed under Most Read.
    static let mostReadCount = 5
    /// Names listed under Genres and under Tags.
    static let facetCount = 5
    /// Series whose genres one visit to Stats asks the servers for.
    static let facetFetches = 20
    static let facetRowGap: CGFloat = Space.s
    static let facetBarHeight: CGFloat = platformValue(tv: 8, touch: 6)
    /// Between two days.
    static let cellGap: CGFloat = platformValue(tv: Space.xs, touch: Space.xs)
}

/// The pages behind Collection > Stats' More Stats (plan section 0a).
enum StatsPage: String, Hashable {
    /// Days of the week, time of day, sittings and pace (`statsPatterns`).
    case patterns
    /// Reading, Paused and Finished, genres and tags, and the time by
    /// format, server and author (`statsBreakdowns` for all but genres).
    case whatYouRead
    /// The goal cards, this year's path and the daily goal by week, and a
    /// row to set the goals (`statsGoals`).
    case goals
    /// The ladders and the hidden stats reached (`statsAchievements`).
    case achievements
    /// Chapters and series read, up to date, favorites and bookmarks.
    case allTime

    var title: String {
        switch self {
        case .patterns: "Reading Patterns"
        case .whatYouRead: "What You Read"
        case .goals: "Goals"
        case .achievements: "Achievements"
        case .allTime: "All Time"
        }
    }
}

struct StatsPageRoute: Hashable {
    /// Nil for Stats itself (iPhone and iPad: from Collection's bar).
    let page: StatsPage?
}

/// A More Stats page, pushed from Stats; on iPhone and iPad also Stats
/// itself (`page` nil).
struct StatsPageView: View {
    let page: StatsPage?
    @Binding var path: NavigationPath

    private var title: String { page?.title ?? "Stats" }

    var body: some View {
        ScrollView(.vertical) {
            #if os(tvOS)
            // tvOS pushed pages have no navigation title.
            Text(title)
                .font(AppFont.ui(.title3, weight: .bold))
                .lineLimit(1) // full-text: fixed label
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Space.l)
            #endif
            StatsSection(path: $path, page: page)
                .backScrollsToTop()
        }
        .screenMargins()
        .browseBar(title, titled: true)
        .accessibilityIdentifier("stats.page.\(page?.rawValue ?? "stats")")
    }
}
