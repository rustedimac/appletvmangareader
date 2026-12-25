import XCTest
@testable import MangaCore

final class ReaderTouchTests: XCTestCase {
    private let left = TapLocation(x: 0.1, y: 0.5)
    private let right = TapLocation(x: 0.9, y: 0.5)

    func testLocationsAreFractions() {
        XCTAssertEqual(TapLocation(x: 30, y: 300, width: 300, height: 600), TapLocation(x: 0.1, y: 0.5))
        XCTAssertEqual(TapLocation(x: -5, y: 900, width: 300, height: 600), TapLocation(x: 0, y: 1))
        XCTAssertEqual(TapLocation(x: 5, y: 5, width: 0, height: 0), .center)
        let grid = TapZoneGrid(zones: .rightAndLeft, mode: .paged, direction: .leftToRight)
        // Thirds: a third's lower edge belongs to it, 1/3 starts the next.
        XCTAssertEqual(grid.action(at: TapLocation(x: 0.333, y: 0.5)), .previous)
        XCTAssertEqual(grid.action(at: TapLocation(x: 1.0 / 3, y: 0.5)), .menu)
        XCTAssertEqual(grid.action(at: TapLocation(x: 2.0 / 3, y: 0.5)), .next)
        XCTAssertEqual(grid.action(at: TapLocation(x: 1, y: 1)), .next)
        XCTAssertEqual(grid.action(at: TapLocation(x: .nan, y: .nan)), .menu)
    }

    /// Cells as a string, rows top to bottom: P previous, N next, M menu.
    private func cells(_ zones: TapZones, _ mode: ReadingMode = .paged, _ direction: ReadingDirection = .leftToRight,
                       _ invert: TapZoneInvert = .none) -> String {
        let grid = TapZoneGrid(zones: zones, mode: mode, direction: direction, invert: invert)
        // Hit-test the middle of each cell, so this checks `action(at:)` too.
        return (0..<3).map { r in
            String((0..<3).map { c -> Character in
                switch grid.action(at: TapLocation(x: (Double(c) + 0.5) / 3, y: (Double(r) + 0.5) / 3)) {
                case .previous: return "P"
                case .next: return "N"
                case .menu: return "M"
                }
            })
        }.joined(separator: "/")
    }

    func testLayoutsLeftToRight() {
        // Mihon's layouts, Next on the right.
        XCTAssertEqual(cells(.lShape), "PPP/PMN/NNN")
        XCTAssertEqual(cells(.kindle), "MMM/PNN/PNN")
        XCTAssertEqual(cells(.edge), "NMN/NMN/NPN")
        XCTAssertEqual(cells(.rightAndLeft), "PMN/PMN/PMN")
        XCTAssertEqual(cells(.disabled), "MMM/MMM/MMM")
    }

    /// No "Default" layout (John, 2026-12-02): new settings start on
    /// Right and Left, and each inversion is offered only where it changes
    /// something.
    func testNoDefaultLayoutAndInversionsThatMatter() {
        XCTAssertEqual(ReaderSettings().tapZones, .rightAndLeft)
        XCTAssertEqual(ReaderSettings.webtoonDefault.tapZones, .lShape)
        XCTAssertEqual(TapZones.choices.map(\.title), ["Edge", "Kindle", "L-Shape", "Right and Left", "Disabled"])
        // A saved Default still does what it did, and shows as that layout.
        XCTAssertEqual(TapZones.default.resolved(for: .paged), .rightAndLeft)
        XCTAssertEqual(TapZones.default.resolved(for: .webtoon), .lShape)
        XCTAssertEqual(TapZones.kindle.resolved(for: .webtoon), .kindle)
        XCTAssertEqual(cells(.default, .paged), cells(.rightAndLeft, .paged))
        XCTAssertEqual(cells(.default, .webtoon), cells(.lShape, .webtoon))
        // Each "matters" flag agrees with the grid: mirroring a layout
        // that's symmetric that way changes nothing.
        for zones in TapZones.choices {
            let plain = cells(zones, .paged)
            XCTAssertEqual(zones.horizontalInvertMatters,
                           plain != cells(zones, .paged, .leftToRight, .horizontal), "\(zones) horizontal")
            XCTAssertEqual(zones.verticalInvertMatters,
                           plain != cells(zones, .paged, .leftToRight, .vertical), "\(zones) vertical")
        }
        XCTAssertFalse(TapZones.rightAndLeft.allows(.vertical))
        XCTAssertFalse(TapZones.rightAndLeft.allows(.both))
        XCTAssertTrue(TapZones.rightAndLeft.allows(.horizontal))
        XCTAssertFalse(TapZones.edge.allows(.horizontal))
        XCTAssertFalse(TapZones.edge.allows(.both))
        XCTAssertTrue(TapZones.edge.allows(.vertical))
        XCTAssertTrue(TapZones.lShape.allows(.both))
        XCTAssertTrue(TapZones.kindle.allows(.both))
        for zones in TapZones.allCases { XCTAssertTrue(zones.allows(.none)) }
        // A layout change drops the directions that do nothing.
        XCTAssertEqual(TapZones.rightAndLeft.limiting(.both), .horizontal)
        XCTAssertEqual(TapZones.rightAndLeft.limiting(.vertical), TapZoneInvert.none)
        XCTAssertEqual(TapZones.edge.limiting(.both), .vertical)
        XCTAssertEqual(TapZones.lShape.limiting(.both), .both)
    }

