import Foundation

/// A byte stream to an SMB server (TCP port 445). The app's is
/// `NWSMBStream`; tests use their own.
protocol SMBStream: Sendable {
    func send(_ data: Data) async throws
    /// Exactly `count` bytes, or an error when the connection ends first.
    func receive(exactly count: Int) async throws -> Data
    func close()
}

/// The connection broke or the server ended the session; `SMBSource`
/// reconnects once when it sees this.
struct SMBConnectionLost: Error {}

/// A small SMB 2 client (MS-SMB2): dialects 2.0.2 and 2.1, NTLMv2 sign-in,
/// signing when the server requires it, and only what reading a share
/// needs (list a folder, read a file or part of one). One connection, one
/// share, one request on the wire at a time; operations take turns request
/// by request, so a cover or a folder listing doesn't wait for a whole
/// book to download.
///
/// SMB 3.1.1 too (MS-SMB2 3.1.4): pre-authentication integrity
/// (SHA-512), keys from SP 800-108, AES-GMAC or AES-CMAC signing, and
/// AES-128-GCM encryption for shares or servers that require it
/// (`SMB3Crypto`). SMB 3.0 and 3.0.2 aren't offered: every server that
/// speaks them also speaks 3.1.1 or 2.1.
actor SMB2Client {
    let host: String
    let share: String
    private let username: String
    private let password: String
    private let stream: SMBStream

    private var messageID: UInt64 = 0
    private var credits = 1
    private var sessionID: UInt64 = 0
    private var treeID: UInt32 = 0
    private var signingKey: Data?
    private(set) var dialect: UInt16 = 0
    private var serverRequiresSigning = false
    // SMB 3.1.1
    private var preauthHash = Data(count: 64)
    private var cipher: UInt16 = 0
    /// 1 = AES-CMAC (the default), 2 = AES-GMAC.
    private var signingAlgorithm: UInt16 = 1
    private var encryptionKey: Data?
    private var decryptionKey: Data?
    /// Every request after sign-in goes encrypted (the session or the share
    /// requires it).
    private(set) var encrypting = false
    private var largeMTU = false
    private var maxRead = 65536
    private(set) var isGuest = false
    private var connected = false

    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var connecting: Task<Void, Error>?
    /// When the server last answered.
    private(set) var lastReply = Date()

    enum Command {
        static let negotiate: UInt16 = 0
        static let sessionSetup: UInt16 = 1
        static let logoff: UInt16 = 2
        static let treeConnect: UInt16 = 3
        static let create: UInt16 = 5
        static let close: UInt16 = 6
        static let read: UInt16 = 8
        static let echo: UInt16 = 0x0D
        static let queryDirectory: UInt16 = 0x0E
    }

    enum Status {
        static let success: UInt32 = 0
        static let pending: UInt32 = 0x0000_0103
        static let noMoreFiles: UInt32 = 0x8000_0006
        static let moreProcessing: UInt32 = 0xC000_0016
        static let endOfFile: UInt32 = 0xC000_0011
        static let accessDenied: UInt32 = 0xC000_0022
        static let objectNameNotFound: UInt32 = 0xC000_0034
        static let objectPathNotFound: UInt32 = 0xC000_003A
        static let logonFailure: UInt32 = 0xC000_006D
        static let accountRestriction: UInt32 = 0xC000_006E
        static let passwordExpired: UInt32 = 0xC000_0071
        static let accountDisabled: UInt32 = 0xC000_0072
        static let notSupported: UInt32 = 0xC000_00BB
        static let badNetworkName: UInt32 = 0xC000_00CC
        static let notADirectory: UInt32 = 0xC000_0103
        static let fileIsADirectory: UInt32 = 0xC000_00BA
        static let userSessionDeleted: UInt32 = 0xC000_0203
        static let networkSessionExpired: UInt32 = 0xC000_035C
        static let networkNameDeleted: UInt32 = 0xC000_00C9
    }

    static let dialects: [UInt16] = [0x0202, 0x0210, 0x0311]
    static let aes128GCM: UInt16 = 0x0002
    static let chunk = 65536

    init(host: String, share: String, username: String, password: String, stream: SMBStream) {
        self.host = host
        self.share = share
        self.username = username
        self.password = password
        self.stream = stream
    }

    deinit { stream.close() }

    // MARK: Public operations (one at a time)

    struct Item: Equatable, Sendable {
        var name: String
        var isDirectory: Bool
        var isHidden: Bool
        var size: Int
        var modified: Date?
    }

    func connect() async throws {
        try await connectIfNeeded()
    }

    /// The folder `path` (share-relative, "\"-separated, "" = the share).
    func list(_ path: String) async throws -> [Item] {
        try await connectIfNeeded()
        let handle = try await create(path, directory: true)
        var items: [Item] = []
        do {
            var restart = true
            while let batch = try await queryDirectory(handle.id, restart: restart) {
                items += batch
                restart = false
            }
        } catch {
            try? await close(handle.id)
            throw error
        }
        try? await close(handle.id)
        return items.filter { $0.name != "." && $0.name != ".." }
    }

    func size(of path: String) async throws -> Int {
        try await connectIfNeeded()
        let handle = try await create(path, directory: false)
        try? await close(handle.id)
        return handle.size
    }

    /// The bytes of `path` in `range` (all of it when nil), clamped to the file.
    func read(_ path: String, range: Range<Int>?, limit: Int = .max) async throws -> Data {
        var out = Data()
        try await read(path, range: range, limit: limit) { piece in out.append(piece) }
        return out
    }

    /// Reads `path` in `range` (all of it when nil) piece by piece, up to
    /// 1 MB at a time, handing each to `consume`. Other operations on this
    /// client go in between the pieces.
    func read(_ path: String, range: Range<Int>?, limit: Int = .max, consume: (Data) throws -> Void) async throws {
        try await connectIfNeeded()
        let handle = try await create(path, directory: false)
        do {
            let lower = max(0, range?.lowerBound ?? 0)
            let upper = min(handle.size, range?.upperBound ?? handle.size)
            guard upper > lower else {
                try? await close(handle.id)
                return
            }
            guard upper - lower <= limit else {
                throw FolderError("This file is too big to open.")
            }
            var offset = lower
            while offset < upper {
                try Task.checkCancellation()
                let piece = try await read(handle.id, offset: offset, length: min(readSize(), upper - offset))
                if piece.isEmpty { break }
                try consume(piece)
                offset += piece.count
            }
            try? await close(handle.id)
        } catch {
            try? await close(handle.id)
            throw error
        }
    }

    /// Whether the server still answers, within `timeout` seconds: an SMB
    /// ECHO. A connection that has sat idle (the device slept, Wi-Fi
    /// changed) can look open and never answer; this finds out quickly
    /// instead of waiting out the read timeout, and closes it if so.
    func isAlive(timeout: TimeInterval) async -> Bool {
        guard connected else { return false }
        let alive = await withTaskGroup(of: Bool.self) { group in
            group.addTask { (try? await self.echo()) != nil }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                return false
            }
            let first = await group.next() ?? false
            if !first { await self.abandon() }
            group.cancelAll()
            return first
        }
        return alive
    }

    /// Closes the connection: every waiting request fails with
    /// `SMBConnectionLost`.
    func abandon() {
        connected = false
        stream.close()
    }

    private func echo() async throws {
        var w = SMBWriter()
        w.u16(4)
        w.u16(0)
        let r = try await request(Command.echo, w.data)
        guard r.status == Status.success else { throw SMBConnectionLost() }
    }

    // MARK: Serializing

    private func serialized<T>(_ body: () async throws -> T) async throws -> T {
        if busy {
            await withCheckedContinuation { waiters.append($0) }
        } else {
            busy = true
        }
        defer {
            if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
        }
        return try await body()
    }

    // MARK: Setup

    /// Negotiates, signs in and opens the share, once: operations that
    /// arrive meanwhile wait for the same attempt.
    private func connectIfNeeded() async throws {
        if connected { return }
        if let connecting { return try await connecting.value }
        let attempt = Task {
            try await self.negotiate()
            try await self.signIn()
            try await self.treeConnect()
            self.markConnected()
        }
        connecting = attempt
        defer { connecting = nil }
        try await attempt.value
    }

    private func markConnected() { connected = true }

    private func negotiate() async throws {
        var w = SMBWriter()
        w.u16(36)
        w.u16(UInt16(Self.dialects.count))
        w.u16(1) // signing enabled
        w.u16(0)
        w.u32(0x44) // large MTU, encryption
        w.bytes(SMBCrypto.random(16))
        // SMB 3.1.1's negotiate contexts follow the dialects, 8-byte aligned
        // from the start of the header.
        let dialectsEnd = 64 + 36 + Self.dialects.count * 2
        let contextsOffset = (dialectsEnd + 7) / 8 * 8
        w.u32(UInt32(contextsOffset))
        w.u16(3)
        w.u16(0)
        for d in Self.dialects { w.u16(d) }
        w.zeros(contextsOffset - dialectsEnd)
        w.bytes(Self.negotiateContexts())
        let r = try await request(Command.negotiate, w.data)
        guard r.status == Status.success else {
            if r.status == Status.notSupported {
                throw FolderError("This server only accepts SMB 3.0, which the app doesn't speak. Allow SMB 3.1.1 or SMB 2 on the server, or use its WebDAV address.")
            }
            throw Self.error(r.status, doing: "connecting")
        }
        let b = r.body
        dialect = r.message.le16(b + 4)
        guard Self.dialects.contains(dialect) else {
            throw FolderError("This server only accepts SMB 3.0, which the app doesn't speak. Allow SMB 3.1.1 or SMB 2 on the server, or use its WebDAV address.")
        }
        serverRequiresSigning = r.message.le16(b + 2) & 0x2 != 0
        largeMTU = dialect >= 0x0300 || (dialect >= 0x0210 && r.message.le32(b + 24) & 0x4 != 0)
        maxRead = max(Self.chunk, Int(r.message.le32(b + 32)))
        if dialect == 0x0311 {
            preauthHash = SMB3Crypto.sha512(Data(count: 64) + r.sent)
            preauthHash = SMB3Crypto.sha512(preauthHash + r.message)
            let offset = Int(r.message.le32(b + 60)), count = Int(r.message.le16(b + 6))
            (cipher, signingAlgorithm) = Self.parseNegotiateContexts(r.message, offset: offset, count: count)
        }
    }

    /// Pre-authentication integrity (SHA-512 with a salt), encryption
    /// (AES-128-GCM) and signing (AES-GMAC, else AES-CMAC).
    static func negotiateContexts() -> Data {
        func context(_ type: UInt16, _ data: Data, last: Bool) -> Data {
            var w = SMBWriter()
            w.u16(type)
            w.u16(UInt16(data.count))
            w.u32(0)
            w.bytes(data)
            if !last { w.zeros((8 - w.data.count % 8) % 8) }
            return w.data
        }
        var preauth = SMBWriter()
        preauth.u16(1)
        preauth.u16(32)
        preauth.u16(1) // SHA-512
        preauth.bytes(SMBCrypto.random(32))
        var encryption = SMBWriter()
        encryption.u16(1)
        encryption.u16(aes128GCM)
        var signing = SMBWriter()
        signing.u16(2)
        signing.u16(2) // AES-GMAC
        signing.u16(1) // AES-CMAC
        return context(1, preauth.data, last: false) + context(2, encryption.data, last: false)
            + context(8, signing.data, last: true)
    }

    /// The cipher and signing algorithm the server picked (0 = no cipher;
    /// AES-CMAC when it sent no signing context).
    static func parseNegotiateContexts(_ message: Data, offset: Int, count: Int) -> (cipher: UInt16, signing: UInt16) {
        var cipher: UInt16 = 0, signing: UInt16 = 1
        var o = offset
        for _ in 0..<count {
            guard o + 8 <= message.count else { break }
            let type = message.le16(o), length = Int(message.le16(o + 2))
            let data = o + 8
            switch type {
            case 2 where length >= 4 && message.le16(data) >= 1: cipher = message.le16(data + 2)
            case 8 where length >= 4 && message.le16(data) >= 1: signing = message.le16(data + 2)
            default: break
            }
            o = (data + length + 7) / 8 * 8
        }
        return (cipher, signing)
    }

    private func signIn() async throws {
        if username.isEmpty {
            // No login: anonymous first, then the usual guest account.
            do {
                try await sessionSetup(user: "", password: "")
            } catch is FolderError {
                // Windows, with its Guest account off, turns both away, and
                // may answer the anonymous try with a bare "invalid
                // parameter": either way, what's missing is a login.
                guard (try? await sessionSetup(user: "Guest", password: "")) != nil else {
                    throw FolderError(Self.needsLogin)
                }
            }
        } else {
            try await sessionSetup(user: username, password: password)
        }
    }

    private func sessionSetup(user: String, password: String) async throws {
        sessionID = 0
        signingKey = nil
        encryptionKey = nil
        decryptionKey = nil
        encrypting = false
        var ntlm = NTLMClient(username: user, password: password)
        let first = try await sessionSetupRequest(SPNEGO.initToken(ntlm.negotiate()))
        // SMB 3.1.1: every sign-in message but the last answer goes into
        // the hash the keys are made from.
        var hash = SMB3Crypto.sha512(preauthHash + first.sent)
        hash = SMB3Crypto.sha512(hash + first.message)
        guard first.status == Status.moreProcessing else { throw Self.error(first.status, doing: "signing in") }
        sessionID = first.message.le64(40)
        guard let challenge = SPNEGO.ntlmToken(in: Self.securityBlob(first)) else {
            throw FolderError("The server's sign-in answer wasn't understood.")
        }
        let auth = try ntlm.authenticate(challengeMessage: challenge)
        let anonymous = user.isEmpty && password.isEmpty
        let mic = anonymous ? nil : ntlm.mic(over: SPNEGO.mechTypeList)
        let second = try await sessionSetupRequest(SPNEGO.responseToken(auth, mic: mic))
        hash = SMB3Crypto.sha512(hash + second.sent)
        guard second.status == Status.success else { throw Self.error(second.status, doing: "signing in") }
        let flags = second.message.le16(second.body + 2)
        isGuest = flags & 0x3 != 0
        guard !isGuest else { return }
        if dialect == 0x0311 {
            // SMB 3.1.1 signs everything after sign-in (the tree connect
            // must be), and encrypts when the server says so.
            let key = ntlm.sessionKey
            signingKey = SMB3Crypto.kdf(key: key, label: "SMBSigningKey", context: hash)
            if cipher == Self.aes128GCM {
                encryptionKey = SMB3Crypto.kdf(key: key, label: "SMBC2SCipherKey", context: hash)
                decryptionKey = SMB3Crypto.kdf(key: key, label: "SMBS2CCipherKey", context: hash)
            }
            if flags & 0x4 != 0 {
                guard encryptionKey != nil else {
                    throw FolderError("This server requires encryption with a cipher the app doesn't have. Allow AES-128-GCM on the server, or use its WebDAV address.")
                }
                encrypting = true
            }
        } else if serverRequiresSigning {
            signingKey = ntlm.sessionKey
        }
    }

    private func sessionSetupRequest(_ token: Data) async throws -> Response {
        var w = SMBWriter()
        w.u16(25)
        w.u8(0)
        w.u8(1) // signing enabled
        w.u32(0)
        w.u32(0)
        w.u16(64 + 24)
        w.u16(UInt16(token.count))
        w.u64(0)
        w.bytes(token)
        return try await request(Command.sessionSetup, w.data)
    }

    private static func securityBlob(_ r: Response) -> Data {
        let offset = Int(r.message.le16(r.body + 4)), length = Int(r.message.le16(r.body + 6))
        return r.message.slice(offset, length)
    }

    private func treeConnect() async throws {
        let path = "\\\\\(host)\\\(share)".utf16LEData
        var w = SMBWriter()
        w.u16(9)
        w.u16(0)
        w.u16(64 + 8)
        w.u16(UInt16(path.count))
        w.bytes(path)
        let r = try await request(Command.treeConnect, w.data)
        guard r.status == Status.success else {
            if r.status == Status.badNetworkName {
                throw FolderError("The server has no share named “\(share)”. Check the address: smb://server/share.")
            }
            throw Self.error(r.status, doing: "opening the share")
        }
        treeID = r.message.le32(36)
        let shareFlags = r.message.le32(r.body + 4)
        if shareFlags & 0x8000 != 0 && !encrypting {
            guard dialect == 0x0311 else {
                throw FolderError("This share requires SMB 3 encryption, and the server won't speak SMB 3.1.1 with the app. Allow SMB 3.1.1 on the server, or use its WebDAV address.")
            }
            guard encryptionKey != nil else {
                throw FolderError(isGuest
                    ? "This share requires encryption, which needs a username and password. Add a login for this server."
                    : "This share requires encryption with a cipher the app doesn't have. Allow AES-128-GCM on the server, or use its WebDAV address.")
            }
            encrypting = true
        }
    }

    // MARK: Files

    private struct Handle {
        var id: Data
        var size: Int
        var isDirectory: Bool
    }

    private func create(_ path: String, directory: Bool) async throws -> Handle {
        let name = path.utf16LEData
        var w = SMBWriter()
        w.u16(57)
        w.u8(0) // security flags
        w.u8(0) // no oplock
        w.u32(2) // impersonation
        w.u64(0)
        w.u64(0)
        w.u32(0x0012_0089) // read data, EA, attributes, control, synchronize
        w.u32(0)
        w.u32(7) // share read, write, delete
        w.u32(1) // open existing
        w.u32(directory ? 0x1 : 0x40)
        w.u16(64 + 56)
        w.u16(UInt16(name.count))
        w.u32(0)
        w.u32(0)
        w.bytes(name.isEmpty ? Data(count: 1) : name)
        let r = try await request(Command.create, w.data)
        guard r.status == Status.success else {
            switch r.status {
            case Status.objectNameNotFound, Status.objectPathNotFound:
                throw FolderError("“\(path.replacingOccurrences(of: "\\", with: "/"))” isn't on the share any more.", isRefusal: true)
            case Status.notADirectory, Status.fileIsADirectory:
                throw FolderError("“\(path.replacingOccurrences(of: "\\", with: "/"))” isn't a \(directory ? "folder" : "file").")
            default:
                throw Self.error(r.status, doing: "opening a file")
            }
        }
        let b = r.body
        return Handle(id: r.message.slice(b + 64, 16), size: Int(clamping: r.message.le64(b + 48)),
                      isDirectory: r.message.le32(b + 56) & 0x10 != 0)
    }

    private func close(_ id: Data) async throws {
        var w = SMBWriter()
        w.u16(24)
        w.u16(0)
        w.u32(0)
        w.bytes(id)
        _ = try await request(Command.close, w.data)
    }

    /// One batch of entries, or nil when there are no more.
    private func queryDirectory(_ id: Data, restart: Bool) async throws -> [Item]? {
        let pattern = "*".utf16LEData
        var w = SMBWriter()
        w.u16(33)
        w.u8(0x01) // FileDirectoryInformation
        w.u8(restart ? 0x01 : 0)
        w.u32(0)
        w.bytes(id)
        w.u16(64 + 32)
        w.u16(UInt16(pattern.count))
        w.u32(UInt32(Self.chunk))
        w.bytes(pattern)
        let r = try await request(Command.queryDirectory, w.data)
        if r.status == Status.noMoreFiles { return nil }
        guard r.status == Status.success else { throw Self.error(r.status, doing: "listing a folder") }
        let offset = Int(r.message.le16(r.body + 2)), length = Int(r.message.le32(r.body + 4))
        let buffer = r.message.slice(offset, length)
        return Self.parseDirectoryInformation(buffer)
    }

    static func parseDirectoryInformation(_ buffer: Data) -> [Item] {
        var items: [Item] = []
        var o = 0
        while o + 64 <= buffer.count {
            let next = Int(buffer.le32(o))
            let attributes = buffer.le32(o + 56)
            let nameLength = Int(buffer.le32(o + 60))
            let name = buffer.slice(o + 64, nameLength).utf16LE
            items.append(Item(name: name, isDirectory: attributes & 0x10 != 0, isHidden: attributes & 0x2 != 0,
                              size: Int(clamping: buffer.le64(o + 40)),
                              modified: NTLMClient.date(fileTime: buffer.le64(o + 24))))
            if next == 0 { break }
            o += next
        }
        return items
    }

    private func readSize() -> Int {
        guard largeMTU else { return Self.chunk }
        return max(Self.chunk, min(maxRead, 1 << 20, max(1, credits) * Self.chunk))
    }

    private func read(_ id: Data, offset: Int, length: Int) async throws -> Data {
        var w = SMBWriter()
        w.u16(49)
        w.u8(0x50)
        w.u8(0)
        w.u32(UInt32(length))
        w.u64(UInt64(offset))
        w.bytes(id)
        w.u32(0)
        w.u32(0)
        w.u32(0)
        w.u16(0)
        w.u16(0)
        w.u8(0)
        let charge = largeMTU ? UInt16((length - 1) / Self.chunk + 1) : 1
        let r = try await request(Command.read, w.data, charge: charge)
        if r.status == Status.endOfFile { return Data() }
        guard r.status == Status.success else { throw Self.error(r.status, doing: "reading a file") }
        return try Self.readData(r.message, body: r.body)
    }

    /// The bytes a READ reply carries. A reply too short to hold the READ
    /// fields is an error, not a crash.
    static func readData(_ message: Data, body: Int) throws -> Data {
        guard message.count >= body + 8 else { throw FolderError("The server sent a short answer to a file read.") }
        let dataOffset = Int(message[message.startIndex + body + 2])
        let dataLength = Int(message.le32(body + 4))
        return message.slice(dataOffset, dataLength)
    }

    // MARK: Messages

    struct Response {
        var status: UInt32
        /// The whole SMB2 message, header first.
        var message: Data
        /// The request it answers, as sent (before any encryption).
        var sent = Data()
        var body: Int { 64 }
    }

    private func request(_ command: UInt16, _ body: Data, charge: UInt16 = 1) async throws -> Response {
        try await serialized { try await self.exchange(command, body, charge: charge) }
    }

    /// One request and its answer on the wire (inside `serialized`).
    private func exchange(_ command: UInt16, _ body: Data, charge: UInt16) async throws -> Response {
        let id = messageID
        messageID += UInt64(max(1, charge))
        credits -= Int(max(1, charge))

        var h = SMBWriter()
        h.bytes(Data([0xFE, 0x53, 0x4D, 0x42]))
        h.u16(64)
        h.u16(dialect >= 0x0210 ? charge : 0)
        h.u32(0)
        h.u16(command)
        h.u16(credits < 256 ? 256 : 16)
        let signs = signingKey != nil && !encrypting
        h.u32(signs ? 0x8 : 0)
        h.u32(0)
        h.u64(id)
        h.u32(0xFEFF)
        h.u32(treeID)
        h.u64(sessionID)
        h.zeros(16)
        var message = h.data + body
        if signs, let key = signingKey {
            let signature: Data
            if dialect < 0x0300 {
                signature = SMBCrypto.hmacSHA256(key: key, message).prefix(16)
            } else if signingAlgorithm == 2 {
                signature = try SMB3Crypto.gmac(key: key, messageID: id, isResponse: false, message)
            } else {
                signature = SMB3Crypto.cmac(key: key, message)
            }
            message.replaceSubrange(48..<64, with: signature)
        }
        let sealedRequest = encrypting && encryptionKey != nil
        let wire = sealedRequest
            ? try SMB3Crypto.encrypt(message, key: encryptionKey!, sessionID: sessionID)
            : message
        var frame = Data([0, UInt8((wire.count >> 16) & 0xFF), UInt8((wire.count >> 8) & 0xFF), UInt8(wire.count & 0xFF)])
        frame.append(wire)

        do {
            try await stream.send(frame)
            while true {
                let head = try await stream.receive(exactly: 4)
                let length = Int(head[head.startIndex + 1]) << 16 | Int(head[head.startIndex + 2]) << 8 | Int(head[head.startIndex + 3])
                let (reply, sealed) = try Self.unseal(try await stream.receive(exactly: length), key: decryptionKey)
                guard reply.count >= 64, reply.starts(with: [0xFE, 0x53, 0x4D, 0x42]) else {
                    throw FolderError("The server sent something that isn't SMB 2.")
                }
                credits += Int(reply.le16(14))
                lastReply = Date()
                let status = reply.le32(8)
                guard reply.le64(24) == id else { continue } // e.g. an oplock break
                try Self.checkSealed(sent: sealedRequest, received: sealed)
                if status == Status.pending, reply.le32(16) & 0x2 != 0 { continue }
                if status == Status.userSessionDeleted || status == Status.networkSessionExpired || status == Status.networkNameDeleted {
                    connected = false
                    throw SMBConnectionLost()
                }
                return Response(status: status, message: reply, sent: message)
            }
        } catch let error as FolderError {
            throw error
        } catch {
            connected = false
            throw SMBConnectionLost()
        }
    }

    /// A reply opened if it came encrypted, and whether it did.
    static func unseal(_ reply: Data, key: Data?) throws -> (message: Data, sealed: Bool) {
        guard reply.starts(with: [0xFD, 0x53, 0x4D, 0x42]) else { return (reply, false) }
        guard let key, let plain = try? SMB3Crypto.decrypt(reply, key: key) else {
            throw FolderError("The server sent an encrypted answer the app couldn't open.")
        }
        return (plain, true)
    }

    /// An encrypted request takes only an encrypted answer: a plain one
    /// could come from anyone on the network path, not the server.
    static func checkSealed(sent: Bool, received: Bool) throws {
        guard !sent || received else {
            throw FolderError("The server answered without encryption on an encrypted connection.")
        }
    }

    static let needsLogin = "This share needs a username and password: add them to this server."

    static func error(_ status: UInt32, doing what: String) -> FolderError {
        switch status {
        case Status.logonFailure:
            return FolderError("The server didn't accept that username and password.")
        case Status.accountRestriction, Status.passwordExpired, Status.accountDisabled:
            return FolderError("The server didn't let this account sign in (it may be disabled, or its password expired).")
        case Status.accessDenied:
            return FolderError("This account isn't allowed to read that on the server.", isRefusal: true)
        default:
            return FolderError("The server answered with error 0x\(String(status, radix: 16, uppercase: true)) while \(what).")
        }
    }
}
