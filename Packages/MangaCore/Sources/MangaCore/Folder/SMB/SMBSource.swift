import Foundation
#if canImport(Network)
import Network
#endif

/// `smb://server[:port]/share[/folder…]`, split into what SMB needs.
struct SMBAddress: Equatable, Sendable {
    var host: String
    var port: Int
    var share: String
    /// The folder inside the share, "\"-separated, "" for the share itself.
    var base: String

    init(_ url: URL) throws {
        guard url.scheme?.lowercased() == "smb", let host = url.host, !host.isEmpty else {
            throw FolderError("Use an address like smb://server/share.")
        }
        let parts = url.path.split(separator: "/").map { String($0).removingPercentEncoding ?? String($0) }
        guard let share = parts.first, !share.isEmpty else {
            throw FolderError("Add the share's name to the address: smb://\(host)/share.")
        }
        self.host = host
        self.port = url.port ?? 445
        self.share = share
        self.base = parts.dropFirst().joined(separator: "\\")
    }

    /// The share-relative SMB path for a folder-source path ("a/b").
    func smbPath(_ path: String) -> String {
        let sub = path.split(separator: "/").joined(separator: "\\")
        if base.isEmpty { return sub }
        return sub.isEmpty ? base : base + "\\" + sub
    }
}

/// A Windows, NAS or Mac share read over SMB 2 (docs/FOLDERS.md). Keeps one
/// connection and opens a new one when the old one drops.
struct SMBSource: FolderSource {
    typealias Connector = @Sendable (_ host: String, _ port: Int) async throws -> SMBStream

    let address: SMBAddress
    private let connection: Connection

    /// - idleCheck: a connection unused this long is checked with an ECHO
    ///   (answer within `idleCheckTimeout`) before the next request.
    init(address: SMBAddress, username: String, password: String,
         idleCheck: TimeInterval = 30, idleCheckTimeout: TimeInterval = 4, connector: @escaping Connector) {
        self.address = address
        connection = Connection(address: address, username: username, password: password,
                                idleCheck: idleCheck, idleCheckTimeout: idleCheckTimeout, connector: connector)
    }

    func list(_ path: String) async throws -> [FolderEntry] {
        let items = try await connection.run { try await $0.list(address.smbPath(path)) }
        return items.map { item in
            FolderEntry(name: item.name, path: FolderPath.join(path, item.name), isDirectory: item.isDirectory,
                        size: item.isDirectory ? nil : item.size, modified: item.modified)
        }
    }

    func read(_ path: String, range: Range<Int>?) async throws -> Data {
        try await connection.run { try await $0.read(address.smbPath(path), range: range, limit: LocalArchiveCache.maxArchiveBytes) }
    }

    func size(of path: String) async throws -> Int {
        try await connection.run { try await $0.size(of: address.smbPath(path)) }
    }

