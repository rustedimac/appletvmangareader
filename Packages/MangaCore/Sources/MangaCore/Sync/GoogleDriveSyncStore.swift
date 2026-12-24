import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// `SyncStore` on the hidden app folder (`appDataFolder`) of the person's
/// Google Drive, over plain HTTPS.
///
/// - One gzipped `SyncDeviceFile` per device. A device writes only its own,
///   with everything it has merged, and reads everyone's, so saves never
///   conflict.
/// - The change token is the version of each file last read. Files are kept in
///   Caches, so only changed ones are downloaded; one that is missing there is
///   downloaded again.
/// - Every sign-in starts with `SyncEngine.startAsNewDevice(host:)`, so a file only
///   ever has one writer.
/// - Never signs in: `accessToken` gives a token that allows `drive.appdata`,
///   or nil when nobody is signed in. Never revoke that access to sign out:
///   Google then signs out all of the person's devices.
///
/// Once this device's own file is deleted from Drive (or, if it never had
/// anything to upload, every file it read), each sync throws
/// `.syncedDataDeleted` until `reset()`.
public actor GoogleDriveSyncStore: SyncStore {
    public nonisolated let serviceName = "Google Drive"
    /// One upload per sync: every save writes the whole file.
    public nonisolated let batchSize = Int.max
    public static let fileKey = "mangareader.sync.drive.v1"

    /// What this device knows about the folder, kept in the `KeyValueStore`: a
    /// device that forgot it would upload everything again after the synced
    /// data was deleted.
    struct Saved: Codable, Equatable {
        enum State: String, Codable {
            /// Drive may or may not have the file (it can't without an `id`).
            case unconfirmed
            case saved
            case deleted
        }
        /// This device's own file.
        var id: String?
        var account: String?
        var state = State.unconfirmed
        /// Files read while this device had none of its own. If all of them are
        /// gone the data was deleted; if there never were any, the folder was
        /// always empty.
        var read: [String] = []

        init(account: String?) { self.account = account }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = c.tolerant(.id)
            account = c.tolerant(.account)
            state = c.tolerant(.state, default: id == nil ? .unconfirmed : .saved)
            read = c.tolerantArray(.read)
        }
    }

    private struct DriveFile: Decodable {
        var id: String
        var name: String?
        var version: String
        var number: Int { Int(version) ?? 0 }
    }

    /// An answer that isn't a success.
    private struct Refusal: Error {
        var status: Int
        var reason: String

        init(status: Int, body: Data) {
            self.status = status
            let error = ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?["error"]
            let details = (error as? [String: Any])?["errors"] as? [[String: Any]]
            reason = error as? String ?? details?.first?["reason"] as? String ?? ""
        }
    }

    private var deviceID: String
    private let keyValue: KeyValueStore
    private let transport: HTTPTransport
    private let cacheURL: URL
    private let accessToken: @Sendable () async throws -> String?
    private var account: String?
    /// Every file's version as of the last fetch.
    private var versions: [String: Int]?

    /// `deviceID`: the journal's.
    public init(deviceID: String, keyValue: KeyValueStore, transport: HTTPTransport = URLSessionTransport(), cacheURL: URL? = nil,
                accessToken: @escaping @Sendable () async throws -> String?) {
        self.deviceID = deviceID
        self.keyValue = keyValue
        self.transport = transport
        self.cacheURL = cacheURL ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GoogleDriveSync")
        self.accessToken = accessToken
    }

    private static let filePrefix = "ato-sync-"
    private var fileName: String { "\(Self.filePrefix)\(deviceID).json.gz" }

    private var saved: Saved {
        get { keyValue.data(forKey: Self.fileKey).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved(account: account) }
        set { keyValue.set(try? JSONEncoder().encode(newValue), forKey: Self.fileKey) }
    }

    // MARK: SyncStore

    public func accountStatus() async throws -> SyncAccountStatus {
        struct About: Decodable {
            struct User: Decodable { var permissionId: String }
            var user: User
        }
        return try await mapped {
            guard try await accessToken() != nil else { return .noAccount }
            let id = try await get(About.self, "drive/v3/about", ["fields": "user(permissionId)"]).user.permissionId
            if saved.account != id { forget() }
            account = id
            if saved.state == .deleted { throw SyncStoreError.syncedDataDeleted }
            return .available(userID: id)
        }
    }

    public func prepare() async throws {}

    public func reset() async { forget() }

    /// Its old file stays: the device this one was copied from may still use it.
    /// shortcut: old files are never removed, so each sign-in adds one to read;
    /// clean up once a file can be known to hold nothing the others don't.
    public func startAsNewDevice(_ deviceID: String) async {
        self.deviceID = deviceID
        forget()
    }

    private func forget() {
        keyValue.set(nil, forKey: Self.fileKey)
        versions = nil
        try? FileManager.default.removeItem(at: cacheURL)
    }

    public func fetchChanges(since token: Data?) async throws -> SyncChangeBatch {
        try await mapped {
            let read = token.flatMap { try? JSONDecoder().decode([String: Int].self, from: $0) } ?? [:]
            let (listed, serverTime) = try await list()
            // The list can be out of date: a file missing from it, or listed
            // with an older version than was already read, stays as it was.
            var current = read.merging(listed.map { ($0.id, $0.number) }, uniquingKeysWith: max)
            if let mine = try await ownFile(in: listed) { current[mine.id] = max(mine.number, current[mine.id] ?? 0) }
            if saved.state != .saved {
                let before = saved.read
                if !before.isEmpty, !listed.contains(where: { before.contains($0.id) }), try await areDeleted(before) {
                    saved.state = .deleted
                    throw SyncStoreError.syncedDataDeleted
                }
                let all = Set(before).union(current.keys).sorted()
                if all != before { saved.read = all }
            }
            let kept = cachedVersions()
            for id in current.keys { current[id] = max(current[id] ?? 0, kept[id]?.max() ?? 0) }
            for (id, numbers) in kept {
                for number in numbers where current[id] == nil || number < read[id] ?? 0 {
                    try? FileManager.default.removeItem(at: cached(id, number))
                }
            }

            var files: [String: [String: SyncRecord]] = [:]
            var changed: Set<String> = []
            // A file missing from Caches counts as unread: the list may be older
            // than what the download gives, so its version proves nothing.
            for (id, number) in current where read[id] != number || kept[id]?.contains(number) != true {
                let before = read[id].flatMap { cachedContents(id, $0) }
                files[id] = try await contents(id, number)
                changed.formUnion((files[id] ?? [:]).filter { before?[$0.key] != $0.value }.keys)
            }
            if !changed.isEmpty {
                for (id, number) in current where files[id] == nil { files[id] = try await contents(id, number) }
                current = current.filter { files[$0.key] != nil }
            }
            versions = current
            return SyncChangeBatch(records: files.values.flatMap { $0.filter { changed.contains($0.key) }.values },
                                   token: try JSONEncoder().encode(current), serverTime: serverTime)
        }
    }

    /// Saves this device's file again, whole: everything read so far with
    /// `records` merged in.
    public func save(_ records: [SyncRecord]) async throws -> [String: SyncSaveOutcome] {
        guard !records.isEmpty else { return [:] }
        if versions == nil { _ = try await fetchChanges(since: nil) }
        return try await mapped {
            var all = Dictionary(grouping: records, by: \.key)
            for (id, number) in versions ?? [:] {
                for (key, record) in try await contents(id, number) ?? [:] { all[key, default: []].append(record) }
            }
            let merged = all.values.compactMap { SyncMerge.merge($0) }.sorted { $0.key < $1.key }
            let data = try Gzip.compress(SyncDeviceFile.data(merged, device: deviceID))
            let file = try await upload(data)
            versions?[file.id] = file.number
            cache(data, file.id, file.number)
            return Dictionary(records.map { ($0.key, .saved($0)) }, uniquingKeysWith: { _, last in last })
        }
    }

    // MARK: This device's file

    /// Its listing. Asked for by ID when the list lacks it: only that answer
    /// says it's deleted.
    private func ownFile(in listed: [DriveFile]) async throws -> DriveFile? {
        let id = saved.id
        let mine = id == nil ? listed.filter { $0.name == fileName }.min { $0.id < $1.id } : listed.first { $0.id == id }
        if let mine {
            saveFile(mine.id, .saved)
            return mine
        }
        guard let id, saved.state == .saved else { return nil }
        return try await deletedIfMissing { try await info(id) }
    }

    private func saveFile(_ id: String, _ state: Saved.State) {
        var new = saved
        new.id = id
        new.state = state
        if new != saved { saved = new }
    }

    private func info(_ id: String) async throws -> DriveFile {
        try await get(DriveFile.self, "drive/v3/files/\(id)", ["fields": "id,version"])
    }

    private func areDeleted(_ ids: [String]) async throws -> Bool {
        for id in ids {
            do {
                _ = try await info(id)
                return false
            } catch let refusal as Refusal where refusal.status == 404 {}
        }
        return true
    }

    private func deletedIfMissing<T>(_ request: () async throws -> T) async throws -> T {
        do {
            return try await request()
        } catch let refusal as Refusal where refusal.status == 404 {
            saved.state = .deleted
            throw SyncStoreError.syncedDataDeleted
        }
    }

    /// The ID comes first and is saved before the file is created with it, so
    /// trying again after a lost answer can't make a second file.
    /// shortcut: Google's simple uploads are meant for files up to 5 MB; use a
    /// resumable upload if gzipped libraries get that big.
    private func upload(_ data: Data) async throws -> DriveFile {
        struct IDs: Decodable { var ids: [String] }
        let id: String
        if let known = saved.id {
            id = known
        } else {
            let ids = try await get(IDs.self, "drive/v3/files/generateIds", ["space": "appDataFolder", "count": "1"]).ids
            guard let new = ids.first else { throw SyncStoreError.other("Google Drive gave no file ID.") }
            id = new
            saveFile(id, .unconfirmed)
        }
        let path = "upload/drive/v3/files", type = "application/gzip"
        if saved.state == .unconfirmed {
            let boundary = UUID().uuidString
            let about = try JSONSerialization.data(withJSONObject: ["id": id, "name": fileName, "parents": ["appDataFolder"], "mimeType": type])
            let body = Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8) + about
                + Data("\r\n--\(boundary)\r\nContent-Type: \(type)\r\n\r\n".utf8) + data + Data("\r\n--\(boundary)--\r\n".utf8)
            do {
                let answer = try await send("POST", path, ["uploadType": "multipart", "fields": "id,version"],
                                            body: body, type: "multipart/related; boundary=\(boundary)").data
                saveFile(id, .saved)
                return try JSONDecoder().decode(DriveFile.self, from: answer)
            } catch let refusal as Refusal where refusal.status == 409 {
                saveFile(id, .saved) // an earlier try got through
            }
        }
        return try await deletedIfMissing {
            let answer = try await send("PATCH", "\(path)/\(id)", ["uploadType": "media", "fields": "id,version"], body: data, type: type).data
            return try JSONDecoder().decode(DriveFile.self, from: answer)
        }
    }

    // MARK: Files

    private func list() async throws -> (files: [DriveFile], serverTime: Date?) {
        struct Page: Decodable { var files: [DriveFile]; var nextPageToken: String? }
        var files: [DriveFile] = [], next: String?, serverTime: Date?
        repeat {
            var query = ["spaces": "appDataFolder", "pageSize": "1000", "fields": "nextPageToken,files(id,name,version)"]
            query["pageToken"] = next
            let answer = try await send("GET", "drive/v3/files", query)
            let page = try JSONDecoder().decode(Page.self, from: answer.data)
            files += page.files.filter { $0.name?.hasPrefix(Self.filePrefix) == true }
            next = page.nextPageToken
            serverTime = answer.response.value(forHTTPHeaderField: "Date").flatMap(Self.httpDate.date)
        } while next != nil
        return (files, serverTime)
    }

    private static let httpDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f
    }()

    /// A file's records by key, from Caches or Drive. Nil when another
    /// device's file is gone.
    private func contents(_ id: String, _ number: Int) async throws -> [String: SyncRecord]? {
        if let records = cachedContents(id, number) { return records }
        let request = { try await self.send("GET", "drive/v3/files/\(id)", ["alt": "media"]).data }
        let data: Data
        if id == saved.id {
            data = try await deletedIfMissing(request)
        } else {
            do { data = try await request() } catch let refusal as Refusal where refusal.status == 404 { return nil }
        }
        let records = try Self.records(in: data)
        cache(data, id, number)
        return records
    }

    private static func records(in data: Data) throws -> [String: SyncRecord] {
        Dictionary(try SyncDeviceFile.records(in: Gzip.decompress(data)).map { ($0.key, $0) },
                   uniquingKeysWith: { SyncMerge.merge($0, $1) })
    }

    private func cached(_ id: String, _ number: Int) -> URL { cacheURL.appendingPathComponent("\(id).\(number)") }

    private func cachedContents(_ id: String, _ number: Int) -> [String: SyncRecord]? {
        (try? Data(contentsOf: cached(id, number))).flatMap { try? Self.records(in: $0) }
    }

    private func cache(_ data: Data, _ id: String, _ number: Int) {
        try? FileManager.default.createDirectory(at: cacheURL, withIntermediateDirectories: true)
        try? data.write(to: cached(id, number), options: .atomic)
    }

    private func cachedVersions() -> [String: [Int]] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: cacheURL.path)) ?? []
        return names.reduce(into: [:]) { found, name in
            let parts = name.split(separator: ".")
            if parts.count == 2, let number = Int(parts[1]) { found[String(parts[0]), default: []].append(number) }
        }
    }

    // MARK: Requests

    private func get<T: Decodable>(_ type: T.Type, _ path: String, _ query: [String: String]) async throws -> T {
        try JSONDecoder().decode(type, from: await send("GET", path, query).data)
    }

    private func send(_ method: String, _ path: String, _ query: [String: String], body: Data? = nil,
                      type: String? = nil) async throws -> (data: Data, response: HTTPURLResponse) {
        guard let token = try await accessToken() else { throw SyncStoreError.notSignedIn }
        var address = URLComponents(string: "https://www.googleapis.com/\(path)")!
        address.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: address.url!, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let type { request.setValue(type, forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else { throw Refusal(status: response.statusCode, body: data) }
        return (data, response)
    }

    // MARK: Errors

    private func mapped<T>(_ work: () async throws -> T) async throws -> T {
        do { return try await work() } catch { throw Self.map(error) }
    }

    static func map(_ error: Error) -> SyncStoreError {
        switch error {
        case let error as SyncStoreError: return error
        case let refusal as Refusal: return map(refusal)
        // From `accessToken`, when it renews the token over HTTP.
        case MangaError.unauthorized: return .notSignedIn
        case MangaError.http(let status, let body): return map(Refusal(status: status, body: Data(body.utf8)))
        case is URLError: return .network
        case SyncDeviceFile.ReadError.newerVersion:
            return .other("Another device syncs with a newer version of the app. Update this one to sync with Google Drive.")
        case is SyncDeviceFile.ReadError, is Gzip.Failure, is ZipArchive.ZipError:
            return .other("A sync file in Google Drive is damaged. Nothing was changed.")
        default: return .other(error.localizedDescription)
        }
    }

    private static func map(_ refusal: Refusal) -> SyncStoreError {
        switch (refusal.status, refusal.reason) {
        case (401, _), (400, "invalid_grant"), (403, "insufficientPermissions"): return .notSignedIn
        case (403, "storageQuotaExceeded"): return .quotaExceeded
        case (403, "rateLimitExceeded"), (403, "userRateLimitExceeded"), (408, _), (429, _), (500..., _): return .network
        default: return .other("Google Drive didn't accept the request (\(refusal.status) \(refusal.reason)).")
        }
    }
}
