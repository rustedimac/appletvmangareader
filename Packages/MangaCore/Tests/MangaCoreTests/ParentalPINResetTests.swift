import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Forgotten parental PIN: only an administrator login for a Kavita or
/// Komga server resets it.
final class ParentalPINResetTests: XCTestCase {
    let kavita = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)
    let komga = ServerConfig(kind: .komga, name: "Komga", baseURL: URL(string: "http://komga.local:25600")!)

    /// A JWT with this payload (the signature isn't checked).
    func jwt(_ payload: [String: Any]) -> String {
        func b64(_ data: Data) -> String {
            data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }
        let header = b64(Data(#"{"alg":"HS512","typ":"JWT"}"#.utf8))
        let body = b64(try! JSONSerialization.data(withJSONObject: payload))
        return "\(header).\(body).sig"
    }

    func testReadsRolesFromTheToken() {
        XCTAssertEqual(ParentalPINReset.jwtRoles(jwt(["role": ["Admin", "Pleb"]])), ["Admin", "Pleb"])
        XCTAssertEqual(ParentalPINReset.jwtRoles(jwt(["role": "Pleb"])), ["Pleb"])
        XCTAssertEqual(ParentalPINReset.jwtRoles("not a token"), [])
    }

    func testKavitaAdminPasses() async throws {
        let mock = MockTransport()
        mock.on("POST", "api/Account/login", body: #"{"username":"owner","token":"\#(jwt(["role": ["Admin", "Pleb"]]))"}"#)
        try await ParentalPINReset.verifyAdmin(server: kavita, username: " owner ", password: "pw", transport: mock)
        let body = String(decoding: mock.lastRequest(containing: "Account/login")?.httpBody ?? Data(), as: UTF8.self)
        XCTAssertTrue(body.contains(#""username":"owner""#), body)
    }

    func testKavitaReaderIsNotEnough() async {
        let mock = MockTransport()
        mock.on("POST", "api/Account/login", body: #"{"username":"kid","token":"\#(jwt(["role": ["Pleb"]]))"}"#)
        await assertFails(.notAdmin) {
            try await ParentalPINReset.verifyAdmin(server: self.kavita, username: "kid", password: "pw", transport: mock)
        }
    }

    func testWrongPasswordFails() async {
        let mock = MockTransport()
        mock.on("POST", "api/Account/login", status: 401, body: #""Your credentials are not correct""#)
        await assertFails(.wrongLogin) {
            try await ParentalPINReset.verifyAdmin(server: self.kavita, username: "owner", password: "nope", transport: mock)
        }
        await assertFails(.wrongLogin) {
            try await ParentalPINReset.verifyAdmin(server: self.kavita, username: "owner", password: "", transport: mock)
        }
    }

    func testKomgaNeedsTheAdminRole() async throws {
        let admin = MockTransport()
        admin.on("GET", "api/v2/users/me", body: #"{"id":"1","email":"me@example.org","roles":["ADMIN","FILE_DOWNLOAD"]}"#)
        try await ParentalPINReset.verifyAdmin(server: komga, username: "me@example.org", password: "pw", transport: admin)
        let auth = admin.lastRequest(containing: "users/me")?.value(forHTTPHeaderField: "Authorization")
        XCTAssertEqual(auth, "Basic " + Data("me@example.org:pw".utf8).base64EncodedString())

        let reader = MockTransport()
        reader.on("GET", "api/v2/users/me", body: #"{"id":"2","email":"kid@example.org","roles":["FILE_DOWNLOAD"]}"#)
        await assertFails(.notAdmin) {
            try await ParentalPINReset.verifyAdmin(server: self.komga, username: "kid@example.org", password: "pw", transport: reader)
        }
    }

    func testOtherServerTypesCantReset() async {
        XCTAssertTrue(ParentalPINReset.supports(.kavita))
        XCTAssertTrue(ParentalPINReset.supports(.komga))
        XCTAssertFalse(ParentalPINReset.supports(.suwayomi))
        XCTAssertFalse(ParentalPINReset.supports(.opds))
        let suwayomi = ServerConfig(kind: .suwayomi, name: "S", baseURL: URL(string: "http://s.local")!)
        await assertFails(.unsupported) {
            try await ParentalPINReset.verifyAdmin(server: suwayomi, username: "a", password: "b", transport: MockTransport())
        }
    }

    private func assertFails(_ expected: ParentalPINReset.Failure, _ body: @escaping () async throws -> Void,
                             file: StaticString = #filePath, line: UInt = #line) async {
        do {
            try await body()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? ParentalPINReset.Failure, expected, file: file, line: line)
        }
    }
}