    /// Writes the file to `file` 1 MB at a time, never holding the book in
    /// memory, so there's no size cap. A dropped connection picks up where
    /// it stopped on the new one. Other requests (covers, listings) go in
    /// between the pieces.
    func download(_ path: String, to file: URL) async throws {
        try? FileManager.default.removeItem(at: file)
        guard FileManager.default.createFile(atPath: file.path, contents: nil) else {
            throw FolderError("Couldn't make a file for the download.")
        }
        let out = try FileHandle(forWritingTo: file)
        defer { try? out.close() }
        let progress = DownloadProgress.current
        let written = ByteCount()
        let smbPath = address.smbPath(path)
        do {
            try await connection.run { client in
                let total = try await client.size(of: smbPath)
                guard written.value < total else { return }
                try await client.read(smbPath, range: written.value..<total) { piece in
                    try out.write(contentsOf: piece)
                    written.add(piece.count)
                    progress?.report(received: Int64(written.value), expected: Int64(total))
                }
            }
        } catch {
            try? out.close()
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    /// The live client (tests).
    func connectionForTests() async throws -> SMB2Client {
        try await connection.run { $0 }
    }

    /// Whether a login was given but the server let it in as its guest
    /// account instead (Samba's "map to guest = bad user" does this for a
    /// wrong password), so the share may show less than expected.
    func signedInAsGuestDespiteLogin() async throws -> Bool {
        guard !connection.username.isEmpty else { return false }
        return try await connection.run { await $0.isGuest }
    }

    /// The live client, made on first use and again after a drop.
    actor Connection {
        let address: SMBAddress
        let username: String
        let password: String
        let connector: Connector
        let idleCheck: TimeInterval
        let idleCheckTimeout: TimeInterval
        private var client: SMB2Client?

        init(address: SMBAddress, username: String, password: String,
             idleCheck: TimeInterval, idleCheckTimeout: TimeInterval, connector: @escaping Connector) {
            self.address = address
            self.username = username
            self.password = password
            self.idleCheck = idleCheck
            self.idleCheckTimeout = idleCheckTimeout
            self.connector = connector
        }

        func run<T: Sendable>(_ body: @Sendable (SMB2Client) async throws -> T) async throws -> T {
            for attempt in 0..<2 {
                let current = try await live()
                do {
                    return try await body(current)
                } catch is SMBConnectionLost {
                    if client === current { client = nil }
                    if attempt == 1 { break }
                }
            }
            throw FolderError("Lost the connection to \(address.host). Check that the server is on and reachable.",
                              isUnanswered: true)
        }

        private func live() async throws -> SMB2Client {
            if let current = client {
                // After sleep or a network change the old connection can
                // look open and never answer; find out in a few seconds,
                // not after the 20 s read timeout.
                guard Date().timeIntervalSince(await current.lastReply) > idleCheck else { return current }
                if await current.isAlive(timeout: idleCheckTimeout) { return current }
                if client === current { client = nil }
            }
            let stream: SMBStream
            do {
                stream = try await connector(address.host, address.port)
            } catch let error as FolderError {
                throw error
            } catch {
                throw FolderError("Couldn't reach \(address.host) on port \(address.port). Check the address and that file sharing (SMB) is on.",
                                  isUnanswered: true)
            }
            let made = SMB2Client(host: address.host, share: address.share, username: username, password: password, stream: stream)
            do {
                try await made.connect()
            } catch is SMBConnectionLost {
                throw FolderError("\(address.host) closed the connection while signing in. Check that it allows SMB 2.",
                                  isUnanswered: true)
            }
            client = made
            return made
        }
    }
}

#if canImport(Network)
/// TCP to an SMB server with Network.framework, with a timeout on every wait.
final class NWSMBStream: SMBStream, @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "smb.stream")
    static let timeout: TimeInterval = 20
    #if os(tvOS)
    static let localNetworkDenied = FolderError(
        "\(AppName.written) isn't allowed to use the local network. Turn it on in Settings → General → Privacy & Security → Local Network.")
    #elseif targetEnvironment(macCatalyst)
    static let localNetworkDenied = FolderError(
        "\(AppName.written) isn't allowed to use the local network. Turn it on in System Settings → Privacy & Security → Local Network.")
    #else
    static let localNetworkDenied = FolderError(
        "\(AppName.written) isn't allowed to use the local network. Turn it on in Settings → Privacy & Security → Local Network.")
    #endif

    private init(_ connection: NWConnection) { self.connection = connection }

    static func connect(host: String, port: Int) async throws -> SMBStream {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { throw FolderError("Bad port \(port).") }
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 10
        tcp.noDelay = true
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: NWParameters(tls: nil, tcp: tcp))
        let stream = NWSMBStream(connection)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let once = Once()
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    once.run { continuation.resume() }
                case .failed(let error), .waiting(let error):
                    once.run {
                        let denied = connection.currentPath?.unsatisfiedReason == .localNetworkDenied
                        connection.cancel()
                        continuation.resume(throwing: denied ? Self.localNetworkDenied : error)
                    }
                case .cancelled:
                    once.run { continuation.resume(throwing: SMBConnectionLost()) }
                default:
                    break
                }
            }
            connection.start(queue: stream.queue)
            stream.queue.asyncAfter(deadline: .now() + timeout) {
                once.run {
                    connection.cancel()
                    continuation.resume(throwing: SMBConnectionLost())
                }
            }
        }
        return stream
    }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    func receive(exactly count: Int) async throws -> Data {
        guard count > 0 else { return Data() }
        var out = Data()
        out.reserveCapacity(count)
        while out.count < count {
            let piece: Data = try await withCheckedThrowingContinuation { continuation in
                let once = Once()
                connection.receive(minimumIncompleteLength: 1, maximumLength: count - out.count) { data, _, isComplete, error in
                    once.run {
                        if let data, !data.isEmpty {
                            continuation.resume(returning: data)
                        } else if let error {
                            continuation.resume(throwing: error)
                        } else {
                            _ = isComplete
                            continuation.resume(throwing: SMBConnectionLost())
                        }
                    }
                }
                queue.asyncAfter(deadline: .now() + Self.timeout) { [connection] in
                    once.run {
                        connection.cancel()
                        continuation.resume(throwing: SMBConnectionLost())
                    }
                }
            }
            out.append(piece)
        }
        return out
    }

    func close() { connection.cancel() }

    /// Runs its block the first time only (a continuation resumes once).
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false

        func run(_ body: () -> Void) {
            lock.lock()
            let first = !done
            done = true
            lock.unlock()
            if first { body() }
        }
    }
}
#endif

/// Bytes written so far by a download, shared with the reconnect retry.
private final class ByteCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
    func add(_ n: Int) { lock.lock(); count += n; lock.unlock() }
}
