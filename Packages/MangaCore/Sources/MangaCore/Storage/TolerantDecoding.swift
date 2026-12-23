import Foundation

/// Decoding helpers for saved data. Saved data outlives the build that
/// wrote it, so a field that's missing (saved before it existed) or holds a
/// value this build doesn't know (an enum case from a newer build) falls
/// back to a default instead of failing the value that holds it. Use these
/// in every `init(from:)` of a type the app saves (see
/// docs/UPGRADE_SAFETY.md; `SavedDataUpgradeTests` checks every field).
extension KeyedDecodingContainer {
    /// The value, or `fallback` when it's missing or can't be read.
    func tolerant<T: Decodable>(_ key: Key, default fallback: @autoclosure () -> T) -> T {
        ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback()
    }

    /// The value, or nil when it's missing or can't be read.
    func tolerant<T: Decodable>(_ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }

    /// Whether there's a value that can't be read as `type`, for fields
    /// where the default would show or unlock something. Missing or null
    /// is false.
    func isUnreadable<T: Decodable>(_ key: Key, as type: T.Type) -> Bool {
        do { _ = try decodeIfPresent(type, forKey: key) } catch { return true }
        return false
    }

    /// The elements that can be read; unreadable ones are skipped.
    func tolerantArray<T: Decodable>(_ key: Key) -> [T] {
        ((try? decodeIfPresent([Lossy<T>].self, forKey: key)) ?? nil)?.compactMap(\.value) ?? []
    }

    /// The entries that can be read; unreadable ones are skipped.
    func tolerantDictionary<T: Decodable>(_ key: Key) -> [String: T] {
        ((try? decodeIfPresent([String: Lossy<T>].self, forKey: key)) ?? nil)?.compactMapValues(\.value) ?? [:]
    }
}

/// Set while decoding when content rules that can't be read were replaced
/// (levels by stricter ones) or dropped (Not Tracked), so
/// `AppStateUpgrade.decode` has the original kept.
final class ReplacedLevels: @unchecked Sendable {
    static let key = CodingUserInfoKey(rawValue: "replacedLevels")!
    var any = false
}

extension Decoder {
    func noteReplacedLevels() { (userInfo[ReplacedLevels.key] as? ReplacedLevels)?.any = true }
}
