import XCTest
@testable import MangaCore

final class ReaderTouchTests: XCTestCase {
    func testRegionsAreThirds() {
        XCTAssertEqual(TapRegion(x: 10, width: 300), .left)
        XCTAssertEqual(TapRegion(x: 150, width: 300), .center)
        XCTAssertEqual(TapRegion(x: 290, width: 300), .right)
        XCTAssertEqual(TapRegion(x: 99.9, width: 300), .left)
        XCTAssertEqual(TapRegion(x: 200, width: 300), .right)
        XCTAssertEqual(TapRegion(x: 5, width: 0), .center)
    }

    func testCenterAlwaysTogglesChrome() {
        for zones in TapZones.allCases {
            for mode in ReadingMode.allCases {
                XCTAssertEqual(ReaderTouch.tap(.center, zones: zones, mode: mode, direction: .rightToLeft), .toggleChrome)
            }
        }
    }

    func testEdgesTurnBySide() {
        XCTAssertEqual(ReaderTouch.tap(.left, zones: .edges, mode: .paged, direction: .rightToLeft), .turn(.left))
        XCTAssertEqual(ReaderTouch.tap(.right, zones: .edges, mode: .paged, direction: .leftToRight), .turn(.right))
    }

    func testLeftHandedBothSidesGoForward() {
        // Right-to-left manga goes forward with a left press.
        XCTAssertEqual(ReaderTouch.tap(.left, zones: .leftHanded, mode: .paged, direction: .rightToLeft), .turn(.left))
        XCTAssertEqual(ReaderTouch.tap(.right, zones: .leftHanded, mode: .paged, direction: .rightToLeft), .turn(.left))
        XCTAssertEqual(ReaderTouch.tap(.left, zones: .leftHanded, mode: .paged, direction: .leftToRight), .turn(.right))
    }

    func testOffAndZoomedOnlyToggle() {
        XCTAssertEqual(ReaderTouch.tap(.left, zones: .off, mode: .paged, direction: .leftToRight), .toggleChrome)
        XCTAssertEqual(ReaderTouch.tap(.right, zones: .edges, mode: .paged, direction: .leftToRight, zoomed: true),
                       .toggleChrome)
    }

    func testVerticalReaderScrolls() {
        XCTAssertEqual(ReaderTouch.tap(.left, zones: .edges, mode: .webtoon, direction: .leftToRight), .scroll(forward: false))
        XCTAssertEqual(ReaderTouch.tap(.right, zones: .edges, mode: .webtoon, direction: .rightToLeft), .scroll(forward: true))
        XCTAssertEqual(ReaderTouch.tap(.left, zones: .leftHanded, mode: .webtoon, direction: .leftToRight), .scroll(forward: true))
    }

    func testSwipeTurns() {
        // Finger to the left = like pressing right.
        XCTAssertEqual(ReaderTouch.swipeTurn(dx: -120, velocity: -100, width: 400), .right)
        XCTAssertEqual(ReaderTouch.swipeTurn(dx: 120, velocity: 100, width: 400), .left)
        // Short and slow: no turn.
        XCTAssertNil(ReaderTouch.swipeTurn(dx: -30, velocity: -100, width: 400))
        // Short but flung: turn.
        XCTAssertEqual(ReaderTouch.swipeTurn(dx: -30, velocity: -900, width: 400), .right)
        // Flung back against the drag: no turn.
        XCTAssertNil(ReaderTouch.swipeTurn(dx: -30, velocity: 900, width: 400))
        // Mostly vertical: no turn.
        XCTAssertNil(ReaderTouch.swipeTurn(dx: -120, dy: 300, velocity: -900, width: 400))
    }

    func testZoomRules() {
        XCTAssertEqual(ReaderTouch.clampedZoom(0.5), 1)
        XCTAssertEqual(ReaderTouch.clampedZoom(9), 4)
        XCTAssertEqual(ReaderTouch.clampedZoom(.nan), 1)
        XCTAssertEqual(ReaderTouch.doubleTapTarget(currentZoom: 1), 2)
        XCTAssertEqual(ReaderTouch.doubleTapTarget(currentZoom: 2.5), 1)
        XCTAssertEqual(ReaderTouch.doubleTapTarget(currentZoom: 1, zoomScale: 3), 3)
    }

    func testOnlyAutomaticFollowsTheWindow() {
        // Two Pages and Single Page are drawn as set, upright or sideways.
        XCTAssertEqual(ReaderTouch.effectiveLayout(.double, portrait: true), .double)
        XCTAssertEqual(ReaderTouch.effectiveLayout(.double, portrait: false), .double)
        XCTAssertEqual(ReaderTouch.effectiveLayout(.single, portrait: true), .single)
        XCTAssertEqual(ReaderTouch.effectiveLayout(.single, portrait: false), .single)
        // Automatic: one page upright, two side by side when wide.
        XCTAssertEqual(ReaderTouch.effectiveLayout(.automatic, portrait: true), .single)
        XCTAssertEqual(ReaderTouch.effectiveLayout(.automatic, portrait: false), .double)
    }

    func testAutomaticIsOfferedOnTouchOnly() {
        XCTAssertEqual(PageLayout.options(touch: true), [.automatic, .single, .double])
        XCTAssertEqual(PageLayout.options(touch: false), [.single, .double])
        XCTAssertEqual(PageLayout.automatic.title, "Automatic")
    }

