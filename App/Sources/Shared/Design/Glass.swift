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

/// Liquid Glass, which every supported OS draws (the app needs
/// iOS/iPadOS/tvOS 26).
enum Glass {
    /// How dark an information plate is over a page, before the device's
    /// transparency and contrast settings.
    static let infoPlateOpacity: Double = 0.55
}

extension View {
    /// The background of chrome that holds controls: Liquid Glass in
    /// `shape`.
    func glassChrome<S: Shape>(in shape: S) -> some View {
        glassEffect(.regular, in: shape) // chrome-ok: shared chrome surface, holds controls
            #if targetEnvironment(macCatalyst)
            // In a window behind another the glass loses its rim, and the
            // reader's bars their edge on a dark page.
            .overlay { shape.stroke(Color.primary.opacity(0.12), lineWidth: 1).allowsHitTesting(false) }
            #endif
    }

    /// A full-bleed glass surface (drawers, the page scrubber): the glass
    /// fills the view and its safe areas.
    func glassChromePanel() -> some View {
        background {
            Color.clear
                .glassEffect(.regular, in: Rectangle()) // chrome-ok: shared chrome surface, holds controls
                .ignoresSafeArea()
        }
    }

    /// Glass in this view fades in and out as the view comes and goes,
    /// instead of morphing into neighbouring glass of its `glassGroup`
    /// (a panel above a bar).
    func glassMaterializes() -> some View {
        glassEffectTransition(.materialize)
    }

    /// Groups neighbouring glass shapes so they blend and morph together,
    /// as Apple's own bars do.
    func glassGroup(spacing: CGFloat? = nil) -> some View {
        GlassEffectContainer(spacing: spacing ?? 20) { self }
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
    /// Touch screens: clear of the page bar, which ends 69 pt up.
    static let abovePageBar: CGFloat = 80
    /// A second pill in the row above the page number: the page number's
    /// inset, its height (caption text plus 6 pt above and below) and
    /// `gap` between the two.
    static let secondRowInset: CGFloat = bottomInset + rowHeight + gap
    /// Height of a caption pill with 6 pt vertical padding.
    static let rowHeight: CGFloat = platformValue(tv: 42, touch: 28)
    static let gap: CGFloat = platformValue(tv: 12, touch: 8)
}
