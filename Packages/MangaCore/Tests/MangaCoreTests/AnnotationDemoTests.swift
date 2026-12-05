import XCTest
@testable import MangaCore

final class AnnotationDemoTests: XCTestCase {
    func testIPadAddsThePencilStepAndDrawsWithThePencil() {
        let pad = AnnotationDemo.steps(pad: true), phone = AnnotationDemo.steps(pad: false)
        XCTAssertEqual(pad.map(\.id), ["draw", "undo", "redo", "palette", "settings", "layers", "pencil", "toggle"])
        XCTAssertEqual(phone.map(\.id), ["draw", "undo", "redo", "palette", "settings", "layers", "toggle"])
        XCTAssertEqual(pad.first?.symbol, "applepencil")
        XCTAssertEqual(phone.first?.symbol, "hand.draw")
        XCTAssertEqual(Set(pad.map(\.id)).count, pad.count, "step ids are unique")
        for step in pad + phone { XCTAssertFalse(step.caption.isEmpty) }
    }

    func testSeenIsPerProfile() {
        let a = UUID(), b = UUID()
        XCTAssertNotEqual(AnnotationDemo.seenKey(profile: a), AnnotationDemo.seenKey(profile: b))
        XCTAssertEqual(AnnotationDemo.seenKey(profile: a), AnnotationDemo.seenKey(profile: a))
    }
}
