import SwiftUI
import MangaCore

/// A year ("2026 in Review") or a month ("November Recap") picked on
/// Collection > Stats.
struct StatsYearRoute: Hashable {
    let year: Int
    var month: Int?

    /// "2026 in Review", or "November Recap".
    var title: String {
        guard let month else { return String(year) + " in Review" }
        return Calendar.current.standaloneMonthSymbols[(month - 1) % 12] + " Recap"
    }
}

extension StatsYearRoute {
    /// The recaps Stats offers today, month first: "November Recap" in
    /// the first week of December (`YearInReview.recapMonth`) and "2026 in
    /// Review" in December and January (`YearInReview.year`), each behind
    /// its gate and only when its days have reading. UI tests see them
    /// only with `-monthlyRecap` (this month) and `-yearInReview` (this
    /// year). Stats lists them all; Home's At a Glance row shows `homePick`.
    @MainActor
    static func offered(model: AppModel, featureAccess: any FeatureAccess, now: Date = Date()) -> [StatsYearRoute] {
        let arguments = ProcessInfo.processInfo.arguments
        let calendar = Calendar.current
        let thisMonth = (year: calendar.component(.year, from: now), month: calendar.component(.month, from: now))
        let recap = UITestingSeed.isUITesting
            ? (arguments.contains("-monthlyRecap") ? thisMonth : nil)
            : YearInReview.recapMonth(on: now)
        let year = UITestingSeed.isUITesting
            ? (arguments.contains("-yearInReview") ? thisMonth.year : nil)
            : YearInReview.year(on: now)
        let profile = model.activeProfile.id
        var routes: [StatsYearRoute] = []
        if featureAccess.isUnlocked(.statsMonthlyRecap), let recap,
           model.state.hasReading(profile: profile, inYear: recap.year, month: recap.month) {
            routes.append(StatsYearRoute(year: recap.year, month: recap.month))
        }
        if featureAccess.isUnlocked(.statsYearInReview), let year, model.state.hasReading(profile: profile, inYear: year) {
            routes.append(StatsYearRoute(year: year))
        }
        return routes
    }

    /// The one recap Home shows: the year's once it has ended (January),
    /// else the month's in its week, else the running year's in December.
    static func homePick(_ offered: [StatsYearRoute], now: Date = Date()) -> StatsYearRoute? {
        let ended = offered.first { $0.month == nil && $0.year < Calendar.current.component(.year, from: now) }
        return ended ?? offered.first
    }
}

/// Year in Review and Monthly Recap (docs/COLLECTION.md): one calendar
/// year, or one month, of the reading log. Its numbers (a month has Best
/// Day where a year has Busiest Month), then the series read longest that
/// the profile can see by name (Hide Titles applies), and on iPhone and
/// iPad a Share picture of the numbers only: no series, no covers.
struct StatsYearView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess
    let route: StatsYearRoute
    @Binding var path: NavigationPath

    var body: some View {
        let review = model.yearInReview(route.year, month: route.month)
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: platformValue(tv: 40, touch: Space.xl)) {
                #if os(tvOS)
                // tvOS pushed pages have no navigation title.
                Text(title)
                    .font(AppFont.ui(.title3, weight: .bold))
                    .lineLimit(1) // full-text: fixed label
                    .accessibilityIdentifier("stats.year.title")
                #endif
                if let review {
                    let tiles = numbers(review)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: StatsMetrics.tileMinWidth), spacing: StatsMetrics.gap,
                                                 alignment: .leading)],
                              alignment: .leading, spacing: StatsMetrics.gap) {
                        ForEach(tiles, id: \.id) { number in
                            StatTile(value: number.value, label: number.label)
                                .accessibilityIdentifier("stats.year.\(number.id)")
                        }
                    }
                    #if os(iOS)
                    if featureAccess.isUnlocked(.statsShareCard) {
                        StatsShareButton(card: StatsShareCard(
                            span: title,
                            headline: .init(value: tiles[0].value, label: tiles[0].label),
                            numbers: tiles.dropFirst().map { .init(value: $0.value, label: $0.label) }))
                    }
                    #endif
                    mostRead(Array(review.series.prefix(StatsMetrics.mostReadCount)))
                } else {
                    BrowseMessage(title: "Nothing read", message: "Nothing was read in this stretch.",
                                  systemImage: "calendar")
                        .emptyStateFocus()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, platformValue(tv: Space.l, touch: Space.s))
            .padding(.bottom, platformValue(tv: 60, touch: Space.xl))
            .backScrollsToTop()
            .readableButtons()
        }
        .statsPageMargins()
        .browseBar(title, titled: true)
        .accessibilityIdentifier("stats.year")
    }

    private var title: String { route.title }

    private struct Number { let id: String; let value: String; let label: String }

    /// Time Read first: it is the share picture's headline.
    private func numbers(_ review: YearInReview) -> [Number] {
        let total = review.summary.total
        return [
            Number(id: "time", value: StatsSection.duration(total.seconds), label: "Time Read"),
            Number(id: "chapters", value: total.chapters.formatted(), label: "Chapters Read"),
            Number(id: "pages", value: total.pages.formatted(), label: "Pages Read"),
            Number(id: "days", value: review.summary.activeDays.formatted(), label: "Days Read"),
            Number(id: "longestStreak", value: StatsSection.days(review.summary.longestStreak?.days ?? 0),
                   label: "Longest Streak"),
            review.month == nil
                ? Number(id: "busiestMonth", value: review.busiestMonth?.month.formatted(.dateTime.month(.wide)) ?? "–",
                         label: "Busiest Month")
                : Number(id: "best", value: StatsSection.duration(review.summary.bestDay?.reading.seconds ?? 0),
                         label: review.summary.bestDay.map { "Best Day, \($0.day.formatted(.dateTime.month(.abbreviated).day()))" }
                            ?? "Best Day"),
            Number(id: "series", value: review.series.count.formatted(), label: "Series Read"),
        ]
    }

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
                        StatsSeriesRow(series: entry.series,
                                       detail: entry.reading.pages == 1 ? "1 page" : "\(entry.reading.pages.formatted()) pages",
                                       trailing: StatsSection.duration(entry.reading.seconds),
                                       identifier: "stats.year.mostRead.\(entry.series.ref.seriesID)") {
                            path.append(entry.series)
                        }
                    }
                }
                .tvFocusSection()
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("stats.year.mostRead")
        }
    }
}
