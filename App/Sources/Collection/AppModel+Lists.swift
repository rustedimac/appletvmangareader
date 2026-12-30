import SwiftUI
import MangaCore

/// Opens a list's page from Collection > Lists.
struct ReadingListRoute: Hashable {
    let id: UUID
}

/// Opens a list's Reorder page (iPhone and iPad).
struct ReadingListReorderRoute: Hashable {
    let id: UUID
}

/// The name prompt for a list: a new one (optionally with the series that
/// asked for it, which goes straight in), a new smart list, or a rename.
enum ListNamePrompt: Identifiable, Equatable {
    case new(adding: SeriesSummary?)
    case newSmart
    case rename(UUID)

    var id: String {
        switch self {
        case .new(let series): "new.\(series?.ref.storageKey ?? "")"
        case .newSmart: "newSmart"
        case .rename(let id): "rename.\(id.uuidString)"
        }
    }
}

/// The active profile's own lists (Collection > Lists; MangaCore
/// `ReadingLists`). App-only: nothing here reaches a server.
extension AppModel {
    var readingLists: [ReadingList] { state.readingLists(profile: activeProfile.id) }

    func readingList(_ id: UUID) -> ReadingList? {
        state.readingList(id, profile: activeProfile.id)
    }

    /// A list's series the profile may see, in list order: its own, the
    /// Favorites that match, or for a smart list from the whole library
    /// what the servers last answered.
    func listEntries(_ id: UUID, upTo level: ContentLevel = .blurred) -> [ListedSeries] {
        state.visibleReadingListEntries(id, profile: activeProfile.id, gates: contentGates, upTo: level,
                                        library: smartListMatches(id)?.series ?? [])
    }

    /// A list's series the profile may see, in the list's sort. Blurred
    /// series are included (the page draws them blurred); Hidden ones never.
    func listSeries(_ id: UUID) -> [SeriesSummary] {
        state.sorted(listEntries(id), list: id, profile: activeProfile.id).map(\.series)
    }

    /// How many series the list shows, after a smart list's limit.
    func listCount(_ id: UUID) -> Int {
        let count = listEntries(id).count
        return readingList(id)?.rules?.limit.map { min($0, count) } ?? count
    }

    /// The series whose cover stands for the list: the first one in list
    /// order that is neither Hidden nor Blurred.
    func listCover(_ id: UUID) -> SeriesSummary? {
        listEntries(id, upTo: .visible).first?.series
    }

    func listSort(_ id: UUID) -> ReadingListSort {
        state.readingListSort(id, profile: activeProfile.id)
    }

    /// Whether the list has its own sort instead of the profile's default.
    func listHasOwnSort(_ id: UUID) -> Bool {
        readingList(id)?.sort != nil
    }

    /// Sets a list's own sort; nil goes back to the default.
    func setListSort(_ sort: ReadingListSort?, list id: UUID) {
        let profile = activeProfile.id
        update { $0.setReadingListSort(sort, list: id, profile: profile) }
    }

    /// Shuffle: Random order with a new seed. iPhone and iPad offer Undo,
    /// which brings back the list's sort before it (its own, or the default).
    func shuffleList(_ id: UUID) {
        let profile = activeProfile.id
        let before = readingList(id)?.sort
        update { $0.shuffleReadingList(id, profile: profile) }
        guard !Platform.isTV else { return }
        offerUndo("List shuffled", as: "Shuffle", while: { [weak self] in self?.readingList(id)?.sort },
                  redo: { [weak self] in self?.setListSort($0, list: id) }) { [weak self] in
            self?.setListSort(before, list: id)
        }
    }

    /// What Start Reading plays: the list's series in its sort, and the one
    /// it opens first: the first in the sort, passing over finished series
    /// when the list skips them. Reading moves on through it after
    /// each series' last chapter (`listPlayNext`).
    func listPlayQueue(_ id: UUID) -> ListPlayQueue? {
        let profile = activeProfile.id
        let sorted = state.sorted(listEntries(id), list: id, profile: profile)
        guard let first = state.readingListStart(sorted, list: id, profile: profile,
                                                 isFinished: listSeriesIsFinished) else { return nil }
        return ListPlayQueue(list: id, series: sorted, first: first.series)
    }

    /// The series to read after the last chapter of `ref` in a list's
    /// Start Reading, or nil at the end of the list.
    func listPlayNext(_ queue: ListPlayQueue, after ref: SeriesRef) -> SeriesSummary? {
        let skips = state.readingListSkipsFinished(queue.list, profile: activeProfile.id)
        return AppState.readingListNext(queue.series, after: ref, skipsFinished: skips,
                                        isFinished: listSeriesIsFinished)?.series
    }

