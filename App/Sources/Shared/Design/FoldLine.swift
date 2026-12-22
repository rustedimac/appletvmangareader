import SwiftUI

/// The fold of an iPhone that opens (iPhone Duo), while the app is on the
/// open screen: down the middle when it's held wide, across it when it's
/// held tall. Nil on every other screen, the closed one included, and in half
/// of Split View.
///
/// Read `FoldLine.current` from a view's body: it is observed, so the view
/// follows as the phone folds, turns or bends. The open screen says it is a
/// phone, so sizes and layouts ask for the fold, not the device.
struct FoldLine: Equatable, Sendable {
    /// Runs top to bottom: the screen has a left half and a right half.
    var isVertical: Bool
    /// The phone is partly folded, like a book held open.
    var isBent: Bool

    static var current: FoldLine? { FoldState.shared.line }

    /// Clear space between two pages that meet at the fold: only while
    /// it's bent, so no art slides into the bend.
    var pageGap: Double { isBent ? 24 : 0 }
}

@Observable
private final class FoldState {
    static let shared = FoldState()
    var line: FoldLine?
}

extension View {
    /// Keeps `FoldLine.current` up to date. Once, around the app's root.
    func tracksFoldLine() -> some View {
        #if os(iOS)
        onGeometryChange(for: FoldLine?.self) { FoldLine(in: $0) } action: { FoldState.shared.line = $0 }
        #else
        self
        #endif
    }
}

#if os(iOS)
private extension FoldLine {
    init?(in proxy: GeometryProxy) {
        if let bent = UITestingSeed.foldIsBent {
            self.init(isVertical: proxy.size.width > proxy.size.height, isBent: bent)
            return
        }
        // The window's middle, measured like the regions: from the safe
        // area's corner, not the window's.
        let insets = proxy.safeAreaInsets
        let middle = CGPoint(x: (proxy.size.width + insets.trailing - insets.leading) / 2,
                             y: (proxy.size.height + insets.bottom - insets.top) / 2)
        guard #available(iOS 27.1, *),
              // Flat, the fold is still there but not active. In half of
              // Split View it runs along the window's edge: no fold for us.
              let fold = proxy.reservedRegions(kind: .division, options: [.includeInactive])
                  .first(where: { $0.frame.contains(middle) })
        else { return nil }
        self.init(isVertical: fold.frame.height > fold.frame.width, isBent: fold.isActive)
    }
}
#endif
