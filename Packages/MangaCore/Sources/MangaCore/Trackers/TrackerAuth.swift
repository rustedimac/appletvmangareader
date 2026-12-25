import Foundation
#if canImport(Security)
import Security
#endif

/// Client ids for the tracker apps registered for this app. They are public
/// by design (every sign-in URL carries them) and there is no client secret.
/// The app reads them from Info.plist (`ANILIST_CLIENT_ID`,
/// `MAL_CLIENT_ID`, `HARDCOVER_CLIENT_ID`, set in `Config/Trackers.xcconfig`); an empty one turns
/// that tracker off in this build.
public struct TrackerConfiguration: Equatable, Sendable {
    public var aniListClientID: String?
    public var myAnimeListClientID: String?
    public var hardcoverClientID: String?
    /// MangaUpdates and Kitsu need no client id: every app build has them.
    public var offersPasswordServices: Bool
    /// The one redirect both services send the browser to (`web/oauth/`).
    public var redirectURL: URL

    public static let defaultRedirectURL = URL(string: "https://rustedimac.github.io/ato-reader-downloads/oauth/")!
    /// The scheme the bridge page hands results to on iPhone and iPad.
    public static let appCallbackScheme = "atoreader-tracker"

    public init(aniListClientID: String?, myAnimeListClientID: String?, offersPasswordServices: Bool = false,
                hardcoverClientID: String? = nil, redirectURL: URL = TrackerConfiguration.defaultRedirectURL) {
        func clean(_ s: String?) -> String? {
            let t = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            // An unexpanded build setting ("$(ANILIST_CLIENT_ID)") is empty too.
            return t.isEmpty || t.hasPrefix("$(") ? nil : t
        }
        self.aniListClientID = clean(aniListClientID)
        self.myAnimeListClientID = clean(myAnimeListClientID)
        self.hardcoverClientID = clean(hardcoverClientID)
        self.offersPasswordServices = offersPasswordServices
        self.redirectURL = redirectURL
    }

    public init(infoDictionary: [String: Any]?) {
        self.init(aniListClientID: infoDictionary?["ANILIST_CLIENT_ID"] as? String,
                  myAnimeListClientID: infoDictionary?["MAL_CLIENT_ID"] as? String,
                  offersPasswordServices: infoDictionary != nil,
                  hardcoverClientID: infoDictionary?["HARDCOVER_CLIENT_ID"] as? String)
    }

    public func clientID(for service: TrackerService) -> String? {
        switch service {
        case .aniList: return aniListClientID
        case .myAnimeList: return myAnimeListClientID
        case .mangaUpdates, .kitsu: return nil
        case .hardcover: return hardcoverClientID
        }
    }

    /// The trackers this build can sign in to.
    public var availableServices: [TrackerService] {
        TrackerService.allCases.filter { $0.signsInWithPassword ? offersPasswordServices : clientID(for: $0) != nil }
    }
}

/// One sign-in attempt, from opening the service's page to the result
/// coming back. Lives only in memory on the device that started it.
///
/// `state` = `<service>.<nonce>.<return>`, where `<return>` is `app` (the
/// bridge page opens `atoreader-tracker://callback`) or the base64url of
/// the Apple TV's phone-page address (the bridge sends the phone there).
/// A result is accepted only with this attempt's nonce, within `lifetime`.
public struct TrackerSignIn: Equatable, Sendable {
    public enum Return: Equatable, Sendable {
        /// iPhone and iPad: back into the app through the callback scheme.
        case app
        /// Apple TV: the phone goes back to this address on the local
        /// network (`PhoneSetupServer`), path `tracker-callback`.
        case localNetwork(URL)
    }

    public static let lifetime: TimeInterval = 10 * 60

    public var service: TrackerService
    public var nonce: String
    /// MyAnimeList's PKCE verifier. Never leaves this device except as the
    /// challenge (MAL supports only `plain`, so the challenge is the same
    /// string; see docs/TRACKERS.md).
    public var codeVerifier: String?
    public var returnTo: Return
    public var startedAt: Date

    public init(service: TrackerService, returnTo: Return, now: Date = Date(),
                nonce: String = TrackerSignIn.randomString(count: 32),
                codeVerifier: String? = nil) {
        self.service = service
        self.nonce = nonce
        self.returnTo = returnTo
        self.startedAt = now
        self.codeVerifier = service == .myAnimeList ? (codeVerifier ?? Self.randomString(count: 64)) : nil
    }

    public var state: String {
        let back: String
        switch returnTo {
        case .app: back = "app"
        case .localNetwork(let url): back = Self.base64URL(Data(url.absoluteString.utf8))
        }
        return "\(service.rawValue).\(nonce).\(back)"
    }

