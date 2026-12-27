import XCTest
@testable import MangaCore

final class CoverDropTests: XCTestCase {
    func testOnlyRowsThatHoldPickedSeriesTakeCovers() {
        XCTAssertTrue([CoverDrop.favorites, .list(isSmart: false), .newList, .downloads].allSatisfy(\.takesCovers))
        XCTAssertFalse(CoverDrop.list(isSmart: true).takesCovers)
        XCTAssertFalse(CoverDrop.other.takesCovers)
    }

    /// Undo takes out what the drop added, so what was there isn't among it.
    func testADropAddsWhatIsNotThereYet() {
        let server = UUID()
        let refs = ["a", "b", "c", "d"].map { SeriesRef(serverID: server, seriesID: $0) }
        XCTAssertEqual(CoverDrop.added([refs[3], refs[1], refs[3], refs[0]], to: [refs[1], refs[2]]), [refs[3], refs[0]])
        XCTAssertEqual(CoverDrop.added([refs[1]], to: [refs[1]]), [])
    }
}
