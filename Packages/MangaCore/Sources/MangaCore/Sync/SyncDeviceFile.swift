import Compression
import Foundation

/// One device's records as a file, in the format of
/// `Tests/MangaCoreTests/Fixtures/AtoSync/README.md`.
enum SyncDeviceFile {
    static let format = "ato-sync"
    static let version = 1

    enum ReadError: Error, Equatable {
        case notASyncFile
        case newerVersion(Int)
    }

    /// Records of unknown kinds and fields are kept as they are.
    static func records(in data: Data) throws -> [SyncRecord] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["format"] as? String == format, let version = root["version"] as? Int else { throw ReadError.notASyncFile }
        guard version <= Self.version else { throw ReadError.newerVersion(version) }
        guard let items = root["records"] as? [[String: Any]] else { throw ReadError.notASyncFile }
        return try items.map { item in
            guard let key = item["key"] as? String, let kind = item["kind"] as? String, key.hasPrefix(kind + "/"),
                  let time = item["modifiedAtMs"] as? Double, let device = item["deviceID"] as? String
            else { throw ReadError.notASyncFile }
            var payload: Data?
            if item["deleted"] as? Bool != true {
                guard let value = item["value"] else { throw ReadError.notASyncFile }
                payload = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
            }
            return SyncRecord(key: key, kind: SyncKind(kind), payload: payload, modifiedAt: Date(milliseconds: time), deviceID: device)
        }
    }

    static func data(_ records: [SyncRecord], device: String) throws -> Data {
        let items = try records.map { record -> [String: Any] in
            var item: [String: Any] = ["key": record.key, "kind": record.kind.rawValue,
                                       "modifiedAtMs": Int64(record.modifiedAt.milliseconds), "deviceID": record.deviceID]
            if let payload = record.payload {
                item["value"] = try JSONSerialization.jsonObject(with: payload, options: .fragmentsAllowed)
            } else {
                item["deleted"] = true
            }
            return item
        }
        return try JSONSerialization.data(withJSONObject: ["format": format, "version": version, "device": device, "records": items],
                                          options: .sortedKeys)
    }
}

extension Gzip {
    static func compress(_ data: Data) throws -> Data {
        // Room for data that doesn't get smaller.
        var body = Data(count: data.count + data.count / 1000 + 1024)
        let size = body.withUnsafeMutableBytes { out in
            data.withUnsafeBytes { input -> Int in
                guard let to = out.bindMemory(to: UInt8.self).baseAddress,
                      let from = input.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_encode_buffer(to, out.count, from, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard size > 0 else { throw Failure.corrupt }
        var file = Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 0xff]) + body.prefix(size)
        for number in [CRC32.checksum(data), data.count] {
            withUnsafeBytes(of: UInt32(truncatingIfNeeded: number).littleEndian) { file.append(contentsOf: $0) }
        }
        return file
    }

    static func decompress(_ file: Data) throws -> Data {
        let bytes = [UInt8](file)
        let start = try headerLength(bytes), end = bytes.count - 8
        guard start < end else { throw Failure.corrupt }
        func number(at i: Int) -> Int { (0..<4).reduce(0) { $0 | Int(bytes[i + $1]) << (8 * $1) } }
        let data = try ZipArchive.inflate(Data(bytes[start..<end]), size: number(at: end + 4))
        guard CRC32.checksum(data) == number(at: end) else { throw Failure.corrupt }
        return data
    }
}