    func testRightToLeftMirrorsPagedZones() {
        XCTAssertEqual(cells(.lShape, .paged, .rightToLeft), "PPP/NMP/NNN")
        XCTAssertEqual(cells(.kindle, .paged, .rightToLeft), "MMM/NNP/NNP")
        XCTAssertEqual(cells(.edge, .paged, .rightToLeft), "NMN/NMN/NPN")
        XCTAssertEqual(cells(.rightAndLeft, .paged, .rightToLeft), "NMP/NMP/NMP")
        XCTAssertEqual(cells(.disabled, .paged, .rightToLeft), "MMM/MMM/MMM")
    }

    func testVerticalReaderIgnoresDirection() {
        for zones in TapZones.allCases {
            XCTAssertEqual(cells(zones, .webtoon, .rightToLeft), cells(zones, .webtoon, .leftToRight), "\(zones)")
        }
    }

    func testInvert() {
        XCTAssertEqual(cells(.lShape, .paged, .leftToRight, .horizontal), "PPP/NMP/NNN")
        XCTAssertEqual(cells(.lShape, .paged, .leftToRight, .vertical), "NNN/PMN/PPP")
        XCTAssertEqual(cells(.lShape, .paged, .leftToRight, .both), "NNN/NMP/PPP")
        XCTAssertEqual(cells(.kindle, .paged, .leftToRight, .vertical), "PNN/PNN/MMM")
        // Horizontal on a right-to-left book undoes the mirror.
        XCTAssertEqual(cells(.lShape, .paged, .rightToLeft, .horizontal), cells(.lShape))
        XCTAssertEqual(cells(.kindle, .webtoon, .rightToLeft, .both), "NNP/NNP/MMM")
        for zones in TapZones.allCases {
            XCTAssertEqual(cells(zones, .paged, .leftToRight, .none), cells(zones))
        }
    }

    func testTapsTurnByReadingOrder() {
        // Left to right: Next turns right.
        XCTAssertEqual(ReaderTouch.tap(right, zones: .rightAndLeft, mode: .paged, direction: .leftToRight), .turn(.right))
        XCTAssertEqual(ReaderTouch.tap(left, zones: .rightAndLeft, mode: .paged, direction: .leftToRight), .turn(.left))
        // Right to left: the left side goes forward, which is a left turn.
        XCTAssertEqual(ReaderTouch.tap(left, zones: .rightAndLeft, mode: .paged, direction: .rightToLeft), .turn(.left))
        XCTAssertEqual(ReaderTouch.tap(right, zones: .rightAndLeft, mode: .paged, direction: .rightToLeft), .turn(.right))
        // L-shape: the bottom band goes forward in both directions.
        let bottom = TapLocation(x: 0.5, y: 0.9), top = TapLocation(x: 0.5, y: 0.1)
        XCTAssertEqual(ReaderTouch.tap(bottom, zones: .lShape, mode: .paged, direction: .leftToRight), .turn(.right))
        XCTAssertEqual(ReaderTouch.tap(bottom, zones: .lShape, mode: .paged, direction: .rightToLeft), .turn(.left))
        XCTAssertEqual(ReaderTouch.tap(top, zones: .lShape, mode: .paged, direction: .rightToLeft), .turn(.right))
        // Inverted vertically, the bottom band goes back.
        XCTAssertEqual(ReaderTouch.tap(bottom, zones: .lShape, invert: .vertical, mode: .paged, direction: .leftToRight),
                       .turn(.left))
    }

