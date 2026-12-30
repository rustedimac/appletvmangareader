import SwiftUI
import MangaCore

/// A day picked on the Stats calendar.
struct StatsDayRoute: Hashable {
    let day: Date
}

/// What the profile read on one day: the day's totals, then each series
/// with its cover, how long and from when, in the order they were opened.
/// Picking one opens its series page.
///
/// Only series the profile can see by name are listed (History's rule,
/// `AppState.dayReading`); the totals count everything, and nothing here
/// says that something was left out.
struct StatsDayView: View {
    @Environment(AppModel.self) private var model
    let day: Date
    @Binding var path: NavigationPath

    var body: some View {
        let reading = model.dayReading(day)
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: platformValue(tv: 40, touch: Space.xl)) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    #if os(tvOS)
                    // tvOS pushed pages have no navigation title.
                    Text(title)
                        .font(AppFont.ui(.title3, weight: .bold))
                        .lineLimit(1) // full-text: fixed label
                        .accessibilityIdentifier("stats.day.title")
                    #endif
                    Text(totals(reading.day.reading))
                        .font(TextStyle.detail)
                        .foregroundStyle(.secondary)
                        .lineLimit(2) // full-text: fixed label
                        .padding(.horizontal, platformValue(tv: 0, touch: RowCardMetrics.inset)) // margin-ok: lines up with the row text, like RowCardHeader
                        .accessibilityIdentifier("stats.day.totals")
                }
                if reading.series.isEmpty {
                    BrowseMessage(title: "No titles to show",
                                  message: "There are no titles to list for this day.",
                                  systemImage: "calendar")
                        .emptyStateFocus()
                } else {
                    RowCard(tvSpacing: 12, separatorLeading: HistoryMetrics.coverWidth + Space.m) {
                        ForEach(reading.series) { row($0) }
                    }
                    .tvFocusSection()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, platformValue(tv: Space.l, touch: Space.s))
            .padding(.bottom, platformValue(tv: 60, touch: Space.xl))
            .backScrollsToTop()
            .readableButtons()
        }
        .statsPage(title)
        .accessibilityIdentifier("stats.day")
    }

    /// "Sat, Dec 5, 2026".
    private var title: String {
        day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
    }

    /// "1h 10m · 70 pages · 4 chapters".
    private func totals(_ reading: ReadingDay) -> String {
        var parts = [StatsSection.duration(reading.seconds)]
        parts.append(reading.pages == 1 ? "1 page" : "\(reading.pages.formatted()) pages")
        if reading.chapters > 0 {
            parts.append(reading.chapters == 1 ? "1 chapter finished" : "\(reading.chapters.formatted()) chapters finished")
        }
        return parts.joined(separator: " · ")
    }

    private func row(_ entry: DaySeriesReading) -> some View {
        StatsSeriesRow(series: entry.series, detail: detail(entry), trailing: started(entry),
                       identifier: "stats.day.series.\(entry.series.ref.seriesID)") {
            path.append(entry.series)
        }
    }

    /// "30 min · 30 pages", with the server when there are several.
    private func detail(_ entry: DaySeriesReading) -> String {
        var parts = [StatsSection.duration(entry.reading.seconds)]
        if entry.reading.pages > 0 {
            parts.append(entry.reading.pages == 1 ? "1 page" : "\(entry.reading.pages.formatted()) pages")
        }
        if model.servers.count > 1, let server = model.state.server(entry.series.ref.serverID) {
            parts.append(server.name)
        }
        return parts.joined(separator: " · ")
    }

    /// When the first sitting began, "8:20 PM".
    private func started(_ entry: DaySeriesReading) -> String {
        let start = Calendar.current.startOfDay(for: day)
        let time = Calendar.current.date(byAdding: .minute, value: entry.start, to: start) ?? start
        return time.formatted(date: .omitted, time: .shortened)
    }
}

/// A series on the Stats screens (a day's titles, Most Read): cover, title
/// and a line under it, with a short value at the trailing end, like a
/// History row. Goes inside a `RowCard`.
struct StatsSeriesRow: View {
    @Environment(AppModel.self) private var model
    let series: SeriesSummary
    let detail: String
    let trailing: String
    /// How much of the series is read (0...1), as a bar under the text,
    /// as wide on every row.
    var progress: Double?
    let identifier: String
    /// Hide Titles is on (`StatsSection.hidesTitles`): no cover and no
    /// title, the numbers stay.
    var hidesTitle = StatsSection.hidesTitles
    let open: () -> Void

    private var title: String { hidesTitle ? "Title hidden" : series.title }

    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.m) {
                PosterImage(url: hidesTitle ? nil : series.coverURL,
                            server: model.client(for: series.ref),
                            blurred: model.isBlurred(series))
                    .frame(width: HistoryMetrics.coverWidth, height: HistoryMetrics.coverWidth * 1.5)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    ValueRowStack {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(title)
                                .foregroundStyle(hidesTitle ? Color.secondary : Color.primary)
                                .fullTextOnFocus(HistoryMetrics.textLines)
                            Text(detail)
                                .font(AppFont.ui(.callout))
                                .foregroundStyle(.secondary)
                                .fullTextOnFocus(HistoryMetrics.textLines)
                        }
                        .layoutPriority(1)
                        Spacer(minLength: Space.s)
                        Text(trailing)
                            .font(AppFont.ui(.callout))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1) // full-text: fixed label
                            .fixedSize()
                    }
                    if let progress {
                        TitleProgressBar(fraction: progress)
                            .accessibilityHidden(true) // the detail says it
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, platformValue(tv: 0, touch: Space.xs))
        }
        .listRowButtonStyle()
        .accessibilityIdentifier(identifier)
        .accessibilityValue(hidesTitle ? "" : model.blurNote(series))
        // Apple TV: Play/Pause opens the reader, Select the series page.
        .playOpensReader(series)
        #if targetEnvironment(macCatalyst)
        .help(title)
        .seriesMenu(series, title: hidesTitle ? [] : [title, detail]) { MacSeriesPlaces(series: series) }
        #else
        .fullTextMenu(title, detail)
        #endif
    }
}
