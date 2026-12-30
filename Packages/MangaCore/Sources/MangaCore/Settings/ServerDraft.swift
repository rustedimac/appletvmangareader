import Foundation

/// The add/edit server form's contents, kept separate from the UI so the
/// parsing and validation rules can be tested with `swift test`.
///
/// Fields are short on purpose: typing on an Apple TV is slow. For Kavita the
/// address field also accepts the full OPDS URL, which carries the API key.
///
/// A Kavita login is either a username and password (the app signs in and
/// keeps an auth key, never the password; see `KavitaClient.signIn`) or a
/// pasted API key / OPDS URL. A Komga or Stump login is an API key or an
/// email or username and password (`komgaMethod`). Suwayomi, OPDS and Calibre have no sign-in
/// choice: a username and password only when the server asks for one.
public struct ServerDraft: Equatable, Sendable {
    /// How a Kavita, Komga or Stump login signs in.
    public enum SignInMethod: String, CaseIterable, Sendable, Identifiable {
        case password
        case apiKey

        public var id: String { rawValue }
        public var title: String { self == .password ? "Username & Password" : "API Key" }

        /// The name in the form for `kind`: Komga signs in with an email.
        public func title(for kind: ServerKind) -> String {
            self == .password && kind == .komga ? "Email & Password" : title
        }

        /// The choices for `kind`, in the order the form lists them. Empty
        /// for servers with one way to log in (or none).
        public static func choices(for kind: ServerKind) -> [SignInMethod] {
            switch kind {
            case .kavita: return [.password, .apiKey]
            case .komga, .stump: return [.apiKey, .password]
            case .suwayomi, .opds, .calibre, .freeLibrary, .folder: return []
            }
        }
    }
    public typealias KavitaSignInMethod = SignInMethod

    public var kind: ServerKind
    public var name: String
    /// Server address, or (Kavita) a pasted OPDS URL.
    public var address: String
    /// Other addresses of the same server (remote, reverse proxy), tried in
    /// order when `address` doesn't answer. Empty entries are dropped.
    public var alternateAddresses: [String]
    public var apiKey: String
    public var username: String
    public var password: String
    public var syncProgress: Bool
    public var kavitaMethod: KavitaSignInMethod
    /// Komga and Stump: an API key (recommended) or the password. Only the
    /// chosen method's fields count.
    public var komgaMethod: SignInMethod
    /// The profile's saved login when editing. An untouched form keeps it.
    public var existing: ServerCredential?
    /// The saved server's address when editing: the saved login is kept
    /// only while the form still points there.
    public var existingAddress: URL?

    public init(kind: ServerKind = .kavita, name: String = "", address: String = "", apiKey: String = "",
                username: String = "", password: String = "", syncProgress: Bool = true,
                kavitaMethod: KavitaSignInMethod = .apiKey, komgaMethod: SignInMethod = .apiKey,
                existing: ServerCredential? = nil, alternateAddresses: [String] = []) {
        self.kind = kind
        self.name = name
        self.address = address
        self.alternateAddresses = alternateAddresses
        self.apiKey = apiKey
        self.username = username
        self.password = password
        self.syncProgress = syncProgress
        self.kavitaMethod = kavitaMethod
        self.komgaMethod = komgaMethod
        self.existing = existing
    }

    /// A draft prefilled from a saved server and the active profile's login.
    /// A Kavita login made with a password shows the username and an empty
    /// password; leaving it that way keeps the saved login.
    public init(editing config: ServerConfig, credential: ServerCredential?, syncProgress: Bool) {
        let kavitaByPassword = config.kind == .kavita && (credential == nil || credential?.username != nil)
        let komgaByPassword = credential?.apiKey?.isEmpty != false && credential?.username != nil
        self.init(kind: config.kind, name: config.name, address: config.baseURL.absoluteString,
                  apiKey: kavitaByPassword ? "" : credential?.apiKey ?? "", username: credential?.username ?? "",
                  password: config.kind == .kavita ? "" : credential?.password ?? "", syncProgress: syncProgress,
                  kavitaMethod: kavitaByPassword ? .password : .apiKey,
                  komgaMethod: komgaByPassword ? .password : .apiKey, existing: credential,
                  alternateAddresses: config.alternateURLs.map(\.absoluteString))
        existingAddress = config.baseURL
    }

    /// The person picked another server type in the form: start that type
    /// from an empty form, since an address and login typed for one kind of
    /// server don't fit another. Only for a choice made in the form; a
    /// prefill or the phone setup sets `kind` directly with its own fields.
    /// `keepsAddress`: the Mac, where a name and address stay; not a picked folder.
    public mutating func switchKind(to newKind: ServerKind, keepsAddress: Bool = false) {
        guard newKind != kind else { return }
        let keeps = keepsAddress && !isLocalFolder
        self = ServerDraft(kind: newKind, name: keeps ? name : "", address: keeps ? address : "",
                           syncProgress: syncProgress, kavitaMethod: .password)
    }

