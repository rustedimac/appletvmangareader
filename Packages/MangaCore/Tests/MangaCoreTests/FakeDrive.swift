import Foundation
@testable import MangaCore

/// Google Drive's hidden app folder in memory, answering the requests
/// `GoogleDriveSyncStore` makes the way Google does. Several accounts, no
/// network.
final class FakeDrive: HTTPTransport, TestCloud, @unchecked Sendable {
    struct File { var name: String; var version: Int; var content: Data }

    private let lock = NSRecursiveLock()
    private var accounts: [String: [String: File]] = [:]
    private var account: String? = "user-1"
    private var number = 0
    /// Each request as "GET drive/v3/files".
    private(set) var requests: [String] = []

    var failure: SyncStoreError?
    var saveFailure: SyncStoreError?
    var serverTime: Date?
    var beforeSave: (() -> Void)?
    /// Runs once, during the next download.
    var duringDownload: (() -> Void)?
    /// The next upload arrives, but its answer doesn't.
    var losesNextAnswer = false
    /// What the list shows instead of the files as they are.
    var staleList: [String: File]?
    /// Splits the list into pages of this many files.
    var pageSize = 1000

    var files: [String: File] {
        get { locked { account.flatMap { accounts[$0] } ?? [:] } }
        set { locked { if let account { accounts[account] = newValue } } }
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        return try body()
    }

    // MARK: TestCloud

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FakeDrive-\(UUID().uuidString)")
    private var keyValues: [String: InMemoryKeyValueStore] = [:]

    deinit { try? FileManager.default.removeItem(at: folder) }

    func cacheURL(_ deviceID: String) -> URL { folder.appendingPathComponent(deviceID) }

    /// The same device again keeps its saved values and Caches, like a relaunch.
    func store(deviceID: String) -> any SyncStore {
        let keyValue = locked { () -> InMemoryKeyValueStore in
            let kept = keyValues[deviceID] ?? InMemoryKeyValueStore()
            keyValues[deviceID] = kept
            return kept
        }
        return store(deviceID, keyValue, cacheURL(deviceID))
    }

    /// Another phone set up from `deviceID`'s backup: its saved values, not its Caches.
    func copiedStore(of deviceID: String) -> any SyncStore {
        let copy = InMemoryKeyValueStore()
        copy.set(locked { keyValues[deviceID] }?.data(forKey: GoogleDriveSyncStore.fileKey), forKey: GoogleDriveSyncStore.fileKey)
        return store(deviceID, copy, cacheURL("\(deviceID)-copy"))
    }

    private func store(_ deviceID: String, _ keyValue: KeyValueStore, _ caches: URL) -> GoogleDriveSyncStore {
        GoogleDriveSyncStore(deviceID: deviceID, keyValue: keyValue, transport: self, cacheURL: caches) { [unowned self] in
            self.locked { self.account.map { "token-\($0)" } }
        }
    }

    var status: SyncAccountStatus {
        get { locked { account.map { .available(userID: $0) } ?? .noAccount } }
        set { locked { if case .available(let id) = newValue { account = id } else { account = nil } } }
    }

    var all: [SyncRecord] {
        Dictionary(grouping: files.values.flatMap { try! Self.records($0.content) }, by: \.key)
            .compactMap { SyncMerge.merge($0.value) }.sorted { $0.key < $1.key }
    }

    static func records(_ content: Data) throws -> [SyncRecord] { try SyncDeviceFile.records(in: Gzip.decompress(content)) }

    /// Into the file of a device that has no store here.
    func put(_ record: SyncRecord) {
        locked {
            let id = "other-\(record.deviceID)"
            let before = files[id].map { try! Self.records($0.content) } ?? []
            putFile(id, try! SyncDeviceFile.data(before.filter { $0.key != record.key } + [record], device: record.deviceID))
        }
    }

    /// `json`: a whole device file, not gzipped.
    func putFile(_ id: String, _ json: Data) {
        locked {
            number += 1
            files[id] = File(name: "ato-sync-\(id).json.gz", version: number, content: try! Gzip.compress(json))
        }
    }

    func wipe() { files = [:] }

    /// Drive's tokens don't expire; what goes missing is a device's Caches.
    func expireTokens() { try? FileManager.default.removeItem(at: folder) }

    /// The file `deviceID` wrote.
    func file(of deviceID: String) -> (id: String, file: File)? {
        files.first { $0.value.name == "ato-sync-\(deviceID).json.gz" }.map { ($0.key, $0.value) }
    }

