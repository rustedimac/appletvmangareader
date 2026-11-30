import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// NTLMv2 sign-in (MS-NLMP), the way SMB servers without Kerberos (NAS
/// boxes, Windows workgroups, macOS file sharing) check a username and
/// password. Messages travel inside SPNEGO (`SPNEGO`).
struct NTLMClient {
    /// "DOMAIN\user" splits into both; a plain name has no domain.
    var user: String
    var domain: String
    var password: String

    /// The three messages so far, for the MIC.
    private(set) var negotiateMessage = Data()
    /// After `authenticate`: the key that signs SMB messages.
    private(set) var sessionKey = Data()
    /// After `authenticate`: the flags both sides agreed on.
    private(set) var negotiatedFlags: UInt32 = 0

    static let signature = Data("NTLMSSP\0".utf8)

    enum Flag {
        static let unicode: UInt32 = 0x0000_0001
        static let requestTarget: UInt32 = 0x0000_0004
        static let sign: UInt32 = 0x0000_0010
        static let ntlm: UInt32 = 0x0000_0200
        static let anonymous: UInt32 = 0x0000_0800
        static let alwaysSign: UInt32 = 0x0000_8000
        static let extendedSessionSecurity: UInt32 = 0x0008_0000
        static let targetInfo: UInt32 = 0x0080_0000
        static let version: UInt32 = 0x0200_0000
        static let bits128: UInt32 = 0x2000_0000
        static let keyExchange: UInt32 = 0x4000_0000
        static let bits56: UInt32 = 0x8000_0000
    }

    static let requestedFlags: UInt32 = Flag.unicode | Flag.requestTarget | Flag.sign | Flag.ntlm
        | Flag.alwaysSign | Flag.extendedSessionSecurity | Flag.targetInfo | Flag.version
        | Flag.bits128 | Flag.keyExchange | Flag.bits56

    init(username: String, password: String) {
        if let slash = username.firstIndex(where: { $0 == "\\" || $0 == "/" }) {
            domain = String(username[..<slash])
            user = String(username[username.index(after: slash)...])
        } else {
            domain = ""
            user = username
        }
        self.password = password
    }

    /// Windows 10-ish version block; servers only log it.
    private static let versionBlock = Data([10, 0, 0x61, 0x4A, 0, 0, 0, 0x0F])

    mutating func negotiate() -> Data {
        var w = SMBWriter()
        w.bytes(Self.signature)
        w.u32(1)
        w.u32(Self.requestedFlags)
        w.zeros(8) // domain
        w.zeros(8) // workstation
        w.bytes(Self.versionBlock)
        negotiateMessage = w.data
        return w.data
    }

    struct Challenge {
        var flags: UInt32
        var serverChallenge: Data
        var targetInfo: Data
    }

    static func parseChallenge(_ m: Data) throws -> Challenge {
        guard m.count >= 48, m.slice(0, 8) == signature, m.le32(8) == 2 else {
            throw FolderError("The server's sign-in answer wasn't understood.")
        }
        let infoLength = Int(m.le16(40)), infoOffset = Int(m.le32(44))
        return Challenge(flags: m.le32(20), serverChallenge: m.slice(24, 8), targetInfo: m.slice(infoOffset, infoLength))
    }

