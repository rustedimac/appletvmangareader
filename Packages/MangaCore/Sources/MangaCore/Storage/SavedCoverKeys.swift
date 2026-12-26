import Foundation

/// Kavita cover addresses are saved without `apiKey`. This takes one out of
/// what is already saved (`…-cover?apiKey=KEY&seriesId=12`). It works on the
/// saved bytes, so nothing else changes and copies that can't be decoded are
/// cleaned too. Only that shape is touched: other saved addresses and ids
/// must stay exactly as they are, or progress and favorites no longer match
/// their series.
extension Data {
    /// Nil when there is nothing to take out.
    func withoutCoverKeys() -> Data? {
        let marker = Data("-cover?apiKey=".utf8)
        var out = Data(), rest = self[...]
        while let found = rest.range(of: marker) {
            out += rest[..<(found.upperBound - "apiKey=".utf8.count)]
            // To the first byte `HTTPClient.escape` never leaves in a key,
            // so the quote (or `\"`) that ends the text always stays.
            rest = rest[found.upperBound...].drop { byte in
                byte == UInt8(ascii: "%") || (byte < 0x80 && HTTPClient.queryAllowed.contains(Unicode.Scalar(byte)))
            }
            if rest.first == UInt8(ascii: "&") { rest = rest.dropFirst() }
        }
        return out.isEmpty ? nil : out + rest
    }
}

extension URL {
    var withoutCoverKey: URL {
        Data(absoluteString.utf8).withoutCoverKeys().flatMap { URL(string: String(decoding: $0, as: UTF8.self)) } ?? self
    }
}

extension KeyValueStore {
    /// `data(forKey:)` without saved cover keys; written back only when it
    /// held one.
    @discardableResult
    func dataWithoutCoverKeys(forKey key: String) -> Data? {
        guard let saved = data(forKey: key) else { return nil }
        guard let clean = saved.withoutCoverKeys() else { return saved }
        set(clean, forKey: key)
        return clean
    }
}

public enum SavedCoverKeys {
    /// Cleans the saved files; a marker in Caches, the one folder Apple TV
    /// lets apps write to, keeps later launches from going through them
    /// again. Call it before the stores that read them exist. A file that
    /// can't be read or written (a locked phone, a full disk) is left as it
    /// is and tried at the next launch.
    public static func cleanFilesOnce(
        support: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
        caches: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    ) {
        let fm = FileManager.default
        let done = caches.appendingPathComponent(".cover-keys-removed")
        guard !fm.fileExists(atPath: done.path) else { return }
        var complete = true
        for folder in ["WordList", "Downloads", "SeriesPages"].map({ support.appendingPathComponent($0) })
            + [caches.appendingPathComponent("HomeRows")] {
            guard let files = fm.enumerator(at: folder, includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in files {
                // Downloads/<server>/<series>/series.json is the deepest;
                // the chapter folders beside it hold no covers.
                if files.level == 3 { files.skipDescendants() }
                guard ["json", "unreadable"].contains(file.pathExtension) else { continue }
                do {
                    if let clean = try Data(contentsOf: file).withoutCoverKeys() {
                        try clean.write(to: file, options: .atomic)
                    }
                } catch {
                    complete = false
                }
            }
        }
        if complete { try? Data().write(to: done) }
    }
}