    func testMenuZonesAndZoomOnlyToggle() {
        for zones in TapZones.allCases where zones != .edge && zones != .kindle {
            for mode in ReadingMode.allCases {
                XCTAssertEqual(ReaderTouch.tap(.center, zones: zones, mode: mode, direction: .rightToLeft), .toggleChrome,
                               "\(zones) \(mode)")
            }
        }
        XCTAssertEqual(ReaderTouch.tap(TapLocation(x: 0.5, y: 0.1), zones: .kindle, mode: .paged, direction: .leftToRight),
                       .toggleChrome)
        XCTAssertEqual(ReaderTouch.tap(left, zones: .disabled, mode: .paged, direction: .leftToRight), .toggleChrome)
        XCTAssertEqual(ReaderTouch.tap(right, zones: .rightAndLeft, mode: .paged, direction: .leftToRight, zoomed: true),
                       .toggleChrome)
    }

    func testVerticalReaderScrolls() {
        let bottom = TapLocation(x: 0.5, y: 0.9), top = TapLocation(x: 0.5, y: 0.1)
        XCTAssertEqual(ReaderTouch.tap(bottom, zones: .lShape, mode: .webtoon, direction: .rightToLeft), .scroll(forward: true))
        XCTAssertEqual(ReaderTouch.tap(top, zones: .lShape, mode: .webtoon, direction: .rightToLeft), .scroll(forward: false))
        XCTAssertEqual(ReaderTouch.tap(right, zones: .lShape, mode: .webtoon, direction: .rightToLeft), .scroll(forward: true))
        XCTAssertEqual(ReaderTouch.tap(left, zones: .rightAndLeft, mode: .webtoon, direction: .leftToRight), .scroll(forward: false))
        XCTAssertEqual(ReaderTouch.tap(left, zones: .edge, mode: .webtoon, direction: .leftToRight), .scroll(forward: true))
    }

