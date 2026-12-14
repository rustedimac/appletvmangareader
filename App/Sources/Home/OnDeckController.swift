import Foundation
import Observation
import MangaCore

/// The On Deck entry of the profile reading now, observable for the bar
/// above the tab bar (iPhone and iPad; `OnDeckBar`). Profiles' entries live
/// on this device in `OnDeckStore`; a guest's stay in memory and go when the
/// session ends. See docs/ON_DECK.md.
@MainActor
@Observable
final class OnDeckController {
    @ObservationIgnored private let saved: OnDeckStore
    @ObservationIgnored private var guest = OnDeckStore(backing: InMemoryKeyValueStore())
    /// Bumped on every write, so views reading the store redraw.
    private var revision = 0

    init(saved: OnDeckStore = OnDeckStore(backing: UserDefaultsStore())) {
        self.saved = saved
    }

    private func store(guest isGuest: Bool) -> OnDeckStore {
        isGuest ? guest : saved
    }

    func entry(profile: UUID, guest isGuest: Bool) -> OnDeckEntry? {
        _ = revision
        return store(guest: isGuest).entry(profile: profile)
    }

    func setEntry(_ entry: OnDeckEntry?, profile: UUID, guest isGuest: Bool) {
        store(guest: isGuest).setEntry(entry, profile: profile)
        revision += 1
    }

    func isEnabled(profile: UUID, guest isGuest: Bool) -> Bool {
        _ = revision
        return store(guest: isGuest).isEnabled(profile: profile)
    }

    func setEnabled(_ enabled: Bool, profile: UUID, guest isGuest: Bool) {
        store(guest: isGuest).setEnabled(enabled, profile: profile)
        revision += 1
    }

    /// A guest session started or ended: the guest's entry is thrown away.
    func resetGuest() {
        guest = OnDeckStore(backing: InMemoryKeyValueStore())
        revision += 1
    }
}

extension AppModel {
    /// What the On Deck bar shows for the profile reading now, or nil: off
    /// in Customize Home, nothing on deck, its server gone or turned off for
    /// this profile, or the series Hidden by a content level.
    var onDeckEntry: OnDeckEntry? {
        let profile = activeProfile.id
        guard onDeck.isEnabled(profile: profile, guest: isGuest),
              let entry = onDeck.entry(profile: profile, guest: isGuest),
              state.server(entry.series.serverID) != nil,
              !state.hidesServer(entry.series.serverID, from: profile),
              contentLevel(of: entry.summary) != .hidden else { return nil }
        return entry
    }

    /// Whether the bar's cover is blurred (Blurred, or Blurred and Locked).
    func onDeckCoverIsBlurred(_ entry: OnDeckEntry) -> Bool {
        isBlurred(entry.summary)
    }

    /// Customize Home > On Deck, per profile, on unless turned off.
    var showsOnDeck: Bool {
        get { onDeck.isEnabled(profile: activeProfile.id, guest: isGuest) }
        set { onDeck.setEnabled(newValue, profile: activeProfile.id, guest: isGuest) }
    }

    /// The bar was swiped away.
    func dismissOnDeck() {
        let profile = activeProfile.id, guest = isGuest
        guard let old = onDeck.entry(profile: profile, guest: guest) else { return }
        onDeck.setEntry(nil, profile: profile, guest: guest)
        offerUndo("Removed from On Deck") { [weak self] in
            self?.onDeck.setEntry(old, profile: profile, guest: guest)
        }
    }

