import XCTest
@testable import MangaCore

final class AnnotationGeometryTests: XCTestCase {
    func testCanvasIsAThousandUnitsWideAtThePagesShape() {
        let canvas = PageInk.canvas(for: PageSize(width: 1400, height: 2100))
        XCTAssertEqual(canvas.width, 1000)
        XCTAssertEqual(canvas.height, 1500)
        XCTAssertEqual(PageInk.canvas(for: PageSize(width: 0, height: 0)).width, 1000)
    }

    func testAPointKeepsItsPageUnitsAtAnyFrameSize() {
        // The middle of the page, on an iPad mini and zoomed on an iPad Pro.
        let small = InkPlacement(frame: Extent(width: 500, height: 750))
        let big = InkPlacement(frame: Extent(width: 2048, height: 3072))
        let a = small.units(x: 250, y: 375)
        let b = big.units(x: 1024, y: 1536)
        XCTAssertEqual(a.x, 500, accuracy: 0.001)
        XCTAssertEqual(a.y, 750, accuracy: 0.001)
        XCTAssertEqual(a.x, b.x, accuracy: 0.001)
        XCTAssertEqual(a.y, b.y, accuracy: 0.001)
        XCTAssertEqual(small.scale, 0.5)
        XCTAssertEqual(small.canvas.height, 1500, accuracy: 0.001)
    }

    func testCropBordersDoesNotMoveInk() {
        // A 1000 x 1500 pt page; then 10% trimmed left and 20% on top, drawn
        // at the same scale: the frame is the visible part only.
        let whole = InkPlacement(frame: Extent(width: 1000, height: 1500))
        let crop = CropInsets(top: 0.2, left: 0.1, bottom: 0, right: 0)
        let cropped = InkPlacement(frame: Extent(width: 900, height: 1200), crop: crop)
        XCTAssertEqual(cropped.scale, whole.scale, accuracy: 0.0001)
        XCTAssertEqual(cropped.originX, -100, accuracy: 0.001)
        XCTAssertEqual(cropped.originY, -300, accuracy: 0.001)
        // The page point (400, 600) sits 300 right and 300 down in the frame.
        let p = cropped.points(x: 400, y: 600)
        XCTAssertEqual(p.x, 300, accuracy: 0.001)
        XCTAssertEqual(p.y, 300, accuracy: 0.001)
        let visible = cropped.visibleUnits(frame: Extent(width: 900, height: 1200))
        XCTAssertEqual(visible.x, 100, accuracy: 0.001)
        XCTAssertEqual(visible.y, 300, accuracy: 0.001)
        XCTAssertEqual(visible.width, 900, accuracy: 0.001)
    }

    func testSplitHalvesShareOneCanvas() {
        // A wide page split in two; each half is drawn 600 pt wide.
        let frame = Extent(width: 600, height: 800)
        let left = InkPlacement(frame: frame, half: .left)
        let right = InkPlacement(frame: frame, half: .right)
        XCTAssertEqual(left.width, 1200)
        XCTAssertEqual(left.scale, 1.2)
        XCTAssertEqual(left.originX, 0)
        XCTAssertEqual(right.originX, -600)
        // Page unit 750 is in the right half, 300 pt in.
        XCTAssertEqual(right.points(x: 750, y: 0).x, 300, accuracy: 0.001)
        // And off the left half's frame.
        XCTAssertGreaterThan(left.points(x: 750, y: 0).x, 600)
    }

    func testRoundTrip() {
        let placement = InkPlacement(frame: Extent(width: 733, height: 1031),
                                     crop: CropInsets(top: 0.03, left: 0.05, bottom: 0.04, right: 0.02), half: .right)
        let u = placement.units(x: 123.4, y: 567.8)
        let p = placement.points(x: u.x, y: u.y)
        XCTAssertEqual(p.x, 123.4, accuracy: 0.0001)
        XCTAssertEqual(p.y, 567.8, accuracy: 0.0001)
    }
}

final class AnnotationBookTests: XCTestCase {
    private let key = AnnotationBookKey(series: SeriesRef(serverID: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
                                                          seriesID: "42"), chapterID: "7")
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testAtMostThreeLayersWithDefaultNames() {
        var book = AnnotationBook(key: key, now: t0)
        XCTAssertTrue(book.isEmpty)
        XCTAssertEqual(book.addLayer(now: t0)?.name, "Layer 1")
        XCTAssertEqual(book.addLayer(now: t0)?.name, "Layer 2")
        let third = book.addLayer(named: "  Vocabulary  ", now: t0)
        XCTAssertEqual(third?.name, "Vocabulary")
        XCTAssertEqual(book.activeLayerID, third?.id)
        XCTAssertFalse(book.canAddLayer)
        XCTAssertNil(book.addLayer(now: t0))
        XCTAssertEqual(book.layers.count, 3)
    }