    func testOverlayAreas() {
        func areas(_ zones: TapZones, _ direction: ReadingDirection = .leftToRight) -> [String] {
            TapZoneGrid(zones: zones, mode: .paged, direction: direction).areas.map { a in
                "\(a.action.title) \(Int(a.x * 3)),\(Int(a.y * 3)) \(Int((a.width * 3).rounded()))x\(Int((a.height * 3).rounded()))"
            }
        }
        // As in Mihon's overlay: two Previous and two Next areas.
        XCTAssertEqual(areas(.lShape), ["Previous 0,0 3x1", "Previous 0,1 1x1", "Menu 1,1 1x1", "Next 2,1 1x1", "Next 0,2 3x1"])
        XCTAssertEqual(areas(.kindle), ["Menu 0,0 3x1", "Previous 0,1 1x2", "Next 1,1 2x2"])
        XCTAssertEqual(areas(.edge), ["Next 0,0 1x3", "Menu 1,0 1x2", "Next 2,0 1x3", "Previous 1,2 1x1"])
        XCTAssertEqual(areas(.rightAndLeft, .rightToLeft), ["Next 0,0 1x3", "Menu 1,0 1x3", "Previous 2,0 1x3"])
        XCTAssertEqual(areas(.disabled), ["Menu 0,0 3x3"])
        // Areas cover the screen once, and say what a tap there does.
        for zones in TapZones.allCases {
            for direction in ReadingDirection.allCases {
                for invert in TapZoneInvert.allCases {
                    let grid = TapZoneGrid(zones: zones, mode: .paged, direction: direction, invert: invert)
                    let total = grid.areas.reduce(0) { $0 + $1.width * $1.height }
                    XCTAssertEqual(total, 1, accuracy: 1e-9)
                    for area in grid.areas {
                        let mid = TapLocation(x: area.x + area.width / 2, y: area.y + area.height / 2)
                        XCTAssertEqual(grid.action(at: mid), area.action)
                    }
                }
            }
        }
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

    func testPinchLetGoJustPastFitSettlesAtFit() {
        XCTAssertEqual(ReaderTouch.settledPinchZoom(1.2), 1)
        XCTAssertEqual(ReaderTouch.settledPinchZoom(0.6), 1)
        XCTAssertEqual(ReaderTouch.settledPinchZoom(1.25), 1.25)
        XCTAssertEqual(ReaderTouch.settledPinchZoom(2.5), 2.5)
        XCTAssertEqual(ReaderTouch.settledPinchZoom(9), 4)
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

    func testMacWindowShowsTwoPagesOnceTheyFit() {
        XCTAssertTrue(ReaderTouch.isOnePageWindow(width: 596, height: 848, strip: false))
        XCTAssertTrue(ReaderTouch.isOnePageWindow(width: 1100, height: 848, strip: false))
        XCTAssertFalse(ReaderTouch.isOnePageWindow(width: 1192, height: 848, strip: false))
        XCTAssertTrue(ReaderTouch.isOnePageWindow(width: 380, height: 300, strip: true))
        XCTAssertFalse(ReaderTouch.isOnePageWindow(width: 720, height: 900, strip: true))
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

    func testOnlyTheDuoStartsOnAutomatic() {
        XCTAssertEqual(PageLayout.touchDefault(model: "iPhone19,4"), .automatic)
        XCTAssertEqual(PageLayout.touchDefault(model: "iPhone18,1"), .single)
        XCTAssertEqual(PageLayout.touchDefault(model: "iPad16,6"), .single)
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
        // A folding iPhone open wide: the default is as wide as the closed phone.
        XCTAssertEqual(ReaderTouch.effectiveWebtoonWidth(0.6, portrait: false, foldsWide: true), 0.5)
        XCTAssertEqual(ReaderTouch.effectiveWebtoonWidth(0.7, portrait: false, foldsWide: true), 0.7)
        XCTAssertEqual(ReaderTouch.effectiveWebtoonWidth(0.6, portrait: true, foldsWide: true), 1.0)
    }

    func testTapZonesDecodeTolerantly() throws {
        func decode(_ json: String) throws -> ReaderSettings {
            try JSONDecoder().decode(ReaderSettings.self, from: Data(json.utf8))
        }
        let old = try decode(#"{"mode":"paged"}"#)
        XCTAssertEqual(old.tapZones, .rightAndLeft)
        XCTAssertEqual(old.tapZoneInvert, .none)
        XCTAssertEqual(try decode(#"{"tapZones":"diagonal"}"#).tapZones, .rightAndLeft)
        // A saved "default" (no longer offered, 2026-12-02) loads as is.
        XCTAssertEqual(try decode(#"{"tapZones":"default"}"#).tapZones, .default)
        // Values from before the Mihon-style layouts.
        XCTAssertEqual(try decode(#"{"tapZones":"edges"}"#).tapZones, .default)
        XCTAssertEqual(try decode(#"{"tapZones":"leftHanded"}"#).tapZones, .edge)
        XCTAssertEqual(try decode(#"{"tapZones":"off"}"#).tapZones, .disabled)
        XCTAssertEqual(try decode(#"{"tapZones":"lShape","tapZoneInvert":"both"}"#).tapZoneInvert, .both)
        XCTAssertEqual(try decode(#"{"tapZoneInvert":"diagonal","layout":"single"}"#).layout, .single)
        // Round trip.
        let settings = ReaderSettings(tapZones: .kindle, tapZoneInvert: .vertical)
        XCTAssertEqual(try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(settings)), settings)
    }

    func testOrientationLockDecodesTolerantly() throws {
        let old = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"tapZones":"off"}"#.utf8))
        XCTAssertEqual(old.orientationLock, .auto)
        let unknown = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"orientationLock":"sideways"}"#.utf8))
        XCTAssertEqual(unknown.orientationLock, .auto)
    }

    func testMenuShowsTapZonesOnlyOnTouch() {
        XCTAssertFalse(ReaderMenuOptions.items(for: .default).contains(.tapZones))
        XCTAssertTrue(ReaderMenuOptions.items(for: .default, touch: true).contains(.orientationLock))
        XCTAssertTrue(ReaderMenuOptions.items(for: .default, touch: true).contains(.lookUp))
        XCTAssertFalse(ReaderMenuOptions.items(for: .default).contains(.lookUp))
        // Slide for Brightness: paged reader on touch screens only, with the taps.
        XCTAssertEqual(ReaderMenuOptions.touchSections(for: .default).first { $0.section == .touch }?.items.prefix(2),
                       [.tapZones, .brightnessSlide])
        XCTAssertFalse(ReaderMenuOptions.items(for: .default).contains(.brightnessSlide))
        XCTAssertFalse(ReaderMenuOptions.items(for: .webtoonDefault, touch: true).contains(.brightnessSlide))
        XCTAssertFalse(ReaderMenuOptions.items(for: .default).contains(.orientationLock))
    }

    /// One Tap Zones row for layout and Invert (John, 2026-12-21): its
    /// value names both, and a series with its own Invert differs.
    func testTapZonesRowSummarisesLayoutAndInvert() {
        XCTAssertEqual(ReaderSettings(tapZones: .lShape).tapZonesSummary, "L-Shape")
        XCTAssertEqual(ReaderSettings(tapZones: .lShape, tapZoneInvert: .both).tapZonesSummary, "L-Shape, Inverted")
        // An Invert that changes nothing isn't mentioned; Default shows what it stands for.
        XCTAssertEqual(ReaderSettings(tapZones: .rightAndLeft, tapZoneInvert: .vertical).tapZonesSummary, "Right and Left")
        XCTAssertEqual(ReaderSettings.webtoonDefault.with(\.tapZones, .default).tapZonesSummary, "L-Shape")
        XCTAssertTrue(ReaderMenuItem.tapZones.differs(ReaderSettings(tapZoneInvert: .horizontal), from: ReaderSettings()))
        XCTAssertFalse(ReaderMenuItem.tapZones.differs(ReaderSettings(), from: ReaderSettings()))
    }

    func testPagedDragIsDecidedByItsFirstMovement() {
        func drag(_ dx: Double, _ dy: Double, pan: Bool = false, at x: Double = 20, on: Bool = true) -> ReaderTouch.PagedDrag {
            ReaderTouch.pagedDrag(dx: dx, dy: dy, canPan: pan, startX: x, width: 400, brightness: on)
        }
        // A spread bigger than the screen is panned, whichever way.
        XCTAssertEqual(drag(0, -14, pan: true), .pan)
        XCTAssertEqual(drag(14, 0, pan: true), .pan)
        // At fit on a side edge: up or down is brightness, sideways turns.
        XCTAssertEqual(drag(3, -14), .brightness)
        XCTAssertEqual(drag(-3, 14, at: 380), .brightness)
        XCTAssertEqual(drag(-14, 3), .turn)
        XCTAssertEqual(drag(14, -6), .turn)
        // A dead diagonal stays a page turn.
        XCTAssertEqual(drag(10, 10), .turn)
        XCTAssertEqual(drag(-10, -10), .turn)
        // The middle half is never brightness: a swipe down there closes
        // the reader (John, 2026-12-01).
        XCTAssertEqual(drag(0, 14, at: 200), .turn)
        XCTAssertEqual(drag(0, -14, at: 101), .turn)
        XCTAssertEqual(drag(0, -14, at: 299), .turn)
        // The strips are a quarter of the width on each side, edges included.
        XCTAssertEqual(drag(0, -14, at: 100), .brightness)
        XCTAssertEqual(drag(0, -14, at: 300), .brightness)
        XCTAssertEqual(drag(0, -14, at: 0), .brightness)
        XCTAssertEqual(drag(0, -14, at: 400), .brightness)
        // No width yet (first layout) or a bad position: never brightness.
        XCTAssertEqual(ReaderTouch.pagedDrag(dx: 0, dy: -14, canPan: false, startX: 10, width: 0), .turn)
        XCTAssertEqual(ReaderTouch.pagedDrag(dx: 0, dy: -14, canPan: false, startX: .nan, width: 400), .turn)
    }

    /// Slide for Brightness off: an up-and-down drag is never brightness.
    func testBrightnessSlideSettingOff() throws {
        XCTAssertEqual(ReaderTouch.pagedDrag(dx: 3, dy: -14, canPan: false, startX: 20, width: 400, brightness: false), .turn)
        XCTAssertEqual(ReaderTouch.pagedDrag(dx: -14, dy: 3, canPan: false, startX: 20, width: 400, brightness: false), .turn)
        XCTAssertEqual(ReaderTouch.pagedDrag(dx: 0, dy: 14, canPan: true, startX: 20, width: 400, brightness: false), .pan)
        // Off by default (John, 2026-12-06), also when the value is missing
        // or unreadable; a saved on stays on.
        XCTAssertFalse(ReaderSettings.default.brightnessSlide)
        XCTAssertFalse(ReaderSettings.webtoonDefault.brightnessSlide)
        XCTAssertFalse(try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"layout":"single"}"#.utf8)).brightnessSlide)
        XCTAssertFalse(try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"brightnessSlide":"maybe"}"#.utf8)).brightnessSlide)
        XCTAssertTrue(try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"brightnessSlide":true}"#.utf8)).brightnessSlide)
        let on = ReaderSettings(brightnessSlide: true)
        XCTAssertTrue(try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(on)).brightnessSlide)
        let off = ReaderSettings(brightnessSlide: false)
        XCTAssertFalse(try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(off)).brightnessSlide)
    }

    func testBrightnessSlide() {
        let full = 800 * ReaderTouch.brightnessTravel
        // Up is brighter, down is dimmer.
        XCTAssertEqual(ReaderTouch.brightness(start: 0.5, dy: -full / 4, height: 800), 0.75, accuracy: 0.0001)
        XCTAssertEqual(ReaderTouch.brightness(start: 0.5, dy: full / 4, height: 800), 0.25, accuracy: 0.0001)
        XCTAssertEqual(ReaderTouch.brightness(start: 0.5, dy: 0, height: 800), 0.5)
        // One stroke of `brightnessTravel` of the height covers the range.
        XCTAssertEqual(ReaderTouch.brightness(start: 0, dy: -full, height: 800), 1, accuracy: 0.0001)
        XCTAssertEqual(ReaderTouch.brightness(start: 1, dy: full, height: 800), 0, accuracy: 0.0001)
        // Stops at the ends.
        XCTAssertEqual(ReaderTouch.brightness(start: 0.9, dy: -2000, height: 800), 1)
        XCTAssertEqual(ReaderTouch.brightness(start: 0.1, dy: 2000, height: 800), 0)
        // Bad input leaves the level alone.
        XCTAssertEqual(ReaderTouch.brightness(start: 0.4, dy: -100, height: 0), 0.4)
        XCTAssertEqual(ReaderTouch.brightness(start: 0.4, dy: .nan, height: 800), 0.4)
        XCTAssertEqual(ReaderTouch.brightness(start: .nan, dy: 0, height: 800), 0.5)
        XCTAssertEqual(ReaderTouch.brightness(start: 3, dy: 0, height: 800), 1)
    }

    func testBrightnessLabel() {
        XCTAssertEqual(ReaderTouch.brightnessLabel(0), "0%")
        XCTAssertEqual(ReaderTouch.brightnessLabel(0.456), "46%")
        XCTAssertEqual(ReaderTouch.brightnessLabel(1), "100%")
        XCTAssertEqual(ReaderTouch.brightnessLabel(7), "100%")
        XCTAssertEqual(ReaderTouch.brightnessLabel(.nan), "0%")
    }

    func testDoubleTapOnlyWhereATapDoesNotTurn() {
        // Taps that turn act at once; no double-tap to wait for.
        XCTAssertFalse(ReaderTouch.doubleTapZooms(left, zones: .rightAndLeft))
        XCTAssertTrue(ReaderTouch.doubleTapZooms(.center, zones: .lShape))
        XCTAssertTrue(ReaderTouch.doubleTapZooms(left, zones: .disabled))
        XCTAssertTrue(ReaderTouch.doubleTapZooms(right, zones: .rightAndLeft, zoomed: true))
        let points = (0..<3).flatMap { r in (0..<3).map { c in TapLocation(x: (Double(c) + 0.5) / 3, y: (Double(r) + 0.5) / 3) } }
        for location in points {
            for zones in TapZones.allCases {
                for invert in TapZoneInvert.allCases {
                    for direction in ReadingDirection.allCases {
                        for zoomed in [false, true] {
                            let turns: Bool
                            if case .turn = ReaderTouch.tap(location, zones: zones, invert: invert, mode: .paged,
                                                            direction: direction, zoomed: zoomed) {
                                turns = true
                            } else {
                                turns = false
                            }
                            XCTAssertEqual(ReaderTouch.doubleTapZooms(location, zones: zones, invert: invert,
                                                                      direction: direction, zoomed: zoomed), !turns)
                        }
                    }
                }
            }
        }
    }

    // MARK: Double Tap to Zoom (Off / Center Only / Everywhere)

    func testDoubleTapZoomDefaultsToCenterAndDecodesTolerantly() throws {
        XCTAssertEqual(ReaderSettings.default.doubleTapZoom, .center)
        func decode(_ json: String) throws -> ReaderSettings {
            try JSONDecoder().decode(ReaderSettings.self, from: Data(json.utf8))
        }
        // Saved before the setting: what the reader did then.
        XCTAssertEqual(try decode(#"{"mode":"paged"}"#).doubleTapZoom, .center)
        XCTAssertEqual(try decode(#"{"doubleTapZoom":"off"}"#).doubleTapZoom, .off)
        XCTAssertEqual(try decode(#"{"doubleTapZoom":"everywhere"}"#).doubleTapZoom, .everywhere)
        let unknown = try decode(#"{"doubleTapZoom":"corners","layout":"single"}"#)
        XCTAssertEqual(unknown.doubleTapZoom, .center)
        XCTAssertEqual(unknown.layout, .single)
        let saved = ReaderSettings(doubleTapZoom: .off)
        XCTAssertEqual(try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(saved)), saved)
        XCTAssertEqual(DoubleTapZoom.allCases.map(\.title), ["Off", "Center Only", "Everywhere"])
    }

    func testDoubleTapOffNeverZoomsAndEverywhereAlwaysDoes() {
        let points = (0..<3).flatMap { r in (0..<3).map { c in TapLocation(x: (Double(c) + 0.5) / 3, y: (Double(r) + 0.5) / 3) } }
        for location in points {
            for zones in TapZones.allCases {
                for zoomed in [false, true] {
                    XCTAssertFalse(ReaderTouch.doubleTapZooms(location, zones: zones, zoomed: zoomed, setting: .off))
                    XCTAssertTrue(ReaderTouch.doubleTapZooms(location, zones: zones, zoomed: zoomed, setting: .everywhere))
                }
            }
        }
    }

    /// The cells the reader puts its double-tap gesture on are the cells
    /// the rule names, in every combination.
    func testDoubleTapCellsMatchTheRule() {
        for setting in DoubleTapZoom.allCases {
            for zones in TapZones.allCases {
                for invert in TapZoneInvert.allCases {
                    for direction in ReadingDirection.allCases {
                        for zoomed in [false, true] {
                            let settings = ReaderSettings(direction: direction, tapZones: zones, tapZoneInvert: invert,
                                                          doubleTapZoom: setting)
                            let cells = ReaderTouch.doubleTapCells(for: settings, zoomed: zoomed)
                            for r in 0..<3 {
                                for c in 0..<3 {
                                    let location = TapLocation(x: (Double(c) + 0.5) / 3, y: (Double(r) + 0.5) / 3)
                                    let expected = ReaderTouch.doubleTapZooms(location, zones: zones, invert: invert,
                                                                              direction: direction, zoomed: zoomed,
                                                                              setting: setting)
                                    XCTAssertEqual(cells[r][c], expected)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Center Only with the default zones: the side columns have no
    /// double-tap gesture, so a side tap turns at once.
    func testCenterOnlyLeavesTheTurningSidesFree() {
        let cells = ReaderTouch.doubleTapCells(for: .default)
        XCTAssertEqual(cells, Array(repeating: [false, true, false], count: 3))
        let lShape = ReaderTouch.doubleTapCells(for: ReaderSettings(direction: .leftToRight, tapZones: .lShape))
        XCTAssertEqual(lShape, [[false, false, false], [false, true, false], [false, false, false]])
        XCTAssertEqual(ReaderTouch.doubleTapCells(for: ReaderSettings(doubleTapZoom: .off)).flatMap { $0 },
                       Array(repeating: false, count: 9))
    }

    // MARK: Grouped rows on touch screens

    func testTouchSectionsGroupRelatedRows() {
        let paged = ReaderMenuOptions.touchSections(for: ReaderSettings(layout: .automatic))
        XCTAssertEqual(paged.map(\.section), [.reading, .pages, .display, .touch])
        XCTAssertEqual(paged.map(\.items), [
            [.mode, .direction],
            [.layout, .firstPageAlone, .splitWidePages],
            [.fit, .cropBorders, .background, .dimInDarkMode, .directionCue, .progressStrip, .orientationLock],
            [.tapZones, .brightnessSlide, .lookUp, .lookUpPageLanguage, .doubleTapZoom, .zoom],
        ])
        let webtoon = ReaderMenuOptions.touchSections(for: .webtoonDefault)
        XCTAssertEqual(webtoon.map(\.section), [.reading, .display, .touch, .verticalScroll])
        XCTAssertEqual(webtoon.map(\.items), [
            [.mode],
            [.background, .dimInDarkMode, .directionCue, .progressStrip, .orientationLock],
            [.tapZones, .lookUp, .lookUpPageLanguage],
            [.webtoonWidth, .autoScroll],
        ])
        // The same titles, in the same order, as Default Reader Settings.
        XCTAssertEqual(ReaderMenuSection.allCases.map(\.title),
                       ["Reading", "Pages", "Display", "Taps and Zoom", "Vertical Scroll"])
    }

    func testTouchRowsAppearOnceAndFlattenToItems() {
        for mode in ReadingMode.allCases {
            for layout in PageLayout.allCases {
                for zones in [TapZones.rightAndLeft, .disabled] {
                    for doubleTap in DoubleTapZoom.allCases {
                        let s = ReaderSettings(mode: mode, layout: layout, tapZones: zones, doubleTapZoom: doubleTap)
                        let items = ReaderMenuOptions.items(for: s, touch: true)
                        XCTAssertEqual(items, ReaderMenuOptions.touchSections(for: s).flatMap(\.items))
                        XCTAssertEqual(Set(items).count, items.count)
                        XCTAssertFalse(items.contains(.keepZoom))
                    }
                }
            }
        }
    }

    /// Zoom Level is how far a double tap zooms: hidden with it off.
    func testZoomLevelFollowsDoubleTapToZoom() {
        let on = ReaderMenuOptions.items(for: .default, touch: true)
        XCTAssertEqual(on.firstIndex(of: .doubleTapZoom).map { on[$0 + 1] }, .zoom)
        let off = ReaderMenuOptions.items(for: ReaderSettings(doubleTapZoom: .off), touch: true)
        XCTAssertTrue(off.contains(.doubleTapZoom))
        XCTAssertFalse(off.contains(.zoom))
        XCTAssertFalse(ReaderMenuOptions.items(for: .webtoonDefault, touch: true).contains(.doubleTapZoom))
        XCTAssertEqual(ReaderMenuItem.zoom.touchTitle, "Zoom Level")
        XCTAssertEqual(ReaderMenuItem.doubleTapZoom.touchTitle, "Double Tap to Zoom")
    }

    /// Apple TV's rows are as they were: no touch rows, same order (no
    /// chapter progress bar there, John 2026-12-16).
    func testAppleTVRowsUnchanged() {
        XCTAssertEqual(ReaderMenuOptions.items(for: ReaderSettings(layout: .double)),
                       [.mode, .layout, .direction, .firstPageAlone, .fit, .cropBorders, .zoom, .keepZoom,
                        .naturalScrolling, .background, .dimInDarkMode, .directionCue, .pageTimerBorder])
        XCTAssertFalse(ReaderMenuOptions.items(for: .default).contains(.doubleTapZoom))
        XCTAssertEqual(ReaderMenuItem.zoom.title, "Click to Zoom")
    }

    func testSwipeDownClosesOnlyWhenMostlyVerticalAndFarOrFast() {
        // Far enough down, straight.
        XCTAssertTrue(ReaderTouch.swipeDownCloses(dx: 0, dy: 200, velocity: 100, height: 800))
        // Short but quick.
        XCTAssertTrue(ReaderTouch.swipeDownCloses(dx: 10, dy: 60, velocity: 1200, height: 800))
        // Too short and slow.
        XCTAssertFalse(ReaderTouch.swipeDownCloses(dx: 0, dy: 60, velocity: 200, height: 800))
        // Up never closes.
        XCTAssertFalse(ReaderTouch.swipeDownCloses(dx: 0, dy: -300, velocity: -1500, height: 800))
        // A slanted page-turn swipe never closes.
        XCTAssertFalse(ReaderTouch.swipeDownCloses(dx: 180, dy: 200, velocity: 1500, height: 800))
        XCTAssertNil(ReaderTouch.swipeTurn(dx: 20, dy: 200, velocity: 100, width: 400))
        XCTAssertTrue(ReaderTouch.isCloseDrag(dx: 10, dy: 30))
        XCTAssertFalse(ReaderTouch.isCloseDrag(dx: -2, dy: 6), "Too early to tell: it may still go sideways")
        XCTAssertFalse(ReaderTouch.isCloseDrag(dx: 30, dy: 30))
    }

    func testSwipeRightClosesTheVerticalReaderOnlyWhenMostlyHorizontal() {
        XCTAssertTrue(ReaderTouch.swipeRightCloses(dx: 150, dy: 10, velocity: 100, width: 400))
        XCTAssertTrue(ReaderTouch.swipeRightCloses(dx: 60, dy: 5, velocity: 1200, width: 400))
        XCTAssertFalse(ReaderTouch.swipeRightCloses(dx: 60, dy: 5, velocity: 200, width: 400))
        XCTAssertFalse(ReaderTouch.swipeRightCloses(dx: -200, dy: 0, velocity: -1500, width: 400))
        // A slanted scroll never closes.
        XCTAssertFalse(ReaderTouch.swipeRightCloses(dx: 150, dy: 140, velocity: 1500, width: 400))
    }

    func testWhatATrackpadScrollDoesToAPage() {
        XCTAssertEqual(ReaderTouch.pageScroll(dx: 2, dy: 9, pans: false, turnsPages: true), .turn)
        XCTAssertEqual(ReaderTouch.pageScroll(dx: -9, dy: 2, pans: false, turnsPages: true), .drag)
        XCTAssertEqual(ReaderTouch.pageScroll(dx: 9, dy: 2, pans: false, turnsPages: false), .nothing)
        XCTAssertEqual(ReaderTouch.pageScroll(dx: 0, dy: 9, pans: true, turnsPages: false), .drag)
        XCTAssertTrue(ReaderTouch.scrollGoesForward(dy: -1))
        XCTAssertFalse(ReaderTouch.scrollGoesForward(dy: 1))
    }

    func testSteppedZoomEndsOnFitAndTheMaximum() {
        XCTAssertEqual(ReaderTouch.steppedZoom(from: 1, closer: true), 1.25, accuracy: 0.0001)
        XCTAssertEqual(ReaderTouch.steppedZoom(from: 3.9, closer: true), ReaderTouch.maxZoom)
        XCTAssertEqual(ReaderTouch.steppedZoom(from: 1.25, closer: false), 1)
        XCTAssertEqual(ReaderTouch.steppedZoom(from: 1, closer: false), 1)
    }
}
