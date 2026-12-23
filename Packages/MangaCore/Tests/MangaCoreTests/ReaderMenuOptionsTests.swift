import XCTest
@testable import MangaCore

final class ReaderMenuOptionsTests: XCTestCase {
    /// The first screen is the everyday rows; the rest sit in closed groups.
    func testPlanKeepsEverydayRowsFirst() {
        let tv = ReaderMenuOptions.plan(for: ReaderSettings(mode: .paged, layout: .double))
        XCTAssertEqual(tv.everyday, [.mode, .layout, .direction, .firstPageAlone, .fit])
        XCTAssertEqual(tv.groups.map(\.group), [.display, .touch])
        XCTAssertEqual(tv.groups[0].items, [.cropBorders, .background, .dimInDarkMode, .directionCue, .pageTimerBorder])
        XCTAssertEqual(tv.groups[1].items, [.zoom, .keepZoom, .naturalScrolling])

        let single = ReaderMenuOptions.plan(for: ReaderSettings(mode: .paged, layout: .single))
        XCTAssertEqual(single.everyday, [.mode, .layout, .direction, .fit])
        XCTAssertEqual(single.groups[0].items, [.cropBorders, .splitWidePages, .fourKoma, .komaView, .background, .dimInDarkMode, .directionCue,
                                                 .pageTimerBorder])

        let touch = ReaderMenuOptions.plan(for: ReaderSettings(mode: .paged, layout: .single), touch: true)
        XCTAssertEqual(touch.everyday, [.mode, .layout, .direction, .fit])
        XCTAssertEqual(touch.groups[0].items, [.splitWidePages, .fourKoma, .komaView, .cropBorders, .background, .dimInDarkMode, .directionCue,
                                                .progressStrip, .orientationLock])
        XCTAssertEqual(touch.groups[1].items.first, .tapZones)

        // The vertical reader on Apple TV has no zoom rows: no empty group.
        let webtoon = ReaderMenuOptions.plan(for: .webtoonDefault)
        XCTAssertEqual(webtoon.everyday, [.mode, .webtoonWidth, .autoScroll])
        XCTAssertEqual(webtoon.groups.map(\.group), [.display])
    }

    /// The plan only arranges rows: it never adds or drops one.
    func testPlanHoldsEveryRowOnce() {
        for mode in ReadingMode.allCases {
            for layout in PageLayout.allCases {
                for touch in [false, true] {
                    let s = ReaderSettings(mode: mode, layout: layout)
                    let plan = ReaderMenuOptions.plan(for: s, touch: touch)
                    let rows = plan.everyday + plan.groups.flatMap(\.items)
                    XCTAssertEqual(rows.count, Set(rows).count, "\(mode) \(layout) touch \(touch): a row twice")
                    XCTAssertEqual(Set(rows), Set(ReaderMenuOptions.items(for: s, touch: touch)),
                                   "\(mode) \(layout) touch \(touch)")
                }
            }
        }
    }

    func testGroupTitles() {
        XCTAssertEqual(ReaderMenuGroup.touch.title(touch: true), "Taps and Zoom")
        XCTAssertEqual(ReaderMenuGroup.touch.title(touch: false), "Zoom")
        XCTAssertEqual(ReaderMenuGroup.display.title(touch: true), "Page Display")
    }

    func testPagedDoubleShowsPairingRows() {
        let s = ReaderSettings(mode: .paged, layout: .double)
        XCTAssertEqual(ReaderMenuOptions.items(for: s),
                       [.mode, .layout, .direction, .firstPageAlone,
                        .fit, .cropBorders, .zoom, .keepZoom, .naturalScrolling, .background, .dimInDarkMode, .directionCue,
                        .pageTimerBorder])
    }

    func testPagedSingleHidesPairingRows() {
        let s = ReaderSettings(mode: .paged, layout: .single)
        XCTAssertEqual(ReaderMenuOptions.items(for: s),
                       [.mode, .layout, .direction, .fit, .cropBorders, .zoom, .keepZoom, .naturalScrolling,
                        .splitWidePages, .fourKoma, .komaView,
                        .background, .dimInDarkMode, .directionCue, .pageTimerBorder])
    }