    /// The AUTHENTICATE message for `challengeMessage` (the server's whole
    /// CHALLENGE). `clientChallenge`, `time` and `exportedKey` are for tests.
    mutating func authenticate(challengeMessage: Data, clientChallenge: Data? = nil, time: UInt64? = nil, exportedKey: Data? = nil) throws -> Data {
        let challenge = try Self.parseChallenge(challengeMessage)
        let flags = challenge.flags & Self.requestedFlags | Flag.unicode
        negotiatedFlags = flags
        let anonymous = user.isEmpty && password.isEmpty

        var lmResponse = Data(count: anonymous ? 1 : 24)
        var ntResponse = Data()
        var baseKey = Data(count: 16)
        var info = AVPairs(challenge.targetInfo)
        let serverTime = info.value(7).map { $0.le64(0) }

        if !anonymous {
            let ntHash = SMBCrypto.md4(password.utf16LEData)
            let responseKey = SMBCrypto.hmacMD5(key: ntHash, (user.uppercased() + domain).utf16LEData)
            let cc = clientChallenge ?? SMBCrypto.random(8)
            let timestamp = serverTime ?? time ?? Self.fileTime(Date())
            if serverTime != nil {
                info.setFlags(info.flags | 0x2) // MIC present
            }
            var temp = SMBWriter()
            temp.u8(1); temp.u8(1); temp.zeros(6)
            temp.u64(timestamp)
            temp.bytes(cc)
            temp.zeros(4)
            temp.bytes(info.encoded)
            temp.zeros(4)
            let proof = SMBCrypto.hmacMD5(key: responseKey, challenge.serverChallenge + temp.data)
            ntResponse = proof + temp.data
            baseKey = SMBCrypto.hmacMD5(key: responseKey, proof)
            if serverTime == nil {
                lmResponse = SMBCrypto.hmacMD5(key: responseKey, challenge.serverChallenge + cc) + cc
            }
        }

        var encryptedKey = Data()
        if flags & Flag.keyExchange != 0, !anonymous {
            let exported = exportedKey ?? SMBCrypto.random(16)
            encryptedKey = SMBCrypto.rc4(key: baseKey, exported)
            sessionKey = exported
        } else {
            sessionKey = baseKey
        }

        let domainData = domain.utf16LEData
        let userData = user.utf16LEData
        let workstation = Data()
        let header = 88
        var payload = Data()
        func field(_ d: Data) -> (UInt16, UInt32) {
            let offset = UInt32(header + payload.count)
            payload.append(d)
            return (UInt16(d.count), offset)
        }
        let fields = [lmResponse, ntResponse, domainData, userData, workstation, encryptedKey].map(field)

        var w = SMBWriter()
        w.bytes(Self.signature)
        w.u32(3)
        for (length, offset) in fields { w.u16(length); w.u16(length); w.u32(offset) }
        w.u32(flags | (anonymous ? Flag.anonymous : 0))
        w.bytes(Self.versionBlock)
        w.zeros(16) // MIC, filled below
        w.bytes(payload)
        var message = w.data
        if serverTime != nil, !anonymous {
            let mic = SMBCrypto.hmacMD5(key: sessionKey, negotiateMessage + challengeMessage + message)
            message.replaceSubrange((message.startIndex + 72)..<(message.startIndex + 88), with: mic)
        }
        return message
    }

    /// NTLM's GSS_GetMIC over `message` (sequence number 0), which SPNEGO
    /// sends as the mechListMIC: servers that sign ask for it.
    func mic(over message: Data) -> Data {
        let signKey = Insecure.MD5.hash(data: sessionKey + Data("session key to client-to-server signing key magic constant\0".utf8))
        var seq = SMBWriter()
        seq.u32(0)
        var checksum = SMBCrypto.hmacMD5(key: Data(signKey), seq.data + message).prefix(8)
        if negotiatedFlags & Flag.keyExchange != 0 {
            let sealKey = Insecure.MD5.hash(data: sessionKey + Data("session key to client-to-server sealing key magic constant\0".utf8))
            checksum = SMBCrypto.rc4(key: Data(sealKey), Data(checksum))
        }
        var w = SMBWriter()
        w.u32(1)
        w.bytes(Data(checksum))
        w.u32(0)
        return w.data
    }

    /// 100 ns ticks since 1601, as Windows counts time.
    static func fileTime(_ date: Date) -> UInt64 {
        UInt64(max(0, (date.timeIntervalSince1970 + 11_644_473_600) * 10_000_000))
    }

    static func date(fileTime: UInt64) -> Date? {
        guard fileTime > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(fileTime) / 10_000_000 - 11_644_473_600)
    }

    /// Target info: (id, value) pairs ending in id 0.
    struct AVPairs {
        var pairs: [(UInt16, Data)] = []

        init(_ data: Data) {
            var o = 0
            while o + 4 <= data.count {
                let id = data.le16(o), length = Int(data.le16(o + 2))
                if id == 0 { break }
                pairs.append((id, data.slice(o + 4, length)))
                o += 4 + length
            }
        }

        func value(_ id: UInt16) -> Data? { pairs.first { $0.0 == id }?.1 }

        var flags: UInt32 { value(6)?.le32(0) ?? 0 }

        mutating func setFlags(_ flags: UInt32) {
            var w = SMBWriter()
            w.u32(flags)
            if let i = pairs.firstIndex(where: { $0.0 == 6 }) { pairs[i].1 = w.data } else { pairs.append((6, w.data)) }
        }

        var encoded: Data {
            var w = SMBWriter()
            for (id, value) in pairs { w.u16(id); w.u16(UInt16(value.count)); w.bytes(value) }
            w.u32(0)
            return w.data
        }
    }
}

