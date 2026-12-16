import Foundation

/// Counts a laid-out section's characters the way `Bookmark.bookOffset`
/// does: spaces, picture placeholders (U+FFFC) and furigana readings left
/// out, in UTF-16 units, as the iPhone/iPad web reader counts them. Apple
/// TV's TextKit pages use it to turn a character of their text into a book
/// bookmark's place and back.
public struct BookTextIndex: Sendable {
    /// `before[i]`: counted characters before UTF-16 unit `i`.
    private let before: [Int]
    private let counted: [Bool]

    /// `skipped`: UTF-16 ranges that don't count (furigana readings).
    public init(utf16 units: some Collection<UInt16>, skipped: [Range<Int>] = []) {
        var counted = units.map { unit in
            // A lone surrogate half (an emoji's) counts, as JavaScript does.
            guard let scalar = Unicode.Scalar(unit) else { return true }
            return unit != 0xFFFC && !scalar.properties.isWhitespace
        }
        for range in skipped {
            for i in range.clamped(to: 0..<counted.count) { counted[i] = false }
        }
        var before = [Int]()
        before.reserveCapacity(counted.count + 1)
        var n = 0
        for c in counted {
            before.append(n)
            if c { n += 1 }
        }
        before.append(n)
        self.before = before
        self.counted = counted
    }

    /// Every counted character.
    public var count: Int { before.last ?? 0 }

    /// The place of the first counted character at or after unit `index`.
    public func offset(atCharacter index: Int) -> Int {
        before[min(max(0, index), before.count - 1)]
    }

    /// The UTF-16 unit of counted character `offset` (the last one when
    /// past the end; 0 when nothing counts).
    public func character(atOffset offset: Int) -> Int {
        guard count > 0 else { return 0 }
        let target = min(max(0, offset), count - 1)
        // The first unit with `target` counted before it and itself counted.
        var lo = 0, hi = counted.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if before[mid] + (counted[mid] ? 1 : 0) <= target { lo = mid + 1 } else { hi = mid }
        }
        return min(lo, counted.count - 1)
    }
}