    /// The reader closed. Before the last page of the last chapter the
    /// series goes on deck; at the very end it comes off. Apple TV has no
    /// bar (John only asked for iPhone and iPad), so nothing is kept there.
    func noteReaderClosed(series: SeriesSummary, chapter: Chapter, chapterCount: Int, isLastChapter: Bool,
                          chapterFinished: Bool, page: Int, pageCount: Int, percent: Int? = nil,
                          sectionTitle: String? = nil, now: Date = Date()) {
        #if os(iOS)
        let profile = activeProfile.id
        guard OnDeckRule.keeps(chapterFinished: chapterFinished, isLastChapter: isLastChapter) else {
            if onDeck.entry(profile: profile, guest: isGuest)?.series == series.ref {
                onDeck.setEntry(nil, profile: profile, guest: isGuest)
            }
            return
        }
        guard onDeck.isEnabled(profile: profile, guest: isGuest) else { return }
        let authors = series.authors ?? seriesCounts.count(for: series.ref)?.authors
        let label = OnDeckLabel.make(chapter: chapter, chapterCount: chapterCount, page: page, pageCount: pageCount,
                                     percent: percent, sectionTitle: sectionTitle)
        let entry = OnDeckEntry(series: series.ref, title: series.title, author: OnDeckEntry.authorLine(authors),
                                coverURL: series.coverURL, libraryID: series.libraryID, chapterID: chapter.id,
                                label: label, format: chapter.format ?? series.format, closedAt: now)
        onDeck.setEntry(entry, profile: profile, guest: isGuest)
        #endif
    }
}

#if os(iOS)
extension AppModel {
    /// The fullest summary the profile knows for the bar's series (for
    /// Favorite and Add to List), else the bar's own.
    func onDeckSummary(_ entry: OnDeckEntry) -> SeriesSummary {
        state.knownSummary(entry.series, profile: activeProfile.id) ?? entry.summary
    }

    /// The bar's hold menu > Download: the chapters `choice` picks, from
    /// where the series continues (the series page's own choices).
    func downloadOnDeck(_ entry: OnDeckEntry, _ choice: DownloadChoice) async throws {
        guard let downloads, downloads.canDownload else { return }
        let detail = try await seriesDetail(entry.series)
        downloads.download(choice, of: detail)
    }

    /// The bar's hold menu > Mark as Read: the chapter on deck is marked
    /// read, and the bar moves on to the next chapter (from its start), or
    /// comes off after the last one, as finishing it in the reader does.
    /// The Undo notice puts the read state, the server's marks and the bar
    /// back (a download Remove After Reading deleted stays deleted).
    func markOnDeckRead(_ entry: OnDeckEntry) async throws {
        let detail = try await seriesDetail(entry.series)
        let chapters = detail.chapters
        guard let index = chapters.firstIndex(where: { $0.id == entry.chapterID }) else {
            throw OnDeckError.chapterGone
        }
        let chapter = chapters[index]
        let libraryID = entry.libraryID ?? detail.summary.libraryID
        let snapshot = progressSnapshot(entry.series)
        // `markRead` marks it on this device before asking the server, so
        // when only the server call fails (offline with sync on) the bar
        // still moves on, Undo is still offered, and the error says the
        // server didn't get it.
        var serverError: Error?
        do {
            try await markRead([chapter], in: entry.series, libraryID: libraryID)
        } catch {
            serverError = error
        }
        let profile = activeProfile.id
        let guest = isGuest
        // The bar moves on only if it still shows this chapter (nothing
        // replaced it while the server answered).
        let moves = onDeck.entry(profile: profile, guest: guest) == entry
        let next = OnDeckRule.next(after: entry, chapters: chapters)
        if moves { onDeck.setEntry(next, profile: profile, guest: guest) }
        undoCenter.post("Marked as read") { [weak self] in
            guard let self else { return }
            // The bar comes back unless something else went on deck since.
            if moves, self.activeProfile.id == profile, self.onDeck.entry(profile: profile, guest: guest) == next {
                self.onDeck.setEntry(entry, profile: profile, guest: guest)
            }
            Task { await self.restoreReadState(snapshot, chapters: [chapter], libraryID: libraryID) }
        }
        if let serverError {
            throw OnDeckError.serverMissed((serverError as? LocalizedError)?.errorDescription
                                           ?? serverError.localizedDescription)
        }
    }
}

enum OnDeckError: LocalizedError {
    case chapterGone
    case serverMissed(String)

    /// The alert's title, where it isn't the action's own.
    var title: String? {
        switch self {
        case .chapterGone: return nil
        case .serverMissed: return "Not on the Server Yet"
        }
    }

    var errorDescription: String? {
        switch self {
        case .chapterGone: return "This chapter is no longer on the server. Open the series to pick another."
        case .serverMissed(let reason):
            return "It's marked read on this device and will reach the server when it can be reached. (\(reason))"
        }
    }
}
#endif
