import XCTest
@testable import MangaCore

/// Signing in to Google Drive, against a made-up Google.
@MainActor
final class GoogleDriveAccountTests: XCTestCase {
    private let google = Google()
    private let store = InMemoryKeyValueStore()

    private func account(_ clientID: String? = "1-test.apps.googleusercontent.com") -> GoogleDriveAccount? {
        GoogleDriveAccount(clientID: clientID, store: store, transport: google)
    }

    private func signIn(_ account: GoogleDriveAccount) async throws {
        let attempt = account.beginSignIn()
        try await account.finish(attempt, callback: callback(attempt, "code=4%2Fcode"))
    }

    private func callback(_ attempt: GoogleSignIn, _ query: String) -> URL {
        URL(string: "\(attempt.redirect)?state=\(attempt.state)&\(query)")!
    }

    /// `body`'s error, as the person reads it.
    private func problem(_ body: () async throws -> Void) async -> String? {
        do { try await body() } catch { return error.localizedDescription }
        return nil
    }

    func testABuildWithoutAClientIDDoesntOfferIt() {
        for id in [nil, "", "$(GOOGLE_CLIENT_ID)"] { XCTAssertNil(account(id)) }
    }

    func testThePageAsksForTheAppFolderOnly() throws {
        let attempt = try XCTUnwrap(account()).beginSignIn()
        let asked = TrackerSignIn.parameters(in: attempt.url)
        XCTAssertEqual(asked["scope"], "https://www.googleapis.com/auth/drive.appdata")
        XCTAssertEqual(asked["client_id"], "1-test.apps.googleusercontent.com")
        XCTAssertEqual(asked["redirect_uri"], "com.googleusercontent.apps.1-test:/oauth2redirect")
        XCTAssertEqual(asked["state"], attempt.state)
        XCTAssertEqual(asked["code_challenge_method"], "S256")
        XCTAssertFalse(attempt.url.absoluteString.contains(attempt.verifier))
        // RFC 7636, appendix B.
        XCTAssertEqual(GoogleSignIn.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    func testSigningInIsKeptOnThisDeviceAndSigningOutOnlyForgetsIt() async throws {
        let first = try XCTUnwrap(account())
        let attempt = first.beginSignIn()
        try await first.finish(attempt, callback: callback(attempt, "code=4%2Fcode"))
        XCTAssertEqual(google.forms, [["client_id": "1-test.apps.googleusercontent.com", "grant_type": "authorization_code",
                                       "code": "4/code", "code_verifier": attempt.verifier, "redirect_uri": attempt.redirect]])
        let again = try XCTUnwrap(account())
        XCTAssertEqual(again.current?.email, "reader@example.com")
        let token = try await again.accessToken()
        XCTAssertEqual(token, "access1")

        again.signOut()
        XCTAssertNil(account()?.current)
        let none = try await again.accessToken()
        XCTAssertNil(none)
        XCTAssertEqual(google.forms.count, 1, "Google hears nothing of it")
    }

    func testASignInThatIsRefusedOrLeavesDriveOutKeepsTheOldOne() async throws {
        let account = try XCTUnwrap(account())
        try await signIn(account)
        let old = account.current
        let attempt = account.beginSignIn()
        let denied = await problem { try await account.finish(attempt, callback: callback(attempt, "error=access_denied")) }
        XCTAssertEqual(denied, "Sign-in didn't finish. Access wasn't allowed.")
        let other = await problem { try await account.finish(account.beginSignIn(), callback: callback(attempt, "code=1")) }
        XCTAssertEqual(other, "Sign-in didn't finish. This sign-in page is from another attempt. Start again.")
        XCTAssertEqual(google.forms.count, 1)
        google.scope = "openid"
        let partial = await problem { try await self.signIn(account) }
        XCTAssertEqual(partial, "Sign-in didn't finish. Allow access to the app's data in Google Drive.")
        XCTAssertEqual(account.current, old)
    }

    func testATokenThatRanOutIsRenewedOnce() async throws {
        google.lasts = 30
        let account = try XCTUnwrap(account())
        try await signIn(account)
        google.lasts = 3600
        for _ in 0..<2 {
            let token = try await account.accessToken()
            XCTAssertEqual(token, "access2")
        }
        XCTAssertEqual(google.forms.dropFirst(), [["client_id": "1-test.apps.googleusercontent.com", "grant_type": "refresh_token",
                                                   "refresh_token": "refresh"]])
        XCTAssertEqual(self.account()?.current?.token.refreshToken, "refresh")
    }

    func testAnEndedSignInAsksToSignInAgain() async throws {
        google.lasts = 30
        let account = try XCTUnwrap(account())
        try await signIn(account)
        google.refusal = (503, "busy")
        _ = await problem { _ = try await account.accessToken() }
        XCTAssertEqual(account.current?.needsSignIn, false, "Google being down ends nothing")
        google.refusal = (400, #"{"error": "invalid_grant"}"#)
        for _ in 0..<2 {
            do {
                _ = try await account.accessToken()
                XCTFail("The sign-in has ended")
            } catch { XCTAssertEqual(error as? MangaError, .unauthorized) }
        }
        XCTAssertEqual(google.forms.count, 3, "An ended sign-in isn't tried again")
        XCTAssertEqual(self.account()?.current?.needsSignIn, true)

        google.refusal = nil
        try await signIn(account)
        XCTAssertEqual(account.current?.needsSignIn, false)
    }

    /// Drive refuses a token before its time: the access may have been removed.
    func testARefusedTokenIsCheckedWithGoogle() async throws {
        let account = try XCTUnwrap(account())
        try await signIn(account)
        await account.checkSignIn()
        XCTAssertEqual(account.current?.token.accessToken, "access2")
        google.refusal = (400, #"{"error": "invalid_grant"}"#)
        await account.checkSignIn()
        XCTAssertEqual(account.current?.needsSignIn, true)
    }

    func testSigningOutDuringARenewalStaysSignedOut() async throws {
        google.lasts = 30
        let account = try XCTUnwrap(account())
        try await signIn(account)
        google.beforeAnswer = { await account.signOut() }
        let token = try await account.accessToken()
        XCTAssertNil(token)
        XCTAssertNil(self.account()?.current)
    }
}

private final class Google: HTTPTransport, @unchecked Sendable {
    var scope = "https://www.googleapis.com/auth/drive.appdata"
    var lasts = 3600
    var refusal: (Int, String)?
    var beforeAnswer: (@Sendable () async -> Void)?
    /// What the token address was sent.
    var forms: [[String: String]] = []

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        func answer(_ status: Int, _ body: String) -> (Data, HTTPURLResponse) {
            (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        if request.url!.path == "/drive/v3/about" { return answer(200, #"{"user": {"emailAddress": "reader@example.com"}}"#) }
        var form = URLComponents()
        form.percentEncodedQuery = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        forms.append(Dictionary(uniqueKeysWithValues: form.queryItems!.map { ($0.name, $0.value!) }))
        await beforeAnswer?()
        if let refusal { return answer(refusal.0, refusal.1) }
        let refresh = forms.last?["grant_type"] == "refresh_token" ? "" : #""refresh_token": "refresh","#
        return answer(200, #"{"access_token": "access\#(forms.count)", "expires_in": \#(lasts), \#(refresh) "scope": "\#(scope)"}"#)
    }
}
