import Foundation
import MangaCore

/// Folders picked in the Files app for a Folder server (docs/FOLDERS.md).
/// iOS lets the app read a picked folder again later only through a
/// security-scoped bookmark, kept here per server and per device (it
/// means nothing on another device, so it isn't synced or backed up).
///
/// `install()` hands MangaCore a resolver, so `FolderSources` gets the
/// real folder for a server whose saved address is just its name.
enum FolderBookmarks {
    static let defaultsKey = "mangareader.folderBookmarks"

    #if targetEnvironment(macCatalyst)
    // A plain bookmark on the Mac opens its folder only until a restart.
    private static let createOptions: URL.BookmarkCreationOptions = .withSecurityScope
    private static let resolveOptions: URL.BookmarkResolutionOptions = .withSecurityScope
    #else
    private static let createOptions: URL.BookmarkCreationOptions = []
    private static let resolveOptions: URL.BookmarkResolutionOptions = []
    #endif

    /// Folders already opened this launch, kept accessed until the app quits.
    private static let lock = NSLock()
    private static var opened: [UUID: URL] = [:]

    static func install() {
        LocalFolderAccess.setResolver { config in url(for: config.id) }
    }

    /// Remembers `folder` (just picked in the Files app) for `server`.
    /// Returns false when iOS won't make a bookmark for it.
    @discardableResult
    static func save(_ folder: URL, for server: UUID) -> Bool {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        guard let data = try? folder.bookmarkData(options: createOptions, includingResourceValuesForKeys: nil, relativeTo: nil) else {
            return false
        }
        var all = stored()
        all[server.uuidString] = data
        UserDefaults.standard.set(all, forKey: defaultsKey)
        lock.lock()
        if let old = opened.removeValue(forKey: server) { old.stopAccessingSecurityScopedResource() }
        lock.unlock()
        return true
    }

    static func remove(_ server: UUID) {
        var all = stored()
        all[server.uuidString] = nil
        UserDefaults.standard.set(all, forKey: defaultsKey)
        lock.lock()
        if let old = opened.removeValue(forKey: server) { old.stopAccessingSecurityScopedResource() }
        lock.unlock()
    }

    /// The folder for `server`, with access started, or nil when there's
    /// no bookmark or the folder is gone.
    static func url(for server: UUID) -> URL? {
        lock.lock()
        defer { lock.unlock() }
        if let known = opened[server] { return known }
        guard let data = stored()[server.uuidString] else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: resolveOptions, relativeTo: nil, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { return nil }
        if stale, let fresh = try? url.bookmarkData(options: createOptions, includingResourceValuesForKeys: nil, relativeTo: nil) {
            var all = stored()
            all[server.uuidString] = fresh
            UserDefaults.standard.set(all, forKey: defaultsKey)
        }
        opened[server] = url
        return url
    }

    private static func stored() -> [String: Data] {
        UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Data] ?? [:]
    }
}