    /// Finished as its poster shows it: the list's saved counts can predate
    /// the reading just done (a series finished a minute ago still said one
    /// unread chapter, so Start Reading opened it again, John 2026-12-15).
    func listSeriesIsFinished(_ listed: ListedSeries) -> Bool {
        let saved = listed.series.withCount(seriesCounts.count(for: listed.series.ref))
        let current = withCurrentProgress(saved)
        if PosterBadges(series: current).corner == .finished || current.isFinished { return true }
        // Reading since the list saved its counts: go by that, not by them.
        guard current == saved else { return false }
        return listed.isFinished
    }

    /// The list's own Start Reading choice: nil follows Settings > Lists.
    func listOwnSkipsFinished(_ id: UUID) -> Bool? {
        readingList(id)?.skipsFinished
    }

    func setListSkipsFinished(_ skips: Bool?, list id: UUID) {
        let profile = activeProfile.id
        update { $0.setReadingListSkipsFinished(skips, list: id, profile: profile) }
    }

    /// When reading this list moves on to its next series (`ListMoveOn`):
    /// its own choice, else Settings > Lists.
    func listMoveOnAfter(_ id: UUID) -> Int {
        state.readingListMoveOnAfter(id, profile: activeProfile.id)
    }

    /// The list's own Move On choice: nil follows Settings > Lists.
    func listOwnMoveOnAfter(_ id: UUID) -> Int? {
        readingList(id)?.moveOnAfter
    }

    func setListMoveOnAfter(_ chapters: Int?, list id: UUID) {
        let profile = activeProfile.id
        update { $0.setReadingListMoveOnAfter(chapters, list: id, profile: profile) }
    }

    // MARK: Settings > Lists

    /// The sort of lists that don't pick their own.
    var listDefaultSort: ReadingListSort { state.readingListDefaultSort(profile: activeProfile.id) }

    func setListDefaultSort(_ sort: ReadingListSort) {
        let profile = activeProfile.id
        update { $0.setReadingListDefaultSort(sort, profile: profile) }
    }

    /// Whether Start Reading passes over finished series in lists that don't say.
    var listDefaultSkipsFinished: Bool { state.readingListDefaultSkipsFinished(profile: activeProfile.id) }

    func setListDefaultSkipsFinished(_ skips: Bool) {
        let profile = activeProfile.id
        update { $0.setReadingListDefaultSkipsFinished(skips, profile: profile) }
    }

    /// When reading moves on to the next series in lists that don't say.
    var listDefaultMoveOnAfter: Int { state.readingListDefaultMoveOnAfter(profile: activeProfile.id) }

    func setListDefaultMoveOnAfter(_ chapters: Int) {
        let profile = activeProfile.id
        update { $0.setReadingListDefaultMoveOnAfter(chapters, profile: profile) }
    }

    /// Whether adding a series that isn't a favorite asks to favorite it.
    var listOffersFavorites: Bool { state.readingListOffersFavorites(profile: activeProfile.id) }

    func setListOffersFavorites(_ offers: Bool) {
        let profile = activeProfile.id
        update { $0.setReadingListOffersFavorites(offers, profile: profile) }
    }

    // MARK: Also Add to Favorites?

    /// After adding to a list: asks to favorite the ones that aren't yet
    /// (adding never favorites by itself, John 2026-12-04). UI tests see it
    /// only with `-uiTestingListFavoriteOffer`.
    func offerFavoritesIfDue(_ series: [SeriesSummary]) {
        let missing = series.filter { !isFavorite($0.ref) }
        guard !missing.isEmpty, guestSession == nil, listOffersFavorites,
              !UITestingSeed.isUITesting || UITestingSeed.arguments.contains("-uiTestingListFavoriteOffer")
        else { return }
        listFavoriteOffer = missing
    }

    /// Add to Favorites, Not Now, or Don't Ask Again (which turns the
    /// Settings > Lists switch off).
    func answerListFavoriteOffer(favorite: Bool, stopAsking: Bool = false) {
        let series = listFavoriteOffer
        guard !series.isEmpty else { return }
        listFavoriteOffer = []
        if stopAsking { setListOffersFavorites(false) }
        guard favorite else { return }
        for item in series where !isFavorite(item.ref) { toggleFavorite(item) }
    }

    // MARK: Moving series by hand

    /// The list's series the profile sees (Blurred ones too), in list order.
    private func shownListRefs(_ id: UUID) -> [SeriesRef] {
        listEntries(id).map(\.series.ref)
    }

