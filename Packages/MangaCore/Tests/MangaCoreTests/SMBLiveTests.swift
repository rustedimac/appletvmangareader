import XCTest
@testable import MangaCore

/// SMB against a real share, when one is given (skipped otherwise, as in
/// CI). Set MR_SMB_URL (smb://server/share), and MR_SMB_USER and
/// MR_SMB_PASSWORD for a login; MR_SMB_FILE names a file in the share to
/// read. Used for macOS file sharing, Samba, Synology, QNAP and Windows.
final class SMBLiveTests: XCTestCase {
    func source() throws -> SMBSource {
        let env = ProcessInfo.processInfo.environment
        guard let text = env["MR_SMB_URL"], let url = URL(string: text) else { throw XCTSkip("MR_SMB_URL not set") }
        #if canImport(Network)
        return SMBSource(address: try SMBAddress(url), username: env["MR_SMB_USER"] ?? "", password: env["MR_SMB_PASSWORD"] ?? "",
                         connector: { host, port in try await NWSMBStream.connect(host: host, port: port) })
        #else
        throw XCTSkip("No Network framework")
        #endif
    }

    func testListsReadsAndReportsTheConnection() async throws {
        let share = try source()
        let root = try await share.list("")
        let client = try await share.connectionForTests()
        let dialect = await client.dialect, encrypting = await client.encrypting, guest = await client.isGuest
        print("SMB live: dialect 0x\(String(dialect, radix: 16)), encrypted \(encrypting), guest \(guest), \(root.count) items")
        if let file = ProcessInfo.processInfo.environment["MR_SMB_FILE"] {
            let size = try await share.size(of: file)
            let start = Date()
            let head = try await share.read(file, range: 0..<min(size, 8 << 20))
            let seconds = Date().timeIntervalSince(start)
            print("SMB live: read \(head.count) bytes in \(String(format: "%.2f", seconds)) s")
            XCTAssertEqual(head.count, min(size, 8 << 20))
        }
    }
}
