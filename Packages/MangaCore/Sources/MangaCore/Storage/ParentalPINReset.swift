import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Resetting a forgotten parental PIN without an admin profile: whoever
/// resets it proves they run one of the servers by signing in to it with an
/// **administrator** login (John, 2026-11-29: "Prove a server login"). A
/// child with their own reader login can't, so the limits stay safe. Only
/// Kavita and Komga have administrator roles to check; Suwayomi, Calibre and
/// OPDS logins can't reset the PIN.
///
/// Nothing is saved from the login: it's checked and forgotten.
public enum ParentalPINReset {
    public enum Failure: Error, Equatable {
        /// The server answered, but the username or password is wrong.
        case wrongLogin
        /// The login works but isn't an administrator on that server.
        case notAdmin
        /// This kind of server has no administrator role to check.
        case unsupported
    }

    /// Server types whose administrator logins can reset the PIN.
    public static func supports(_ kind: ServerKind) -> Bool { kind == .kavita || kind == .komga }

    /// Succeeds when `username`/`password` is an administrator login on
    /// `server`. Throws `Failure`, or a network error when the server
    /// can't be reached.
    public static func verifyAdmin(server: ServerConfig, username: String, password: String,
                                   transport: HTTPTransport) async throws {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, !password.isEmpty else { throw Failure.wrongLogin }
        switch server.kind {
        case .kavita: try await kavita(server.baseURL, user, password, transport)
        case .komga: try await komga(server.baseURL, user, password, transport)
        default: throw Failure.unsupported
        }
    }

    /// `POST api/Account/login`; the JWT it returns carries the user's roles
    /// in its `role` claim ("Admin" for administrators).
    static func kavita(_ baseURL: URL, _ username: String, _ password: String,
                       _ transport: HTTPTransport) async throws {
        struct User: Decodable { var token: String? }
        let http = HTTPClient(baseURL: baseURL, transport: transport)
        let user: User
        do {
            user = try await http.post("api/Account/login", body: KavitaLoginDTO(username: username, password: password))
        } catch MangaError.unauthorized {
            throw Failure.wrongLogin
        }
        guard let token = user.token, !token.isEmpty else { throw Failure.wrongLogin }
        guard jwtRoles(token).contains(where: { $0.caseInsensitiveCompare("Admin") == .orderedSame }) else {
            throw Failure.notAdmin
        }
    }

    /// `GET api/v2/users/me` with basic auth; administrators have the
    /// `ADMIN` role.
    static func komga(_ baseURL: URL, _ email: String, _ password: String,
                      _ transport: HTTPTransport) async throws {
        let auth = "Basic " + Data("\(email):\(password)".utf8).base64EncodedString()
        let http = HTTPClient(baseURL: baseURL, transport: transport, defaultHeaders: ["Authorization": auth])
        let me: KomgaUserDTO
        do {
            me = try await http.get("api/v2/users/me")
        } catch MangaError.unauthorized {
            throw Failure.wrongLogin
        }
        guard (me.roles ?? []).contains(where: { $0.uppercased() == "ADMIN" }) else { throw Failure.notAdmin }
    }

    /// The `role` claim of a JWT (a string or an array of strings). Empty
    /// when the token can't be read.
    static func jwtRoles(_ token: String) -> [String] {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return [] }
        var b64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let keys = ["role", "http://schemas.microsoft.com/ws/2008/06/identity/claims/role"]
        for key in keys {
            if let one = json[key] as? String { return [one] }
            if let many = json[key] as? [String] { return many }
        }
        return []
    }
}