    /// The moves a series' hold menu offers on its list's page: only while
    /// the list is in List Order, and only those that change something.
    func listMoves(for ref: SeriesRef, in id: UUID) -> [ReadingListMove] {
        let sort = listSort(id)
        guard sort.key == .listOrder, readingList(id)?.isSmart == false else { return [] }
        return ReadingListMove.available(for: ref, in: shownListRefs(id), ascending: sort.ascending)
    }

    func moveInList(_ ref: SeriesRef, _ move: ReadingListMove, list id: UUID) {
        let sort = listSort(id)
        guard sort.key == .listOrder,
              let target = move.target(of: ref, in: shownListRefs(id), ascending: sort.ascending) else { return }
        let profile = activeProfile.id
        update { $0.moveSeries(ref, to: target, inReadingList: id, profile: profile) }
    }

    /// The Reorder page's rows: the list's series in List Order, the way
    /// the list shows them (Last to First stays that way; any other sort
    /// shows First to Last, the order a move switches the list to).
    func listReorderRows(_ id: UUID) -> (series: [SeriesSummary], ascending: Bool) {
        let sort = listSort(id)
        let ascending = sort.key == .listOrder ? sort.ascending : true
        let series = listEntries(id).map(\.series)
        return (ascending ? series : series.reversed(), ascending)
    }

    /// A drag on the Reorder page: the row at `from` dropped before the
    /// row at `to`. Puts the list in List Order.
    func dragInList(_ id: UUID, from: Int, to: Int) {
        let rows = listReorderRows(id)
        guard rows.series.indices.contains(from),
              let target = ReadingListMoveTarget.drag(from: from, to: to, in: rows.series.map(\.ref),
                                                      ascending: rows.ascending) else { return }
        let ref = rows.series[from].ref, profile = activeProfile.id
        update { $0.moveSeries(ref, to: target, inReadingList: id, profile: profile) }
    }

    /// Makes a list. A name another list has gets a number ("Mine 2"), so
    /// the prompt never has to send anyone back. Nil for an empty name.
    @discardableResult
    func createList(named raw: String, adding series: SeriesSummary? = nil) -> ReadingList? {
        let profile = activeProfile.id
        guard let name = freeListName(raw, except: nil) else { return nil }
        var made: ReadingList?
        update { state in
            made = state.createReadingList(named: name, profile: profile)
            if let made, let series { state.setSeries(series, inReadingList: made.id, true, profile: profile) }
        }
        if made != nil, let series { offerFavoritesIfDue([series]) }
        return made
    }

    /// Makes a smart list: the series that match `rules`
    /// (Search's genre filter saves one with `SmartListRules.genres`). A
    /// taken name gets a number, as with `createList`. Nil for an empty
    /// name.
    @discardableResult
    func createSmartList(named raw: String, rules: SmartListRules, sort: ReadingListSort? = nil) -> ReadingList? {
        let profile = activeProfile.id
        guard let name = freeListName(raw, except: nil) else { return nil }
        var made: ReadingList?
        update { made = $0.createSmartList(named: name, rules: rules, sort: sort, profile: profile) }
        return made
    }

    /// The names the rule editor's value picker offers for a field, most
    /// used first (`AppState.smartListSuggestions`).
    func smartListSuggestions(_ field: SmartListField) -> [SmartListSuggestion] {
        state.smartListSuggestions(for: field, profile: activeProfile.id)
    }

    func setSmartListRules(_ rules: SmartListRules, list id: UUID) {
        let profile = activeProfile.id
        update { $0.setSmartListRules(rules, list: id, profile: profile) }
    }

    /// Deletes rules from a smart list and offers Undo, which puts the
    /// list's rules back as they were.
    func deleteSmartListRules(_ ids: Set<UUID>, list id: UUID) {
        guard var rules = readingList(id)?.rules else { return }
        let before = rules
        rules.rules.removeAll { ids.contains($0.id) }
        guard rules != before else { return }
        setSmartListRules(rules, list: id)
        offerUndo(ids.count == 1 ? "Rule deleted" : "\(ids.count) rules deleted", as: ids.count == 1 ? "Delete Rule" : "Delete Rules",
                  while: { [weak self] in self?.readingList(id)?.rules }, redo: { [weak self] _ in self?.deleteSmartListRules(ids, list: id) }) { [weak self] in
            self?.setSmartListRules(before, list: id)
        }
    }

