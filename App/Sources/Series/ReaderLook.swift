import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The reader's own look: its bars, menus and sheets follow the page, not
/// the app. A light page (White, or Automatic while the app is light) gets
/// light bars; a black or grey page, or a dark book theme, gets dark ones
/// (docs/DESIGN_GUIDE.md "Light and dark").
extension EnvironmentValues {
    /// Whether the app itself is dark right now (Settings > Display >
    /// Appearance, or the device's setting on Automatic). Read where the
    /// reader decides an Automatic background, because inside the reader
    /// `colorScheme` is the page's scheme, not the app's.
    @Entry var appIsDark: Bool = true
    /// The scheme of the reader's bars and menus: the page's. Sheets and
    /// popovers the reader opens set it on their own presentation.
    @Entry var readerScheme: ColorScheme = .dark
    /// The Mac: the bars and panels round a manga's page are the window's, in
    /// the app's scheme; a series' own background is the page's alone. Nil:
    /// they're in the page's.
    @Entry var readerWindowScheme: ColorScheme?
}

extension View {
    /// Tells the reader whether the app is dark. Goes on the reader where
    /// it's presented (`ReaderHost`).
    func readerKnowsAppLook() -> some View {
        modifier(AppLookModifier())
    }

    /// Draws the reader's bars and menus in the page's scheme, without
    /// touching the screens behind the reader.
    ///
    /// iPhone and iPad: `.preferredColorScheme` here flipped the screen
    /// behind the cover (series page, Home) for 135 to 255 ms as the cover
    /// started to present: the "blink" when opening a chapter (John,
    /// 2026-12-04; recorded on iOS 27.2). The SwiftUI content gets the
    /// scheme from the environment instead, and the cover's own view
    /// controller takes it for UIKit (menus, popovers and sheets the reader
    /// presents), so nothing outside the cover changes.
    ///
    /// tvOS shows nothing behind the reader, so it keeps the preference.
    func readerChrome(light: Bool) -> some View {
        let scheme: ColorScheme = light ? .light : .dark
        #if os(iOS)
        return environment(\.colorScheme, scheme)
            .environment(\.readerScheme, scheme)
            .background(PresentationStyleAnchor(style: light ? .light : .dark)
                .frame(width: 0, height: 0).accessibilityHidden(true))
        #else
        return environment(\.readerScheme, scheme)
            .preferredColorScheme(scheme)
        #endif
    }
}

private struct AppLookModifier: ViewModifier {
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.standard
    @State private var deviceIsDark = DeviceStyleProbe.deviceIsDark()

    func body(content: Content) -> some View {
        let dark: Bool = switch appearance {
        case .automatic: deviceIsDark
        case .light: false
        case .dark: true
        }
        content
            .environment(\.appIsDark, dark)
            .background(DeviceStyleProbe(isDark: $deviceIsDark).frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

/// Reads the device's own Light or Dark setting from the window scene,
/// which no window or controller override reaches, and follows changes
/// while the reader is open.
private struct DeviceStyleProbe: UIViewRepresentable {
    @Binding var isDark: Bool

    static func deviceIsDark() -> Bool {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return (scene?.traitCollection.userInterfaceStyle ?? .dark) != .light
    }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onChange = { isDark = $0 }
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.onChange = { isDark = $0 }
    }

    final class ProbeView: UIView {
        var onChange: ((Bool) -> Void)?
        private var registration: (any UITraitChangeRegistration)?
        private weak var scene: UIWindowScene?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let scene = window?.windowScene
            guard scene !== self.scene else { return }
            // Off the old scene first (also when the reader closes: a
            // UIView's deinit can't call UIKit).
            if let registration, let old = self.scene { old.unregisterForTraitChanges(registration) }
            registration = nil
            self.scene = scene
            guard let scene else { return }
            report(scene)
            registration = scene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (scene: UIWindowScene, _) in
                self?.report(scene)
            }
        }

        private func report(_ scene: UIWindowScene) {
            let dark = scene.traitCollection.userInterfaceStyle != .light
            DispatchQueue.main.async { [weak self] in self?.onChange?(dark) }
        }
    }
}

#if os(iOS)
/// Sets `overrideUserInterfaceStyle` on the view controller that presents
/// this view (the full-screen cover's), once it's in a window and whenever
/// the page's scheme changes.
private struct PresentationStyleAnchor: UIViewRepresentable {
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.style = style
        return view
    }

    func updateUIView(_ view: AnchorView, context: Context) {
        view.style = style
    }

    final class AnchorView: UIView {
        var style: UIUserInterfaceStyle = .dark {
            didSet { if style != oldValue { apply() } }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        private func apply() {
            guard window != nil, let presented = presentedController,
                  presented.overrideUserInterfaceStyle != style else { return }
            presented.overrideUserInterfaceStyle = style
        }

        /// The cover's own controller: the first controller up the
        /// responder chain, then its parents to the top. Only a presented
        /// one, never the window's root, so the screens behind stay as
        /// they are.
        private var presentedController: UIViewController? {
            var responder: UIResponder? = next
            while let r = responder, !(r is UIViewController) { responder = r.next }
            guard var vc = responder as? UIViewController else { return nil }
            while let parent = vc.parent { vc = parent }
            guard vc.presentingViewController != nil, vc !== window?.rootViewController else { return nil }
            return vc
        }
    }
}
#endif
