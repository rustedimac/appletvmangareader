import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// The hashes and cipher NTLM needs that CryptoKit doesn't have (MD4, RC4),
/// plus the HMACs it does. NTLM is old; these are the algorithms it was
/// built on, used here only to sign in to SMB shares.
enum SMBCrypto {
    static func hmacMD5(key: Data, _ message: Data) -> Data {
        Data(HMAC<Insecure.MD5>.authenticationCode(for: message, using: SymmetricKey(data: key)))
    }

    static func hmacSHA256(key: Data, _ message: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: key)))
    }

    static func random(_ count: Int) -> Data {
        var g = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &g) })
    }

    /// RFC 1320.
    static func md4(_ message: Data) -> Data {
        var bytes = [UInt8](message)
        let bitLength = UInt64(bytes.count) * 8
        bytes.append(0x80)
        while bytes.count % 64 != 56 { bytes.append(0) }
        for i in 0..<8 { bytes.append(UInt8((bitLength >> (8 * UInt64(i))) & 0xFF)) }

        var a: UInt32 = 0x67452301, b: UInt32 = 0xEFCDAB89, c: UInt32 = 0x98BADCFE, d: UInt32 = 0x10325476
        func rotl(_ x: UInt32, _ n: UInt32) -> UInt32 { (x << n) | (x >> (32 - n)) }

        for chunk in stride(from: 0, to: bytes.count, by: 64) {
            var x = [UInt32](repeating: 0, count: 16)
            for i in 0..<16 {
                let o = chunk + i * 4
                x[i] = UInt32(bytes[o]) | UInt32(bytes[o + 1]) << 8 | UInt32(bytes[o + 2]) << 16 | UInt32(bytes[o + 3]) << 24
            }
            let (aa, bb, cc, dd) = (a, b, c, d)
            func f(_ x: UInt32, _ y: UInt32, _ z: UInt32) -> UInt32 { (x & y) | (~x & z) }
            func g(_ x: UInt32, _ y: UInt32, _ z: UInt32) -> UInt32 { (x & y) | (x & z) | (y & z) }
            func h(_ x: UInt32, _ y: UInt32, _ z: UInt32) -> UInt32 { x ^ y ^ z }
            for i in [0, 4, 8, 12] {
                a = rotl(a &+ f(b, c, d) &+ x[i], 3)
                d = rotl(d &+ f(a, b, c) &+ x[i + 1], 7)
                c = rotl(c &+ f(d, a, b) &+ x[i + 2], 11)
                b = rotl(b &+ f(c, d, a) &+ x[i + 3], 19)
            }
            for i in [0, 1, 2, 3] {
                a = rotl(a &+ g(b, c, d) &+ x[i] &+ 0x5A827999, 3)
                d = rotl(d &+ g(a, b, c) &+ x[i + 4] &+ 0x5A827999, 5)
                c = rotl(c &+ g(d, a, b) &+ x[i + 8] &+ 0x5A827999, 9)
                b = rotl(b &+ g(c, d, a) &+ x[i + 12] &+ 0x5A827999, 13)
            }
            for i in [0, 2, 1, 3] {
                a = rotl(a &+ h(b, c, d) &+ x[i] &+ 0x6ED9EBA1, 3)
                d = rotl(d &+ h(a, b, c) &+ x[i + 8] &+ 0x6ED9EBA1, 9)
                c = rotl(c &+ h(d, a, b) &+ x[i + 4] &+ 0x6ED9EBA1, 11)
                b = rotl(b &+ h(c, d, a) &+ x[i + 12] &+ 0x6ED9EBA1, 15)
            }
            a = a &+ aa; b = b &+ bb; c = c &+ cc; d = d &+ dd
        }
        var out = Data()
        for v in [a, b, c, d] { withUnsafeBytes(of: v.littleEndian) { out.append(contentsOf: $0) } }
        return out
    }

    /// RC4, used once per sign-in to send the session key (NTLM key exchange).
    static func rc4(key: Data, _ data: Data) -> Data {
        let k = [UInt8](key)
        var s = [UInt8](0...255)
        var j = 0
        for i in 0..<256 {
            j = (j + Int(s[i]) + Int(k[i % k.count])) & 0xFF
            s.swapAt(i, j)
        }
        var i = 0
        j = 0
        var out = [UInt8]()
        out.reserveCapacity(data.count)
        for byte in data {
            i = (i + 1) & 0xFF
            j = (j + Int(s[i])) & 0xFF
            s.swapAt(i, j)
            out.append(byte ^ s[(Int(s[i]) + Int(s[j])) & 0xFF])
        }
        return Data(out)
    }
}

/// Little-endian writer for SMB2 and NTLM structures.
struct SMBWriter {
    var data = Data()

    mutating func u8(_ v: UInt8) { data.append(v) }
    mutating func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    mutating func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    mutating func u64(_ v: UInt64) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    mutating func bytes(_ d: Data) { data.append(d) }
    mutating func zeros(_ n: Int) { data.append(Data(count: n)) }
}

/// Little-endian reads at absolute offsets; out-of-range reads return 0 /
/// empty, and callers check sizes first where it matters.
extension Data {
    func le16(_ o: Int) -> UInt16 {
        guard o >= 0, o + 2 <= count else { return 0 }
        let s = startIndex + o
        return UInt16(self[s]) | UInt16(self[s + 1]) << 8
    }

    func le32(_ o: Int) -> UInt32 {
        guard o >= 0, o + 4 <= count else { return 0 }
        return UInt32(le16(o)) | UInt32(le16(o + 2)) << 16
    }

    func le64(_ o: Int) -> UInt64 {
        guard o >= 0, o + 8 <= count else { return 0 }
        return UInt64(le32(o)) | UInt64(le32(o + 4)) << 32
    }

    func slice(_ o: Int, _ n: Int) -> Data {
        guard o >= 0, n >= 0, o + n <= count else { return Data() }
        return Data(self[(startIndex + o)..<(startIndex + o + n)])
    }

    var utf16LE: String {
        var units: [UInt16] = []
        units.reserveCapacity(count / 2)
        var i = 0
        while i + 1 < count { units.append(le16(i)); i += 2 }
        return String(decoding: units, as: UTF16.self)
    }
}

extension String {
    var utf16LEData: Data {
        var w = SMBWriter()
        for unit in utf16 { w.u16(unit) }
        return w.data
    }
}
