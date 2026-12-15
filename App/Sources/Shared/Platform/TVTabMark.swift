#if os(tvOS)
import SwiftUI
import UIKit
import MangaCore

/// The ato。 mark at the leading edge of the Apple TV tab bar, on Home only
/// (look job 11, the mockup's Home: 46 pt tall, on the tab bar's row). It
/// sits in the tab bar's own `leadingAccessoryView` (a container the bar
/// owns), so it moves and hides with the bar. Not focusable; VoiceOver reads "Ato Reader".
struct TVTabMark: UIViewControllerRepresentable {
    /// Home is the selected tab.
    var shown: Bool

    static let height: CGFloat = 46

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.shown = shown
    }

    final class Controller: UIViewController {
        var shown = false {
            didSet { apply() }
        }

        private lazy var mark: UIView = {
            host.sizingOptions = .intrinsicContentSize
            host.view.backgroundColor = .clear
            host.view.isAccessibilityElement = true
            host.view.accessibilityLabel = AppName.spoken
            host.view.accessibilityTraits = .image
            host.view.accessibilityIdentifier = "tvTabMark"
            return host.view
        }()
        private let host = UIHostingController(rootView: MarkView())

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
            view.isHidden = true
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        private func apply() {
            applyNow()
            // shortcut: SwiftUI may still be building the tab bar, so set it
            // again once that has settled (as `TVTabBadge` does).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.applyNow() }
        }

        private func applyNow() {
            guard let root = view.window?.rootViewController,
                  let bar = TVTabBadge.Controller.find(in: root)?.tabBar else { return }
            let container = bar.leadingAccessoryView
            if mark.superview !== container {
                mark.removeFromSuperview()
                mark.translatesAutoresizingMaskIntoConstraints = false
                // Its own size (46 pt tall), even if the bar gives the
                // container less room.
                container.addSubview(mark)
                NSLayoutConstraint.activate([
                    mark.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                    mark.centerYAnchor.constraint(equalTo: container.centerYAnchor),
                ])
            }
            mark.isHidden = !shown
        }
    }

    /// Ivory on the midnight ground, the `_LIGHT` mark on the light one.
    private struct MarkView: View {
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            AtoMark(palette: scheme == .dark ? .dark : .light)
                .frame(width: TVTabMark.height * AtoMark.aspect, height: TVTabMark.height)
        }
    }
}
#endif
