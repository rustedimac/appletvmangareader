import SwiftUI

// Liquid Glass and the device's transparency settings (docs/DESIGN_GUIDE.md,
// "Glass and transparency").
//
// Two kinds of floating surface, and only these two:
//
// 1. Chrome that holds controls (the iPhone/iPad reader bars, the Apple TV
//    reader drawer, page scrubber and choices panel) is Apple's own Liquid
//    Glass on iOS, iPadOS and tvOS 26. The system draws it, so it follows
//    the device: Clear or Tinted (Settings > Display & Brightness > Liquid
//    Glass), Reduce Transparency (frosted, nearly opaque), Increase Contrast
//    (borders, darker plate) and Reduce Motion (no shimmer). On older
//    systems it is a system material, which also follows Reduce
//    Transparency and Increase Contrast. Never a hand-drawn blur or fill.
//
// 2. Information over the page (page number, page timer, the reader's
//    title and hint, notices) is not a button, so it gets no glass (John,
//    2026-11-28: no button look on things that aren't buttons). It is a
//    flat dark plate, `InfoPlate`, that turns opaque with Reduce
//    Transparency and darker, with full-white text, with Increase Contrast.
//
// This file is the only place `.glassEffect(` is written; everything else
// calls these helpers.

/// Is Liquid Glass drawn on this device? (iOS/iPadOS/tvOS 26 and an SDK
/// that has it.) Builds with an older SDK, such as CI's Xcode 16, always
/// take the material path.
enum Glass {
    /// How dark an information plate is over a page, before the device's
    /// transparency and contrast settings.
    static let infoPlateOpacity: Double = 0.55

    static var isAvailable: Bool {
        #if compiler(>=6.2)
        if #available(iOS 26.0, tvOS 26.0, *) { return true }
        #endif
        return false
    }
}

extension View {
    /// The background of chrome that holds controls: Liquid Glass in
    /// `shape` where the OS has it, else `fallback` (a system material).
    @ViewBuilder
    func glassChrome<S: Shape>(in shape: S, fallback: Material = .regularMaterial) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, tvOS 26.0, *) {
            glassEffect(.regular, in: shape) // chrome-ok: shared chrome surface, holds controls
        } else {
            background(fallback, in: shape)
        }
        #else
        background(fallback, in: shape)
        #endif
    }

    /// A full-bleed glass surface (drawers, the page scrubber): the glass
    /// fills the view and its safe areas.
    @ViewBuilder
    func glassChromePanel(fallback: Material = .regularMaterial) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, tvOS 26.0, *) {
            background {
                Color.clear
                    .glassEffect(.regular, in: Rectangle()) // chrome-ok: shared chrome surface, holds controls
                    .ignoresSafeArea()
            }
        } else {
            background(fallback)
        }
        #else
        background(fallback)
        #endif
    }

    /// Groups neighbouring glass shapes so they blend and morph together,
    /// as Apple's own bars do. Does nothing without Liquid Glass.
    @ViewBuilder
    func glassGroup(spacing: CGFloat? = nil) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, tvOS 26.0, *) {
            GlassEffectContainer(spacing: spacing ?? 20) { self }
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Names a glass shape inside a `glassGroup`, so swapping it for
    /// another shape with the same id morphs one into the other (the
    /// annotation palette collapsing to its button). Does nothing without
    /// Liquid Glass.
    @ViewBuilder
    func glassMorphID<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, tvOS 26.0, *) {
            glassEffectID(id, in: namespace)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// A flat plate for information over the page or a cover (not a
    /// button). Sets white text.
    func infoPlate<S: Shape>(in shape: S, opacity: Double = Glass.infoPlateOpacity) -> some View {
        modifier(InfoPlate(shape: shape, opacity: opacity))
    }
}

/// Information over artwork or a page (reader page number and HUD, the
/// tags on covers): a flat dark plate with white text, no outline, no
/// glass. Follows Reduce Transparency (opaque) and Increase Contrast
/// (at least 80 % black), docs/HIG_AUDIT.md E1.
struct InfoPlate<S: Shape>: ViewModifier {
    let shape: S
    let opacity: Double
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .background(Color.black.opacity(InfoPlateOpacity.value(opacity,
                                                                   reduceTransparency: reduceTransparency,
                                                                   increasedContrast: contrast == .increased)),
                        in: shape)
    }
}

enum InfoPlateOpacity {
    /// Reduce Transparency: opaque. Increase Contrast: at least 80 %.
    static func value(_ base: Double, reduceTransparency: Bool, increasedContrast: Bool) -> Double {
        if reduceTransparency { return 1 }
        if increasedContrast { return max(base, 0.8) }
        return base
    }
}

/// Where the page-number pills sit over the page.
enum ReaderPill {
    /// Apple TV: inside the 60 pt title-safe area (TVs may crop the edge).
    /// Touch screens: 24 pt.
    static let bottomInset: CGFloat = platformValue(tv: 60, touch: 24)
    /// A second pill in the row above the page number: the page number's
    /// inset, its height (caption text plus 6 pt above and below) and
    /// `gap` between the two.
    static let secondRowInset: CGFloat = bottomInset + rowHeight + gap
    /// Height of a caption pill with 6 pt vertical padding.
    static let rowHeight: CGFloat = platformValue(tv: 42, touch: 28)
    static let gap: CGFloat = platformValue(tv: 12, touch: 8)
}