    func testDefaultNameReusesAFreedNumber() {
        var book = AnnotationBook(key: key, now: t0)
        let first = book.addLayer(now: t0)!
        book.addLayer(now: t0)
        book.deleteLayer(first.id, now: t0)
        XCTAssertEqual(book.nextLayerName, "Layer 1")
    }

    func testRenameTrimsLimitsAndIgnoresEmpty() {
        var book = AnnotationBook(key: key, now: t0)
        let layer = book.addLayer(now: t0)!
        XCTAssertFalse(book.renameLayer(layer.id, to: "   "))
        XCTAssertTrue(book.renameLayer(layer.id, to: String(repeating: "あ", count: 50)))
        XCTAssertEqual(book.layers[0].name.count, AnnotationLayer.nameLimit)
        XCTAssertFalse(book.renameLayer(UUID(), to: "x"))
    }

    func testDeletingTheActiveLayerPicksANeighbour() {
        var book = AnnotationBook(key: key, now: t0)
        let a = book.addLayer(now: t0)!
        let b = book.addLayer(now: t0)!
        let c = book.addLayer(now: t0)!
        book.noteInk(layer: b.id, page: 3, hasInk: true, now: t0)
        book.setActiveLayer(b.id)
        XCTAssertEqual(book.deleteLayer(b.id, now: t0), [3])
        XCTAssertEqual(book.activeLayerID, c.id)
        XCTAssertFalse(book.hasInk(layer: b.id, page: 3))
        book.deleteLayer(c.id, now: t0)
        XCTAssertEqual(book.activeLayerID, a.id)
        book.deleteLayer(a.id, now: t0)
        XCTAssertNil(book.activeLayerID)
        XCTAssertTrue(book.isEmpty)
    }

    func testVisibilityAndTheMasterSwitch() {
        var book = AnnotationBook(key: key, now: t0)
        let a = book.addLayer(now: t0)!
        let b = book.addLayer(now: t0)!
        book.setLayer(a.id, visible: false, now: t0)
        XCTAssertEqual(book.visibleLayers.map(\.id), [b.id])
        book.showsAnnotations = false
        XCTAssertTrue(book.visibleLayers.isEmpty)
        // The layers' own switches are untouched.
        XCTAssertEqual(book.layers.map(\.isVisible), [false, true])
    }

    func testDrawingMakesTheFirstLayerAndShowsAHiddenOne() {
        var book = AnnotationBook(key: key, now: t0)
        let made = book.layerForDrawing(now: t0)
        XCTAssertEqual(book.layers.map(\.id), [made.id])
        book.setLayer(made.id, visible: false, now: t0)
        book.showsAnnotations = false
        let again = book.layerForDrawing(now: t0)
        XCTAssertEqual(again.id, made.id)
        XCTAssertTrue(again.isVisible)
        XCTAssertTrue(book.showsAnnotations)
    }

    func testInkedPagesAndShiftedPages() {
        var book = AnnotationBook(key: key, pageCount: 20, now: t0)
        let a = book.addLayer(now: t0)!
        let b = book.addLayer(now: t0)!
        XCTAssertFalse(book.pagesMayHaveShifted(currentPageCount: 21))
        book.noteInk(layer: a.id, page: 12, hasInk: true, pageSize: PageSize(width: 800, height: 1200), now: t0)
        book.noteInk(layer: a.id, page: 2, hasInk: true, now: t0)
        book.noteInk(layer: b.id, page: 12, hasInk: true, now: t0)
        book.noteInk(layer: UUID(), page: 1, hasInk: true, now: t0)
        XCTAssertEqual(book.inkedPages(layer: a.id), [2, 12])
        XCTAssertEqual(book.annotatedPages, [2, 12])
        XCTAssertEqual(book.info(layer: a.id, page: 12)?.pageSize, PageSize(width: 800, height: 1200))
        XCTAssertTrue(book.pagesMayHaveShifted(currentPageCount: 21))
        XCTAssertFalse(book.pagesMayHaveShifted(currentPageCount: 20))
        book.noteInk(layer: a.id, page: 2, hasInk: false, now: t0)
        XCTAssertEqual(book.inkedPages(layer: a.id), [12])
    }