    func testWebtoonShowsWidthAndHidesPagedRows() {
        let s = ReaderSettings(mode: .webtoon, layout: .double)
        XCTAssertEqual(ReaderMenuOptions.items(for: s), [.mode, .webtoonWidth, .autoScroll, .background, .dimInDarkMode, .directionCue])
    }

    /// The page timer's border: Apple TV's page reader only (the vertical
    /// reader has no page timer; touch screens don't show it), a
    /// difference from the default marks the series.
    func testPageTimerBorderRow() {
        XCTAssertTrue(ReaderMenuOptions.items(for: .default).contains(.pageTimerBorder))
        XCTAssertFalse(ReaderMenuOptions.items(for: .webtoonDefault).contains(.pageTimerBorder))
        XCTAssertFalse(ReaderMenuOptions.items(for: .default, touch: true).contains(.pageTimerBorder))
        XCTAssertEqual(ReaderSettings.default.pageTimerBorder, .orange)
        XCTAssertTrue(ReaderMenuItem.pageTimerBorder.differs(ReaderSettings(pageTimerBorder: .blue), from: .default))
        XCTAssertFalse(ReaderMenuItem.pageTimerBorder.differs(.default, from: .default))
    }

    func testPageTimerBorderFadesInOverTheLastFiveSeconds() {
        XCTAssertEqual(PageTimerBorder.opacity(remaining: 8), 0)
        XCTAssertEqual(PageTimerBorder.opacity(remaining: 5), 0)
        XCTAssertEqual(PageTimerBorder.opacity(remaining: 2.5), 0.45, accuracy: 1e-9)
        XCTAssertEqual(PageTimerBorder.opacity(remaining: 0), 0.9, accuracy: 1e-9)
        XCTAssertEqual(PageTimerBorder.opacity(remaining: -1), 0.9, accuracy: 1e-9)
        XCTAssertEqual(PageTimerBorder.opacity(remaining: .infinity), 0) // paused
    }

    /// Keep Zoom follows Click to Zoom on Apple TV. Touch screens don't
    /// offer it yet: a zoomed page doesn't turn there.
    func testKeepZoomIsAnAppleTVPagedRow() {
        let paged = ReaderMenuOptions.items(for: .default)
        let zoom = paged.firstIndex(of: .zoom)
        XCTAssertNotNil(zoom)
        XCTAssertEqual(zoom.map { paged[$0 + 1] }, .keepZoom)
        XCTAssertFalse(ReaderMenuOptions.items(for: .default, touch: true).contains(.keepZoom))
        XCTAssertFalse(ReaderMenuOptions.items(for: .webtoonDefault).contains(.keepZoom))
        XCTAssertEqual(ReaderMenuItem.keepZoom.title, "Keep Zoom")
    }

