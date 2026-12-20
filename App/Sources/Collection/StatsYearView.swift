import SwiftUI
import MangaCore

/// A year picked from "2026 in Review" on Collection > Stats.
struct StatsYearRoute: Hashable {
    let year: Int
}

/// Year in Review (docs/COLLECTION.md): one calendar year of the reading
/// log. Its numbers, then the series read longest that the profile can see
/// by name (Hide Titles applies), and on iPhone and iPad a Share picture of
/// the numbers only: no series, no covers.
struct StatsYearView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess
    let year: Int
    @Binding var path: NavigationPath

    var body: some View {
        let review = model.yearInReview(year)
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
                    BrowseMessage(title: "Nothing read", message: "Reading in \(String(year)) shows up here.",
                                  systemImage: "calendar")
                        .emptyStateFocus()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, platformValue(tv: Space.l, touch: Space.s))
            .padding(.bottom, platformValue(tv: 60, touch: Space.xl))
            .backScrollsToTop()
        }
        .screenMargins()
        .groupedPageBackground()
        .browseBar(title, titled: true)
        .accessibilityIdentifier("stats.year")
    }

    /// "2026 in Review".
    private var title: String { String(year) + " in Review" }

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
            Number(id: "busiestMonth", value: review.busiestMonth?.month.formatted(.dateTime.month(.wide)) ?? "–",
                   label: "Busiest Month"),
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
