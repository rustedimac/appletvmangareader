import SwiftUI
import MangaCore

/// Your Reading on the series page (docs/COLLECTION.md): what the profile's
/// reading log holds for this series, "3h 10m · 240 pages · 9 sittings",
/// "Dec 1 – Dec 19", and the time left in its unread chapters at the
/// profile's own pace. Nothing when the series has no sittings, for a
/// guest, or while Show Stats is off. The page itself asks for the PIN
/// first on a Blurred and Locked series, so this never shows before it.
struct SeriesYourReading: View {
    @Environment(AppModel.self) private var model
    let series: SeriesRef
    let chapters: [Chapter]

    var body: some View {
        if !model.isGuest, !model.statsPreferences.hidesSection,
           let totals = model.state.seriesReading(profile: model.activeProfile.id, series: series) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Your Reading")
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                Text(lines(totals).joined(separator: "\n"))
                    .font(AppFont.ui(.callout))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("series.yourReading")
        }
    }

    private func lines(_ totals: SeriesReadingTotals) -> [String] {
        var first = [StatsSection.duration(totals.reading.seconds)]
        first.append(totals.reading.pages == 1 ? "1 page" : "\(totals.reading.pages.formatted()) pages")
        first.append(totals.sittings == 1 ? "1 sitting" : "\(totals.sittings.formatted()) sittings")
        let day = Date.FormatStyle.dateTime.month(.abbreviated).day()
        var out = [first.joined(separator: " · "),
                   totals.firstDay == totals.lastDay
                       ? totals.firstDay.formatted(day)
                       : "\(totals.firstDay.formatted(day)) – \(totals.lastDay.formatted(day))"]
        if let left = timeLeftMinutes {
            out.append("About \(TimeLeft.duration(minutes: left)) left at your pace")
        }
        return out
    }

    /// The unread chapters' pages at this profile's pace for the series
    /// (the reader's own pace, `ReaderPace`); nil without a pace or for books.
    private var timeLeftMinutes: Int? {
        guard let pages = TimeLeft.seriesPagesLeft(chapters) else { return nil }
        let key = ReadingPaceBook.key(serverID: series.serverID, seriesID: series.seriesID)
        let pace = ReaderPace.fixedSecondsPerPage
            ?? ReaderPace.book(for: model, tutorial: false)
                .secondsPerPage(series: key, mode: model.readerSettings(for: series).mode)
        return TimeLeft.minutes(pagesLeft: pages, secondsPerPage: pace)
    }
}
