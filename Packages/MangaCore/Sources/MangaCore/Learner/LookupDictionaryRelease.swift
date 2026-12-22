import Foundation
import Compression
import CryptoKit

// Getting the Look Up dictionary onto the device (docs/LOOKUP.md). The
// database is not in the app: it is built by a workflow in the app's
// repository and published as a release asset, with a small manifest next
// to it. The app downloads the manifest, then the gzipped database, checks
// it and keeps it in Application Support.

/// `learner-dict.json` in the release.
public struct LookupDictionaryManifest: Codable, Hashable, Sendable {
    /// Must equal `LookupDictionarySchema.version` for this build to read the file.
    public var schema: String
    /// The build date, "20261129". Newer sorts higher.
    public var version: String
    /// The asset's file name in the same release.
    public var file: String
    /// Size of the download.
    public var compressedBytes: Int
    /// Size on the device.
    public var bytes: Int
    /// SHA-256 of the database after decompression, lowercase hex.
    public var sha256: String
    public var entries: Int?
    /// Ed25519 signature of `signedText`, base64, made by the release
    /// build (`tools/learner-dict/sign_manifests.py`).
    public var signature: String?

    public init(schema: String, version: String, file: String, compressedBytes: Int, bytes: Int, sha256: String,
                entries: Int? = nil, signature: String? = nil) {
        self.schema = schema; self.version = version; self.file = file
        self.compressedBytes = compressedBytes; self.bytes = bytes; self.sha256 = sha256; self.entries = entries
        self.signature = signature
    }

    /// What the signature covers. The checksum pins the database, so a
    /// signed manifest vouches for the file it names.
    public var signedText: String {
        ["atoreader-lookup-v1", schema, version, file, String(bytes), sha256.lowercased()].joined(separator: "\n")
    }

    /// Signed by the key the release build holds.
    public func isSigned(by key: Curve25519.Signing.PublicKey = LookupDictionaryRelease.signingKey) -> Bool {
        guard let signature, let raw = Data(base64Encoded: signature) else { return false }
        return key.isValidSignature(raw, for: Data(signedText.utf8))
    }

    /// This build can read the database.
    public var isReadable: Bool { schema == LookupDictionarySchema.version }

    /// A file name only: the manifest can't point the download anywhere else.
    public var hasSafeFileName: Bool {
        !file.isEmpty && !file.contains("/") && !file.contains("\\") && !file.hasPrefix(".") && file.count < 100
    }

    public func isNewer(than installed: LookupDictionaryManifest?) -> Bool {
        guard let installed else { return true }
        return version > installed.version
    }
}

public enum LookupDictionaryRelease {
    /// The fixed release the workflow keeps up to date.
    public static let base = URL(string: "https://github.com/rustedimac/ato-reader-downloads/releases/download/learner-dict-latest/")!
    public static let manifestName = "learner-dict.json"
    /// The public half of the key `ato-reader-downloads` signs manifests
    /// with (its secret LOOKUP_SIGNING_KEY). A new key needs an app update.
    public static let signingKey = try! Curve25519.Signing.PublicKey(
        rawRepresentation: Data(base64Encoded: "f9kn7mw10HKPjR9VpWcBpwONPIJQ64tVMv2vCyZWY0A=")!)

    public static var manifestURL: URL { base.appendingPathComponent(manifestName) }

    public static func fileURL(for manifest: LookupDictionaryManifest) -> URL? {
        manifest.hasSafeFileName ? base.appendingPathComponent(manifest.file) : nil
    }

    /// Days between checks for a newer dictionary.
    public static let checkInterval: TimeInterval = 30 * 24 * 3600

    public static func isCheckDue(lastCheck: Date?, now: Date = Date()) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= checkInterval || lastCheck > now
    }
}

public enum LookupDictionaryInstallError: Error, Equatable {
    /// The release or the file isn't there (HTTP 404): nothing has been published yet.
    case notPublished
    /// The published dictionary needs a newer version of the app.
    case needsNewerApp
    case badManifest
    case badDownload
    case checksumMismatch
    case notADictionary
}

/// What the person sees about the dictionary in Settings and in the panel.
public enum LookupDictionaryState: Equatable, Sendable {
    case notInstalled
    /// 0…1.
    case downloading(Double)
    case installing
    case installed(LookupDictionaryManifest)
    case failed(LookupDictionaryInstallError)

    public var isInstalled: Bool { if case .installed = self { return true }; return false }
    public var isBusy: Bool {
        switch self {
        case .downloading, .installing: return true
        default: return false
        }
    }

    /// One line for the row under the Download button.
    public static func message(for error: LookupDictionaryInstallError) -> String {
        switch error {
        case .notPublished: return "Dictionary isn't available yet. Try again later."
        case .needsNewerApp: return "The dictionary needs a newer version of the app."
        case .badManifest, .badDownload, .checksumMismatch, .notADictionary:
            return "The download didn't finish correctly. Try again."
        }
    }
}

