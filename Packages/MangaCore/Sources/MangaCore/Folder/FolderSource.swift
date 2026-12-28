import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// One file or folder in a `FolderSource`.
public struct FolderEntry: Hashable, Sendable {
    /// The last path component, as the file system or server spells it.
    public var name: String
    /// Path from the source's root, components joined with "/", no leading
    /// or trailing slash. The root itself is "".
    public var path: String
    public var isDirectory: Bool
    /// Bytes, for files, when the source says.
    public var size: Int?
    public var modified: Date?

    public init(name: String, path: String, isDirectory: Bool, size: Int? = nil, modified: Date? = nil) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
    }

    /// Lowercased extension ("" for none).
    public var fileExtension: String { (name as NSString).pathExtension.lowercased() }

    /// The name without its extension, for titles.
    public var baseName: String {
        isDirectory ? name : (name as NSString).deletingPathExtension
    }
}

/// A tree of files the Folder server type reads: a folder on the device,
/// a WebDAV share, or an SMB share. Paths are relative to the
/// root the user picked (see `FolderEntry.path`).
public protocol FolderSource: Sendable {
    /// The files and folders directly inside `path` ("" = the root). Hidden
    /// files may be included; `FolderLayout` skips them.
    func list(_ path: String) async throws -> [FolderEntry]

    /// The bytes of the file at `path`: all of it when `range` is nil, else
    /// just that byte range (clamped to the file).
    func read(_ path: String, range: Range<Int>?) async throws -> Data

    /// The size of the file at `path` in bytes.
    func size(of path: String) async throws -> Int

    /// Saves the whole file at `path` to `file` on this device, a piece at
    /// a time where the source can, so a book of any size fits (the archive
    /// cache then maps it from disk). Reports to `DownloadProgress.current`.
    func download(_ path: String, to file: URL) async throws

    /// A `file://` URL for the file at `path` when it's on this device, so
    /// images can be read straight from disk. Nil for network sources.
    func localURL(for path: String) -> URL?
}

public extension FolderSource {
    func localURL(for path: String) -> URL? { nil }

    /// Through `read`, so in memory: for sources without a streamed read.
    func download(_ path: String, to file: URL) async throws {
        try await read(path, range: nil).write(to: file)
    }
}

/// A problem with a folder source, worded for the person using the app.
public struct FolderError: Error, LocalizedError, Equatable, Sendable {
    public var message: String
    /// The answer was that this login may not open it, or that it's gone,
    /// unlike a failed connection or a listing that couldn't be read.
    public var isRefusal: Bool
    /// Nothing answered, or the connection was lost before an answer came.
    public var isUnanswered: Bool

    public init(_ message: String, isRefusal: Bool = false, isUnanswered: Bool = false) {
        self.message = message
        self.isRefusal = isRefusal
        self.isUnanswered = isUnanswered
    }

    public var errorDescription: String? { message }
}

/// Path helpers shared by the sources.
enum FolderPath {
    /// "a/b" + "c" = "a/b/c"; "" + "c" = "c".
    static func join(_ parent: String, _ name: String) -> String {
        parent.isEmpty ? name : parent + "/" + name
    }

    /// The path's components, or nil when it tries to leave the root
    /// ("..", or an absolute path).
    static func components(_ path: String) -> [String]? {
        guard !path.hasPrefix("/") else { return nil }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !parts.contains(".."), !parts.contains(".") else { return nil }
        return parts
    }

    /// The last component ("" for the root).
    static func name(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? ""
    }

    /// The parent's path ("" for top-level items and the root).
    static func parent(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }
}

// MARK: - A folder on this device

/// Files under a folder the app can read directly: its own Documents
/// folder ("On This iPhone"), or one picked in the Files app (the app
/// holds a security-scoped bookmark and starts access before making this).
public struct LocalFolderSource: FolderSource {
    public let root: URL

    public init(root: URL) {
        self.root = root.standardizedFileURL
    }

    func url(for path: String) throws -> URL {
        guard let parts = FolderPath.components(path) else { throw MangaError.notFound }
        return parts.reduce(root) { $0.appendingPathComponent($1) }
    }

    public func list(_ path: String) async throws -> [FolderEntry] {
        let folder = try url(for: path)
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let items: [URL]
        do {
            items = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)
        } catch {
            if !FileManager.default.fileExists(atPath: folder.path) { throw MangaError.notFound }
            throw FolderError("The folder can't be read: \(error.localizedDescription)",
                              isRefusal: (error as? CocoaError)?.code == .fileReadNoPermission)
        }
        return items.map { item in
            let values = try? item.resourceValues(forKeys: Set(keys))
            let name = item.lastPathComponent
            return FolderEntry(name: name, path: FolderPath.join(path, name), isDirectory: values?.isDirectory ?? false,
                               size: values?.fileSize, modified: values?.contentModificationDate)
        }
    }

    public func read(_ path: String, range: Range<Int>?) async throws -> Data {
        let file = try url(for: path)
        guard let handle = try? FileHandle(forReadingFrom: file) else { throw MangaError.notFound }
        defer { try? handle.close() }
        guard let range else { return try handle.readToEnd() ?? Data() }
        try handle.seek(toOffset: UInt64(max(0, range.lowerBound)))
        return try handle.read(upToCount: max(0, range.count)) ?? Data()
    }

    public func size(of path: String) async throws -> Int {
        let file = try url(for: path)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              let size = attributes[.size] as? NSNumber else { throw MangaError.notFound }
        return size.intValue
    }

    public func download(_ path: String, to file: URL) async throws {
        let source = try url(for: path)
        guard FileManager.default.fileExists(atPath: source.path) else { throw MangaError.notFound }
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.copyItem(at: source, to: file)
    }

    public func localURL(for path: String) -> URL? { try? url(for: path) }
}