    /// On by default since 2026-11-30 (John): settings saved before the
    /// field existed load with it on; a saved choice is kept.
    func testKeepZoomIsOnByDefaultAndSurvivesOlderSaves() throws {
        XCTAssertTrue(ReaderSettings.default.keepZoom)
        let old = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"mode":"paged"}"#.utf8))
        XCTAssertTrue(old.keepZoom)
        let garbage = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"keepZoom":"yes please"}"#.utf8))
        XCTAssertTrue(garbage.keepZoom)
        let off = ReaderSettings.default.with(\.keepZoom, false)
        let decoded = try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(off))
        XCTAssertFalse(decoded.keepZoom)
        XCTAssertEqual(decoded, off)
        let savedOff = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"keepZoom":false}"#.utf8))
        XCTAssertFalse(savedOff.keepZoom)
    }

    /// Natural Scrolling follows Keep Zoom on Apple TV, and isn't offered
    /// on touch screens (the finger is on the page) or in the vertical reader.
    func testNaturalScrollingIsAnAppleTVPagedRow() {
        let paged = ReaderMenuOptions.items(for: .default)
        let keep = paged.firstIndex(of: .keepZoom)
        XCTAssertNotNil(keep)
        XCTAssertEqual(keep.map { paged[$0 + 1] }, .naturalScrolling)
        XCTAssertFalse(ReaderMenuOptions.items(for: .default, touch: true).contains(.naturalScrolling))
        XCTAssertFalse(ReaderMenuOptions.items(for: .webtoonDefault).contains(.naturalScrolling))
        XCTAssertEqual(ReaderMenuItem.naturalScrolling.title, "Natural Scrolling")
    }

    func testNaturalScrollingIsOffByDefaultAndSurvivesOlderSaves() throws {
        XCTAssertFalse(ReaderSettings.default.naturalScrolling)
        let old = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"mode":"paged","keepZoom":true}"#.utf8))
        XCTAssertFalse(old.naturalScrolling)
        let garbage = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"naturalScrolling":"sure"}"#.utf8))
        XCTAssertFalse(garbage.naturalScrolling)
        let on = ReaderSettings.default.with(\.naturalScrolling, true)
        let decoded = try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(on))
        XCTAssertTrue(decoded.naturalScrolling)
        XCTAssertEqual(decoded, on)
    }

    /// Look Up is in Taps and Zoom (it changes what a tap does), in both
    /// readers, and never on Apple TV.
    func testLookUpIsATouchRow() {
        for settings in [ReaderSettings.default, .webtoonDefault] {
            let touch = ReaderMenuOptions.touchSections(for: settings).first { $0.section == .touch }
            XCTAssertEqual(touch?.items.contains(.lookUp), true)
        }
        XCTAssertFalse(ReaderMenuOptions.items(for: .default).contains(.lookUp))
        XCTAssertFalse(ReaderMenuOptions.items(for: .webtoonDefault).contains(.lookUp))
        XCTAssertEqual(ReaderMenuItem.lookUp.title, "Hold Text to Look Up")
    }

    /// On by default (John, 2026-12-01: a hold on text looks up with no mode
    /// to turn on). The old off-by-default `lookUp` key is no longer read.
    func testHoldToLookUpIsOnByDefaultAndIgnoresTheOldSwitch() throws {
        XCTAssertTrue(ReaderSettings.default.lookUp)
        let old = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"mode":"paged","keepZoom":true}"#.utf8))
        XCTAssertTrue(old.lookUp)
        let oldSwitch = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"lookUp":false}"#.utf8))
        XCTAssertTrue(oldSwitch.lookUp)
        let garbage = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"holdLookUp":3}"#.utf8))
        XCTAssertTrue(garbage.lookUp)
        let off = ReaderSettings.default.with(\.lookUp, false)
        let data = try JSONEncoder().encode(off)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(#""holdLookUp":false"#))
        let decoded = try JSONDecoder().decode(ReaderSettings.self, from: data)
        XCTAssertFalse(decoded.lookUp)
        XCTAssertEqual(decoded, off)
    }

    /// Apple Pencil Draws (docs/ANNOTATIONS.md): Always by default (John,
    /// 2026-11-29), and settings saved before it, or with a value this
    /// build doesn't know, keep drawing the moment the Pencil touches.
    func testPencilDrawsDefaultsToAlwaysAndSurvivesOlderSaves() throws {
        XCTAssertEqual(ReaderSettings.default.pencilDraws, .always)
        XCTAssertEqual(ReaderSettings.webtoonDefault.pencilDraws, .always)
        let old = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"mode":"paged","lookUp":true}"#.utf8))
        XCTAssertEqual(old.pencilDraws, .always)
        XCTAssertTrue(old.lookUp)
        let unknown = try JSONDecoder().decode(ReaderSettings.self,
                                               from: Data(#"{"pencilDraws":"withTheEraserEnd","fit":"width"}"#.utf8))
        XCTAssertEqual(unknown.pencilDraws, .always)
        XCTAssertEqual(unknown.fit, .width, "an unknown Pencil value must not reset other settings")
        let garbage = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"pencilDraws":7}"#.utf8))
        XCTAssertEqual(garbage.pencilDraws, .always)
        let saved = try JSONDecoder().decode(ReaderSettings.self, from: Data(#"{"pencilDraws":"whileAnnotating"}"#.utf8))
        XCTAssertEqual(saved.pencilDraws, .whileAnnotating)
        let set = ReaderSettings.default.with(\.pencilDraws, .whileAnnotating)
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(set), encoding: .utf8))
        XCTAssertTrue(json.contains(#""pencilDraws":"whileAnnotating""#), json)
        XCTAssertEqual(try JSONDecoder().decode(ReaderSettings.self, from: Data(json.utf8)), set)
    }

    /// The row sits in the Annotations group of the iPad page reader only:
    /// never with the rows above it, on iPhone, in webtoon or on Apple TV.
    func testPencilDrawsIsAnIPadAnnotationsRow() {
        XCTAssertEqual(ReaderMenuItem.pencilDraws.title, "Apple Pencil Draws")
        XCTAssertEqual(ApplePencilDraws.allCases.map(\.title), ["Always", "While Annotating"])
        XCTAssertEqual(ReaderMenuOptions.annotationItems(for: .default, pad: true), [.pencilDraws])
        XCTAssertEqual(ReaderMenuOptions.annotationItems(for: .default, pad: false), [])
        XCTAssertEqual(ReaderMenuOptions.annotationItems(for: .webtoonDefault, pad: true), [])
        for settings in [ReaderSettings.default, .webtoonDefault] {
            XCTAssertFalse(ReaderMenuOptions.items(for: settings, touch: true).contains(.pencilDraws))
            XCTAssertFalse(ReaderMenuOptions.items(for: settings).contains(.pencilDraws))
        }
    }

    func testZoomLabel() {
        XCTAssertEqual(ReaderMenuOptions.zoomLabel(2), "2×")
        XCTAssertEqual(ReaderMenuOptions.zoomLabel(1.5), "1.5×")
        XCTAssertEqual(ReaderMenuOptions.zoomLabel(3.0), "3×")
    }

    func testEveryItemHasATitle() {
        for item in ReaderMenuItem.allCases { XCTAssertFalse(item.title.isEmpty) }
    }

    func testWidthSteppingSnapsAndClamps() {
        XCTAssertEqual(ReaderMenuOptions.steppedWidth(0.6, by: 1), 0.7, accuracy: 1e-9)
        XCTAssertEqual(ReaderMenuOptions.steppedWidth(0.6, by: -1), 0.5, accuracy: 1e-9)
        // Off-grid values snap to the nearest step first.
        XCTAssertEqual(ReaderMenuOptions.steppedWidth(0.62, by: 1), 0.7, accuracy: 1e-9)
        XCTAssertEqual(ReaderMenuOptions.steppedWidth(1.0, by: 1), 1.0, accuracy: 1e-9)
        XCTAssertEqual(ReaderMenuOptions.steppedWidth(0.3, by: -1), 0.3, accuracy: 1e-9)
        XCTAssertEqual(ReaderMenuOptions.steppedWidth(5, by: 0), 1.0, accuracy: 1e-9)
        XCTAssertEqual(ReaderMenuOptions.steppedWidth(-1, by: 0), 0.3, accuracy: 1e-9)
    }

    func testCanStepWidthAtEnds() {
        XCTAssertTrue(ReaderMenuOptions.canStepWidth(0.6, by: 1))
        XCTAssertFalse(ReaderMenuOptions.canStepWidth(1.0, by: 1))
        XCTAssertTrue(ReaderMenuOptions.canStepWidth(1.0, by: -1))
        XCTAssertFalse(ReaderMenuOptions.canStepWidth(0.3, by: -1))
    }

    func testWidthLabel() {
        XCTAssertEqual(ReaderMenuOptions.widthLabel(0.6), "60%")
        XCTAssertEqual(ReaderMenuOptions.widthLabel(1.0), "100%")
        XCTAssertEqual(ReaderMenuOptions.widthLabel(0.33), "30%")
    }

    func testPositionLabel() {
        XCTAssertEqual(ReaderMenuOptions.positionLabel(visiblePages: [0], pageCount: 6), "Page 1 of 6")
        XCTAssertEqual(ReaderMenuOptions.positionLabel(visiblePages: [1, 2], pageCount: 6), "Pages 2–3 of 6")
        XCTAssertEqual(ReaderMenuOptions.positionLabel(visiblePages: [], pageCount: 6), "")
        XCTAssertEqual(ReaderMenuOptions.positionLabel(visiblePages: [0], pageCount: 0), "")
    }

    func testWithChangesOneField() {
        let s = ReaderSettings.default
        let changed = s.with(\.background, .white)
        XCTAssertEqual(changed.background, .white)
        XCTAssertEqual(changed.with(\.background, s.background), s)
    }

    func testNoSeparateShiftRow() {
        // "Shift by one" did exactly what Cover on Its Own Page does, so the menu
        // has one pairing row.
        XCTAssertNil(ReaderMenuItem(rawValue: "shiftPairing"))
        XCTAssertEqual(ReaderMenuOptions.items(for: .default).filter { $0 == .firstPageAlone }.count, 1)
    }
}

final class ReaderSettingsCodingTests: XCTestCase {
    func testSettingsFromAnOlderBuildStillDecode() throws {
        // Saved before crop/fit/zoom existed.
        let json = #"{"mode":"paged","direction":"leftToRight","layout":"single","firstPageAlone":false,"shiftPairing":true,"background":"gray","webtoonWidth":0.8,"webtoonScrollStep":0.5}"#
        let s = try JSONDecoder().decode(ReaderSettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.direction, .leftToRight)
        XCTAssertEqual(s.layout, .single)
        XCTAssertTrue(s.shiftPairing)
        XCTAssertEqual(s.webtoonWidth, 0.8)
        XCTAssertFalse(s.cropBorders)
        XCTAssertEqual(s.fit, .screen)
        XCTAssertEqual(s.zoomScale, 2)
    }

    func testUnknownValuesFallBackToDefaults() throws {
        let json = #"{"mode":"carousel","fit":"stretch","cropBorders":true}"#
        let s = try JSONDecoder().decode(ReaderSettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.mode, .paged)
        XCTAssertEqual(s.fit, .screen)
        XCTAssertTrue(s.cropBorders)
    }

    func testRoundTrip() throws {
        let s = ReaderSettings(cropBorders: true, fit: .width, zoomScale: 3)
        let back = try JSONDecoder().decode(ReaderSettings.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }

    func testZoomIsClamped() {
        XCTAssertEqual(ReaderSettings(zoomScale: 10).clampedZoomScale, 4)
        XCTAssertEqual(ReaderSettings(zoomScale: 0.5).clampedZoomScale, 1.25)
    }

    // MARK: "This Series" marks

    /// A group is marked when the series has its own value for one of its
    /// rows, and only that group.
    func testOnlyTheChangedGroupDiffers() {
        let defaults = ReaderSettings.default
        let changed = defaults.with(\.tapZones, .kindle)
        let marked = ReaderMenuOptions.touchSections(for: changed).filter {
            ReaderMenuOptions.differs($0.items, settings: changed, defaults: defaults)
        }
        XCTAssertEqual(marked.map(\.section), [.touch])
        XCTAssertTrue(ReaderMenuOptions.touchSections(for: defaults).allSatisfy {
            !ReaderMenuOptions.differs($0.items, settings: defaults, defaults: defaults)
        })
    }

    /// Every row compares its own value; Auto-Scroll's speed isn't per series.
    func testEachRowComparesItsOwnValue() {
        let d = ReaderSettings.default
        XCTAssertTrue(ReaderMenuItem.directionCue.differs(d.with(\.showsDirectionCue, !d.showsDirectionCue), from: d))
        XCTAssertTrue(ReaderMenuItem.zoom.differs(d.with(\.zoomScale, d.zoomScale + 1), from: d))
        XCTAssertTrue(ReaderMenuItem.firstPageAlone.differs(d.withFirstPageAlone(!d.showsFirstPageAlone), from: d))
        XCTAssertFalse(ReaderMenuItem.mode.differs(d.with(\.tapZones, .kindle), from: d))
        XCTAssertFalse(ReaderMenuItem.autoScroll.differs(d.with(\.webtoonWidth, 1), from: d))
        for item in ReaderMenuItem.allCases { XCTAssertFalse(item.differs(d, from: d), "\(item)") }
    }
}
