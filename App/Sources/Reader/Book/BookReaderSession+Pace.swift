import Foundation
import QuartzCore
import MangaCore

/// Time left in a book (docs/BOOKS-AND-PDF.md, "Time left"): each screen
/// is timed until it's turned forward, and the median is this profile's
/// pace for the series (MangaCore `ReadingPace`, books' own bucket). A
/// screen is a page of the reader, so the pace follows the text size the
/// reader uses. Nothing shows until there is a pace.
extension BookReaderSession {
    private var paceKey: String {
        ReadingPaceBook.bookKey(serverID: series.ref.serverID, seriesID: series.ref.seriesID)
    }

    private var secondsPerScreen: Double? {
        ReaderPace.fixedSecondsPerPage
            ?? paceBook.secondsPerPage(series: paceKey, bucket: ReadingPaceBook.bookBucket)
    }

    /// Minutes left in this section (a chapter of the book, as its
    /// contents mostly split it), nil on the last screen or without a pace.
    var chapterMinutesLeft: Int? {
        guard loadState == .loaded, edge == nil, pageCount > 0 else { return nil }
        return TimeLeft.minutes(pagesLeft: pageCount - 1 - cursor.page, secondsPerPage: secondsPerScreen)
    }

    /// Minutes left in the whole book (sections not laid out yet count as
    /// the average of those that are).
    var bookMinutesLeft: Int? {
        guard loadState == .loaded, edge == nil,
              let screens = TimeLeft.bookScreensLeft(section: cursor.section, page: cursor.page,
                                                     pageCounts: pageCounts, sectionCount: sectionCount)
        else { return nil }
        return TimeLeft.minutes(pagesLeft: screens, secondsPerPage: secondsPerScreen)
    }

    /// "6 min left · 3 hr 40 min in book", or nil before there's a pace.
    var timeLeftLabel: String? {
        var parts: [String] = []
        if let chapter = chapterMinutesLeft { parts.append(TimeLeft.label(minutes: chapter)) }
        if let book = bookMinutesLeft, book != chapterMinutesLeft {
            parts.append("\(TimeLeft.duration(minutes: book)) in book")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// A screen turn: forward counts the time on the screen just left;
    /// back forgets it.
    func notePaceTurn(forward: Bool) {
        let now = CACurrentMediaTime()
        guard forward else { dwell.reset(); return }
        guard let seconds = dwell.take(at: now) else { return }
        if paceBook.add(seconds: seconds, pages: 1, series: paceKey, bucket: ReadingPaceBook.bookBucket,
                        now: Date().timeIntervalSince1970) {
            paceNeedsSave = true
        }
    }

    /// The options or a panel came in front of the page, or went away.
    func paceCovered(_ covered: Bool) {
        let now = CACurrentMediaTime()
        if covered { dwell.pause(at: now) } else { dwell.resume(at: now) }
    }

    /// Writes the pace on close. Never for a guest.
    func savePace() {
        guard paceNeedsSave else { return }
        paceNeedsSave = false
        guard !model.isGuest, belongsToActiveProfile, let store = ReaderPace.store else { return }
        store.save(paceBook, profile: model.activeProfile.id)
    }
}
