import XCTest
@testable import MangaCore

/// What every page turn costs in saved state: the reader records the page
/// (`AppModel.recordLocalProgress`), which saves the whole `AppState` as
/// JSON and compares the old and new state for the Top Shelf. Measured on a
/// heavy reader's state: 200 series with 60 read chapters each.
final class StateSaveSpeedTests: XCTestCase {
    private static func heavyState() -> (AppState, UUID) {
        var state = AppState.initial()
        let profile = state.activeProfileID!
        let server = UUID()
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        for s in 0..<200 {
            let ref = SeriesRef(serverID: server, seriesID: "\(1000 + s)")
            let series = SeriesSummary(ref: ref, title: "Series number \(s) with a longer title",
                                       coverURL: URL(string: "http://kavita.home/api/image/series-cover?seriesId=\(1000 + s)"))
            for c in 0..<60 {
                state.recordProgress(ref, chapterID: "\(s * 1000 + c)", page: 0, completed: true,
                                     profile: profile, now: start.addingTimeInterval(Double(s * 60 + c)), series: series)
            }
        }
        return (state, profile)
    }

    /// One turn's state work: record the page, save, compare.
    func testOneTurnOnAHeavyState() throws {
        let (base, profile) = Self.heavyState()
        let store = StateStore(backing: InMemoryKeyValueStore())
        let ref = SeriesRef(serverID: UUID(), seriesID: "open")
        var state = base
        var page = 0
        store.save(state)
        let size = try JSONEncoder().encode(state).count
        print("TURN-STATE json bytes: \(size)")
        measure(metrics: [XCTClockMetric()]) {
            for _ in 0..<10 {
                let old = state
                page += 1
                state.recordProgress(ref, chapterID: "c1", page: page, completed: false, profile: profile)
                store.save(state)
                XCTAssertTrue(old != state)
            }
        }
    }

    func testPartsOfATurn() {
        let (base, profile) = Self.heavyState()
        let store = StateStore(backing: InMemoryKeyValueStore())
        let ref = SeriesRef(serverID: UUID(), seriesID: "open")
        var state = base
        func time(_ name: String, _ body: () -> Void) {
            let t = Date()
            for _ in 0..<50 { body() }
            print(String(format: "TURN-STATE %@: %.2f ms", name, Date().timeIntervalSince(t) * 1000 / 50))
        }
        var page = 0
        time("record") { page += 1; state.recordProgress(ref, chapterID: "c1", page: page, completed: false, profile: profile) }
        time("save") { store.save(state) }
        var old = state
        state.recordProgress(ref, chapterID: "c1", page: 0, completed: false, profile: profile)
        time("compare") { XCTAssertTrue(old != state) }
        old = state
        time("compare same") { XCTAssertFalse(old != state) }
    }
}

/// Background saves (`StateStore.saveInBackground`): the newest state wins
/// and nothing is lost by `load`, `save` or `flush`.
final class StateStoreBackgroundSaveTests: XCTestCase {
    private func state(page: Int) -> AppState {
        var state = AppState.initial()
        state.recordProgress(SeriesRef(serverID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, seriesID: "s"),
                             chapterID: "c", page: page, completed: false, profile: state.activeProfileID!)
        return state
    }

    private func page(_ state: AppState) -> Int? { state.profileData.values.first?.progress.values.first?.page }

    func testNewestBackgroundSaveIsWritten() {
        let backing = InMemoryKeyValueStore()
        let store = StateStore(backing: backing)
        for p in 1...50 { store.saveInBackground(state(page: p)) }
        store.flush()
        XCTAssertEqual(page(StateStore(backing: backing).load()), 50)
    }

    func testLoadWaitsForBackgroundSaves() {
        let store = StateStore(backing: InMemoryKeyValueStore())
        store.saveInBackground(state(page: 7))
        XCTAssertEqual(page(store.load()), 7)
    }

    func testSaveReplacesAWaitingBackgroundSave() {
        let store = StateStore(backing: InMemoryKeyValueStore())
        for p in 1...20 { store.saveInBackground(state(page: p)) }
        store.save(state(page: 99))
        store.flush()
        XCTAssertEqual(page(store.load()), 99)
    }
}
