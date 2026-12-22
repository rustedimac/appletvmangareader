import Foundation
import QuartzCore
import MangaCore

/// Where the reading clock last started: the first page on screen and how
/// many pages were showing.
struct PaceAnchor: Equatable {
    var chapterID: String
    var page: Int
    var pages: Int
}

/// Where the reading pace lives and the test hooks around it.
enum ReaderPace {
    /// Each profile's pace, on this device only. UI tests keep it in memory
    /// so runs don't teach each other a pace.
    static let store: ReadingPaceStore? = {
        ProcessInfo.processInfo.arguments.contains("-uiTesting") ? nil : ReadingPaceStore()
    }()

    /// `-readerPace 30`: a fixed 30 seconds a page (UI tests, screenshots).
    static let fixedSecondsPerPage: Double? = {
        let value = UserDefaults.standard.double(forKey: "readerPace")
        return value > 0 ? value : nil
    }()

    /// The pace a reader starts from. A guest and the tutorial start from
    /// nothing and leave nothing behind.
    @MainActor
    static func book(for model: AppModel, tutorial: Bool) -> ReadingPaceBook {
        guard !tutorial, !model.isGuest, let store else { return ReadingPaceBook() }
        return store.book(profile: model.activeProfile.id)
    }
}

/// Time left in the chapter (docs/CONTROLS.md, "Time left"): the reader
/// times each page until it is turned forward and keeps the median as this
/// profile's pace for the series (MangaCore `ReadingPace`).
extension ReaderSession {
    private var paceKey: String {
        ReadingPaceBook.key(serverID: series.ref.serverID, seriesID: series.ref.seriesID)
    }

    /// Whole minutes left in this chapter at the reader's own pace. Nil
    /// until there is a pace, on the last page and on the chapter card.
    var timeLeftMinutes: Int? {
        guard loadState == .loaded, edge == nil, !isTutorial, pageCount > 0 else { return nil }
        let lastShown = settings.mode == .webtoon ? currentPage : navigator.progressPage
        let pace = ReaderPace.fixedSecondsPerPage
            ?? paceBook.secondsPerPage(series: paceKey, mode: settings.mode)
        return TimeLeft.minutes(pagesLeft: pageCount - 1 - lastShown, secondsPerPage: pace)
    }

    /// "6 min left", or nil when there is nothing to show.
    var timeLeftLabel: String? { timeLeftMinutes.map(TimeLeft.label(minutes:)) }

    /// The reader moved (a turn, a scroll onto the next page, a jump, a
    /// new chapter). Reading on to the very next page counts the time spent
    /// on the one just left; anything else only restarts the clock.
    func notePaceAfterMove() {
        guard !isTutorial, loadState == .loaded else { return }
        let now = CACurrentMediaTime()
        let page = navigator.currentPage
        let showing = settings.mode == .webtoon ? 1 : max(1, navigator.visiblePages.count)
        let anchor = paceAnchor
        paceAnchor = PaceAnchor(chapterID: chapter.id, page: page, pages: showing)
        guard let anchor, anchor.chapterID == chapter.id else {
            dwell.start(at: now)
            return
        }
        // The other half of a split page, or the chapter card: same page.
        if page == anchor.page { return }
        guard page == anchor.page + anchor.pages else {
            dwell.start(at: now)
            return
        }
        guard let seconds = dwell.take(at: now) else { return }
        if paceBook.add(seconds: seconds, pages: anchor.pages, series: paceKey, mode: settings.mode,
                        now: Date().timeIntervalSince1970) {
            paceNeedsSave = true
        }
    }

    /// The options or the page thumbnails came in front of the page, or
    /// went away: time in front of them isn't reading.
    func paceCoverChanged(covered: Bool) {
        let now = CACurrentMediaTime()
        if covered { dwell.pause(at: now) } else { dwell.resume(at: now) }
    }

    /// Writes the pace with the rest of the progress. Never for a guest.
    func savePace() {
        guard paceNeedsSave else { return }
        paceNeedsSave = false
        guard !isTutorial, !model.isGuest, belongsToActiveProfile, let store = ReaderPace.store else { return }
        store.save(paceBook, profile: model.activeProfile.id)
    }
}
