import SwiftUI
import UIKit

/// Settings > Display > Appearance: whether the app follows the device's
/// Light or Dark setting or stays on one (John, 2026-12-04: "support dark
/// mode, based on system settings"). A setting of this device, like the
/// iPad menu layout: every profile and guest sees the same, and it is
/// never synced or backed up.
enum AppAppearance: String, CaseIterable, Identifiable {
    /// Follows the device (Settings > Display & Brightness on iPhone and
    /// iPad, Settings > General > Appearance on Apple TV).
    case automatic
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// What the app's windows are told. `.unspecified` hands the choice
    /// back to the system.
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .automatic: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    static let storageKey = "mangareader.appearance"
    static let standard = AppAppearance.automatic

    /// UI tests pin a choice with `-uiTestingAppearance
    /// light|dark|automatic`. Without it each launch starts over on
    /// Automatic (the setting is kept on the simulator, and one test's
    /// choice would leak into the next launch), so it follows the
    /// simulator: Dark on an Apple TV simulator, which can't be switched
    /// (`simctl ui appearance` isn't supported there), so Apple TV tests
    /// see what they saw while the app was dark only. Runs once, before
    /// the first read.
    static let prepareForUITesting: Void = {
        guard UITestingSeed.isUITesting else { return }
        if let raw = UITestingSeed.value(after: "-uiTestingAppearance"), let pinned = AppAppearance(rawValue: raw) {
            UserDefaults.standard.set(pinned.rawValue, forKey: storageKey)
        } else {
            UserDefaults.standard.removeObject(forKey: storageKey)
        }
    }()
}

extension Color {
    /// A color with its own value in each appearance, for the few custom
    /// surfaces system colors don't cover (a cover's placeholder). System
    /// semantic colors come first; see docs/DESIGN_GUIDE.md "Light and
    /// dark".
    init(light: UIColor, dark: UIColor) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

/// What stands in for a cover that is missing or still loading: a soft
/// grey card, lighter than the page in Dark and clearly darker than it in
/// Light (Apple TV's light page is about 0.90 white),
/// with the title in the middle. Symbols drawn on it use `text` too.
enum PosterPlaceholder {
    static let top = Color(light: UIColor(white: 0.84, alpha: 1), dark: UIColor(white: 0.28, alpha: 1))
    static let bottom = Color(light: UIColor(white: 0.78, alpha: 1), dark: UIColor(white: 0.16, alpha: 1))
    /// At least 6.5:1 on the light card and 5.5:1 on the dark one.
    static let text = Color(light: UIColor(white: 0.0, alpha: 0.7), dark: UIColor(white: 1.0, alpha: 0.7))
}

extension View {
    /// Makes the window this view is in, and everything presented from it
    /// (sheets, popovers, alerts, the keyboard), follow Settings >
    /// Appearance. Goes on the root view of each scene.
    ///
    /// The style is set on the window, not with `preferredColorScheme`:
    /// that one is a preference a presented screen can lose (Add Server
    /// flipped to light mid-edit on 2026-11-25, which is why the Apple TV
    /// app was locked to Dark until now), and passing nil doesn't reliably
    /// hand an open sheet back to the system. A screen that must keep its
    /// own scheme (the reader) still sets `preferredColorScheme` on its
    /// own presentation.
    func followsAppAppearance() -> some View {
        modifier(AppAppearanceModifier())
    }
}

private struct AppAppearanceModifier: ViewModifier {
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.standard

    init() {
        _ = AppAppearance.prepareForUITesting
    }

    func body(content: Content) -> some View {
        content
            #if os(tvOS)
            .background { PinnedPageGround(appearance: appearance) }
            #endif
            .background(WindowStyleSetter(style: appearance.interfaceStyle))
    }
}

#if os(tvOS)
/// Apple TV draws the ground behind every app itself, light or dark with
/// the Apple TV's own setting, and a window's style doesn't change it: with
/// Light picked on a Dark Apple TV the page stayed dark under black text
/// (seen 2026-12-04). So a pinned Light or Dark draws its own ground behind
/// the whole app; Automatic keeps the system's. Light is a little darker
/// than the system's row plates (0.94 white) and lighter than the app's
/// own cards (0.85), so both keep an edge; the launch color matches it.
private extension Color {
    static let pinnedLightGround = Color(white: 0.90)
}

extension View {
    /// An opaque page ground for a full-screen cover, which tvOS draws with
    /// no background of its own: the pinned Light or Dark ground, or under
    /// Automatic the system's (black in Dark, the light ground in Light).
    /// A hard-coded black left Light's dark text on black (2026-12-13).
    func tvCoverGround() -> some View {
        modifier(TVCoverGround())
    }
}

private struct TVCoverGround: ViewModifier {
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.standard
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.background {
            if appearance == .automatic {
                (scheme == .dark ? Color.black : Color.pinnedLightGround).ignoresSafeArea()
            } else {
                PinnedPageGround(appearance: appearance)
            }
        }
    }
}

private struct PinnedPageGround: View {
    let appearance: AppAppearance

    var body: some View {
        switch appearance {
        case .automatic: EmptyView()
        case .light: Color.pinnedLightGround.ignoresSafeArea()
        case .dark: Color(white: 0.11).ignoresSafeArea()
        }
    }
}
#endif

/// A zero-size view that sets its window's interface style: as soon as it
/// joins the window (before the first frame, so a Light choice never
/// flashes dark) and whenever the setting changes.
private struct WindowStyleSetter: UIViewRepresentable {
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.style = style
        return view
    }

    func updateUIView(_ view: Probe, context: Context) {
        view.style = style
    }

    final class Probe: UIView {
        var style: UIUserInterfaceStyle = .unspecified {
            didSet { apply() }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        private func apply() {
            guard let window, window.overrideUserInterfaceStyle != style else { return }
            window.overrideUserInterfaceStyle = style
        }
    }
}
