import Foundation

/// Character limits for every text field in the app (John 2026-11-29).
///
/// Names are limited by the layout: a server alias shows on Library and
/// Settings rows, poster labels and page titles; a profile name sits under
/// an avatar on the "Who's reading?" screen. Technical fields only get a
/// generous safety cap, well above anything real (a pasted Kavita OPDS URL
/// can go in the API key field, so that one is as long as an address).
///
/// Counted in `Character`s (what people see), so an emoji or an accented
/// letter is one.
public enum TextLimit: CaseIterable, Sendable {
    /// Server alias ("Name (optional)"): 32.
    case serverName
    /// Profile name, under its avatar: 20.
    case profileName
    /// Search box.
    case search
    /// Login username or Komga email (RFC 5321 caps addresses at 254).
    case username
    /// Password.
    case password
    /// Server address, also each extra address.
    case address
    /// API key, or the OPDS URL pasted into it.
    case apiKey
    /// Annotation layer name (`AnnotationLayer.nameLimit`): 32.
    case layerName
    /// A bookmark's note: a few sentences, 500.
    case bookmarkNote

    public var max: Int {
        switch self {
        case .serverName: return 32
        case .profileName: return 20
        case .search: return 100
        case .username: return 254
        case .password: return 256
        case .address, .apiKey: return 2048
        case .layerName: return AnnotationLayer.nameLimit
        case .bookmarkNote: return 500
        }
    }

    /// Names and bookmark notes show a "12/32" counter once they're this
    /// close to the limit.
    public var showsCounter: Bool {
        self == .serverName || self == .profileName || self == .layerName || self == .bookmarkNote
    }

    /// The counter text once `text` is near the limit (the last quarter),
    /// nil before that.
    public func counter(for text: String) -> String? {
        guard showsCounter, text.count >= max - Swift.max(4, max / 4) else { return nil }
        return "\(text.count)/\(max)"
    }

    /// What a field should hold after an edit from `old` to `new`, or nil
    /// to leave the edit alone.
    ///
    /// Only an edit that makes the text longer than the limit is cut back.
    /// Anything shorter is never rewritten (no per-keystroke tidying), and
    /// a value saved before the limit existed can still be shortened or
    /// edited in place; it just can't grow.
    public func clamped(old: String, new: String) -> String? {
        guard new.count > max, new.count > old.count else { return nil }
        if old.count >= max { return old }
        return String(new.prefix(max))
    }
}
