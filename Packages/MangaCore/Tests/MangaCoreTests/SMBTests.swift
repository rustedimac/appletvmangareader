import XCTest
@testable import MangaCore

/// The SMB client behind smb:// Folder servers (docs/FOLDERS.md): the
/// NTLM pieces against the MS-NLMP worked example (section 4.2.4), SPNEGO
/// framing, addresses, directory listings and SMB 3.1.1's cryptography
/// (AES-CMAC against RFC 4493, GCM encryption, negotiate contexts). The
/// whole client was also run against Samba 4.19, which CI doesn't have:
/// SMB 2.0.2, 2.1 and 3.1.1, signing mandatory (HMAC, CMAC and GMAC),
/// an encrypted share, guest, wrong passwords, a 50 MB read alongside
/// listings, a dropped connection and a frozen one (`SMBLiveTests` runs
/// against any share when given one).
final class SMBTests: XCTestCase {
    func testAServerThatCantBeReachedIsTriedAgain() async throws {
        let source = SMBSource(address: try SMBAddress(XCTUnwrap(URL(string: "smb://nas.local/manga"))),
                               username: "", password: "", connector: { _, _ in throw SMBConnectionLost() })
        do {
            _ = try await source.read("a.jpg", range: nil)
            XCTFail("read from nowhere")
        } catch { XCTAssertTrue(RetryPolicy.isRetryable(error), "\(error)") }
    }

    func testAServerThatHangsUpWhileSigningInIsTriedAgain() async throws {
        struct HangsUp: SMBStream {
            func send(_ data: Data) async throws { throw SMBConnectionLost() }
            func receive(exactly count: Int) async throws -> Data { throw SMBConnectionLost() }
            func close() {}
        }
        let source = SMBSource(address: try SMBAddress(XCTUnwrap(URL(string: "smb://nas.local/manga"))),
                               username: "", password: "", connector: { _, _ in HangsUp() })
        do {
            _ = try await source.read("a.jpg", range: nil)
            XCTFail("read from nowhere")
        } catch { XCTAssertTrue(RetryPolicy.isRetryable(error), "\(error)") }
    }

    func hex(_ s: String) -> Data {
        var out = Data()
        var chars = Array(s.filter { !$0.isWhitespace })
        while chars.count >= 2 {
            out.append(UInt8(String(chars[0...1]), radix: 16)!)
            chars.removeFirst(2)
        }
        return out
    }

    func testMD4() {
        XCTAssertEqual(SMBCrypto.md4(Data()), hex("31d6cfe0d16ae931b73c59d7e0c089c0"))
        XCTAssertEqual(SMBCrypto.md4(Data("abc".utf8)), hex("a448017aaf21d8525fc10ae87aa6729d"))
        XCTAssertEqual(SMBCrypto.md4(Data("12345678901234567890123456789012345678901234567890123456789012345678901234567890".utf8)),
                       hex("e33b4ddc9c38f2199c3e7b164fcc0536"))
    }

    func testRC4() {
        // RFC 6229-style check: "Key" / "Plaintext".
        XCTAssertEqual(SMBCrypto.rc4(key: Data("Key".utf8), Data("Plaintext".utf8)), hex("BBF316E8D940AF0AD3"))
    }

    /// The CHALLENGE from MS-NLMP 4.2.4: domain "Domain", server "Server".
    func challengeMessage(flags: UInt32 = NTLMClient.requestedFlags, timestamp: UInt64? = nil) -> Data {
        var info = SMBWriter()
        for (id, value) in [(UInt16(2), "Domain"), (UInt16(1), "Server")] {
            let v = value.utf16LEData
            info.u16(id); info.u16(UInt16(v.count)); info.bytes(v)
        }
        if let timestamp { info.u16(7); info.u16(8); info.u64(timestamp) }
        info.u32(0)
        let target = "Domain".utf16LEData
        var w = SMBWriter()
        w.bytes(NTLMClient.signature)
        w.u32(2)
        w.u16(UInt16(target.count)); w.u16(UInt16(target.count)); w.u32(56)
        w.u32(flags)
        w.bytes(hex("0123456789abcdef"))
        w.zeros(8)
        w.u16(UInt16(info.data.count)); w.u16(UInt16(info.data.count)); w.u32(UInt32(56 + target.count))
        w.zeros(8)
        w.bytes(target)
        w.bytes(info.data)
        return w.data
    }