    func count(_ request: String) -> Int { locked { requests.filter { $0.hasPrefix(request) }.count } }
    /// Accepted or not.
    var uploads: Int { count("POST upload") + count("PATCH upload") }
    var downloads: Int { count("GET media") }

    // MARK: HTTPTransport

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!, method = request.httpMethod ?? "GET"
        let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        let path = String(url.path.dropFirst()), isUpload = path.hasPrefix("upload/")
        locked { requests.append("\(method) \(query["alt"] ?? path)") }
        if isUpload, let hook = beforeSave {
            beforeSave = nil
            hook()
        }
        if query["alt"] == "media", let hook = duringDownload {
            duringDownload = nil
            hook()
        }
        if let failure = failure ?? (isUpload ? saveFailure : nil) { return try refuse(failure, url) }
        return try locked {
            guard let account, request.value(forHTTPHeaderField: "Authorization") == "Bearer token-\(account)" else {
                return answer(url, 401, Self.error("authError"))
            }
            switch (method, path) {
            case ("GET", "drive/v3/about"): return answer(url, 200, ["user": ["permissionId": account]])
            case ("GET", "drive/v3/files"):
                guard query["spaces"] == "appDataFolder" else { return answer(url, 200, ["files": []]) }
                let all = (staleList ?? files).sorted { $0.key < $1.key }
                let start = Int(query["pageToken"] ?? "") ?? 0, end = min(start + pageSize, all.count)
                var page: [String: Any] = ["files": all[start..<end].map { ["id": $0.key, "name": $0.value.name, "version": String($0.value.version)] }]
                if end < all.count { page["nextPageToken"] = String(end) }
                return answer(url, 200, page)
            case ("GET", "drive/v3/files/generateIds"):
                number += 1
                return answer(url, 200, ["ids": ["file-\(number)"]])
            case ("POST", "upload/drive/v3/files"):
                let (about, content) = Self.parts(of: request)
                let id = about["id"] as! String
                guard files[id] == nil else { return answer(url, 409, Self.error("fileIdInUse")) }
                guard about["parents"] as? [String] == ["appDataFolder"] else { return answer(url, 400, Self.error("invalid")) }
                return try store(content, as: id, name: about["name"] as! String, url)
            default:
                let id = url.lastPathComponent
                guard let file = files[id] else { return answer(url, 404, Self.error("notFound")) }
                if method == "PATCH", isUpload { return try store(request.httpBody!, as: id, name: file.name, url) }
                return query["alt"] == "media" ? (file.content, response(url, 200)) : answer(url, 200, ["id": id, "version": String(file.version)])
            }
        }
    }

    private func store(_ content: Data, as id: String, name: String, _ url: URL) throws -> (Data, HTTPURLResponse) {
        number += 1
        files[id] = File(name: name, version: number, content: content)
        if losesNextAnswer {
            losesNextAnswer = false
            throw URLError(.networkConnectionLost)
        }
        return answer(url, 200, ["id": id, "version": String(number)])
    }

    private static func parts(of request: URLRequest) -> ([String: Any], Data) {
        let body = request.httpBody!, gap = Data("\r\n\r\n".utf8)
        let boundary = request.value(forHTTPHeaderField: "Content-Type")!.components(separatedBy: "boundary=")[1]
        let first = body.range(of: gap)!
        let middle = body.range(of: Data("\r\n--\(boundary)\r\n".utf8))!
        let second = body.range(of: gap, in: middle.upperBound..<body.endIndex)!
        let end = body.range(of: Data("\r\n--\(boundary)--".utf8), options: .backwards)!
        let about = try! JSONSerialization.jsonObject(with: body[first.upperBound..<middle.lowerBound]) as! [String: Any]
        return (about, Data(body[second.upperBound..<end.lowerBound]))
    }

    private func refuse(_ failure: SyncStoreError, _ url: URL) throws -> (Data, HTTPURLResponse) {
        switch failure {
        case .notSignedIn: return answer(url, 401, Self.error("authError"))
        case .quotaExceeded: return answer(url, 403, Self.error("storageQuotaExceeded"))
        default: throw URLError(.notConnectedToInternet)
        }
    }

    private static func error(_ reason: String) -> [String: Any] {
        ["error": ["errors": [["reason": reason]], "message": reason]]
    }

    private func answer(_ url: URL, _ status: Int, _ json: [String: Any]) -> (Data, HTTPURLResponse) {
        (try! JSONSerialization.data(withJSONObject: json), response(url, status))
    }

    private func response(_ url: URL, _ status: Int) -> HTTPURLResponse {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                               headerFields: serverTime.map { ["Date": f.string(from: $0)] } ?? [:])!
    }
}