    /// The most other addresses the form offers.
    public static let maxAlternateAddresses = 4

    /// Whether the form can offer one more address field.
    public var canAddAlternateAddress: Bool { alternateAddresses.count < Self.maxAlternateAddresses }

    /// The other addresses to save: parsed like `address` (a Kavita OPDS URL
    /// counts as its server address), empty and repeated ones dropped.
    public var resolvedAlternateURLs: [URL] {
        var seen = Set([resolvedURL?.absoluteString ?? ""])
        return alternateAddresses.compactMap { parseAddress($0) }
            .filter { seen.insert($0.absoluteString).inserted }
    }

    /// A Folder server's `file://` folder (picked in the Files app) or
    /// `smb://` share, kept as typed; nil for anything else. A Windows
    /// path (`\\nas\share\folder`) reads as the same share over SMB.
    static func folderURL(_ text: String) -> URL? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("\\\\") {
            let parts = s.split(whereSeparator: { $0 == "\\" || $0 == "/" }).map(String.init)
            let encoded = parts.map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? $0 }
            s = "smb://" + encoded.joined(separator: "/")
        }
        let lower = s.lowercased()
        guard lower.hasPrefix("file://") || lower.hasPrefix("smb://"), let url = URL(string: s) else { return nil }
        if url.scheme?.lowercased() == "smb", url.host?.isEmpty ?? true { return nil }
        return url
    }

    /// True when the Folder server is a folder on this device rather than
    /// an address on the network.
    public var isLocalFolder: Bool { kind == .folder && resolvedURL?.isFileURL == true }

    private func parseAddress(_ text: String) -> URL? {
        if kind == .kavita, let parsed = KavitaOPDS.parse(text) { return parsed.baseURL }
        return Self.normalizedURL(text, keepQuery: kind == .opds)
    }

    /// Tidies the address (and, for Kavita, the API key) once the person is
    /// done typing: on Return, Test Connection or Save. Never call this on
    /// every keystroke: the address would rewrite itself mid-typing.
    ///
    /// For Kavita, a full OPDS URL in either field splits into the server
    /// address and the API key, and switches to API key sign-in. Returns
    /// true when a field changed.
    @discardableResult
    public mutating func absorbOPDS() -> Bool {
        guard kind == .kavita else { return false }
        let before = (address, apiKey, kavitaMethod)
        if let parsed = KavitaOPDS.parse(address) {
            address = parsed.baseURL.absoluteString
            apiKey = parsed.apiKey
            kavitaMethod = .apiKey
        } else if let url = resolvedURL, Self.trimmedServicePath(address, kind: kind) {
            // `http://host/api/opds/` with no key: keep just the server.
            address = url.absoluteString
        }
        if kavitaMethod == .apiKey {
            let key = resolvedAPIKey
            if !key.isEmpty, key != apiKey { apiKey = key }
        }
        return before != (address, apiKey, kavitaMethod)
    }

    /// Kavita with a username and password, so the app has to sign in
    /// (`KavitaClient.signIn`) to get the credential.
    var usesKavitaPassword: Bool {
        kind == .kavita && kavitaMethod == .password && KavitaOPDS.parse(address) == nil
    }

    /// Editing a Kavita password login without typing a new password.
    public var keepsExistingLogin: Bool {
        guard usesKavitaPassword, password.isEmpty, let existing, existing.apiKey?.isEmpty == false else { return false }
        // Another address (typed, or sent from a phone) never gets the saved
        // key: it would go to whoever runs that address during the test.
        if let existingAddress, resolvedURL.map({ SyncRemap.sameAddress($0, existingAddress) }) != true { return false }
        let typed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty || typed.caseInsensitiveCompare(existing.username ?? "") == .orderedSame
    }

    /// True when saving needs a Kavita sign-in with `username`/`password`.
    public var needsKavitaSignIn: Bool { usesKavitaPassword && !keepsExistingLogin }

    /// The server's base URL. Adds `http://` when no scheme was typed and
    /// drops a trailing slash. For Kavita, an OPDS URL resolves to its base.
    /// The API path people often copy from the browser (`/api/opds/`,
    /// `/api/graphql`, `/api/v1`) is dropped for every server with its own API.
    public var resolvedURL: URL? {
        if kind == .kavita, let parsed = KavitaOPDS.parse(address) { return parsed.baseURL }
        if kind == .folder, let local = Self.folderURL(address) { return local }
        guard let url = Self.normalizedURL(address, keepQuery: kind == .opds) else { return nil }
        return Self.droppingServicePath(url, kind: kind)
    }

    /// The API key to use. For Kavita it comes from an OPDS URL in the
    /// address field, or from the API key field, which also accepts the
    /// whole OPDS URL (or just `api/opds/<key>`) pasted into it.
    public var resolvedAPIKey: String {
        if kind == .kavita, let parsed = KavitaOPDS.parse(address) { return parsed.apiKey }
        let typed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard kind == .kavita else { return typed }
        if let parsed = KavitaOPDS.parse(typed) { return parsed.apiKey }
        if let parsed = KavitaOPDS.parse("http://host/" + typed) { return parsed.apiKey }
        return typed
    }

    /// The help shown under the address field.
    public static func addressHelp(for kind: ServerKind) -> String {
        switch kind {
        case .kavita:
            return "The address you open Kavita at in a browser, for example http://kavita.local:5000. The full OPDS URL from Kavita → User Settings → 3rd Party Clients works too."
        case .komga:
            return "The address you open Komga at in a browser, for example http://komga.local:25600."
        case .stump:
            return "The address you open Stump at in a browser, for example http://stump.local:10801."
        case .suwayomi:
            return "The address you open Suwayomi at in a browser, for example http://suwayomi.local:4567."
        case .opds:
            return "The catalog URL, for example http://books.local:8083/opds. Just the address works for most servers, Calibre-Web included."
        case .calibre:
            return "Calibre's content server, for example http://calibre.local:8080 (Connect/share → Start Content server). For Calibre-Web, choose OPDS."
        case .folder:
            return "The folder's WebDAV address on your NAS, for example https://nas.local:5006/manga. Each folder in it becomes a library or a series."
        case .freeLibrary:
            return ""
        }
    }

    /// Path suffixes that point at a server's API rather than the server.
    static func servicePaths(for kind: ServerKind) -> [[String]] {
        switch kind {
        case .kavita: return [["api", "opds"], ["api"]]
        case .suwayomi: return [["api", "graphql"], ["api", "v1"], ["api"]]
        case .komga: return [["api", "v1"], ["api", "v2"], ["api"]]
        case .stump: return [["api", "graphql"], ["api", "v2"], ["api"], ["opds", "v1.2", "catalog"], ["opds", "v2.0", "catalog"]]
        case .calibre: return [["ajax"], ["opds"]]
        case .opds, .freeLibrary, .folder: return []
        }
    }

    static func droppingServicePath(_ url: URL, kind: ServerKind) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        let parts = components.path.split(separator: "/").map { $0.lowercased() }
        for suffix in servicePaths(for: kind) where parts.count >= suffix.count && Array(parts.suffix(suffix.count)) == suffix {
            let kept = components.path.split(separator: "/").dropLast(suffix.count)
            components.path = kept.isEmpty ? "" : "/" + kept.joined(separator: "/")
            return components.url ?? url
        }
        return url
    }

    /// True when `resolvedURL` drops an API path from the typed address.
    static func trimmedServicePath(_ address: String, kind: ServerKind) -> Bool {
        guard let url = normalizedURL(address, keepQuery: kind == .opds) else { return false }
        return droppingServicePath(url, kind: kind) != url
    }

    /// Why the form can't be saved yet, or nil when it can.
    public var validationMessage: String? {
        if address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return kind == .folder ? "Choose a folder, or enter a WebDAV address." : "Enter the server address."
        }
        guard resolvedURL != nil else { return "That doesn't look like a web address." }
        for (index, other) in alternateAddresses.enumerated()
        where !other.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && parseAddress(other) == nil {
            return "Address \(index + 2) doesn't look like a web address."
        }
        if usesKavitaPassword {
            if keepsExistingLogin { return nil }
            if username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Enter your Kavita username." }
            if password.isEmpty { return "Enter your Kavita password." }
            return nil
        }
        if kind == .kavita, resolvedAPIKey.isEmpty { return "Enter the API key from Kavita → User Settings → 3rd Party Clients, or use the full OPDS URL as the address." }
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind == .suwayomi || kind == .opds || kind == .calibre, user.isEmpty != password.isEmpty { return "Enter both a username and a password, or neither." }
        if kind == .komga {
            if komgaMethod == .apiKey, resolvedAPIKey.isEmpty { return "Enter the API key from Komga → Account Settings → API Keys." }
            if komgaMethod == .password, user.isEmpty || password.isEmpty { return "Enter both your Komga email and password." }
        }
        if kind == .stump {
            if komgaMethod == .apiKey, resolvedAPIKey.isEmpty { return "Enter the API key from Stump → Settings → API Keys." }
            if komgaMethod == .password, user.isEmpty || password.isEmpty { return "Enter both your Stump username and password." }
        }
        return nil
    }

    public var isValid: Bool { validationMessage == nil }

    /// The name to save: what was typed, or the server's host name.
    public var resolvedName: String {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { return typed }
        if let url = resolvedURL, url.isFileURL {
            return url == LocalFolderAccess.onThisDeviceURL ? LocalFolderAccess.onThisDeviceName : url.lastPathComponent
        }
        return resolvedURL?.host ?? kind.displayName
    }

    /// The login to save. Nil for a Kavita password login that still has
    /// to sign in (`needsKavitaSignIn`). When the address moved, a saved
    /// key or password the form still holds unchanged is dropped: it would
    /// go to whoever runs the new address during the test. Typing it again
    /// sends it.
    public var credential: ServerCredential? {
        guard let login = formCredential else { return nil }
        guard let existing, let existingAddress,
              resolvedURL.map({ SyncRemap.sameAddress($0, existingAddress) }) != true else { return login }
        let keepsKey = login.apiKey?.isEmpty == false && login.apiKey == existing.apiKey
        let keepsPassword = login.password?.isEmpty == false && login.password == existing.password
        return keepsKey || keepsPassword ? nil : login
    }

    private var formCredential: ServerCredential? {
        switch kind {
        case .kavita:
            if usesKavitaPassword { return keepsExistingLogin ? existing : nil }
            let key = resolvedAPIKey
            guard !key.isEmpty else { return nil }
            // Keep the known owner of an unchanged key.
            return ServerCredential(apiKey: key, username: existing?.apiKey == key ? existing?.username : nil)
        case .suwayomi:
            let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !user.isEmpty else { return nil }
            let unchanged = existing?.username == user && existing?.password == password
            return ServerCredential(username: user, password: password,
                                    suwayomiLogin: unchanged ? existing?.suwayomiLogin : nil)
        case .opds, .calibre, .folder:
            let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
            return user.isEmpty ? nil : ServerCredential(username: user, password: password)
        case .komga, .stump:
            // Only the chosen method counts; the other's fields are hidden.
            if komgaMethod == .apiKey {
                let key = resolvedAPIKey
                return key.isEmpty ? nil : ServerCredential(apiKey: key)
            }
            let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
            return user.isEmpty ? nil : ServerCredential(username: user, password: password)
        case .freeLibrary:
            return nil
        }
    }

    /// The config to save. Pass the existing id when editing.
    public func config(id: UUID = UUID()) -> ServerConfig? {
        guard isValid, let url = resolvedURL else { return nil }
        return ServerConfig(id: id, kind: kind, name: resolvedName, baseURL: url, alternateURLs: resolvedAlternateURLs)
    }

    /// Parses a typed address. Accepts `host`, `host:port`, or a full URL.
    /// OPDS catalog URLs keep their query (`keepQuery`).
    public static func normalizedURL(_ string: String, keepQuery: Bool = false) -> URL? {
        var s = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.contains(" ") else { return nil }
        if !s.contains("://") { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        guard var components = URLComponents(string: s),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else { return nil }
        components.scheme = scheme
        if !keepQuery { components.query = nil }
        components.fragment = nil
        return components.url
    }
}

