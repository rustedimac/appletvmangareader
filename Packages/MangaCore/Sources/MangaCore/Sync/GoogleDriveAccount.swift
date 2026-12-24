import CryptoKit
import Foundation
import Observation
#if canImport(Security)
import Security
#endif

/// A sign-in to Google Drive (docs/ICLOUD.md, "Google Drive").
public struct GoogleAccount: Codable, Equatable, Sendable {
    /// It always has a refresh token.
    public var token: TrackerToken
    public var email: String?
    /// Google ended the sign-in. Nothing here is deleted for it.
    public var needsSignIn: Bool

    public init(token: TrackerToken, email: String?, needsSignIn: Bool = false) {
        self.token = token
        self.email = email
        self.needsSignIn = needsSignIn
    }
}

/// One try at signing in: Google's page to open, and the address that must
/// come back. Lives only in memory.
public struct GoogleSignIn: Sendable {
    static let scope = "https://www.googleapis.com/auth/drive.appdata"

    let clientID: String
    let state = TrackerSignIn.randomString(count: 32)
    /// PKCE: only its hash is in the page's address.
    let verifier = TrackerSignIn.randomString(count: 64)

    /// Google's rule for an iOS client: its ID, turned around.
    public var callbackScheme: String {
        "com.googleusercontent.apps." + clientID.dropLast(GoogleDriveAccount.clientIDEnding.count)
    }

    var redirect: String { callbackScheme + ":/oauth2redirect" }

    public var url: URL {
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [.init(name: "client_id", value: clientID),
                        .init(name: "redirect_uri", value: redirect),
                        .init(name: "response_type", value: "code"),
                        .init(name: "scope", value: Self.scope),
                        .init(name: "state", value: state),
                        .init(name: "prompt", value: "select_account"),
                        .init(name: "code_challenge", value: Self.challenge(verifier)),
                        .init(name: "code_challenge_method", value: "S256")]
        return c.url!
    }

    static func challenge(_ verifier: String) -> String {
        TrackerSignIn.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    func code(in callback: URL) throws -> String {
        let parameters = TrackerSignIn.parameters(in: callback)
        guard parameters["state"] == state else {
            throw TrackerError.signInFailed("This sign-in page is from another attempt. Start again.")
        }
        guard let code = parameters["code"], !code.isEmpty else {
            throw TrackerError.signInFailed(parameters["error"] == "access_denied" ? "Access wasn't allowed." : "Try again.")
        }
        return code
    }
}

/// This device's Google Drive sign-in, one for all its profiles. It gives
/// `GoogleDriveSyncStore` its access token.
@MainActor
@Observable
public final class GoogleDriveAccount {
    nonisolated static let clientIDEnding = ".apps.googleusercontent.com"
    nonisolated private static let key = "googleDrive"

    public private(set) var current: GoogleAccount?
    @ObservationIgnored private let clientID: String
    @ObservationIgnored private let store: KeyValueStore
    @ObservationIgnored private let transport: HTTPTransport

    /// Nil without a Google client ID: this build doesn't offer Google Drive.
    /// UI tests pass the `account` to start with.
    public init?(clientID: String?, store: KeyValueStore, transport: HTTPTransport = URLSessionTransport(),
                 account: GoogleAccount? = nil) {
        guard let clientID, clientID.hasSuffix(Self.clientIDEnding) else { return nil }
        self.clientID = clientID
        self.store = store
        self.transport = transport
        current = account ?? saved
    }

    public func beginSignIn() -> GoogleSignIn { GoogleSignIn(clientID: clientID) }

    /// `callback`: the address Google's page came back with.
    public func finish(_ attempt: GoogleSignIn, callback: URL) async throws {
        let reply = try await token([("grant_type", "authorization_code"), ("code", attempt.code(in: callback)),
                                     ("code_verifier", attempt.verifier), ("redirect_uri", attempt.redirect)])
        // Google's page lets the person leave a permission out.
        guard let refresh = reply.refresh_token,
              reply.scope?.split(separator: " ").contains(Substring(GoogleSignIn.scope)) == true else {
            throw TrackerError.signInFailed("Allow access to the app's data in Google Drive.")
        }
        let account = GoogleAccount(token: reply.token(refresh: refresh), email: try? await email(reply.access_token))
        save(account)
        guard saved == account else { throw CredentialSaveError(status: (store as? KeychainStatusReporting)?.lastStatus) }
        current = account
    }