/// The few SPNEGO (RFC 4178) shapes an NTLM sign-in uses, in DER.
enum SPNEGO {
    static let spnegoOID = Data([0x06, 0x06, 0x2B, 0x06, 0x01, 0x05, 0x05, 0x02])
    static let ntlmOID = Data([0x06, 0x0A, 0x2B, 0x06, 0x01, 0x04, 0x01, 0x82, 0x37, 0x02, 0x02, 0x0A])

    static func tlv(_ tag: UInt8, _ content: Data) -> Data {
        var out = Data([tag])
        let n = content.count
        if n < 0x80 {
            out.append(UInt8(n))
        } else if n < 0x100 {
            out.append(contentsOf: [0x81, UInt8(n)])
        } else if n < 0x10000 {
            out.append(contentsOf: [0x82, UInt8(n >> 8), UInt8(n & 0xFF)])
        } else {
            out.append(contentsOf: [0x83, UInt8(n >> 16), UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)])
        }
        return out + content
    }

    /// GSS-API InitialContextToken carrying NegTokenInit with NTLM.
    /// The MechTypeList the mechListMIC covers.
    static let mechTypeList = tlv(0x30, ntlmOID)

    static func initToken(_ ntlm: Data) -> Data {
        let mechTypes = tlv(0xA0, mechTypeList)
        let token = tlv(0xA2, tlv(0x04, ntlm))
        let negTokenInit = tlv(0xA0, tlv(0x30, mechTypes + token))
        return tlv(0x60, spnegoOID + negTokenInit)
    }

    /// NegTokenResp carrying the client's next NTLM message, and its
    /// mechListMIC when there is one.
    static func responseToken(_ ntlm: Data, mic: Data? = nil) -> Data {
        var fields = tlv(0xA2, tlv(0x04, ntlm))
        if let mic { fields += tlv(0xA3, tlv(0x04, mic)) }
        return tlv(0xA1, tlv(0x30, fields))
    }

    /// The NTLM message inside the server's NegTokenResp (or a raw NTLM
    /// message, which some servers send).
    static func ntlmToken(in blob: Data) -> Data? {
        if blob.starts(with: NTLMClient.signature) { return blob }
        var reader = DER(blob)
        guard let (tag, body) = reader.next(), tag == 0xA1 else { return nil }
        var outer = DER(body)
        guard let (seqTag, seq) = outer.next(), seqTag == 0x30 else { return nil }
        var fields = DER(seq)
        while let (fieldTag, field) = fields.next() {
            if fieldTag == 0xA2 {
                var inner = DER(field)
                if let (octetTag, token) = inner.next(), octetTag == 0x04 { return token }
            }
        }
        return nil
    }

    /// negState from a NegTokenResp: 0 accept-completed, 1 accept-incomplete,
    /// 2 reject. Nil when absent.
    static func negState(in blob: Data) -> Int? {
        var reader = DER(blob)
        guard let (tag, body) = reader.next(), tag == 0xA1 else { return nil }
        var outer = DER(body)
        guard let (_, seq) = outer.next() else { return nil }
        var fields = DER(seq)
        while let (fieldTag, field) = fields.next() {
            if fieldTag == 0xA0 {
                var inner = DER(field)
                if let (enumTag, value) = inner.next(), enumTag == 0x0A, let v = value.first { return Int(v) }
            }
        }
        return nil
    }

    struct DER {
        var data: Data
        var offset = 0

        init(_ data: Data) { self.data = Data(data) }

        mutating func next() -> (UInt8, Data)? {
            guard offset + 2 <= data.count else { return nil }
            let tag = data[offset]
            var length = Int(data[offset + 1])
            var o = offset + 2
            if length & 0x80 != 0 {
                let n = length & 0x7F
                guard n <= 4, o + n <= data.count else { return nil }
                length = 0
                for i in 0..<n { length = length << 8 | Int(data[o + i]) }
                o += n
            }
            guard o + length <= data.count else { return nil }
            offset = o + length
            return (tag, data.subdata(in: o..<(o + length)))
        }
    }
}