public extension AppState {
    /// Profiles that write their reading progress to a server.
    func profilesSyncing(to server: UUID) -> [Profile] {
        profiles.filter { serverSettings(profile: $0.id, server: server).syncProgressToServer }
    }

    /// The one profile whose progress syncs with a server that keeps a
    /// single progress for everyone (Suwayomi); the first in profile order
    /// if several still do.
    func progressOwner(of server: UUID) -> UUID? { profilesSyncing(to: server).first?.id }

    /// Makes `owner` the only profile syncing progress with `server`, or
    /// none with nil. The others keep their progress in the app.
    mutating func setProgressOwner(_ owner: UUID?, server: UUID) {
        for profile in profiles {
            var settings = serverSettings(profile: profile.id, server: server)
            guard settings.syncProgressToServer != (profile.id == owner) else { continue }
            settings.syncProgressToServer = profile.id == owner
            setServerSettings(settings, profile: profile.id, server: server)
        }
    }

    /// A name for a new profile that isn't taken yet: "Profile 2", "Profile 3"...
    func nextProfileName() -> String {
        let taken = Set(profiles.map { $0.name.lowercased() })
        var n = profiles.count + 1
        while taken.contains("profile \(n)") { n += 1 }
        return "Profile \(n)"
    }
}

/// Avatar choices for the profile editor (SF Symbol names). The app maps
/// `Profile.colorIndex` onto its own color palette.
public enum ProfileAvatars {
    public static let symbols: [String] = [
        "person.fill", "face.smiling", "star.fill", "heart.fill", "bolt.fill", "flame.fill",
        "leaf.fill", "moon.fill", "sun.max.fill", "cloud.fill", "pawprint.fill", "hare.fill",
        "tortoise.fill", "bird.fill", "fish.fill", "gamecontroller.fill", "book.fill", "crown.fill",
    ]
    public static let colorCount = 8
}