    func field(_ m: Data, at offset: Int) -> Data {
        m.slice(Int(m.le32(offset + 4)), Int(m.le16(offset)))
    }

    func testNTLMv2MatchesTheSpecExample() throws {
        var ntlm = NTLMClient(username: "Domain\\User", password: "Password")
        XCTAssertEqual(ntlm.user, "User")
        XCTAssertEqual(ntlm.domain, "Domain")
        _ = ntlm.negotiate()
        let auth = try ntlm.authenticate(challengeMessage: challengeMessage(), clientChallenge: hex("aaaaaaaaaaaaaaaa"),
                                         time: 0, exportedKey: hex("55555555555555555555555555555555"))
        XCTAssertEqual(auth.slice(0, 8), NTLMClient.signature)
        XCTAssertEqual(auth.le32(8), 3)
        XCTAssertEqual(field(auth, at: 12), hex("86c35097ac9cec102554764a57cccc19aaaaaaaaaaaaaaaa"), "LMv2")
        XCTAssertEqual(field(auth, at: 20).prefix(16), hex("68cd0ab851e51c96aabc927bebef6a1c"), "NTProofStr")
        XCTAssertEqual(field(auth, at: 28), "Domain".utf16LEData)
        XCTAssertEqual(field(auth, at: 36), "User".utf16LEData)
        XCTAssertEqual(field(auth, at: 52), hex("c5dad2544fc9799094ce1ce90bc9d03e"), "encrypted session key")
        XCTAssertEqual(ntlm.sessionKey, hex("55555555555555555555555555555555"))
        XCTAssertEqual(auth.slice(72, 16), Data(count: 16), "no MIC without a server timestamp")
    }

    func testNTLMWithoutKeyExchangeUsesTheBaseKey() throws {
        var ntlm = NTLMClient(username: "Domain\\User", password: "Password")
        _ = ntlm.negotiate()
        let flags = NTLMClient.requestedFlags & ~NTLMClient.Flag.keyExchange
        let auth = try ntlm.authenticate(challengeMessage: challengeMessage(flags: flags), clientChallenge: hex("aaaaaaaaaaaaaaaa"), time: 0)
        XCTAssertEqual(ntlm.sessionKey, hex("8de40ccadbc14a82f15cb0ad0de95ca3"), "SessionBaseKey")
        XCTAssertTrue(field(auth, at: 52).isEmpty)
    }

    func testNTLMWithAServerTimestampAddsTheMIC() throws {
        var ntlm = NTLMClient(username: "user", password: "pw")
        _ = ntlm.negotiate()
        let auth = try ntlm.authenticate(challengeMessage: challengeMessage(timestamp: 0x01D0_0000_0000_0000))
        XCTAssertEqual(field(auth, at: 12), Data(count: 24), "LM response is zeros when the server sends a time")
        XCTAssertNotEqual(auth.slice(72, 16), Data(count: 16))
        // The time inside the NT response is the server's.
        XCTAssertEqual(field(auth, at: 20).le64(16 + 8), 0x01D0_0000_0000_0000)
        // MsvAvFlags with "MIC present" was added to the echoed target info.
        let info = NTLMClient.AVPairs(field(auth, at: 20).slice(16 + 28, field(auth, at: 20).count - 16 - 28))
        XCTAssertEqual(info.flags & 0x2, 0x2)
    }

    func testAnonymousSignIn() throws {
        var ntlm = NTLMClient(username: "", password: "")
        _ = ntlm.negotiate()
        let auth = try ntlm.authenticate(challengeMessage: challengeMessage())
        XCTAssertEqual(field(auth, at: 12), Data(count: 1))
        XCTAssertTrue(field(auth, at: 20).isEmpty)
        XCTAssertNotEqual(auth.le32(60) & NTLMClient.Flag.anonymous, 0)
    }

