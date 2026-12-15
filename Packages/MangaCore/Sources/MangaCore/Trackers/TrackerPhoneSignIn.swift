import Foundation

/// Apple TV tracker sign-in through a phone (docs/TRACKERS.md). Neither
/// tracker has a TV code flow, so while the sign-in screen is open the
/// Apple TV serves `http://<tv-address>:<port>/<code>/`, the same way
/// "Set Up from Your Phone" does:
///
/// 1. The phone scans the QR code and opens that page, which links to the
///    tracker's own sign-in page (`TrackerSignIn.authorizeURL`).
/// 2. The tracker sends the phone to the bridge page (`web/oauth/`), which
///    sends it back here, to `/<code>/callback?…`, with the result.
/// 3. This checks the result against the attempt (`TrackerSignIn.accept`)
///    and hands it to the Apple TV, which finishes signing in.
///
/// The code is random per visit; any other path gets a 404.
public enum TrackerPhoneSignInHTTP {
    public static func route(_ request: BackupHTTP.Request, code: String, attempt: TrackerSignIn,
                             configuration: TrackerConfiguration, now: Date = Date(),
                             complete: (TrackerSignIn.Outcome) async -> Result<String, Error>) async -> BackupHTTP.Response {
        let parts = request.path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let path = parts.first.map(String.init) ?? request.path
        let base = "/\(code)/"
        guard path == "/\(code)" || path.hasPrefix(base) else { return .text(404, "Not found") }
        let rest = path == "/\(code)" ? "" : String(path.dropFirst(base.count))
        guard request.method == "GET" else { return .text(405, "Method not allowed") }
        switch rest {
        case "":
            guard let url = try? attempt.authorizeURL(configuration: configuration) else {
                return page(title: "Not available", message: TrackerError.notConfigured.localizedDescription)
            }
            return page(title: "Sign in to \(attempt.service.displayName)",
                        message: "Sign in on \(attempt.service.displayName)'s own page and allow \(AppName.written). Then this phone comes back here and the Apple TV finishes signing in.",
                        link: (url, "Continue to \(attempt.service.displayName)"))
        case "callback":
            var c = URLComponents()
            c.percentEncodedQuery = parts.count > 1 ? String(parts[1]) : ""
            var params: [String: String] = [:]
            for item in c.queryItems ?? [] { params[item.name] = item.value ?? "" }
            let outcome: TrackerSignIn.Outcome
            do { outcome = try attempt.accept(params, now: now) } catch {
                return page(title: "Sign-in didn't finish", message: error.localizedDescription, status: 400)
            }
            switch await complete(outcome) {
            case .success(let message): return page(title: "Done", message: message)
            case .failure(let error): return page(title: "Sign-in didn't finish", message: error.localizedDescription, status: 422)
            }
        default:
            return .text(404, "Not found")
        }
    }

    static func page(title: String, message: String, link: (URL, String)? = nil, status: Int = 200) -> BackupHTTP.Response {
        let h = PhoneSetupHTTP.html(_:)
        let button = link.map { "<p><a class=\"button\" href=\"\(h($0.0.absoluteString))\">\(h($0.1))</a></p>" } ?? ""
        let body = """
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="referrer" content="no-referrer">
        <title>\(h(title))</title>
        <style>
        body{font:17px -apple-system,system-ui,sans-serif;max-width:560px;margin:32px auto;padding:0 16px;color:#1d1d1f;background:#fff}
        @media (prefers-color-scheme:dark){body{color:#f5f5f7;background:#111}}
        h1{font-size:26px}.button{display:inline-block;margin-top:12px;padding:12px 20px;border-radius:10px;background:#0a84ff;color:#fff;text-decoration:none}
        p.small{opacity:.7;font-size:15px}
        </style></head><body>
        <h1>\(h(title))</h1>
        <p>\(h(message))</p>
        \(button)
        <p class="small">This page works only while the sign-in screen is open on the Apple TV.</p>
        </body></html>
        """
        return BackupHTTP.Response(status: status, contentType: "text/html; charset=utf-8", body: Data(body.utf8))
    }
}

/// Where the bridge page may send a phone: plain HTTP to a private
/// network address with a port, so it can't be used to bounce someone's
/// sign-in result to a site on the internet. The bridge page applies the
/// same rule in JavaScript (`web/oauth/index.html`).
public enum TrackerReturnAddress {
    public static func isAllowed(_ url: URL) -> Bool {
        guard url.scheme == "http", url.port != nil, url.user == nil, let host = url.host else { return false }
        let octets = host.split(separator: ".").compactMap { UInt8($0) }
        guard octets.count == 4, host.split(separator: ".").count == 4 else { return false }
        switch (octets[0], octets[1]) {
        case (10, _), (192, 168), (169, 254): return true
        case (172, let b): return (16...31).contains(b)
        default: return false
        }
    }
}

#if canImport(Network)
/// Serves `TrackerPhoneSignInHTTP` while the Apple TV's sign-in screen is
/// open. Make the attempt with `.localNetwork(address)` once the port is
/// known (`start`), then `begin`.
public final class TrackerPhoneSignInServer: @unchecked Sendable {
    public let code: String
    private let server: LocalHTTPServer
    private let holder: Holder

    public init(code: String = BackupHTTP.makeCode(), configuration: TrackerConfiguration,
                complete: @escaping @Sendable (TrackerSignIn, TrackerSignIn.Outcome) async -> Result<String, Error>) {
        self.code = code
        let holder = Holder()
        self.server = LocalHTTPServer { request in
            guard let attempt = holder.attempt() else { return .text(404, "Not found") }
            return await TrackerPhoneSignInHTTP.route(request, code: code, attempt: attempt, configuration: configuration) {
                // One sign-in per attempt: a replayed or second callback
                // (anyone with the page's code can send one) can't swap in
                // another account. A failed one can be tried again.
                guard holder.claim() else { return .failure(TrackerError.signInFailed("This sign-in was already used. Start again on the Apple TV.")) }
                let result = await complete(attempt, $0)
                if case .failure = result { holder.release() }
                return result
            }
        }
        self.holder = holder
    }

    /// Starts listening and returns the port (8792 when it's free).
    public func start(preferredPort: UInt16 = 8792) async throws -> UInt16 {
        try await server.start(preferredPort: preferredPort)
    }

    /// The attempt the page signs in with; its return address must point here.
    public func begin(_ attempt: TrackerSignIn) {
        holder.set(attempt)
    }

    public func stop() {
        holder.set(nil)
        server.stop()
    }

    private final class Holder: @unchecked Sendable {
        private let lock = NSLock()
        private var value: TrackerSignIn?
        private var claimed = false
        func attempt() -> TrackerSignIn? { lock.withLock { value } }
        func set(_ a: TrackerSignIn?) { lock.withLock { value = a; claimed = false } }
        /// True for the first callback of the current attempt only.
        func claim() -> Bool { lock.withLock { defer { claimed = true }; return !claimed } }
        func release() { lock.withLock { claimed = false } }
    }
}
#endif
