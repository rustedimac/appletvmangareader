import SwiftUI

/// The keypad's sizes: the Apple TV's fixed ones, or ones fitted to an
/// iPhone or iPad window.
struct PINPadMetrics {
    var key: CGSize
    var keySpacing: CGFloat
    var blockSpacing: CGFloat
    var headingSpacing: CGFloat
    var padding: CGFloat
    var lockSize: CGFloat
    var showsLock = true
    var dotSize: CGFloat
    var dotSpacing: CGFloat
    var dotLine: CGFloat
    var messageFont: Font = .body
    /// Heading on the left, keys on the right.
    var sideBySide = false

    static let tv = PINPadMetrics(key: CGSize(width: 140, height: 100), keySpacing: 28, blockSpacing: 44,
                                  headingSpacing: 14, padding: 60, lockSize: 50, dotSize: 34, dotSpacing: 30,
                                  dotLine: 3)

    /// Sizes for a window of `size` (already inside the safe area).
    static func touch(in size: CGSize) -> PINPadMetrics {
        var m = PINPadMetrics(key: CGSize(width: 96, height: 64), keySpacing: 16, blockSpacing: 24,
                              headingSpacing: 10, padding: 24, lockSize: 34, dotSize: 18, dotSpacing: 20,
                              dotLine: 2, messageFont: .subheadline)
        if size.width > size.height && size.height < 520 {
            // A short, wide window: keys beside the heading, as tall as fit.
            m.sideBySide = true
            m.padding = 16
            m.keySpacing = 10
            m.blockSpacing = 16
            m.showsLock = size.height >= 300
            m.key.height = min(60, max(36, (size.height - 2 * m.padding - 3 * m.keySpacing) / 4))
            return m
        }
        m.key.width = min(96, max(60, (size.width - 2 * m.padding - 2 * m.keySpacing) / 3))
        if size.height < 620 {
            // A short iPhone: tighter, and no lock symbol above the title.
            m.showsLock = false
            m.blockSpacing = 14
            m.keySpacing = 10
            m.padding = 16
            m.key.height = min(64, max(44, (size.height - 2 * m.padding - 3 * m.blockSpacing - 3 * m.keySpacing - 150) / 4))
        }
        return m
    }
}

extension View {
    /// iPhone and iPad keys draw their own face (`keyFace`).
    @ViewBuilder func pinKeyStyle() -> some View {
        #if os(tvOS)
        self
        #else
        buttonStyle(.plain)
        #endif
    }
}
