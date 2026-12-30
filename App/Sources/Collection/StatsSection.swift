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
        Array((readingBreakdown(summary)?.series ?? []).prefix(StatsMetrics.mostReadCount))
    }

    /// The summary's reading by series; nil for a summary without days.
    func readingBreakdown(_ summary: ReadingRangeSummary) -> ReadingBreakdown? {
        guard let first = summary.days.first?.day, let last = summary.days.last?.day else { return nil }
        return state.readingBreakdown(profile: activeProfile.id, gates: contentGates, from: first, through: last)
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

    /// How much of each library is finished (`AppState.finishedByLibrary`),
    /// from the Library's saved series counts.
    var finishedByLibrary: [PatternBar] {
        state.finishedByLibrary(profile: activeProfile.id, gates: contentGates,
                                libraryName: { self.libraryNames.name(server: $0, library: $1) },
                                seriesCount: { id, library in
                                    self.state.server(id).flatMap { self.libraryStats(for: $0) }?.seriesCount(in: library)
                                })
    }

    /// Chapters that arrived each week in the favorites the profile can see,
    /// without Not Tracked and Hide Activity series.
    var newChaptersByWeek: [PatternBar] {
        isGuest ? [] : state.newChaptersByWeek(favorites.filter { !isUntracked($0.series) })
    }

    /// The stars the profile gave series (Rate on the series page).
    func rating(of ref: SeriesRef) -> Int? {
        isGuest ? nil : state.rating(of: ref, profile: activeProfile.id)
    }

    func setRating(_ stars: Int?, of series: SeriesSummary) {
        guard !isGuest else { return }
        let profile = activeProfile.id
        update { $0.setRating(stars, of: series, profile: profile) }
        sendRating(stars, of: series.ref)
    }

    /// How many series got each number of stars (`AppState.ratingSpread`).
    var ratingSpread: [PatternBar] {
        isGuest ? [] : state.ratingSpread(profile: activeProfile.id, gates: contentGates)
    }

    /// Asks the servers with a finished series for their library names and
    /// series counts; the saved counts show until the answer.
    func loadFinishedByLibrary() {
        let finished = state.seriesByState(profile: activeProfile.id, gates: contentGates)[.finished] ?? []
        for id in Set(finished.map(\.series.ref.serverID)) {
            guard let server = state.server(id), server.kind != .opds else { continue }
            libraryNames.request(server: id, client: client(for: server))
            refreshLibraryStats(for: server)
        }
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
        state.statsActivity(profile: activeProfile.id)?.monthsRead ?? []
    }

    /// The first day in the profile's reading log, if any.
    var readingLogStart: Date? {
        state.statsActivity(profile: activeProfile.id)?.days.keys
            .compactMap { ReadingActivity.date(fromDayKey: $0) }.min()
    }
}