    /// Whether any series matches a smart list's rules, hidden ones too
    /// (an empty page says "No favorites match" or "Nothing to show").
    func smartListHasMatches(_ id: UUID) -> Bool {
        !state.readingListEntries(id, profile: activeProfile.id, library: smartListMatches(id)?.series ?? []).isEmpty
    }

    func renameList(_ id: UUID, to raw: String) {
        let profile = activeProfile.id
        guard let name = freeListName(raw, except: id) else { return }
        update { _ = $0.renameReadingList(id, to: name, profile: profile) }
    }

    func duplicateList(_ id: UUID) {
        let profile = activeProfile.id
        update { _ = $0.duplicateReadingList(id, profile: profile) }
    }

    func deleteList(_ id: UUID) {
        let profile = activeProfile.id
        update { $0.deleteReadingList(id, profile: profile) }
        smartLists.delete(id)
    }

    /// Puts a series in a list or takes it out. Never touches Favorites.
    func setSeries(_ series: SeriesSummary, inList id: UUID, _ member: Bool) {
        guard member else { return removeSeries([series], fromList: id) }
        let profile = activeProfile.id
        update { $0.setSeries(series, inReadingList: id, true, profile: profile) }
        offerFavoritesIfDue([series])
        #if os(iOS)
        saveSeriesPage(series.ref)
        #endif
    }

    /// Takes series out of a list, with one Undo for all.
    func removeSeries(_ series: [SeriesSummary], fromList id: UUID) {
        let profile = activeProfile.id
        guard let old = state.readingList(id, profile: profile) else { return }
        // In the list's order, so each goes back to its place.
        let going = old.items.compactMap { item in series.first { $0.ref == item.ref } }
        guard !going.isEmpty else { return }
        update { state in
            for item in going { state.setSeries(item, inReadingList: id, false, profile: profile) }
        }
        offerUndo("Removed \(going.count == 1 ? "" : "\(going.count) ")from \u{201C}\(old.name)\u{201D}", as: "Remove from \u{201C}\(old.name)\u{201D}",
                  while: { [weak self] in self?.listed(going, in: id, profile: profile) },
                  redo: { [weak self] _ in self?.removeSeries(going, fromList: id) }) { [weak self] in
            self?.update { state in
                for item in going { state.restoreSeries(item, inReadingList: old, profile: profile) }
            }
        }
    }

    /// Which of `series` a list has; nil once it's gone.
    func listed(_ series: [SeriesSummary], in id: UUID, profile: UUID) -> [SeriesRef]? {
        let refs = Set(series.map(\.ref))
        return state.readingList(id, profile: profile)?.items.map(\.ref).filter(refs.contains)
    }

    /// The cleaned name, numbered when another list (not `id`) has it.
    private func freeListName(_ raw: String, except id: UUID?) -> String? {
        guard let name = ReadingList.cleanName(raw) else { return nil }
        let profile = activeProfile.id
        guard state.isReadingListNameTaken(name, except: id, profile: profile) else { return name }
        var n = 2
        while state.isReadingListNameTaken("\(name) \(n)", except: id, profile: profile) { n += 1 }
        return "\(name) \(n)"
    }
}

extension View {
    /// "Also Add to Favorites?" after adding series that aren't favorites
    /// to a list. One presenter, on the root view.
    func listFavoriteOffer(_ model: AppModel) -> some View {
        let series = model.listFavoriteOffer
        return alert("Also Add to Favorites?",
                     isPresented: Binding(get: { !model.listFavoriteOffer.isEmpty },
                                          set: { if !$0 { model.answerListFavoriteOffer(favorite: false) } })) {
            Button("Add to Favorites") { model.answerListFavoriteOffer(favorite: true) }
                .accessibilityIdentifier("listFavoriteOffer.add")
            Button("Don't Ask Again") { model.answerListFavoriteOffer(favorite: false, stopAsking: true) }
                .accessibilityIdentifier("listFavoriteOffer.never")
            Button("Not Now", role: .cancel) { model.answerListFavoriteOffer(favorite: false) }
                .accessibilityIdentifier("listFavoriteOffer.notNow")
        } message: {
            Text(series.count == 1
                 ? "\u{201C}\(series[0].title)\u{201D} isn't a favorite yet."
                 : "\(series.count) of these series aren't favorites yet.")
        }
    }
}

/// A list's Start Reading: its series in the order Start Reading saw them
/// (kept for the whole session, so a sort by Last Read or Unread doesn't
/// reshuffle under the reader), and the one it opened first.
struct ListPlayQueue: Hashable {
    let list: UUID
    let series: [ListedSeries]
    let first: SeriesSummary
}