    func testSPNEGOFraming() {
        let ntlm = Data("NTLMSSP\0rest".utf8)
        let initToken = SPNEGO.initToken(ntlm)
        XCTAssertEqual(initToken.first, 0x60)
        XCTAssertNotNil(initToken.range(of: SPNEGO.ntlmOID))
        XCTAssertNotNil(initToken.range(of: ntlm))

        let response = SPNEGO.responseToken(ntlm, mic: Data([1, 2, 3]))
        XCTAssertEqual(SPNEGO.ntlmToken(in: response), ntlm)

        // A server NegTokenResp: negState accept-incomplete, NTLM, token.
        let server = SPNEGO.tlv(0xA1, SPNEGO.tlv(0x30,
            SPNEGO.tlv(0xA0, SPNEGO.tlv(0x0A, Data([1]))) + SPNEGO.tlv(0xA1, SPNEGO.ntlmOID) + SPNEGO.tlv(0xA2, SPNEGO.tlv(0x04, ntlm))))
        XCTAssertEqual(SPNEGO.ntlmToken(in: server), ntlm)
        XCTAssertEqual(SPNEGO.negState(in: server), 1)
        XCTAssertEqual(SPNEGO.ntlmToken(in: ntlm), ntlm, "a raw NTLM message passes through")

        // Long-form lengths.
        let big = Data(repeating: 7, count: 300)
        XCTAssertEqual(SPNEGO.ntlmToken(in: SPNEGO.responseToken(big)), big)
    }

    func testAddresses() throws {
        let a = try SMBAddress(URL(string: "smb://nas.local/Media/Manga%20Books")!)
        XCTAssertEqual(a.host, "nas.local")
        XCTAssertEqual(a.port, 445)
        XCTAssertEqual(a.share, "Media")
        XCTAssertEqual(a.base, "Manga Books")
        XCTAssertEqual(a.smbPath(""), "Manga Books")
        XCTAssertEqual(a.smbPath("Alpha/Vol 1.cbz"), "Manga Books\\Alpha\\Vol 1.cbz")

        let b = try SMBAddress(URL(string: "smb://192.168.1.5:1445/books/")!)
        XCTAssertEqual(b.port, 1445)
        XCTAssertEqual(b.base, "")
        XCTAssertEqual(b.smbPath(""), "")
        XCTAssertEqual(b.smbPath("Alpha"), "Alpha")

        XCTAssertThrowsError(try SMBAddress(URL(string: "smb://nas.local/")!)) { error in
            XCTAssertTrue((error as? FolderError)?.message.contains("share") == true)
        }
    }

    func testDirectoryListingParse() {
        func entry(_ name: String, attributes: UInt32, size: UInt64, last: Bool) -> Data {
            let n = name.utf16LEData
            var w = SMBWriter()
            let length = (64 + n.count + 7) / 8 * 8
            w.u32(last ? 0 : UInt32(length))
            w.u32(0)
            w.u64(0); w.u64(0)
            w.u64(NTLMClient.fileTime(Date(timeIntervalSince1970: 1_795_946_400)))
            w.u64(0)
            w.u64(size); w.u64(size)
            w.u32(attributes)
            w.u32(UInt32(n.count))
            w.bytes(n)
            if !last { w.zeros(length - w.data.count) }
            return w.data
        }
        let buffer = entry(".", attributes: 0x10, size: 0, last: false)
            + entry("Vol 1.cbz", attributes: 0x20, size: 1234, last: false)
            + entry("Alpha", attributes: 0x10, size: 0, last: false)
            + entry(".DS_Store", attributes: 0x22, size: 6, last: true)
        let items = SMB2Client.parseDirectoryInformation(buffer)
        XCTAssertEqual(items.map(\.name), [".", "Vol 1.cbz", "Alpha", ".DS_Store"])
        XCTAssertEqual(items[1].size, 1234)
        XCTAssertFalse(items[1].isDirectory)
        XCTAssertTrue(items[2].isDirectory)
        XCTAssertTrue(items[3].isHidden)
        XCTAssertEqual(items[1].modified?.timeIntervalSince1970 ?? 0, 1_795_946_400, accuracy: 0.001)
    }

    // MARK: SMB 3.1.1

    func testAESCMACMatchesRFC4493() {
        let key = hex("2b7e151628aed2a6abf7158809cf4f3c")
        XCTAssertEqual(SMB3Crypto.cmac(key: key, Data()), hex("bb1d6929e95937287fa37d129b756746"))
        XCTAssertEqual(SMB3Crypto.cmac(key: key, hex("6bc1bee22e409f96e93d7e117393172a")), hex("070a16b46b4d4144f79bdd9dd04a287c"))
        XCTAssertEqual(SMB3Crypto.cmac(key: key, hex("6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e5130c81c46a35ce411")),
                       hex("dfa66747de9ae63030ca32611497c827"))
        XCTAssertEqual(SMB3Crypto.cmac(key: key, hex("""
            6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51
            30c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710
            """)), hex("51f0bebf7e3b9d92fc49741779363cfe"))
    }

