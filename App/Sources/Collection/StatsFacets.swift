import SwiftUI
import MangaCore

/// A part of Collection > Stats below the tiles. Each section asks
/// `isOpen` before it draws, so one place decides what Stats shows. Every
/// part is open.
enum StatsPart: CaseIterable {
    case calendar, mostRead, genres

    var isOpen: Bool { true }
}

extension AppModel {
    /// The profile's reading by genre and tag over the summary's days,
    /// from the series it can see by name.
    func readingFacets(_ summary: ReadingRangeSummary) -> ReadingFacetTally {
        guard let first = summary.days.first?.day, let last = summary.days.last?.day else {
            return ReadingFacetTally(genres: [], tags: [])
        }
        return state.readingFacets(profile: activeProfile.id, gates: contentGates, from: first, through: last)
    }

    /// Asks the servers for the genres, and the status and year, of series
    /// read in the summary's days that have either not kept yet (read before the app kept them, or never
    /// opened since): the most read first, at most
    /// `StatsMetrics.facetFetches` a visit, each series once per launch.
    func fillReadingFacets(_ summary: ReadingRangeSummary) async {
        guard guestSession == nil,
              let first = summary.days.first?.day, let last = summary.days.last?.day else { return }
        let profile = activeProfile.id
        let read = state.readingBreakdown(profile: profile, gates: contentGates, from: first, through: last).series
        let missing = read.map(\.series.ref)
            .filter { (state.seriesFacets?[$0.storageKey] == nil || state.seriesReleases?[$0.storageKey] == nil)
                && !facetsAsked.contains($0) }
            .prefix(StatsMetrics.facetFetches)
        for ref in missing {
            guard !Task.isCancelled, activeProfile.id == profile else { return }
            facetsAsked.insert(ref)
            guard let client = client(for: ref), let detail = try? await client.seriesDetail(ref.seriesID) else { continue }
            noteFacets(of: detail, for: ref)
        }
    }
}

/// Genres and Tags on Collection > Stats: the names the range's reading
/// went to, most time first, each with a bar against the longest and its
/// time. Side by side where there is room, Genres over Tags on iPhone.
/// A list with no names isn't drawn.
struct StatsFacets: View {
    let tally: ReadingFacetTally
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if sideBySide {
                HStack(alignment: .top, spacing: StatsMetrics.gap) {
                    list("Genres", tally.genres, identifier: "stats.genres")
                    list("Tags", tally.tags, identifier: "stats.tags")
                }
            } else {
                VStack(alignment: .leading, spacing: platformValue(tv: Space.m, touch: Space.l)) {
                    list("Genres", tally.genres, identifier: "stats.genres")
                    list("Tags", tally.tags, identifier: "stats.tags")
                }
            }
            Text("A series counts toward each of its genres and tags.")
                .font(AppFont.ui(.callout))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("stats.facets.footnote")
        }
    }

    private var sideBySide: Bool {
        guard !tally.genres.isEmpty, !tally.tags.isEmpty else { return false }
        #if os(iOS)
        return sizeClass == .regular
        #else
        return true
        #endif
    }

    @ViewBuilder
    private func list(_ title: String, _ all: [FacetReading], identifier: String) -> some View {
        let rows = Array(all.prefix(StatsMetrics.facetCount))
        if let longest = rows.first?.reading.seconds {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title)
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                // Apple TV: takes focus, so the page scrolls to it.
                TVFocusLift {
                    VStack(alignment: .leading, spacing: StatsMetrics.facetRowGap) {
                        ForEach(rows) { row in
                            StatsBarRow(name: row.name, seconds: row.reading.seconds,
                                        share: longest > 0 ? row.reading.seconds / longest : 0,
                                        spokenDetail: row.series == 1 ? "1 series" : "\(row.series) series",
                                        identifier: "stats.facet.\(row.id)")
                        }
                    }
                    .padding(StatsMetrics.tilePadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardBackground()
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(identifier)
        }
    }
}

/// One bar of a Stats list (a genre, a tag, a weekday, a part of the day):
/// its name and time on a line, its bar under them.
struct StatsBarRow: View {
    let name: String
    let seconds: Double
    /// `seconds` is a number of things, not a time.
    var isCount = false
    /// What a count is out of: "3 of 84".
    var total: Int?
    /// Its time against the list's longest, 0...1.
    let share: Double
    /// Said after the time by VoiceOver, if anything.
    var spokenDetail: String?
    let identifier: String

    private var count: String? {
        guard isCount else { return nil }
        let number = Int(seconds).formatted()
        return total.map { "\(number) of \($0.formatted())" } ?? number
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(name)
                    .font(AppFont.ui(.body))
                    .fullTextWraps(1)
                    .fullTextMenu(name)
                Spacer(minLength: Space.s)
                Text(count ?? StatsSection.duration(seconds))
                    .font(AppFont.ui(.callout))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: fixed label
                    .layoutPriority(1)
            }
            Capsule()
                .fill(Color.primary.opacity(0.12))
                .frame(height: StatsMetrics.facetBarHeight)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(.tint)
                            .frame(width: share > 0 ? max(proxy.size.width * share, StatsMetrics.facetBarHeight) : 0)
                    }
                }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue([count ?? StatsSection.spokenDuration(seconds), spokenDetail].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier(identifier)
    }
}
