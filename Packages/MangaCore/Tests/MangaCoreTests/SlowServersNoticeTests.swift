import XCTest
@testable import MangaCore

/// The note after the launch splash names the servers that didn't answer
/// (John 2026-12-07). Server names are made up.
final class SlowServersNoticeTests: XCTestCase {
    private func section(_ name: String, issue: ServerIssue?) -> HomeServerSection {
        HomeServerSection(server: ServerConfig(kind: .kavita, name: name, baseURL: URL(string: "https://\(name).invalid")!),
                          rows: [], issue: issue)
    }

    func testOnlyServersThatDidNotAnswerAreNamed() {
        let sections = [
            section("Answered", issue: nil),
            section("Slow", issue: .timedOut(after: .seconds(8))),
            section("Login", issue: ServerIssue(kind: .signIn, message: "")),
            section("Filtered", issue: ServerIssue(kind: .hiddenByFilters, message: "")),
            section("CutOff", issue: ServerIssue(kind: .connection, message: "", interrupted: true)),
            section("Down", issue: ServerIssue(kind: .connection, message: "")),
        ]
        XCTAssertEqual(SlowServersNotice.servers(in: sections).map(\.name), ["Slow", "Down"])
    }

    func testTitleListsTheNames() {
        XCTAssertNil(SlowServersNotice.title(for: []))
        XCTAssertEqual(SlowServersNotice.title(for: ["Harbor"]), "Harbor didn't answer")
        XCTAssertEqual(SlowServersNotice.title(for: ["Harbor", "Lantern"]), "Harbor and Lantern didn't answer")
        XCTAssertEqual(SlowServersNotice.title(for: ["Harbor", "Lantern", "Quay"]), "Harbor, Lantern and Quay didn't answer")
    }
}