    /// Forgets the sign-in here. It never revokes it: Google would sign out
    /// all of the person's devices.
    public func signOut() {
        save(nil)
        current = nil
    }

    /// For Drive, renewed when it has run out. Nil when signed out,
    /// `MangaError.unauthorized` when Google ended the sign-in.
    public func accessToken() async throws -> String? {
        guard var account = current else { return nil }
        if account.needsSignIn { throw MangaError.unauthorized }
        guard account.token.isExpired(), let refresh = account.token.refreshToken else { return account.token.accessToken }
        do {
            account.token = try await token([("grant_type", "refresh_token"), ("refresh_token", refresh)]).token(refresh: refresh)
        } catch MangaError.http(400, let body) where body.contains("invalid_grant") {
            account.needsSignIn = true
        }
        // Signed out, or in again, while Google answered.
        guard current?.token.refreshToken == refresh else { return try await accessToken() }
        save(account)
        current = account
        if account.needsSignIn { throw MangaError.unauthorized }
        return account.token.accessToken
    }

    /// Drive refused an access token that hadn't run out: asks Google whether
    /// the sign-in ended.
    public func checkSignIn() async {
        current?.token.expiresAt = .distantPast
        _ = try? await accessToken()
    }

    private var saved: GoogleAccount? {
        store.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(GoogleAccount.self, from: $0) }
    }

    private func save(_ account: GoogleAccount?) {
        store.set(account.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key)
    }

    // MARK: Google

    private struct Reply: Decodable {
        var access_token: String
        var expires_in: Double
        var refresh_token: String?
        var scope: String?

        func token(refresh: String) -> TrackerToken {
            TrackerToken(accessToken: access_token, refreshToken: refresh, expiresAt: Date().addingTimeInterval(expires_in))
        }
    }

    private func token(_ form: [(String, String)]) async throws -> Reply {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = TrackerHTTP.formBody([("client_id", clientID)] + form)
        return try await send(request)
    }

    private func email(_ accessToken: String) async throws -> String? {
        struct About: Decodable {
            struct User: Decodable { var emailAddress: String? }
            var user: User
        }
        var request = URLRequest(url: URL(string: "https://www.googleapis.com/drive/v3/about?fields=user(emailAddress)")!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return try await send(request, as: About.self).user.emailAddress
    }

    private func send<T: Decodable>(_ request: URLRequest, as type: T.Type = T.self) async throws -> T {
        var request = request
        request.timeoutInterval = 30
        let (data, response) = try await transport.send(request)
        guard response.statusCode == 200 else {
            throw MangaError.http(status: response.statusCode, body: String(decoding: data.prefix(500), as: UTF8.self))
        }
        return try JSONDecoder().decode(type, from: data)
    }
}

#if canImport(Security)
/// Values in the Keychain that stay on this device: not in iCloud Keychain,
/// nor in another device's backup.
public final class KeychainKeyValueStore: KeyValueStore, KeychainStatusReporting, @unchecked Sendable {
    private let service: String
    private let lock = NSLock()
    private var status = errSecSuccess
    public var lastStatus: Int32? { lock.withLock { status } }

    public init(service: String) { self.service = service }

    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
    }

    public func data(forKey key: String) -> Data? {
        var result: AnyObject?
        SecItemCopyMatching(query(key).merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &result)
        return result as? Data
    }

    public func set(_ data: Data?, forKey key: String) {
        let query = query(key)
        let new: OSStatus
        if let data {
            let attributes: [String: Any] = [kSecValueData as String: data,
                                             kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
            let updated = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            new = updated == errSecItemNotFound ? SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil) : updated
        } else {
            new = SecItemDelete(query as CFDictionary)
        }
        lock.withLock { status = new }
    }
}
#endif