/// Collection > Stats. From the top: today and the streak, the goals, then
/// one stretch of the reading log picked with the range tabs and the period
/// bar under them (`StatsPeriodBar`): its tiles, its days (a calendar for a
/// week or a month, whose days open `StatsDayView`, and bars) and the series
/// read longest (Most Read). Under those the recaps and More Stats, whose
/// pages (`StatsPage`) this view also draws.
///
/// On Apple TV the range tabs, the Most Read rows and the days with
/// reading take focus; days without reading and everything else are plain.
struct StatsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess
    @Environment(\.dynamicTypeSize) private var textSize
    @Binding var path: NavigationPath
    /// A page behind More Stats; nil for Collection > Stats itself.
    var page: StatsPage?
    #if os(iOS)
    /// The month grid opened under `periodBarID`.
    var monthsOpened: () -> Void = {}
    static let periodBarID = "stats.periodBar"
    #endif
    @State private var range: ReadingRange = StatsSection.savedRange
    /// The day the period on screen is picked by; nil = the current one.
    @State private var anchor: Date? = StatsSection.periodAnchor
    @FocusState private var focus: String?
    /// Hide Titles, as shown; the rows are built from it.
    @State private var titlesHidden = StatsSection.hidesTitles
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The share card picked from the ⋯ menu.
    @State private var sharedCard: StatsShareFile?
    private var words: WordListModel { .shared }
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
        .onAppear {
            range = Self.savedRange
            anchor = Self.periodAnchor
            #if os(iOS)
            words.bind(model)
            #endif
            if page == .whatYouRead, featureAccess.isUnlocked(.statsBreakdowns) { model.loadFinishedByLibrary() }
        }
        .onChange(of: anchor) { _, picked in Self.periodAnchor = picked }
        .task(id: "\(range.rawValue) \(anchor?.timeIntervalSinceReferenceDate ?? 0)") {
            if page == .whatYouRead, StatsPart.genres.isOpen { await model.fillReadingFacets(model.readingSummary(range, at: anchor)) }
        }
        // Apple TV: on the margin line with the section tabs and Favorites.
        .padding(.top, platformValue(tv: Space.l, touch: Space.s))
        .padding(.bottom, platformValue(tv: 30, touch: Space.l))
        #if os(iOS)
        .statsShareSheet($sharedCard)
        #endif
    }

    /// Collection > Stats itself: what matters at a glance, then More
    /// Stats for the rest (plan section 0a, John 2026-12-20).
    @ViewBuilder
    private func mainContent(_ summary: ReadingRangeSummary) -> some View {
        let stats = model.readingStats
        #if targetEnvironment(macCatalyst)
        nowCards(stats)
        #else
        tileGrid(Array(tiles(stats).prefix(2)), prefix: "stats")
        if featureAccess.isUnlocked(.statsGoals) {
            StatsGoals(daily: model.state.dailyGoalProgress(profile: model.activeProfile.id),
                       yearly: model.state.yearlyGoalPace(profile: model.activeProfile.id),
                       japanese: model.japaneseGoal)
        }
        #endif
        #if os(iOS)
        rangeRow { moreMenu(summary) }
        #else
        rangeTabs
        #endif
        tileGrid(tiles(summary), prefix: "stats.range")
        #if os(tvOS)
        hideTitlesButton
            .tvFocusSection()
        #endif
        if summary.activeDays == 0 {
            emptyPage
        } else {
            activity(summary)
            if StatsPart.mostRead.isOpen, !(Platform.isMac && showsCalendar) {
                mostRead(model.mostRead(summary))
            }
        }
        reviewButtons
        moreStats(chapters: stats.chaptersRead)
        // With Achievements open, the hidden stats reached live there.
        if !featureAccess.isUnlocked(.statsAchievements) {
            hiddenStats(title: "Hidden Stats")
        }
        note([footnote, model.unsentProgressLine].compactMap { $0 }.joined(separator: " "), id: "footnote")
    }

    /// The range's days: the calendar for a week or a month, the bars for
    /// any range. Side by side where there is room; on iPhone a month is
    /// its calendar alone, which says the same as its bars.
    @ViewBuilder
    private func activity(_ summary: ReadingRangeSummary) -> some View {
        if showsCalendar {
            let calendar = StatsCalendar(days: summary.wholePeriod()) { path.append(StatsDayRoute(day: $0.day)) }
            if isWide {
                // The calendar leads, so on Apple TV Down from above lands
                // on its days; the bars are as tall as it is.
                HStack(alignment: .top, spacing: StatsMetrics.blockGap) {
                    calendar
                    #if targetEnvironment(macCatalyst)
                    // The calendar says each day's minutes under the pointer:
                    // no second chart of the same days.
                    if StatsPart.mostRead.isOpen {
                        mostRead(model.mostRead(summary)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    #else
                    chart(summary, fills: true)
                    #endif
                }
                .fixedSize(horizontal: false, vertical: true)
                .tvFocusSection()
            } else {
                calendar
                if range == .week { chart(summary) }
            }
        } else {
            chart(summary)
        }
    }

    private var showsCalendar: Bool { (range == .week || range == .month) && StatsPart.calendar.isOpen }

    #if targetEnvironment(macCatalyst)
    /// Today, the streak and the goals in one row; today's minutes are in its
    /// goal's card when it has one.
    private func nowCards(_ stats: ReadingStats) -> some View {
        let profile = model.activeProfile.id, hasGoals = featureAccess.isUnlocked(.statsGoals)
        let daily = hasGoals ? model.state.dailyGoalProgress(profile: profile) : nil
        let now = tiles(stats).prefix(2).filter { daily == nil || $0.id != "today" }
        return StatsGoals(daily: daily, yearly: hasGoals ? model.state.yearlyGoalPace(profile: profile) : nil,
                          japanese: hasGoals ? model.japaneseGoal : nil, tileCount: now.count) {
            ForEach(now, id: \.id) { tile in
                StatTile(value: tile.value, label: tile.label, week: tile.week).accessibilityIdentifier("stats.\(tile.id)")
            }
        }
    }
    #endif

    private var isWide: Bool {
        #if os(iOS)
        return sizeClass == .regular
        #else
        return true
        #endif
    }

    private func note(_ text: String, id: String) -> some View {
        Text(text)
            .font(AppFont.ui(.callout))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("stats.\(id)")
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
                tileGrid(tiles(patterns), prefix: "stats.patterns", focusable: true)
                books(patterns)
                StatsPatterns(patterns: patterns)
            }
        case .whatYouRead:
            rangeTabs
            if featureAccess.isUnlocked(.statsBreakdowns), range == .week, range.samePeriod(anchor ?? Date(), Date()) {
                weekCompare(model.weekOverWeek)
            }
            let tally = model.readingFacets(summary)
            if summary.activeDays == 0 {
                emptyPage
            } else {
                if featureAccess.isUnlocked(.statsBreakdowns), let read = model.readingBreakdown(summary),
                   !read.timedSeries.isEmpty {
                    tileGrid(tiles(read), prefix: "stats.variety", focusable: true)
                }
                if StatsPart.genres.isOpen, !tally.isEmpty {
                    StatsFacets(tally: tally)
                }
                if featureAccess.isUnlocked(.statsBreakdowns) {
                    StatsSplits(splits: model.readingSplits(summary))
                }
            }
            if featureAccess.isUnlocked(.statsBreakdowns) {
                stateTiles(model.seriesStates)
                StatsBarList(title: "Finished by Library", bars: model.finishedByLibrary, identifier: "stats.finishedByLibrary",
                             rowPrefix: "stats.split", isCount: true)
                StatsBarList(title: "Your Ratings", bars: model.ratingSpread, identifier: "stats.ratings",
                             rowPrefix: "stats.split", isCount: true)
                StatsBarList(title: "New Chapters in Favorites", bars: model.newChaptersByWeek, identifier: "stats.newChapters",
                             rowPrefix: "stats.split", isCount: true)
            }
        case .goals:
            let profile = model.activeProfile.id
            StatsGoals(daily: model.state.dailyGoalProgress(profile: profile),
                       yearly: model.state.yearlyGoalPace(profile: profile),
                       japanese: model.japaneseGoal)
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
            StatsAchievements(ladders: achievements,
                              firsts: model.state.firsts(profile: model.activeProfile.id, gates: model.contentGates))
            hiddenStats(title: "Secret", focusable: true)
        case .words:
            #if os(iOS)
            rangeTabs
            wordsPage
            #else
            EmptyView()
            #endif
        case .allTime:
            tileGrid(Array(tiles(model.readingStats).dropFirst(2)), prefix: "stats")
            note("Chapters, series and Up to Date come from what each series has marked read, so they include reading from before Stats.",
                 id: "allTime.footnote")
        }
    }

    private var emptyPage: some View {
        note(model.readingLogStart == nil ? "Days you read show up here."
             : "Nothing read \(range == .all ? "yet" : "in this \(range.title.lowercased())").", id: "empty")
    }

    private var rangeTabs: some View { rangeRow { EmptyView() } }

    /// The range tabs with `trailing` at the end of their row, and under
    /// them the period on screen with ‹ ›.
    private func rangeRow(@ViewBuilder trailing: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.s)) {
            HStack(spacing: Space.s) {
                tabBar
                trailing()
            }
            if range != .all {
                #if os(tvOS)
                StatsPeriodBar(range: range, anchor: $anchor, firstDay: model.readingLogStart,
                               monthsRead: model.readingMonths)
                #else
                StatsPeriodBar(range: range, anchor: $anchor, firstDay: model.readingLogStart,
                               monthsRead: model.readingMonths, monthsOpened: monthsOpened)
                    .id(Self.periodBarID)
                #endif
            }
        }
    }

    private var tabBar: some View {
        SectionTabBar(tabs: ReadingRange.allCases, selection: $range, title: \.title,
                      identifier: { "stats.range.\($0.rawValue)" }, focus: $focus,
                      focusKey: { "range.\($0.rawValue)" }, trackIdentifier: "stats.ranges")
            #if os(iOS)
            // At large text the tabs scroll: not under the ⋯ beside them.
            .clipShape(Capsule())
            #endif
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
                    moreRow(.achievements, detail: reached == 0 ? nil : "\(reached.formatted()) earned")
                }
                #if os(iOS)
                if featureAccess.isUnlocked(.statsWords), !words.list.isEmpty || words.recent.lookupDays != nil {
                    moreRow(.words, detail: words.list.isEmpty ? nil : "\(words.list.entries.count.formatted()) saved")
                }
                #endif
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
            ValueRowStack {
                Text(page.title)
                    .rowLines()
                    .layoutPriority(1)
                Spacer(minLength: Space.s)
                if let detail {
                    Text(detail)
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .rowLines()
                        .fixedSize(horizontal: !textSize.stacksRows, vertical: true)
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
    /// change on the right. Shown while the range is this week.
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
        #if os(iOS)
        let kanji = words.list.kanjiSaved
        #else
        let kanji = 0
        #endif
        let reached = featureAccess.isUnlocked(.statsHidden)
            ? model.state.hiddenStats(profile: model.activeProfile.id, gates: model.contentGates,
                                    onTV: Self.isTV, kanji: kanji).filter(\.isUnlocked) : []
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
            .borderedButtonStyle()
            .accessibilityIdentifier("stats.hideTitles")
            .focused($focus, equals: "hideTitles")
    }
    #else
    /// The ⋯ menu at the end of Stats' range tabs: Share (its gate open,
    /// with reading in the range) and Hide Titles. In the page, not the bar:
    /// the bar belongs to every section (John, 2026-12-24).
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
                .labelStyle(.iconOnly)
                .imageScale(.large)
                // Larger dots would touch the tabs beside them.
                .dynamicTypeSize(...DynamicTypeSize.tightFit)
                .frame(width: Size.minTarget, height: SectionTabMetrics.tabHeight, alignment: Platform.isMac ? .center : .trailing)
                .contentShape(Rectangle())
                .hoverFill(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("stats.menu")
    }
    #endif

    /// The recaps on offer (`StatsYearRoute.offered`), each on its own
    /// line under Most Read.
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
        .borderedButtonStyle()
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
        case .bingeDay, .polyglot, .kanjiHunter: value = Int(p.value).formatted()
        case .comeback: value = "\(Int(p.value).formatted()) days"
        case .timeTraveler: value = "\(Int(p.value).formatted()) years"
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
        let value: Double
        var id: Date { day }
    }

    /// `focusable`: each tile takes focus on Apple TV (`TVFocusLift`), for
    /// a page whose only other content can't (Achievements' Secret, Reading
    /// Patterns), so the page scrolls to them.
    private func tileGrid(_ tiles: [Tile], prefix: String, focusable: Bool = false) -> some View {
        tileRow(count: tiles.count) {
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

    /// Tiles in columns. On iPhone and iPad, tiles that fit on one row
    /// share its whole width; on the Mac see `StatsTileGrid`.
    @ViewBuilder
    private func tileRow<Tiles: View>(count: Int, @ViewBuilder tiles: () -> Tiles) -> some View {
        #if targetEnvironment(macCatalyst)
        StatsTileGrid(count: count, tiles: tiles)
        #else
        let content = tiles()
        let grid = LazyVGrid(columns: [GridItem(.adaptive(minimum: StatsMetrics.tileMinWidth), spacing: StatsMetrics.gap,
                                                alignment: .leading)],
                             alignment: .leading, spacing: StatsMetrics.gap) { content }
        if Platform.isTV || count < 2 {
            grid
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: StatsMetrics.gap) {
                    content.frame(minWidth: StatsMetrics.tileMinWidth, maxWidth: .infinity)
                }
                .fixedSize(horizontal: false, vertical: true)
                grid
            }
        }
        #endif
    }

    /// Reading, Paused and Finished, each only when it counts a series;
    /// picking one lists its series (`StatsStateView`).
    /// All time, so they sit under what follows the range.
    @ViewBuilder
    private func stateTiles(_ s: SeriesStates) -> some View {
        let counts = [(SeriesState.reading, s.reading), (.paused, s.paused), (.finished, s.finished)].filter { $0.1 > 0 }
        if !counts.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("All Your Series")
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                tileRow(count: counts.count) {
                    ForEach(counts, id: \.0) { state, count in
                        Button { path.append(StatsStateRoute(state: state)) } label: {
                            StatTile(value: count.formatted(), label: state.title)
                        }
                        .buttonStyle(StatsTileButtonStyle())
                        .accessibilityIdentifier("stats.\(state.rawValue)")
                    }
                }
                .tvFocusSection()
            }
        }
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
        ]
    }

    /// How spread out the open range's reading is: the series read, and the
    /// share of their time the longest read took.
    private func tiles(_ b: ReadingBreakdown) -> [Tile] {
        var tiles = [Tile(id: "series", value: b.timedSeries.count.formatted(), label: "Series Read")]
        for (count, label) in [(1, "Time on Top 1"), (3, "Time on Top 3")] {
            guard let share = b.share(ofTop: count) else { continue }
            tiles.append(Tile(id: "top\(count)", value: share.formatted(.percent.precision(.fractionLength(0))), label: label))
        }
        return tiles
    }

    #if os(iOS)
    /// The open range as a picture to share: its days, the numbers its
    /// tiles show and its longest streak, no series. Nil when the range has no reading.
    private func shareCard(_ summary: ReadingRangeSummary) -> StatsShareCard? {
        guard summary.activeDays > 0, let first = summary.days.first?.day, let last = summary.days.last?.day else { return nil }
        let streak = Tile(id: "longestStreak", value: Self.days(summary.longestStreak?.days ?? 0), label: "Longest Streak")
        let numbers = (tiles(summary) + [streak]).map { StatsShareCard.Number(value: $0.value, label: $0.label) }
        let day = Date.FormatStyle(date: .abbreviated, time: .omitted)
        return StatsShareCard(span: first == last ? last.formatted(day) : "\(first.formatted(day)) – \(last.formatted(day))",
                              headline: numbers[0], numbers: Array(numbers.dropFirst()))
    }
    #endif

    /// `fills`: as tall as what stands beside it.
    private func chart(_ summary: ReadingRangeSummary, fills: Bool = false) -> some View {
        let monthly = summary.chartsByMonth
        let days = summary.wholePeriod()
        let points: [ChartPoint] = monthly
            ? ReadingCalendar.months(days).map { ChartPoint(day: $0.month, value: $0.reading.seconds / 60) }
            : days.map { ChartPoint(day: $0.day, value: $0.reading.seconds / 60) }
        return bars(monthly ? "Minutes Read per Month" : "Minutes Read per Day", points, monthly: monthly,
                    unit: "Minutes", fills: fills)
    }

    /// The range as a titled bar chart, a bar a day or a month.
    private func bars(_ title: String, _ points: [ChartPoint], monthly: Bool, unit: String,
                      fills: Bool = false) -> some View {
        let label: Date.FormatStyle = monthly ? .dateTime.month(.abbreviated)
            : (range == .week ? .dateTime.weekday(.abbreviated) : .dateTime.month(.abbreviated).day())
        return VStack(alignment: .leading, spacing: Space.xs) {
            Text(title)
                .font(AppFont.ui(.callout, weight: .semibold))
                .foregroundStyle(.secondary)
            Chart(points) { point in
                BarMark(x: .value("Day", point.day, unit: monthly ? .month : .day),
                        y: .value(unit, point.value))
            }
            .chartXAxis {
                // Each label starts at its tick, so none runs past the
                // chart's trailing edge.
                AxisMarks(values: ticks(points, range: range)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: label, anchor: .topLeading).font(TextStyle.badge)
                }
            }
            // Whole numbers only: a range with one word saved has no "0.5".
            .chartYAxis {
                AxisMarks(values: .automatic(minimumStride: 1)) { _ in
                    AxisGridLine()
                    AxisValueLabel().font(TextStyle.badge)
                }
            }
            .frame(minHeight: StatsMetrics.chartHeight, idealHeight: StatsMetrics.chartHeight,
                   maxHeight: fills ? .infinity : StatsMetrics.chartHeight)
            // The marks' names run into each other above this.
            .dynamicTypeSize(...DynamicTypeSize.tightFit)
            .accessibilityIdentifier("stats.chart")
            .modifier(ChartFollowsWindow())
        }
    }

    #if os(iOS)
    /// The words looked up over the range, and the words and phrases saved
    /// in it that are still in the Word List, then the pages read in
    /// Japanese: tiles over bars for each.
    @ViewBuilder
    private var wordsPage: some View {
        let period = range.period(containing: anchor ?? Date())
        let first = period?.start ?? [words.list.firstSaved, words.recent.firstLookup].compactMap { $0 }.min() ?? Date()
        let last = period?.end.addingTimeInterval(-1) ?? Date()
        let lookedUp = words.recent.lookedUp(from: first, through: last)
        let saved = words.list.saved(from: first, through: last)
        let pages = model.state.japanesePages(profile: model.activeProfile.id, gates: model.contentGates,
                                              from: period?.start, through: last)
        let sent = words.list.sentToAnki(from: first, through: last)
        let anki = sent == 0 ? [] : [Tile(id: "anki", value: sent.formatted(), label: "Sent to Anki")]
        if lookedUp.isEmpty && saved.isEmpty && sent == 0 {
            note("No words looked up or saved \(range == .all ? "yet" : "in this \(range.title.lowercased())").", id: "empty")
        }
        if !lookedUp.isEmpty {
            wordCounts(lookedUp, tiles: [Tile(id: "lookedUp", value: lookedUp.words.formatted(), label: "Looked Up")],
                       title: "Looked Up", id: "lookups")
            StatsBarList(title: "JLPT Level (Estimated)", bars: words.recent.jlptLevels(from: first, through: last),
                         identifier: "stats.jlpt", rowPrefix: "stats.jlpt", isCount: true)
            let most = words.recent.mostLookedUp(from: first, through: last, limit: StatsMetrics.mostReadCount)
            StatsBarList(title: "Most Looked Up", bars: most.words,
                         identifier: "stats.topWords", rowPrefix: "stats.topWord", isCount: true)
            StatsBarList(title: "Most Looked Up Kanji", bars: most.kanji,
                         identifier: "stats.topKanji", rowPrefix: "stats.topKanji", isCount: true)
        }
        if !saved.isEmpty {
            wordCounts(saved, tiles: [
                Tile(id: "words", value: saved.words.formatted(), label: "Words Saved"),
                Tile(id: "phrases", value: saved.phrases.formatted(), label: "Phrases Saved"),
            ] + anki, title: "Saved", id: "words")
        } else if !anki.isEmpty {
            tileGrid(anki, prefix: "stats.words")
        }
        if !pages.isEmpty {
            wordCounts(pages, tiles: [Tile(id: "pages", value: pages.words.formatted(), label: "Japanese Pages")],
                       title: "Japanese Pages", id: "japanese")
        }
    }

    @ViewBuilder
    private func wordCounts(_ counts: SavedWords, tiles: [Tile], title: String, id: String) -> some View {
        let monthly = range == .year || (range == .all && counts.days.count > 62)
        let points = (monthly ? counts.months() : counts.days).map { ChartPoint(day: $0.day, value: Double($0.count)) }
        tileGrid(tiles + (counts.bestDay.map { best in
            [Tile(id: "best", value: best.count.formatted(),
                  label: "Best Day, \(best.day.formatted(.dateTime.month(.abbreviated).day()))")]
        } ?? []), prefix: "stats.\(id)")
        bars("\(title) per \(monthly ? "Month" : "Day")", points, monthly: monthly, unit: title)
    }
    #endif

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

    /// The words read in books and how fast (characters in Japanese and
    /// Chinese), for a range that has any.
    @ViewBuilder
    private func books(_ p: ReadingPatterns) -> some View {
        let words = p.wordsPerMinute.map {
            [Tile(id: "words", value: p.text.words.formatted(), label: "Words Read"),
             Tile(id: "wordsPace", value: Int($0.rounded()).formatted(), label: "Words a Minute")]
        } ?? []
        let characters = p.charactersPerMinute.map {
            [Tile(id: "characters", value: p.text.characters.formatted(), label: "Characters Read"),
             Tile(id: "charactersPace", value: Int($0.rounded()).formatted(), label: "Characters a Min")]
        } ?? []
        if !p.text.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Books")
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                tileGrid(words + characters, prefix: "stats.books", focusable: true)
            }
        }
    }

    private var footnote: String {
        if model.statsPreferences.pausesRecording {
            return "Stats are paused in Settings, so reading time and pages aren't being counted."
        }
        guard let start = model.readingLogStart else {
            return "Reading time and pages start counting the next time you read."
        }
        return "Reading time and pages are counted since \(start.formatted(date: .long, time: .omitted))."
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
                .rowLines()
            Text(value)
                .font(AppFont.numbers(.title2, weight: .semibold))
                .rowLines()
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
                .pressDim(configuration.isPressed, touch: 0.6)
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
        // Seven letters over a tile's width have no room to grow further.
        .dynamicTypeSize(...DynamicTypeSize.tightFit)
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

#if targetEnvironment(macCatalyst)
/// Tiles side by side: up to four fill the row, or two by two where they don't
/// fit, so a row isn't half empty and the fourth isn't left alone.
struct StatsTileGrid<Tiles: View>: View {
    let count: Int
    @ViewBuilder let tiles: Tiles
    /// Kept, not worked out in the layout: `ViewThatFits` lays the tiles out
    /// twice at every pixel of a window's edge.
    @State private var fitsRow = true

    var body: some View {
        let perRow = max(1, min(count, 4))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: StatsMetrics.gap, alignment: .leading),
                                 count: fitsRow ? perRow : 2),
                  alignment: .leading, spacing: StatsMetrics.gap) { tiles }
            .onGeometryChange(for: Bool.self) {
                $0.size.width >= CGFloat(perRow) * (StatsMetrics.tileMinWidth + StatsMetrics.gap) - StatsMetrics.gap
            } action: { fitsRow = $0 }
    }
}
#endif