/// A source that can't be read on this device yet, e.g. an `smb://`
/// address before the SMB client exists, or a folder picked on another
/// device. Every call explains why.
public struct UnavailableFolderSource: FolderSource {
    public let reason: String

    public init(reason: String) {
        self.reason = reason
    }

    public func list(_ path: String) async throws -> [FolderEntry] { throw FolderError(reason) }
    public func read(_ path: String, range: Range<Int>?) async throws -> Data { throw FolderError(reason) }
    public func size(of path: String) async throws -> Int { throw FolderError(reason) }
}

// MARK: - Picking the source for a saved server

/// Makes the `FolderSource` for a Folder server from its address:
/// `http(s)://` is WebDAV, `file://` a folder on this device, `smb://` an
/// SMB share (`SMBSource`).
public enum FolderSources {
    public static func make(config: ServerConfig, credential: ServerCredential?, transport: HTTPTransport) -> FolderSource {
        let url = config.baseURL
        switch url.scheme?.lowercased() {
        case "http", "https":
            guard let username = credential?.username, !username.isEmpty else {
                return WebDAVSource(baseURL: url, transport: transport)
            }
            let auth = PasswordAuth(username: username, password: credential?.password ?? "")
            return WebDAVSource(baseURL: url, transport: PasswordAuthTransport(inner: transport, auth: auth, origins: [url]))
        case "file":
            guard let folder = LocalFolderAccess.resolve(config) else {
                if BooksLibrary.isBooks(config) { return UnavailableFolderSource(reason: BooksLibrary.elsewhereReason) }
                return UnavailableFolderSource(reason: DeviceName.words("This folder isn't on this device. Folders picked in the Files app open only on the device they were picked on; pick it again in \(DeviceName.isMac ? "Settings > Files > Folders" : "Settings → Servers") if it moved."))
            }
            return LocalFolderSource(root: folder)
        case "smb":
            #if canImport(Network)
            do {
                let address = try SMBAddress(url)
                return SMBSource(address: address, username: credential?.username ?? "", password: credential?.password ?? "",
                                 connector: { host, port in try await NWSMBStream.connect(host: host, port: port) })
            } catch {
                return UnavailableFolderSource(reason: (error as? FolderError)?.message ?? "Use an address like smb://server/share.")
            }
            #else
            return UnavailableFolderSource(reason: "SMB isn't available on this system. Use the share's WebDAV address.")
            #endif
        default:
            return UnavailableFolderSource(reason: "Use a WebDAV address that starts with http:// or https://.")
        }
    }
}

/// Folders on this device. A folder picked in the Files app is only
/// readable through a security-scoped bookmark the app keeps (iOS:
/// `FolderBookmarks`), so the app installs a resolver; the address saved
/// with the server is just for showing its name.
///
/// `onThisDeviceURL` stands for the app's own Documents folder ("On My
/// iPhone → ato。Reader" in the Files app), whose real path changes when
/// the app is updated.
public enum LocalFolderAccess {
    public static let onThisDeviceURL = URL(string: "file:///on-this-device/")!

    /// The fallback name; the app names it "On This iPhone/iPad".
    public static let onThisDeviceName = "On This Device"

    public typealias Resolver = @Sendable (ServerConfig) -> URL?

    private static let lock = NSLock()
    private static var resolver: Resolver?

    /// Called once at launch by the app.
    public static func setResolver(_ resolver: @escaping Resolver) {
        lock.lock()
        self.resolver = resolver
        lock.unlock()
    }

    /// The app's Documents folder, created if needed.
    public static var documentsFolder: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// The readable folder for a `file://` Folder server, or nil when it
    /// isn't on this device.
    public static func resolve(_ config: ServerConfig) -> URL? {
        if BooksLibrary.isBooks(config) {
            // The app's own Books folder (`BooksLibrary`), on iPhone and
            // iPad only.
            #if os(iOS)
            let folder = BooksLibrary.folder
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
            #else
            return nil
            #endif
        }
        if config.baseURL == onThisDeviceURL {
            #if os(tvOS)
            return nil
            #else
            return documentsFolder
            #endif
        }
        lock.lock()
        let custom = resolver
        lock.unlock()
        if let url = custom?(config) { return url }
        return FileManager.default.fileExists(atPath: config.baseURL.path) ? config.baseURL : nil
    }
}
