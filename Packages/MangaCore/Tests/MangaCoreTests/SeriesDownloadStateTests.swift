import XCTest
@testable import MangaCore

/// The series page's round download button (`SeriesDownloadState`): one
/// case per outcome, in the order the type checks them, plus the
/// chapters a server can't hand out as files (docs/DOWNLOADS.md).
final class SeriesDownloadStateTests: XCTestCase {
    let server = UUID()

    func chapter(_ n: Int, read: Bool = false, format: ContentFormat? = nil) -> Chapter {
        Chapter(id: "c\(n)", seriesRef: SeriesRef(serverID: server, seriesID: "s1"), title: "Chapter \(n)",
                number: Double(n), pageCount: 10, lastPageRead: 0, isRead: read, format: format)
    }

    func detail(_ chapters: [Chapter]) -> SeriesDetail {
        SeriesDetail(summary: SeriesSummary(ref: SeriesRef(serverID: server, seriesID: "s1"), title: "Harbor Lights", coverURL: nil),
                     synopsis: nil, authors: [], genres: [], status: nil, chapters: chapters)
    }

    /// The state with `rows` for the chapters named, `.none` for the rest.
    func state(_ d: SeriesDetail, offline: Bool = false, downloadable: @escaping (Chapter) -> Bool = { _ in true },
               _ rows: [String: DownloadRowState] = [:]) -> SeriesDownloadState {
        SeriesDownloadState(detail: d, offline: offline, downloadable: downloadable,
                            rowState: { rows[$0.id] ?? .none })
    }

    func testTapDownloadsTheNextFiveUnread() {
        XCTAssertEqual(SeriesDownloadState.tapChoice, .nextUnread(5))
        XCTAssertEqual(SeriesDownloadState.ready.accessibilityValue, "Next 5 Unread")
    }

    func testReadyWhileATapHasSomethingToFetch() {
        let d = detail([chapter(1, read: true), chapter(2), chapter(3)])
        XCTAssertEqual(state(d), .ready)
        // One of the next unread still missing is enough.
        XCTAssertEqual(state(d, ["c2": .downloaded]), .ready)
    }

    func testDownloadingWinsWhileChaptersComeIn() {
        let d = detail([chapter(1), chapter(2)])
        XCTAssertEqual(state(d, ["c1": .queued()]), .downloading)
        XCTAssertEqual(state(d, ["c1": .downloading(fraction: 0.4)]), .downloading)
        XCTAssertEqual(state(d, ["c1": .downloading(fraction: nil)]), .downloading)
        // Checked before offline: a queued chapter still shows the spinner.
        XCTAssertEqual(state(d, offline: true, ["c1": .queued()]), .downloading)
    }

    func testWaitingForRoomOrNetworkIsNotDownloading() {
        let d = detail([chapter(1), chapter(2)])
        XCTAssertEqual(state(d, ["c1": .queued(waitingFor: .waitingForNetwork), "c2": .downloaded]), .idle)
    }

    func testDownloadedOnceTheNextUnreadAreOnTheDevice() {
        let d = detail([chapter(1, read: true), chapter(2), chapter(3)])
        XCTAssertEqual(state(d, ["c2": .downloaded, "c3": .downloaded]), .downloaded)
        // A read chapter left undownloaded doesn't spoil the check.
        XCTAssertEqual(state(detail([chapter(1, read: true), chapter(2)]), ["c2": .downloaded]), .downloaded)
    }

    func testIdleWithNothingForATapToFetch() {
        // Everything read, nothing downloaded.
        XCTAssertEqual(state(detail([chapter(1, read: true), chapter(2, read: true)])), .idle)
        // Offline: nothing can download.
        XCTAssertEqual(state(detail([chapter(1), chapter(2)]), offline: true), .idle)
        // Offline with one chapter on the device but the next unread
        // missing: no check (it would say they're all there).
        let partly = detail([chapter(1, read: true), chapter(2), chapter(3)])
        XCTAssertEqual(state(partly, offline: true, ["c1": .downloaded]), .idle)
        XCTAssertEqual(state(partly, offline: true, ["c2": .downloaded, "c3": .downloaded]), .downloaded)
        // A failed or paused download needs the rows below.
        let d = detail([chapter(1), chapter(2)])
        XCTAssertEqual(state(d, ["c1": .failed(message: nil), "c2": .downloaded]), .idle)
        XCTAssertEqual(state(d, ["c1": .paused, "c2": .downloaded]), .idle)
    }

    /// Books on a server that doesn't offer the files: a tap would fetch
    /// nothing, so the button opens the choices instead of looking ready.
    func testBooksTheServerCantHandOutAreNotReady() {
        let d = detail([chapter(1, format: .epub), chapter(2, format: .text)])
        let noBooks: (Chapter) -> Bool = { !($0.format?.isText ?? false) }
        XCTAssertEqual(state(d, downloadable: noBooks), .idle)
        XCTAssertEqual(state(d), .ready, "with book files on offer they download like chapters")
        // A picture chapter among them is still fetched.
        XCTAssertEqual(state(detail([chapter(1, format: .epub), chapter(2)]), downloadable: noBooks), .ready)
    }
}