    func testFolderNameIsStableAndFileSafe() {
        XCTAssertEqual(key.storageKey, "11111111-1111-1111-1111-111111111111|42|7")
        XCTAssertEqual(key.folderName, AnnotationBookKey(series: key.series, chapterID: "7").folderName)
        XCTAssertNotEqual(key.folderName, AnnotationBookKey(series: key.series, chapterID: "8").folderName)
        let odd = AnnotationBookKey(series: key.series, chapterID: "/api/v1/../chapter 9?x|y")
        XCTAssertTrue(odd.folderName.allSatisfy { $0.isHexDigit })
    }

    // Saved data outlives the build that wrote it (docs/UPGRADE_SAFETY.md).
    func testSavedIndexFixtureLoads() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "annotation-book-v1", withExtension: "json",
                                                  subdirectory: "Fixtures/SavedData"))
        let book = try JSONDecoder().decode(AnnotationBook.self, from: Data(contentsOf: url))
        XCTAssertEqual(book.layers.map(\.name), ["Layer 1", "Vocabulary"])
        XCTAssertEqual(book.activeLayer?.name, "Vocabulary")
        XCTAssertEqual(book.annotatedPages, [0, 4])
        XCTAssertEqual(book.pageCount, 24)
        XCTAssertEqual(try JSONDecoder().decode(AnnotationBook.self, from: JSONEncoder().encode(book)), book)
    }

    func testEveryFieldButTheKeyMayBeMissingOrUnknown() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "annotation-book-v1", withExtension: "json",
                                                  subdirectory: "Fixtures/SavedData"))
        let whole = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        for field in whole.keys where field != "key" {
            var cut = whole
            cut[field] = nil
            let data = try JSONSerialization.data(withJSONObject: cut)
            XCTAssertNoThrow(try JSONDecoder().decode(AnnotationBook.self, from: data), "without \(field)")
            cut[field] = "from-a-newer-build"
            let odd = try JSONSerialization.data(withJSONObject: cut)
            XCTAssertNoThrow(try JSONDecoder().decode(AnnotationBook.self, from: odd), "unknown \(field)")
        }
        // More layers than this build allows, an active layer that's gone
        // and pages of a layer that's gone: the rest still loads.
        var odd = whole
        var layers = try XCTUnwrap(whole["layers"] as? [[String: Any]])
        for n in 0..<3 {
            layers.append(["id": UUID().uuidString, "name": "Extra \(n)"])
        }
        layers.append(["name": "no id"])
        odd["layers"] = layers
        odd["activeLayerID"] = UUID().uuidString
        var pages = try XCTUnwrap(whole["pages"] as? [String: Any])
        pages[UUID().uuidString] = ["1": ["kind": "ink"]]
        odd["pages"] = pages
        let book = try JSONDecoder().decode(AnnotationBook.self, from: JSONSerialization.data(withJSONObject: odd))
        XCTAssertEqual(book.layers.count, AnnotationBook.layerLimit)
        XCTAssertEqual(book.activeLayerID, book.layers.first?.id)
        XCTAssertEqual(book.pages.count, 2)
    }
}

final class AnnotationStoreTests: XCTestCase {
    private let profile = UUID()
    private let other = UUID()
    private let key = AnnotationBookKey(series: SeriesRef(serverID: UUID(), seriesID: "s/1|a"), chapterID: "c|9/x")
    private let t0 = Date(timeIntervalSince1970: 2_000_000)
    private var root: URL!

    override func setUp() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("annotations-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
    }

    private func stores() -> [any AnnotationStoring] {
        [FileAnnotationStore(root: root), MemoryAnnotationStore()]
    }

    func testInkRoundTripsPerLayerAndPage() {
        for store in stores() {
            var session = AnnotationSession(store: store, profile: profile, key: key, seriesTitle: "Series",
                                            chapterTitle: "Chapter 9", pageCount: 30, now: t0)
            // Nothing is written until there is ink.
            XCTAssertNil(store.book(key, profile: profile))
            let first = session.setInk(Data([1, 2, 3]), page: 4, pageSize: PageSize(width: 10, height: 20),
                                       pageCount: 30, now: t0)
            XCTAssertEqual(session.book.layers.count, 1)
            session.update { $0.addLayer(named: "Study", now: self.t0) }
            let second = session.setInk(Data([9]), page: 4, now: t0)
            XCTAssertNotEqual(first, second)
            XCTAssertEqual(session.ink(layer: first!, page: 4), Data([1, 2, 3]))
            XCTAssertEqual(session.ink(layer: second!, page: 4), Data([9]))
            XCTAssertNil(session.ink(layer: first!, page: 5))

            // Reopening reads the same book.
            let reopened = AnnotationSession(store: store, profile: profile, key: key)
            XCTAssertEqual(reopened.book, session.book)
            XCTAssertEqual(reopened.book.pageCount, 30)
            XCTAssertEqual(reopened.book.seriesTitle, "Series")
            XCTAssertEqual(reopened.ink(layer: first!, page: 4), Data([1, 2, 3]))

            // Another profile sees nothing.
            XCTAssertNil(store.book(key, profile: other))
            XCTAssertNil(store.ink(key, profile: other, layer: first!, page: 4))
            XCTAssertEqual(store.books(profile: profile).count, 1)
            XCTAssertTrue(store.books(profile: other).isEmpty)
        }
    }

