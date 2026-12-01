import Foundation

/// Writes a ZIP with every file stored (no compression): enough for the
/// small EPUBs the demo servers hand out (`SampleBookFile`) and for tests.
public enum StoredZip {
    public static func make(_ files: [(path: String, data: Data)]) -> Data {
        var out = Data()
        var central = Data()
        func u16(_ data: inout Data, _ values: Int...) {
            for v in values { data.append(contentsOf: [UInt8(v & 0xff), UInt8((v >> 8) & 0xff)]) }
        }
        func u32(_ data: inout Data, _ values: Int...) {
            for v in values { u16(&data, v & 0xffff, (v >> 16) & 0xffff) }
        }
        for (path, body) in files {
            let name = Data(path.utf8)
            let crc = CRC32.checksum(body)
            let offset = out.count
            u32(&out, 0x04034b50)
            u16(&out, 20, 0, 0, 0, 0)
            u32(&out, crc, body.count, body.count)
            u16(&out, name.count, 0)
            out.append(name)
            out.append(body)
            u32(&central, 0x02014b50)
            u16(&central, 20, 20, 0, 0, 0, 0)
            u32(&central, crc, body.count, body.count)
            u16(&central, name.count, 0, 0, 0, 0)
            u32(&central, 0, offset)
            central.append(name)
        }
        let start = out.count
        out.append(central)
        u32(&out, 0x06054b50)
        u16(&out, 0, 0, files.count, files.count)
        u32(&out, central.count, start)
        u16(&out, 0)
        return out
    }
}

enum CRC32 {
    static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ data: Data) -> Int {
        var c: UInt32 = 0xFFFFFFFF
        for byte in data { c = table[Int((c ^ UInt32(byte)) & 0xff)] ^ (c >> 8) }
        return Int(c ^ 0xFFFFFFFF)
    }
}