/// Reads a gzip file as a stream, so a 60 MB database never sits in memory.
public enum Gzip {
    public enum Failure: Error { case notGzip, corrupt, io }

    /// Offset of the deflate data after the gzip header.
    static func headerLength(_ bytes: [UInt8]) throws -> Int {
        guard bytes.count >= 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else { throw Failure.notGzip }
        let flags = bytes[3]
        var i = 10
        if flags & 0x04 != 0 {                      // FEXTRA
            guard i + 2 <= bytes.count else { throw Failure.corrupt }
            i += 2 + Int(bytes[i]) + Int(bytes[i + 1]) << 8
        }
        for flag in [UInt8(0x08), 0x10] where flags & flag != 0 {   // FNAME, FCOMMENT: zero-terminated
            while i < bytes.count, bytes[i] != 0 { i += 1 }
            i += 1
        }
        if flags & 0x02 != 0 { i += 2 }             // FHCRC
        guard i < bytes.count else { throw Failure.corrupt }
        return i
    }

    /// Decompresses `source` (a .gz file) into `destination`, returning the
    /// size written. `progress` gets the fraction of the input consumed.
    /// More than `limit` bytes out is `Failure.corrupt`, so a wrong or
    /// hostile file can't fill the disk before its checksum is checked.
    @discardableResult
    public static func inflate(_ source: URL, to destination: URL, limit: Int = .max,
                               progress: ((Double) -> Void)? = nil) throws -> Int {
        guard let input = try? FileHandle(forReadingFrom: source) else { throw Failure.io }
        defer { try? input.close() }
        let total = (try? FileManager.default.attributesOfItem(atPath: source.path)[.size] as? Int) ?? 0
        guard let head = try? input.read(upToCount: 1 << 16), !head.isEmpty else { throw Failure.notGzip }
        let start = try headerLength([UInt8](head))
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        guard let output = try? FileHandle(forWritingTo: destination) else { throw Failure.io }
        defer { try? output.close() }

        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { throw Failure.io }
        defer { compression_stream_destroy(stream) }
        let bufferSize = 1 << 16
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }

        var chunk = head.subdata(in: start..<head.count)
        var consumed = start
        var written = 0
        var finished = false
        while !finished {
            if chunk.isEmpty {
                chunk = (try? input.read(upToCount: bufferSize)) ?? Data()
            }
            let atEnd = chunk.isEmpty
            var status = COMPRESSION_STATUS_OK
            try chunk.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                stream.pointee.src_ptr = raw.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer(buffer)
                stream.pointee.src_size = raw.count
                repeat {
                    stream.pointee.dst_ptr = buffer
                    stream.pointee.dst_size = bufferSize
                    status = compression_stream_process(stream, atEnd ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0)
                    guard status != COMPRESSION_STATUS_ERROR else { throw Failure.corrupt }
                    let produced = bufferSize - stream.pointee.dst_size
                    if produced > 0 {
                        do { try output.write(contentsOf: Data(bytes: buffer, count: produced)) } catch { throw Failure.io }
                        written += produced
                        guard written <= limit else { throw Failure.corrupt }
                    }
                } while status == COMPRESSION_STATUS_OK && (stream.pointee.src_size > 0 || stream.pointee.dst_size == 0)
            }
            consumed += chunk.count
            chunk = Data()
            if total > 0 { progress?(min(1, Double(consumed) / Double(total))) }
            if status == COMPRESSION_STATUS_END { finished = true } else if atEnd { throw Failure.corrupt }
        }
        return written
    }
}

