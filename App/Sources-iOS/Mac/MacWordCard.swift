#if targetEnvironment(macCatalyst)
import SwiftUI

// A card pointing at a word on the page: Look Up and a highlight
// (docs/MAC.md, "The panels"). The page stays where it is and takes clicks.

extension View {
    /// `place` is the word's, in this view's own coordinates or the window's.
    func macWordCard(isPresented: Binding<Bool>, at place: CGRect?, isInWindow: Bool = false,
                     @ViewBuilder card: @escaping () -> some View) -> some View {
        modifier(MacWordCard(isPresented: isPresented, place: place, isInWindow: isInWindow, card: card))
    }
}

enum MacWordCardMetrics {
    static let width: CGFloat = 320
    static let maxHeight: CGFloat = 420
}

extension EnvironmentValues {
    /// Told how high the scrolled words of a card are, which then is as high.
    @Entry var cardMeasured: (@MainActor (CGFloat) -> Void)?
}

/// As high as its words, up to 420 pt; then they scroll.
struct MacFittedCard<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var height: CGFloat = 160

    var body: some View {
        content()
            .environment(\.cardMeasured) { height = $0 }
            // The scroll bar stays out of the round corners.
            .contentMargins(.vertical, Space.m, for: .scrollIndicators)
            .frame(width: MacWordCardMetrics.width, height: min(height, MacWordCardMetrics.maxHeight))
    }
}

/// The page gets the clicks beside the card, so one on another word goes there.
/// The system no longer closes the card then: `MacReadingWindowModel.pressed` does.
private struct PassesClicks: UIViewRepresentable {
    func makeUIView(context: Context) -> Finder { Finder() }
    func updateUIView(_ view: Finder, context: Context) {}

    final class Finder: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            passClicks()
        }

        /// SwiftUI takes it back when the card gets another height.
        override func layoutSubviews() {
            super.layoutSubviews()
            DispatchQueue.main.async { [weak self] in self?.passClicks() }
        }

        private func passClicks() {
            var responder: UIResponder? = self
            while let current = responder, !(current is UIViewController) { responder = current.next }
            var controller = responder as? UIViewController
            while let parent = controller?.parent { controller = parent }
            guard let controller, let page = controller.presentingViewController?.view else { return }
            controller.popoverPresentationController?.passthroughViews = [page]
        }
    }
}

private struct MacWordCard<Card: View>: ViewModifier {
    @Binding var isPresented: Bool
    let place: CGRect?
    let isInWindow: Bool
    @ViewBuilder let card: () -> Card
    @Environment(\.readerScheme) private var readerScheme
    // A popover here inherits neither, nor the app's button style.
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?

    func body(content: Content) -> some View {
        content.overlay {
            GeometryReader { room in
                let origin = isInWindow ? room.frame(in: .global).origin : .zero
                let word = place?.offsetBy(dx: -origin.x, dy: -origin.y)
                    ?? CGRect(x: room.size.width / 2, y: room.size.height / 2, width: 1, height: 1)
                Color.clear
                    .frame(width: max(1, word.width), height: max(1, word.height))
                    .popover(isPresented: $isPresented) {
                        card()
                            .environment(model)
                            .environment(\.featureAccess, featureAccess)
                            .environment(window)
                            .buttonStyle(.borderless)
                            // The menus stay the reader's: Next Page, which closes it.
                            .focusedSceneValue(\.readingWindow, window)
                            .closesOnEscape { isPresented = false }
                            .preferredColorScheme(readerScheme)
                            .presentationCompactAdaptation(.popover)
                            // Over a picture (Add from Picture) the system closes it.
                            .background { if window != nil { PassesClicks() } }
                    }
                    .position(x: word.midX, y: word.midY)
            }
            .allowsHitTesting(false)
        }
    }
}
#endif