enum StatsMetrics {
    static let tileMinWidth: CGFloat = platformValue(tv: 300, touch: 150)
    static let gap: CGFloat = platformValue(tv: Space.m, touch: Space.s)
    static let tilePadding: CGFloat = platformValue(tv: Space.m, touch: Space.s)
    static let chartHeight: CGFloat = platformValue(tv: 210, touch: 180)
    /// The calendar: seven day cells across. Apple TV cells stay at least
    /// `Size.minTarget` (66 pt) wide.
    static let blockMaxWidth: CGFloat = platformValue(tv: 580, touch: 364)
    /// Between the calendar and the bars beside it.
    static let blockGap: CGFloat = platformValue(tv: Space.l, touch: Space.xl)
    /// Between the calendar's title and its weekday letters (John,
    /// 2026-12-21: more air than between the rows of days).
    static let calendarTitleGap: CGFloat = Space.m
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
    /// Words looked up and saved (`statsWords`; iPhone and iPad).
    case words
    /// Chapters and series read, up to date, favorites and bookmarks.
    case allTime

    var title: String {
        switch self {
        case .patterns: "Reading Patterns"
        case .whatYouRead: "What You Read"
        case .goals: "Goals"
        case .achievements: "Achievements"
        case .words: "Words"
        case .allTime: "Totals"
        }
    }
}