    func testClearingAPageAndDeletingALayerRemoveTheirInk() {
        for store in stores() {
            var session = AnnotationSession(store: store, profile: profile, key: key, now: t0)
            let a = session.setInk(Data([1]), page: 0, now: t0)!
            session.setInk(Data([2]), page: 1, now: t0)
            session.setInk(nil, page: 0, now: t0)
            XCTAssertNil(store.ink(key, profile: profile, layer: a, page: 0))
            XCTAssertEqual(session.book.inkedPages(layer: a), [1])
            session.deleteLayer(a, now: t0)
            XCTAssertNil(store.ink(key, profile: profile, layer: a, page: 1))
            // The last layer is gone, so the book is too.
            XCTAssertNil(store.book(key, profile: profile))
            XCTAssertTrue(store.books(profile: profile).isEmpty)
        }
    }

    func testClearingWithNoLayerMakesNothing() {
        let store = MemoryAnnotationStore()
        var session = AnnotationSession(store: store, profile: profile, key: key, now: t0)
        XCTAssertNil(session.setInk(nil, page: 0, now: t0))
        XCTAssertTrue(session.book.isEmpty)
        XCTAssertNil(store.book(key, profile: profile))
    }

    func testRemovingAProfileRemovesOnlyItsAnnotations() {
        for store in stores() {
            var mine = AnnotationSession(store: store, profile: profile, key: key, now: t0)
            var theirs = AnnotationSession(store: store, profile: other, key: key, now: t0)
            let a = mine.setInk(Data([1]), page: 0, now: t0)!
            let b = theirs.setInk(Data([2]), page: 0, now: t0)!
            store.removeProfile(profile)
            XCTAssertNil(store.book(key, profile: profile))
            XCTAssertNil(store.ink(key, profile: profile, layer: a, page: 0))
            XCTAssertEqual(store.ink(key, profile: other, layer: b, page: 0), Data([2]))
        }
    }

    func testGuestStoreNeverTouchesDisk() {
        let guest = MemoryAnnotationStore()
        var session = AnnotationSession(store: guest, profile: profile, key: key, now: t0)
        session.setInk(Data([1]), page: 0, now: t0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }
}

final class AnnotationSyncTests: XCTestCase {
    private let profile = UUID()
    private let key = AnnotationBookKey(series: SeriesRef(serverID: UUID(), seriesID: "12"), chapterID: "a/b|c")
    private let t0 = Date(timeIntervalSince1970: 3_000_000)

    private func device(ink: [Int: Data], at date: Date) -> (MemoryAnnotationStore, UUID) {
        let store = MemoryAnnotationStore()
        var session = AnnotationSession(store: store, profile: profile, key: key, now: date)
        var layer: UUID?
        for (page, data) in ink.sorted(by: { $0.key < $1.key }) {
            layer = session.setInk(data, page: page, now: date)
        }
        return (store, layer!)
    }

    func testRecordsHaveOneKeyPerLayerPage() {
        let (store, layer) = device(ink: [0: Data([1]), 5: Data([2])], at: t0)
        let records = AnnotationSync.records(store: store, profile: profile, deviceID: "tv")
        XCTAssertEqual(records.count, 3)
        let bookID = "\(profile.uuidString)/\(key.storageKey)"
        XCTAssertNotNil(records["annotationBook/\(bookID)"])
        let ink = records["annotationInk/\(bookID)/\(layer.uuidString)/5"]
        XCTAssertEqual(ink?.modifiedAt, t0)
        XCTAssertEqual(ink?.deviceID, "tv")
    }

    func testANewDeviceReceivesEverything() {
        let (source, layer) = device(ink: [0: Data([1]), 5: Data([2])], at: t0)
        let records = Array(AnnotationSync.records(store: source, profile: profile, deviceID: "ipad").values)
        let target = MemoryAnnotationStore()
        // Order must not matter: ink may arrive before its layer list.
        XCTAssertEqual(AnnotationSync.apply(records.reversed(), to: target), 3)
        XCTAssertEqual(target.book(key, profile: profile), source.book(key, profile: profile))
        XCTAssertEqual(target.ink(key, profile: profile, layer: layer, page: 5), Data([2]))
        // Applying again changes nothing.
        XCTAssertEqual(AnnotationSync.apply(records, to: target), 0)
    }

