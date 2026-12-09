import SwiftUI
import UIKit

#if os(tvOS)
/// One focus sound per direction (John, 2026-12-08: moving through the page
/// picker played one of two system sounds at random). Two short ticks made
/// for the app (`tools/make_focus_sounds.py`): a lower one for moving left,
/// a higher one for moving right. Up and down keep the system's sound.
enum FocusSounds {
    static let left = UIFocusSoundIdentifier(rawValue: "ato.focus.left")
    static let right = UIFocusSoundIdentifier(rawValue: "ato.focus.right")

    @MainActor private static var registered = false

    /// Registers the sounds with the focus system, once.
    @MainActor static func register() {
        guard !registered else { return }
        registered = true
        for (id, name) in [(left, "focus-left"), (right, "focus-right")] {
            if let url = Bundle.main.url(forResource: name, withExtension: "wav") {
                UIFocusSystem.register(url, forSoundIdentifier: id)
            }
        }
    }

    /// The sound for a focus move heading that way; nil keeps the system's.
    static func sound(for heading: UIFocusHeading) -> UIFocusSoundIdentifier? {
        if heading.contains(.left) { return left }
        if heading.contains(.right) { return right }
        return nil
    }
}

/// Hosts `content` in a UIKit hosting controller of its own, so focus moves
/// inside it play `FocusSounds` (UIKit asks the focus environments for the
/// sound; SwiftUI has no say). Environment values the content needs that
/// the system doesn't provide must be set on `content` by the caller.
struct DirectionalFocusSounds<Content: View>: UIViewControllerRepresentable {
    let content: Content

    func makeUIViewController(context: Context) -> Host {
        FocusSounds.register()
        let host = Host(rootView: content)
        host.view.backgroundColor = .clear
        return host
    }

    func updateUIViewController(_ host: Host, context: Context) {
        host.rootView = content
    }

    final class Host: UIHostingController<Content> {
        override func soundIdentifierForFocusUpdate(in context: UIFocusUpdateContext) -> UIFocusSoundIdentifier? {
            FocusSounds.sound(for: context.focusHeading) ?? super.soundIdentifierForFocusUpdate(in: context)
        }
    }
}
#endif
