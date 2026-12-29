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

/// What stands in for a cover that is missing or still loading: a flat
/// soft grey card (no gradient, per the Ato look), lighter than the page
/// in Dark and clearly darker than it in Light (Apple TV's light page is
/// 0.90 white), with the title in the middle. Symbols drawn on it use
/// `text` too.
enum PosterPlaceholder {
    static let fill = Color(light: UIColor(white: 0.81, alpha: 1), dark: UIColor(white: 0.22, alpha: 1))
    /// 6.8:1 on the light card and 6.7:1 on the dark one.
    static let text = Color(light: UIColor(white: 0.0, alpha: 0.7), dark: UIColor(white: 1.0, alpha: 0.7))
}

extension UIColor {
    /// `.secondary` for UIKit and for places that need a plain colour.
    static let supportingLabel = Platform.isMac
        ? UIColor { $0.userInterfaceStyle == .dark ? .secondaryLabel : UIColor(white: 0, alpha: $0.accessibilityContrast == .high ? 0.72 : 0.58) }
        : .secondaryLabel
}

#if targetEnvironment(macCatalyst)
/// `.foregroundStyle(.secondary)` on the Mac. Its own small grey text is 4:1 on
/// white in Light and less on grey; this is 5.3:1 and 5.0:1. Swift takes
/// these over SwiftUI's generic ones, so no row says so itself. A share of the
/// text's own colour, as the system's is: white rows stay white.
enum TextLevel {
    case primary, secondary, tertiary

    fileprivate struct Style: ShapeStyle {
        let level: TextLevel

        func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
            // Named in full: `AnyShapeStyle(.secondary)` would be this again, for ever.
            switch level {
            case .primary: AnyShapeStyle(HierarchicalShapeStyle.primary)
            case .secondary where environment.colorScheme == .light:
                AnyShapeStyle(HierarchicalShapeStyle.primary.opacity(environment.colorSchemeContrast == .increased ? 0.85 : 0.68))
            case .secondary: AnyShapeStyle(HierarchicalShapeStyle.secondary)
            case .tertiary: AnyShapeStyle(HierarchicalShapeStyle.tertiary)
            }
        }
    }
}

extension View {
    func foregroundStyle(_ level: TextLevel) -> some View { foregroundStyle(TextLevel.Style(level: level)) }
}

extension Color {
    static let secondary = Color(uiColor: .supportingLabel)
}

extension AnyShapeStyle {
    init(_ level: TextLevel) { self.init(TextLevel.Style(level: level)) }
}

extension Text {
    func foregroundStyle(_ level: TextLevel) -> Text { foregroundStyle(TextLevel.Style(level: level)) }
}
#endif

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
            // Text with no font of its own reads in Pretendard body; smaller
            // text (captions, badges, form footers) sets its own TextStyle
            // font (`SettingsFooter`).
            .font(AppFont.ui(.body))
            #if os(tvOS)
            .background { AppColor.background.ignoresSafeArea() }
            #else
            // The violet tint, set here and on the window: the catalog's
            // global AccentColor never reached the iPhone/iPad app (buttons,
            // tabs and menus drew system blue, seen in every screenshot
            // through 2026-12-21).
            .tint(Color("AccentColor"))
            #endif
            .background(WindowStyleSetter(style: appearance.interfaceStyle))
    }
}

#if os(tvOS)
extension View {
    /// An opaque page ground for a full-screen cover, which tvOS draws with
    /// no background of its own: the same brand ground as the app's root.
    func tvCoverGround() -> some View {
        font(AppFont.ui(.body)).background { AppColor.background.ignoresSafeArea() }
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
            #if os(iOS)
            // UIKit's menus, alerts and system sheets take the window's tint.
            window?.tintColor = UIColor(named: "AccentColor")
            #endif
            #if targetEnvironment(macCatalyst)
            // Every page names itself, so the title bar doesn't (docs/MAC.md).
            // No toolbar: with one, macOS takes the clicks in the bars' row.
            window?.windowScene?.titlebar?.titleVisibility = .hidden
            window?.windowScene?.titlebar?.toolbar = nil
            #endif
            apply()
        }

        private func apply() {
            guard let window, window.overrideUserInterfaceStyle != style else { return }
            window.overrideUserInterfaceStyle = style
        }
    }
}
