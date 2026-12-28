import XCTest
@testable import MangaCore

/// The Mac's own page layout: shown there, never saved in the profile, which syncs.
final class OwnLayoutTests: XCTestCase {
    private let profile = UUID()
    private let manga = SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "1"), title: "Manga", coverURL: nil)
    private var pdf: SeriesSummary { var pdf = manga; pdf.format = .pdf; return pdf }

    private func saved(_ state: AppState) -> ReaderSettings? { state.profileData[profile.uuidString]?.defaultReaderSettings }

    func testTheMacsLayoutIsShownForMangaOnly() {
        var state = AppState()
        state.setDefaultReaderSettings(ReaderSettings(layout: .single), profile: profile)
        XCTAssertEqual(state.readerSettings(for: manga, profile: profile, layout: .automatic).layout, .automatic)
        XCTAssertEqual(state.readerSettings(for: pdf, profile: profile, layout: .automatic).layout, .single)
        XCTAssertEqual(state.readerSettings(for: manga, profile: profile).layout, .single, "The other devices")
    }

    func testOtherSettingsChangedOnTheMacDontTakeItsLayoutAlong() {
        var state = AppState()
        state.setDefaultReaderSettings(ReaderSettings(layout: .single), profile: profile)
        // Manga's page, Set as Default while reading, and a reset's Undo.
        var shown = ReaderSettings(layout: .automatic, cropBorders: true)
        state.setDefaultReaderSettings(shown, profile: profile, keepsLayout: true)
        XCTAssertEqual(saved(state)?.layout, .single)
        XCTAssertEqual(saved(state)?.cropBorders, true)
        shown.fit = .width
        state.setDefaultReaderSettings(shown, from: manga, profile: profile, keepsLayout: true)
        XCTAssertEqual(saved(state)?.layout, .single)
        XCTAssertEqual(saved(state)?.fit, .width)
        state.setReaderDefaults(ReaderDefaults(main: shown).resetting(.manga, layout: .automatic), profile: profile, keepsLayout: true)
        XCTAssertEqual(saved(state)?.layout, .single)
        XCTAssertEqual(saved(state)?.cropBorders, false)
    }

    func testASeriesKeepsOnlyWhatWasPickedForIt() {
        var state = AppState()
        state.setDefaultReaderSettings(ReaderSettings(layout: .single), profile: profile)
        func now() -> ReaderSettings { state.readerSettings(for: manga, profile: profile, layout: .automatic) }
        func pick(_ new: ReaderSettings) { state.recordReaderSettingsChange(from: now(), to: new, for: manga, profile: profile, layout: .automatic) }
        pick(now().with(\.cropBorders, true))
        XCTAssertEqual(state.readerSettings(for: manga, profile: profile).layout, .single, "The Mac's layout became the series' own")
        // The profile's own value, but not the Mac's: kept.
        pick(now().with(\.layout, .single))
        XCTAssertEqual(now().layout, .single)
        XCTAssertEqual(state.readerSettings(for: manga, profile: profile, layout: .double).layout, .single)
        // Back to the Mac's: the series follows it again.
        pick(state.defaultReaderSettings(for: manga, profile: profile, layout: .automatic))
        XCTAssertEqual(state.readerSettings(for: manga, profile: profile, layout: .double).layout, .double)
    }
}
