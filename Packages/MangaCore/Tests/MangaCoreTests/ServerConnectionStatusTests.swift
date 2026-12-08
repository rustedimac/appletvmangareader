import XCTest
@testable import MangaCore

final class ServerConnectionStatusTests: XCTestCase {
    private let down = ServerIssue(kind: .connection, message: "No answer.")
    private let signIn = ServerIssue(kind: .signIn, message: "Sign in again.")

    private func status(loaded: Bool = true, last: ServerIssue? = nil, visible: ServerIssue? = nil,
                        needsSignIn: Bool = false, off: Bool = false) -> ServerConnectionStatus {
        .status(loaded: loaded, lastIssue: last, visibleIssue: visible, needsSignIn: needsSignIn, turnedOff: off)
    }

    func testConnectedOnlyAfterAnAnswer() {
        XCTAssertEqual(status(), .connected)
        XCTAssertEqual(status(loaded: false), .checking)
        // A failure that isn't confirmed yet says nothing either way.
        XCTAssertEqual(status(last: down), .checking)
        XCTAssertEqual(status(last: down, visible: down), .problem(down))
        XCTAssertTrue(status(last: down, visible: down).cantConnect)
        XCTAssertFalse(status(last: signIn, visible: signIn).cantConnect)
    }

    func testOffAndSignInComeFirst() {
        XCTAssertEqual(status(last: down, visible: down, off: true), .turnedOff)
        XCTAssertEqual(status(loaded: false, needsSignIn: true), .notSignedIn)
        XCTAssertEqual(status(last: signIn, visible: signIn, needsSignIn: true), .problem(signIn))
    }

    func testSummary() {
        XCTAssertEqual(ServerConnectionStatus.summary([]), "None")
        XCTAssertEqual(ServerConnectionStatus.summary([.turnedOff]), "Off")
        XCTAssertEqual(ServerConnectionStatus.summary([.connected]), "Connected")
        XCTAssertEqual(ServerConnectionStatus.summary([.connected, .connected, .turnedOff]), "2 connected")
        XCTAssertEqual(ServerConnectionStatus.summary([.connected, .problem(down)]), "1 of 2 reachable")
        XCTAssertEqual(ServerConnectionStatus.summary([.notSignedIn]), "1 needs attention")
        XCTAssertEqual(ServerConnectionStatus.summary([.notSignedIn, .notSignedIn, .connected]), "2 need attention")
        XCTAssertEqual(ServerConnectionStatus.summary([.notSignedIn, .problem(down)]), "0 of 2 reachable")
        XCTAssertEqual(ServerConnectionStatus.summary([.checking]), "1 server")
        XCTAssertEqual(ServerConnectionStatus.summary([.connected, .checking]), "2 servers")
    }
}