public enum FileChecksum {
    /// SHA-256 of a file, lowercase hex, read in pieces.
    public static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let data = try handle.read(upToCount: 1 << 20), !data.isEmpty { hasher.update(data: data) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// The dictionary's files on the device: `dictionary.sqlite` and the
/// manifest it was installed from, in a folder under Application Support
/// that is left out of backups (it can always be downloaded again).
public struct LookupDictionaryFiles: Sendable {
    /// The main dictionary, or one language's meanings (`LookupGlosses.swift`).
    public enum Kind: Sendable, Equatable {
        case dictionary
        /// JMdict code ("ger").
        case glosses(String)
        /// KanjiVG stroke order (LookupStrokes.swift).
        case strokes
        /// The Korean dictionary (KoreanDictionary.swift).
        case korean
        /// One language's meanings for the Korean dictionary ("eng").
        case koreanGlosses(String)
    }

    public let directory: URL
    public let kind: Kind

    public init(directory: URL, kind: Kind = .dictionary) {
        self.directory = directory
        self.kind = kind
    }

    private var stem: String {
        switch kind {
        case .dictionary: return "dictionary"
        case .glosses(let code): return "glosses-\(code)"
        case .strokes: return "strokes"
        case .korean: return "korean"
        case .koreanGlosses(let code): return "korean-\(code)"
        }
    }

    /// The schema a manifest must name for this kind of file.
    public var schema: String {
        switch kind {
        case .dictionary: return LookupDictionarySchema.version
        case .glosses: return LookupGlossSchema.version
        case .strokes: return LookupStrokeSchema.version
        case .korean: return KoreanDictionarySchema.version
        case .koreanGlosses: return KoreanGlossSchema.version
        }
    }

    public var database: URL { directory.appendingPathComponent("\(stem).sqlite") }
    public var manifestFile: URL { directory.appendingPathComponent("\(stem).json") }

    /// The installed dictionary's manifest, when the database is there too.
    public var installed: LookupDictionaryManifest? {
        guard FileManager.default.fileExists(atPath: database.path), let data = try? Data(contentsOf: manifestFile) else { return nil }
        return try? JSONDecoder().decode(LookupDictionaryManifest.self, from: data)
    }

    public static func decodeManifest(_ data: Data, schema: String = LookupDictionarySchema.version) throws -> LookupDictionaryManifest {
        guard let manifest = try? JSONDecoder().decode(LookupDictionaryManifest.self, from: data),
              manifest.hasSafeFileName, manifest.sha256.count == 64, manifest.bytes > 0 else {
            throw LookupDictionaryInstallError.badManifest
        }
        guard manifest.schema == schema else { throw LookupDictionaryInstallError.needsNewerApp }
        return manifest
    }

    /// `decodeManifest`, for a manifest downloaded from a release: it must
    /// carry a good signature, since its checksum comes from the same place
    /// as the file.
    public static func verifiedManifest(_ data: Data, schema: String = LookupDictionarySchema.version,
                                        key: Curve25519.Signing.PublicKey = LookupDictionaryRelease.signingKey) throws -> LookupDictionaryManifest {
        let manifest = try decodeManifest(data, schema: schema)
        guard manifest.isSigned(by: key) else { throw LookupDictionaryInstallError.badManifest }
        return manifest
    }

    /// Unpacks a downloaded .gz, checks it against the manifest and that it
    /// opens as a dictionary, then puts it in place. The old dictionary
    /// stays until the new one has passed every check.
    public func install(compressed: URL, manifest: LookupDictionaryManifest, progress: ((Double) -> Void)? = nil) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let staging = directory.appendingPathComponent("\(stem).sqlite.new")
        try? fm.removeItem(at: staging)
        defer { try? fm.removeItem(at: staging) }
        do { try Gzip.inflate(compressed, to: staging, limit: manifest.bytes, progress: progress) } catch {
            throw LookupDictionaryInstallError.badDownload
        }
        guard (try? FileChecksum.sha256(of: staging)) == manifest.sha256.lowercased() else {
            throw LookupDictionaryInstallError.checksumMismatch
        }
        do {
            switch kind {
            case .dictionary: _ = try LookupDictionary(path: staging.path)
            case .glosses: _ = try LookupGlossDictionary(path: staging.path)
            case .strokes: _ = try LookupStrokeDictionary(path: staging.path)
            case .korean: _ = try KoreanDictionary(path: staging.path)
            case .koreanGlosses: _ = try KoreanGlossDictionary(path: staging.path)
            }
        } catch LookupDictionaryError.wrongSchema {
            throw LookupDictionaryInstallError.needsNewerApp
        } catch {
            throw LookupDictionaryInstallError.notADictionary
        }
        // Swapped in one step: a crash or full disk never leaves no
        // dictionary where the old one worked.
        if fm.fileExists(atPath: database.path) {
            _ = try fm.replaceItemAt(database, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: database)
        }
        try JSONEncoder().encode(manifest).write(to: manifestFile, options: .atomic)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }

    public func remove() {
        try? FileManager.default.removeItem(at: database)
        try? FileManager.default.removeItem(at: manifestFile)
    }

    /// "19 MB".
    public static func sizeLabel(bytes: Int) -> String {
        let mb = Double(bytes) / 1_000_000
        return mb >= 10 ? "\(Int(mb.rounded())) MB" : String(format: "%.1f MB", mb)
    }

    /// "29 November 2026" style date from a manifest version ("20261129"); the version itself when it isn't a date.
    public static func dateLabel(version: String, locale: Locale = .current) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX"); parser.timeZone = TimeZone(identifier: "UTC"); parser.dateFormat = "yyyyMMdd"
        guard version.count == 8, let date = parser.date(from: version) else { return version }
        let out = DateFormatter()
        out.locale = locale; out.timeZone = TimeZone(identifier: "UTC"); out.dateStyle = .long
        return out.string(from: date)
    }
}
