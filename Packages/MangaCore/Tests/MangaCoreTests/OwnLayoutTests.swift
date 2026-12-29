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

    /// A series' layout is shared, also one that equals what the Mac starts
    /// with: another change on the Mac mustn't take it from the iPad.
    func testALayoutPickedOnAnotherDeviceStays() {
        for (shared, own) in [(PageLayout.single, PageLayout.automatic), (.single, .double), (.double, .single), (.double, .automatic)] {
            var state = AppState()
            state.setDefaultReaderSettings(ReaderSettings(layout: shared), profile: profile)
            func onIPad() -> ReaderSettings { state.readerSettings(for: manga, profile: profile) }
            func onMac() -> ReaderSettings { state.readerSettings(for: manga, profile: profile, layout: .automatic) }
            state.recordReaderSettingsChange(from: onIPad(), to: onIPad().with(\.layout, own), for: manga, profile: profile)
            state.recordReaderSettingsChange(from: onMac(), to: onMac().with(\.cropBorders, true), for: manga, profile: profile, layout: .automatic)
            XCTAssertEqual(onIPad().layout, own)
            XCTAssertEqual(onMac().layout, own)
            XCTAssertTrue(onIPad().cropBorders)
            // And the other way round.
            state.recordReaderSettingsChange(from: onIPad(), to: onIPad().with(\.cropBorders, false), for: manga, profile: profile)
            XCTAssertEqual(onMac().layout, own)
            // Set as Default and a reset leave the series' own settings alone.
            state.setDefaultReaderSettings(onMac(), from: manga, profile: profile, keepsLayout: true)
            state.setReaderDefaults(state.readerDefaults(profile: profile).resetting(.manga, layout: .automatic), profile: profile, keepsLayout: true)
            XCTAssertEqual(onIPad().layout, own)
            // Use My Defaults on the Mac clears all the series has.
            var reset = state
            reset.removeReaderSettings(for: manga.ref, profile: profile)
            XCTAssertEqual(reset.readerSettings(for: manga, profile: profile).layout, shared)
            // Picking the Mac's default for the series gives its own up.
            guard own != .automatic else { continue }
            state.recordReaderSettingsChange(from: onMac(), to: onMac().with(\.layout, .automatic), for: manga, profile: profile, layout: .automatic)
            XCTAssertEqual(onIPad().layout, shared)
        }
    }

    /// Single Page picked on the Mac is what the iPad starts with.
    func testALayoutPickedOnTheMacStaysAfterAnEditElsewhere() {
        var state = AppState()
        state.setDefaultReaderSettings(ReaderSettings(layout: .single), profile: profile)
        func onMac() -> ReaderSettings { state.readerSettings(for: manga, profile: profile, layout: .automatic) }
        state.recordReaderSettingsChange(from: onMac(), to: onMac().with(\.layout, .single), for: manga, profile: profile, layout: .automatic)
        let onIPad = state.readerSettings(for: manga, profile: profile)
        state.recordReaderSettingsChange(from: onIPad, to: onIPad.with(\.cropBorders, true), for: manga, profile: profile)
        XCTAssertEqual(onMac().layout, .single)

        // Another layout and back to the default, picked there, lets go of it.
        for layout in [PageLayout.double, .single] {
            let now = state.readerSettings(for: manga, profile: profile)
            state.recordReaderSettingsChange(from: now, to: now.with(\.layout, layout), for: manga, profile: profile)
        }
        XCTAssertEqual(onMac().layout, .automatic)
        XCTAssertEqual(state.readerSettings(for: manga, profile: profile).cropBorders, true)

        // Reset to Default leaves nothing of the series' own.
        state.removeReaderSettings(for: manga.ref, profile: profile)
        XCTAssertNil(state.profileData[profile.uuidString]?.readerOverrides[manga.ref.storageKey])
    }

    /// A PDF's default isn't the Mac's own, so its layout follows it as everywhere.
    func testAPDFsLayoutIsDroppedOnceItIsTheDefault() {
        var state = AppState()
        let start = state.readerSettings(for: pdf, profile: profile)
        state.recordReaderSettingsChange(from: start, to: start.with(\.layout, .double), for: pdf, profile: profile, layout: .automatic)
        state.setPDFReaderSettings(start.with(\.layout, .double), profile: profile)
        let now = state.readerSettings(for: pdf, profile: profile)
        state.recordReaderSettingsChange(from: now, to: now.with(\.cropBorders, true), for: pdf, profile: profile, layout: .automatic)
        XCTAssertNil(state.profileData[profile.uuidString]?.readerOverrides[pdf.ref.storageKey]?.layout)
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