    func testAutomaticPairsLikeTwoPagesUntilResolved() {
        let tall = PageSize(width: 800, height: 1200)
        let sizes: [PageSize?] = [tall, tall, tall]
        let auto = ReaderSettings(layout: .automatic, firstPageAlone: true)
        XCTAssertEqual(auto.layout(for: sizes).spreads, [.single(0), .double(1, 2)])
        let upright = auto.with(\.layout, ReaderTouch.effectiveLayout(auto.layout, portrait: true))
        XCTAssertEqual(upright.layout(for: sizes).spreads, [.single(0), .single(1), .single(2)])
    }

    func testAutomaticMenuShowsPairingAndSplitRows() {
        let auto = ReaderMenuOptions.items(for: ReaderSettings(layout: .automatic))
        XCTAssertTrue(auto.contains(.firstPageAlone))
        XCTAssertTrue(auto.contains(.splitWidePages))
    }

    func testLayoutDecodesTolerantly() throws {
        func decode(_ json: String) throws -> ReaderSettings {
            try JSONDecoder().decode(ReaderSettings.self, from: Data(json.utf8))
        }
        XCTAssertEqual(try decode(#"{"layout":"automatic"}"#).layout, .automatic)
        // Saved by earlier builds: both values keep their meaning.
        XCTAssertEqual(try decode(#"{"layout":"double"}"#).layout, .double)
        XCTAssertEqual(try decode(#"{"layout":"single"}"#).layout, .single)
        XCTAssertEqual(try decode(#"{"layout":"triple"}"#).layout, PageLayout.platformDefault)
        XCTAssertEqual(try decode(#"{"mode":"paged"}"#).layout, PageLayout.platformDefault)
        let saved = try JSONEncoder().encode(ReaderSettings(layout: .automatic))
        XCTAssertEqual(try JSONDecoder().decode(ReaderSettings.self, from: saved).layout, .automatic)
    }

    func testReplacingSavedTwoPageLayouts() {
        var state = AppState.initial()
        let profile = state.profiles[0].id
        let own = SeriesRef(serverID: UUID(), seriesID: "1")
        let auto = SeriesRef(serverID: UUID(), seriesID: "2")
        state.setDefaultReaderSettings(ReaderSettings(layout: .double), profile: profile)
        state.setReaderSettings(ReaderSettings(direction: .leftToRight, layout: .double), for: own, profile: profile)
        state.setReaderSettings(ReaderSettings(layout: .automatic), for: auto, profile: profile)
        XCTAssertTrue(state.replaceTwoPageLayouts(with: .single))
        XCTAssertEqual(state.readerSettings(for: SeriesRef(serverID: UUID(), seriesID: "9"), profile: profile).layout, .single)
        let changed = state.readerSettings(for: own, profile: profile)
        XCTAssertEqual(changed.layout, .single)
        XCTAssertEqual(changed.direction, .leftToRight, "other settings are kept")
        XCTAssertEqual(state.readerSettings(for: auto, profile: profile).layout, .automatic)
        XCTAssertFalse(state.replaceTwoPageLayouts(with: .single), "nothing left to change")
    }

    func testPortraitColumnFillsTheWidth() {
        XCTAssertEqual(ReaderTouch.effectiveWebtoonWidth(0.6, portrait: true), 1.0)
        XCTAssertEqual(ReaderTouch.effectiveWebtoonWidth(0.6, portrait: false), 0.6)
    }

    func testTapZonesDecodeTolerantly() throws {
        let old = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"mode":"paged"}"#.utf8))
        XCTAssertEqual(old.tapZones, .edges)
        let unknown = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"tapZones":"diagonal"}"#.utf8))
        XCTAssertEqual(unknown.tapZones, .edges)
    }

    func testOrientationLockDecodesTolerantly() throws {
        let old = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"tapZones":"off"}"#.utf8))
        XCTAssertEqual(old.orientationLock, .auto)
        let unknown = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"orientationLock":"sideways"}"#.utf8))
        XCTAssertEqual(unknown.orientationLock, .auto)
    }

    func testMenuShowsTapZonesOnlyOnTouch() {
        XCTAssertFalse(ReaderMenuOptions.items(for: .default).contains(.tapZones))
        XCTAssertEqual(ReaderMenuOptions.items(for: .default, touch: true).suffix(2), [.tapZones, .orientationLock])
        XCTAssertFalse(ReaderMenuOptions.items(for: .default).contains(.orientationLock))
    }

    func testDoubleTapOnlyWhereATapDoesNotTurn() {
        // Side taps that turn act at once; no double-tap to wait for.
        XCTAssertFalse(ReaderTouch.doubleTapZooms(.left, zones: .edges))
        XCTAssertFalse(ReaderTouch.doubleTapZooms(.right, zones: .leftHanded))
        XCTAssertTrue(ReaderTouch.doubleTapZooms(.center, zones: .edges))
        XCTAssertTrue(ReaderTouch.doubleTapZooms(.left, zones: .off))
        XCTAssertTrue(ReaderTouch.doubleTapZooms(.right, zones: .edges, zoomed: true))
        for region in [TapRegion.left, .center, .right] {
            for zones in TapZones.allCases {
                for zoomed in [false, true] {
                    let turns: Bool
                    if case .turn = ReaderTouch.tap(region, zones: zones, mode: .paged, direction: .rightToLeft, zoomed: zoomed) {
                        turns = true
                    } else {
                        turns = false
                    }
                    XCTAssertEqual(ReaderTouch.doubleTapZooms(region, zones: zones, zoomed: zoomed), !turns)
                }
            }
        }
    }
}