    /// The service's sign-in page.
    public func authorizeURL(configuration: TrackerConfiguration) throws -> URL {
        guard let clientID = configuration.clientID(for: service) else { throw TrackerError.notConfigured }
        var c: URLComponents
        switch service {
        case .aniList:
            // Implicit grant: the redirect is the one set on the AniList app.
            c = URLComponents(string: "https://anilist.co/api/v2/oauth/authorize")!
            c.queryItems = [.init(name: "client_id", value: clientID),
                            .init(name: "response_type", value: "token"),
                            .init(name: "state", value: state)]
        case .myAnimeList:
            c = URLComponents(string: "https://myanimelist.net/v1/oauth2/authorize")!
            c.queryItems = [.init(name: "response_type", value: "code"),
                            .init(name: "client_id", value: clientID),
                            .init(name: "redirect_uri", value: configuration.redirectURL.absoluteString),
                            .init(name: "code_challenge", value: codeVerifier),
                            .init(name: "code_challenge_method", value: "plain"),
                            .init(name: "state", value: state)]
        case .mangaUpdates, .kitsu, .hardcover: throw TrackerError.notConfigured
        }
        guard let url = c.url else { throw TrackerError.notConfigured }
        return url
    }

    /// What came back.
    public enum Outcome: Equatable, Sendable {
        /// AniList: the token itself.
        case token(TrackerToken)
        /// MyAnimeList: a code to exchange with `codeVerifier`.
        case code(String)
    }

    /// Checks a callback against this attempt. `parameters` are the
    /// callback's query and fragment items (`TrackerSignIn.parameters(in:)`).
    public func accept(_ parameters: [String: String], now: Date = Date()) throws -> Outcome {
        if let error = parameters["error"] {
            let detail = parameters["error_description"] ?? error
            throw TrackerError.signInFailed(error == "access_denied" ? "Access wasn't allowed." : detail)
        }
        guard let state = parameters["state"], Self.nonce(inState: state) == nonce,
              state.hasPrefix(service.rawValue + ".") else {
            throw TrackerError.signInFailed("This sign-in page is from another attempt. Start again.")
        }
        guard now.timeIntervalSince(startedAt) <= Self.lifetime, now >= startedAt.addingTimeInterval(-60) else {
            throw TrackerError.signInFailed("It took too long. Start again.")
        }
        switch service {
        case .aniList:
            guard let token = parameters["access_token"], !token.isEmpty else {
                throw TrackerError.signInFailed("AniList didn't send a token.")
            }
            let expires = parameters["expires_in"].flatMap(Double.init).map { now.addingTimeInterval($0) }
            return .token(TrackerToken(accessToken: token, expiresAt: expires))
        case .myAnimeList:
            guard let code = parameters["code"], !code.isEmpty else {
                throw TrackerError.signInFailed("MyAnimeList didn't send a code.")
            }
            return .code(code)
        case .mangaUpdates, .kitsu, .hardcover: throw TrackerError.notConfigured
        }
    }

    /// The nonce part of a `state`.
    public static func nonce(inState state: String) -> String? {
        let parts = state.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count >= 3 ? String(parts[1]) : nil
    }

    /// Query and fragment items of a callback URL (AniList puts the token
    /// in the fragment, MyAnimeList the code in the query). The fragment
    /// wins when both name the same item.
    public static func parameters(in url: URL) -> [String: String] {
        var result: [String: String] = [:]
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        for item in components?.queryItems ?? [] { result[item.name] = item.value ?? "" }
        if let fragment = components?.percentEncodedFragment {
            var f = URLComponents()
            f.percentEncodedQuery = fragment
            for item in f.queryItems ?? [] { result[item.name] = item.value ?? "" }
        }
        return result
    }

    // MARK: Randomness and encoding

    /// Unreserved characters only, so it is valid as a PKCE verifier
    /// (43 to 128 of `[A-Za-z0-9-._~]`) and as a nonce.
    public static func randomString(count: Int) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        var bytes = [UInt8](repeating: 0, count: count)
        #if canImport(Security)
        if SecRandomCopyBytes(kSecRandomDefault, count, &bytes) != errSecSuccess {
            bytes = (0..<count).map { _ in UInt8.random(in: 0...255) }
        }
        #else
        var rng = SystemRandomNumberGenerator()
        bytes = (0..<count).map { _ in UInt8.random(in: 0...255, using: &rng) }
        #endif
        return String(bytes.map { alphabet[Int($0) % alphabet.count] })
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