    func testEncryptionRoundTripAndTamperCheck() throws {
        let key = Data(repeating: 7, count: 16)
        let message = Data((0..<200).map { UInt8($0) })
        let frame = try SMB3Crypto.encrypt(message, key: key, sessionID: 42)
        XCTAssertEqual(frame.prefix(4), Data([0xFD, 0x53, 0x4D, 0x42]))
        XCTAssertEqual(frame.count, 52 + message.count)
        XCTAssertEqual(try SMB3Crypto.decrypt(frame, key: key), message)
        var tampered = frame
        tampered[60] ^= 1
        XCTAssertThrowsError(try SMB3Crypto.decrypt(tampered, key: key))
    }

    /// On an encrypted connection a plain answer is refused (anyone on the
    /// path could send one); an encrypted one opens.
    func testEncryptedRequestTakesOnlyAnEncryptedAnswer() throws {
        let key = Data(repeating: 7, count: 16)
        var plain = Data([0xFE, 0x53, 0x4D, 0x42])
        plain.append(Data(count: 60))
        let sealed = try SMB3Crypto.encrypt(plain, key: key, sessionID: 1)
        let opened = try SMB2Client.unseal(sealed, key: key)
        XCTAssertTrue(opened.sealed)
        XCTAssertEqual(opened.message, plain)
        XCTAssertFalse(try SMB2Client.unseal(plain, key: key).sealed)
        XCTAssertNoThrow(try SMB2Client.checkSealed(sent: true, received: true))
        XCTAssertNoThrow(try SMB2Client.checkSealed(sent: false, received: false))
        XCTAssertThrowsError(try SMB2Client.checkSealed(sent: true, received: false))
    }

    func testOnlyAccessDeniedIsARefusal() {
        XCTAssertTrue(SMB2Client.error(SMB2Client.Status.accessDenied, doing: "listing a folder").isRefusal)
        XCTAssertFalse(SMB2Client.error(SMB2Client.Status.logonFailure, doing: "signing in").isRefusal)
    }

    func testKeyDerivationShape() {
        let a = SMB3Crypto.kdf(key: Data(repeating: 1, count: 16), label: "SMBSigningKey", context: Data(count: 64))
        let b = SMB3Crypto.kdf(key: Data(repeating: 1, count: 16), label: "SMBC2SCipherKey", context: Data(count: 64))
        XCTAssertEqual(a.count, 16)
        XCTAssertNotEqual(a, b)
    }

    func testNegotiateContextsRoundTrip() {
        let contexts = SMB2Client.negotiateContexts()
        // Preauth (8 + 38, padded to 48), encryption (8 + 4, padded to 16), signing (8 + 6).
        XCTAssertEqual(contexts.count, 48 + 16 + 14)
        let picked = SMB2Client.parseNegotiateContexts(Data(count: 8) + contexts, offset: 8, count: 3)
        XCTAssertEqual(picked.cipher, SMB2Client.aes128GCM, "the first cipher offered")
        XCTAssertEqual(picked.signing, 2, "the first signing algorithm offered (GMAC)")
        let none = SMB2Client.parseNegotiateContexts(Data(), offset: 0, count: 0)
        XCTAssertEqual(none.cipher, 0)
        XCTAssertEqual(none.signing, 1, "AES-CMAC when the server names none")
    }

    /// A READ reply only as long as the SMB2 header must fail, not crash
    /// (it used to index byte 66 of a 64-byte frame).
    func testShortReadReplyThrows() throws {
        var header = Data([0xFE, 0x53, 0x4D, 0x42]); header += Data(count: 60)
        XCTAssertThrowsError(try SMB2Client.readData(header, body: 64))
        // A whole reply: StructureSize 17, DataOffset 80, length 3, then the data.
        var w = SMBWriter()
        w.u16(17); w.u8(80); w.u8(0); w.u32(3); w.u32(0); w.u32(0)
        let reply = header + w.data + Data([1, 2, 3])
        XCTAssertEqual(try SMB2Client.readData(reply, body: 64), Data([1, 2, 3]))
        // A length past the end gives nothing rather than reading outside.
        var lying = SMBWriter()
        lying.u16(17); lying.u8(80); lying.u8(0); lying.u32(1_000_000); lying.u32(0); lying.u32(0)
        XCTAssertEqual(try SMB2Client.readData(header + lying.data, body: 64), Data())
    }
}
