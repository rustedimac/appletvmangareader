import SwiftUI
import UIKit

extension View {
    /// ⌘F opens Search and ⌘, opens Settings from any tab, with a hardware
    /// keyboard on iPad or iPhone and on the Mac (HIG Keyboards: the
    /// shortcuts people know from Apple's own apps; docs/IOS.md §2). Holding
    /// ⌘ on iPad lists both in the system's shortcut overlay.
    ///
    /// UIKit sends hardware keys to the first responder, and right after
    /// launch, or once the reader or a sheet has closed, nothing is first
    /// responder: SwiftUI's `.keyboardShortcut` then never fires (seen in CI,
    /// 2026-12-04). So a key catcher, like the readers' `ReaderKeyCatcher`,
    /// becomes first responder whenever nothing else is. It never takes over
    /// from a text field or a reader, and does nothing while a sheet, cover
    /// or alert is over the tabs.
    func tabKeyboardShortcuts(_ tab: Binding<String>) -> some View {
        background {
            TabShortcutCatcher(tab: tab)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}

private struct TabShortcutCatcher: UIViewRepresentable {
    @Binding var tab: String

    func makeUIView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.select = { tab = $0 }
        return view
    }

    func updateUIView(_ view: CatcherView, context: Context) {
        view.select = { tab = $0 }
        view.takeKeysIfFree()
    }

    static func dismantleUIView(_ view: CatcherView, coordinator: ()) {
        view.stopWatching()
    }

    final class CatcherView: UIView {
        var select: (String) -> Void = { _ in }
        private var timer: Timer?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override var canBecomeFirstResponder: Bool { true }

        override var keyCommands: [UIKeyCommand]? {
            [UIKeyCommand(title: "Search", action: #selector(openSearch), input: "f", modifierFlags: .command),
             UIKeyCommand(title: "Settings", action: #selector(openSettings), input: ",", modifierFlags: .command)]
        }

        @objc private func openSearch() { if !isCovered { select("search") } }
        @objc private func openSettings() { if !isCovered { select("settings") } }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                stopWatching()
            } else {
                takeKeysIfFree()
                // Nothing tells a view that the first responder resigned (a
                // closed reader, a dismissed sheet, a search field left), so
                // look again now and then. One responder lookup a second.
                if timer == nil {
                    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                        MainActor.assumeIsolated { self?.takeKeysIfFree() }
                    }
                }
            }
        }

        func stopWatching() {
            timer?.invalidate()
            timer = nil
        }

        /// Becomes first responder when nothing is, so the shortcuts work
        /// before anything has been tapped.
        func takeKeysIfFree() {
            DispatchQueue.main.async { [weak self] in
                guard let self, window != nil, !isFirstResponder, !isCovered,
                      UIApplication.shared.applicationState == .active,
                      FirstResponder.current == nil else { return }
                becomeFirstResponder()
            }
        }

        /// A sheet, cover, alert or the reader is over the tabs.
        private var isCovered: Bool {
            var responder: UIResponder? = self
            while let current = responder {
                if let controller = current as? UIViewController {
                    return controller.presentedViewController != nil
                }
                responder = current.next
            }
            return false
        }
    }
}

/// The app's first responder, if any (UIKit has no property for it: an
/// action sent to nil goes to the first responder, which reports itself).
@MainActor
private enum FirstResponder {
    private static weak var found: UIResponder?

    static var current: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(UIResponder.tabShortcutsReportFirstResponder), to: nil,
                                        from: nil, for: nil)
        // With no first responder UIKit may hand the action to the window
        // or the app instead: those don't count.
        guard let found, found.isFirstResponder else { return nil }
        return found
    }

    static func report(_ responder: UIResponder) { found = responder }
}

extension UIResponder {
    @objc fileprivate func tabShortcutsReportFirstResponder() {
        MainActor.assumeIsolated { FirstResponder.report(self) }
    }
}