    func testDifferentPagesMergeAndTheNewestInkWinsOnTheSamePage() {
        let (ipad, layer) = device(ink: [0: Data([1])], at: t0)
        let first = Array(AnnotationSync.records(store: ipad, profile: profile, deviceID: "ipad").values)
        let phone = MemoryAnnotationStore()
        AnnotationSync.apply(first, to: phone)

        // The phone draws page 3; the iPad redraws page 0 later.
        var onPhone = AnnotationSession(store: phone, profile: profile, key: key)
        onPhone.setInk(Data([7]), layer: layer, page: 3, now: t0.addingTimeInterval(10))
        var onPad = AnnotationSession(store: ipad, profile: profile, key: key)
        onPad.setInk(Data([8]), layer: layer, page: 0, now: t0.addingTimeInterval(20))

        let fromPhone = Array(AnnotationSync.records(store: phone, profile: profile, deviceID: "phone").values)
        let fromPad = Array(AnnotationSync.records(store: ipad, profile: profile, deviceID: "ipad").values)
        AnnotationSync.apply(fromPhone, to: ipad)
        AnnotationSync.apply(fromPad, to: phone)
        for store in [ipad, phone] {
            XCTAssertEqual(store.ink(key, profile: profile, layer: layer, page: 0), Data([8]))
            XCTAssertEqual(store.ink(key, profile: profile, layer: layer, page: 3), Data([7]))
            XCTAssertEqual(store.book(key, profile: profile)?.inkedPages(layer: layer), [0, 3])
        }
    }

    func testAClearedPageAndADeletedBookTravel() {
        let (ipad, layer) = device(ink: [0: Data([1]), 1: Data([2])], at: t0)
        let phone = MemoryAnnotationStore()
        AnnotationSync.apply(Array(AnnotationSync.records(store: ipad, profile: profile, deviceID: "ipad").values), to: phone)
        let inkID = AnnotationSync.inkID(profile: profile, key: key, layer: layer, page: 1)
        let cleared = SyncRecord(key: SyncRecord.key(.annotationInk, inkID), kind: .annotationInk, payload: nil,
                                 modifiedAt: t0.addingTimeInterval(5), deviceID: "ipad")
        XCTAssertEqual(AnnotationSync.apply([cleared], to: phone), 1)
        XCTAssertNil(phone.ink(key, profile: profile, layer: layer, page: 1))
        XCTAssertEqual(phone.book(key, profile: profile)?.inkedPages(layer: layer), [0])

        // An older deletion loses to newer local ink.
        let stale = SyncRecord(key: SyncRecord.key(.annotationInk, AnnotationSync.inkID(profile: profile, key: key, layer: layer, page: 0)),
                               kind: .annotationInk, payload: nil, modifiedAt: t0.addingTimeInterval(-5), deviceID: "ipad")
        XCTAssertEqual(AnnotationSync.apply([stale], to: phone), 0)

        let gone = SyncRecord(key: SyncRecord.key(.annotationBook, AnnotationSync.bookID(profile: profile, key: key)),
                              kind: .annotationBook, payload: nil, modifiedAt: t0.addingTimeInterval(60), deviceID: "ipad")
        XCTAssertEqual(AnnotationSync.apply([gone], to: phone), 1)
        XCTAssertNil(phone.book(key, profile: profile))
        XCTAssertNil(phone.ink(key, profile: profile, layer: layer, page: 0))
    }

    func testOversizedInkStaysOutOfSync() {
        let (store, _) = device(ink: [0: Data(count: AnnotationSync.largestInk + 1), 1: Data([1])], at: t0)
        let records = AnnotationSync.records(store: store, profile: profile, deviceID: "ipad")
        XCTAssertEqual(records.values.filter { $0.kind == .annotationInk }.count, 1)
    }

    func testIdsWithSlashesAndBarsParse() {
        let layer = UUID()
        let id = AnnotationSync.inkID(profile: profile, key: key, layer: layer, page: 12)
        let parsed = AnnotationSync.parse(id, ink: true)
        XCTAssertEqual(parsed?.profile, profile)
        XCTAssertEqual(parsed?.key, key)
        XCTAssertEqual(parsed?.layer, layer)
        XCTAssertEqual(parsed?.page, 12)
        XCTAssertEqual(AnnotationSync.parse(AnnotationSync.bookID(profile: profile, key: key), ink: false)?.key, key)
        XCTAssertNil(AnnotationSync.parse("nonsense", ink: false))
    }
}
