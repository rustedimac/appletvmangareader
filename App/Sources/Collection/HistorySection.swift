import SwiftUI
import MangaCore

extension AppModel {
    /// Collection > History for the active profile (`AppState.history`).
    var history: [HistoryEntry] { state.history(profile: activeProfile.id, gates: contentGates) }

    /// Removes a series from History until it's read again.
    func hideFromHistory(_ ref: SeriesRef) { hideFromHistory([ref]) }

    /// Several, with one Undo for all.
    func hideFromHistory(_ refs: [SeriesRef]) {
        let profile = activeProfile.id
        let old = refs.map { ($0, state.hiddenFromHistory($0, profile: profile)) }
        update { state in for ref in refs { state.hideFromHistory(ref, profile: profile) } }
        offerUndo("Removed \(refs.count == 1 ? "" : "\(refs.count) ")from History") { [weak self] in
            self?.update { state in for (ref, date) in old { state.setHiddenFromHistory(ref, at: date, profile: profile) } }
        }
    }

    /// Settings > Clear History & Stats: clears what `choices` picks.
    func clearHistoryAndStats(_ choices: ClearChoices) {
        guard !choices.isEmpty else { return }
        let profile = activeProfile.id
        if choices.readingTime {
            // Time counted but not yet logged goes with the log.
            readingClock = ReadingClock()
            pendingReading = .zero
            pendingText = .zero
        }
        update { $0.clearHistoryAndStats(profile: profile, choices: choices) }
    }
}

/// Collection > History: every series the profile has read, newest first,
/// under Today, Yesterday, Last 7 Days and Earlier, with a search box over
/// them (title, author, server). Picking one opens its
/// series page; holding select (long press on iPhone and iPad) offers
/// Remove from History, which leaves progress alone.
struct HistorySection: View {
    @Environment(AppModel.self) private var model
    @Binding var path: NavigationPath
    /// Apple TV asks before Remove from History (John 2026-12-13); iPhone
    /// and iPad remove at once and offer Undo.
    @State private var confirmsRemove: HistoryEntry?
    @State private var query = ""

    var body: some View {
        list
            .confirmDestructive("Remove \u{201C}\(confirmsRemove?.series.title ?? "")\u{201D} from History?",
                                isPresented: Binding(get: { confirmsRemove != nil },
                                                     set: { if !$0 { confirmsRemove = nil } }),
                                action: "Remove", actionID: "history.confirmRemove",
                                message: "Its progress stays. It comes back when you read it again.") {
                if let entry = confirmsRemove { model.hideFromHistory(entry.series.ref) }
            }
    }