struct StatsPageRoute: Hashable {
    let page: StatsPage
}

/// A More Stats page, pushed from Stats.
struct StatsPageView: View {
    let page: StatsPage
    @Binding var path: NavigationPath

    var body: some View {
        #if os(iOS)
        StatsScroll(path: $path, page: page)
            .statsPage(page.title)
        #else
        ScrollView(.vertical) {
            // tvOS pushed pages have no navigation title.
            Text(page.title)
                .font(AppFont.ui(.title3, weight: .bold))
                .lineLimit(1) // full-text: fixed label
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Space.l)
            StatsSection(path: $path, page: page)
                .backScrollsToTop()
                .readableButtons()
        }
        .screenMargins()
        .browseBar(page.title, titled: true)
        .accessibilityIdentifier("stats.page.\(page.rawValue)")
        #endif
    }
}

#if os(iOS)
/// Stats (`page` nil, Collection's last page) or a More Stats page in its
/// scroll view. iPhone on its side: the month grid would open under the
/// screen's bottom edge, so the page scrolls its title to the top.
struct StatsScroll: View {
    @Binding var path: NavigationPath
    var page: StatsPage?
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                StatsSection(path: $path, page: page) {
                    guard verticalSizeClass == .compact else { return }
                    withMotion(.snappy) { proxy.scrollTo(StatsSection.periodBarID, anchor: .top) }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityIdentifier("stats.page.\(page?.rawValue ?? "stats")")
    }
}
#endif

extension View {
    /// The margins and the bar of a page opened from Stats: Stats' own column.
    func statsPage(_ title: String) -> some View {
        iPadReadingScrollColumn().browseBar(title, titled: true).onIPadReadingColumn()
    }
}
