import XCTest
@testable import MangaCore

/// Top Shelf links: hidden servers, the PIN, and switching profiles
/// (`DeepLinkGate`, audit A-05, A-70 and Q-27).
final class DeepLinkGateTests: XCTestCase {
    private var state = AppState.initial()
    private var parent: UUID!
    private var kid: UUID!
    private let kavita = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.test")!)

    override func setUp() {
        state = AppState.initial()
        parent = state.activeProfileID
        kid = state.addProfile(name: "Kid").id
        state.addServer(kavita)
    }

    private func link(_ server: UUID? = nil, profile: UUID?) -> DeepLink {
        .series(SeriesRef(serverID: server ?? kavita.id, seriesID: "1"), profile: profile)
    }

    private func decide(_ link: DeepLink, onScreen: UUID? = nil, picking: Bool = false, guest: Bool = false,
                        locked: Set<UUID> = []) -> DeepLinkGate.Decision {
        DeepLinkGate.decide(link, state: state, onScreen: onScreen ?? parent, isPickingProfile: picking,
                            isGuest: guest, isLocked: { locked.contains($0) })
    }

    func testOpensInTheProfileOnScreen() {
        XCTAssertEqual(decide(link(profile: parent)), .open(parent))
        // No profile, or one that's gone: the profile on screen.
        XCTAssertEqual(decide(link(profile: nil)), .open(parent))
        XCTAssertEqual(decide(link(profile: UUID())), .open(parent))
    }

    func testRejectsAServerThatIsGone() {
        XCTAssertEqual(decide(link(UUID(), profile: parent)), .reject)
    }

    /// A-05: a link with no profile must not open a server hidden from
    /// the child on screen.
    func testRejectsAServerHiddenFromTheProfile() {
        var mine = kavita
        mine.onlyForProfileID = parent
        state.updateServer(mine)
        XCTAssertEqual(decide(link(profile: nil), onScreen: kid), .reject)
        XCTAssertEqual(decide(link(profile: kid), onScreen: kid), .reject)
        // Still opens for the profile it's for.
        XCTAssertEqual(decide(link(profile: parent)), .open(parent))
    }

    func testRejectsAServerTheProfileTurnedOff() {
        state.setServerTurnedOff(true, profile: kid, server: kavita.id)
        XCTAssertEqual(decide(link(profile: nil), onScreen: kid), .reject)
        XCTAssertEqual(decide(link(profile: nil), onScreen: parent), .open(parent))
    }

    func testProfileThatAsksForThePINAsksFirst() {
        state.setRequiresPINToOpen(true, profile: parent)
        XCTAssertEqual(decide(link(profile: parent), onScreen: kid, locked: [parent]), .unlock(parent))
        // Already opened with the PIN this session: a switch still confirms.
        XCTAssertEqual(decide(link(profile: parent), onScreen: kid), .confirm(parent))
        XCTAssertEqual(decide(link(profile: parent), onScreen: parent), .open(parent))
    }

    /// Q-27: a link made for another profile doesn't move the child into
    /// it without asking.
    func testSwitchingToAnotherProfileConfirms() {
        XCTAssertEqual(decide(link(profile: parent), onScreen: kid), .confirm(parent))
        XCTAssertEqual(decide(link(profile: kid), onScreen: parent), .confirm(kid))
    }

    /// "Who's reading?" is up: no profile is on screen, opening is the pick.
    func testAtWhosReadingTheLinkIsThePick() {
        XCTAssertEqual(decide(link(profile: kid), onScreen: parent, picking: true), .open(kid))
    }

    /// A guest leaving for a real profile always asks; the PIN wins when
    /// the profile needs it. Nothing here ends the session (A-70).
    func testGuestConfirmsOrUnlocks() {
        XCTAssertEqual(decide(link(profile: parent), guest: true), .confirm(parent))
        XCTAssertEqual(decide(link(profile: nil), guest: true), .confirm(parent))
        state.setRequiresPINToOpen(true, profile: parent)
        XCTAssertEqual(decide(link(profile: parent), guest: true, locked: [parent]), .unlock(parent))
    }
}