    @ViewBuilder
    private var list: some View {
        let all = model.history
        let groups = DayGroup.make(all.filter {
            $0.matches(query, serverName: model.state.server($0.series.ref.serverID)?.name)
        }, date: \.readAt)
        if all.isEmpty {
            BrowseMessage(title: "Nothing read yet",
                          message: "Series you read show up here, the most recent first.",
                          systemImage: "clock")
        } else {
            LazyVStack(alignment: .leading, spacing: platformValue(tv: 50, touch: Space.xl)) {
                BookmarkSearchField(query: $query, identifier: "history.search", prompt: "Search History")
                if groups.isEmpty {
                    Text("Nothing in History matches \u{201C}\(query)\u{201D}.")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("history.noMatch")
                }
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 12) {
                        RowCardHeader(group.title)
                            .accessibilityIdentifier("history.group.\(group.id)")
                        RowCard(tvSpacing: 12, separatorLeading: HistoryMetrics.coverWidth + Space.m) {
                            ForEach(group.entries) { row($0) }
                        }
                    }
                    .tvFocusSection()
                }
            }
            // On the screen margin line with the section tabs and Favorites.
            .padding(.top, Space.l)
            .padding(.bottom, platformValue(tv: 30, touch: Space.l))
        }
    }

    private func row(_ entry: HistoryEntry) -> some View {
        Button {
            path.append(entry.series)
        } label: {
            HStack(spacing: Space.m) {
                PosterImage(url: entry.series.coverURL, server: model.client(for: entry.series.ref),
                            blurred: model.isBlurred(entry.series))
                    .frame(width: HistoryMetrics.coverWidth, height: HistoryMetrics.coverWidth * 1.5)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
                    .accessibilityHidden(true)
                // Title and detail wrap on narrow phones rather than lose
                // the series name or server to the date column.
                ValueRowStack {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(entry.series.title).fullTextOnFocus(HistoryMetrics.textLines)
                        RowDetail(text: detail(entry))
                    }
                    .layoutPriority(1)
                    Spacer(minLength: Space.s)
                    Text(DayGroup<HistoryEntry>.when(entry.readAt))
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                        .lineLimit(1) // full-text: fixed label
                        .fixedSize()
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, platformValue(tv: 0, touch: Space.xs))
        }
        .listRowButtonStyle()
        .accessibilityIdentifier("history.\(entry.series.ref.seriesID)")
        // Apple TV: Play/Pause opens the reader, Select the series page.
        .playOpensReader(entry.series)
        .seriesMenu(entry.series, title: [entry.series.title, detail(entry)]) {
            Button("Go to Series") { path.append(entry.series) }
            Button("Remove from History", role: .destructive) {
                if Platform.isTV { confirmsRemove = entry } else { model.hideFromHistory(entry.series.ref) }
            }
        }
    }

    private func detail(_ entry: HistoryEntry) -> String {
        var parts: [String] = []
        if entry.chaptersRead > 0 {
            parts.append(entry.chaptersRead == 1 ? "1 chapter read" : "\(entry.chaptersRead) chapters read")
        } else {
            parts.append("Started")
        }
        if model.servers.count > 1, let server = model.state.server(entry.series.ref.serverID) {
            parts.append(server.name)
        }
        return parts.joined(separator: " · ")
    }
}

/// A History row's second line, "2 chapters read · Demo Kavita".
/// On iPhone and iPad, where it doesn't fit on one line, each part gets its
/// own and the dot goes: it was left alone at the end of the first.
struct RowDetail: View {
    let text: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(text)
            Text(Platform.isTV ? text : text.replacingOccurrences(of: " · ", with: "\n"))
        }
        .font(AppFont.ui(.callout))
        .foregroundStyle(.secondary)
        .fullTextOnFocus(HistoryMetrics.textLines)
    }
}

enum HistoryMetrics {
    /// Cover thumbnail width (2:3 covers).
    static let coverWidth: CGFloat = platformValue(tv: 60, touch: 40)
    #if os(tvOS)
    static let textLines = 1
    static let weekday: Date.FormatStyle.Symbol.Weekday = .wide
    #else
    /// Title and detail wrap to two lines on phones.
    static let textLines = 2
    /// "Thu" leaves the title room on iPhone SE.
    static let weekday: Date.FormatStyle.Symbol.Weekday = .abbreviated
    #endif
}

/// Rows under a heading by how long ago they happened (History, Updates).
struct DayGroup<Entry>: Identifiable {
    let id: String
    let title: String
    let entries: [Entry]

    /// Keeps the order; empty groups are left out.
    static func make(_ entries: [Entry], date: (Entry) -> Date, now: Date = Date(),
                     calendar: Calendar = .current) -> [DayGroup] {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let week = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let buckets: [(id: String, title: String, test: (Date) -> Bool)] = [
            ("today", "Today", { $0 >= today }),
            ("yesterday", "Yesterday", { $0 >= yesterday && $0 < today }),
            ("week", "Last 7 Days", { $0 >= week && $0 < yesterday }),
            ("earlier", "Earlier", { $0 < week }),
        ]
        return buckets.compactMap { bucket in
            let items = entries.filter { bucket.test(date($0)) }
            return items.isEmpty ? nil : DayGroup(id: bucket.id, title: bucket.title, entries: items)
        }
    }

    /// The time for today and yesterday, the weekday within the week, the
    /// date before that.
    static func when(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) || calendar.isDateInYesterday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        if let week = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: Date())), date >= week {
            return date.formatted(.dateTime.weekday(HistoryMetrics.weekday))
        }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}
