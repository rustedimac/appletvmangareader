#if targetEnvironment(macCatalyst)
import SwiftUI
import UIKit

/// What the pointer is over gets a faint fill: rows, chips and icons. A tint
/// only; nothing moves (John, 2026-12-21).
enum MacHover {
    static let opacity = 0.06
    static let duration = 0.1
}

struct HoverFill<Fill: Shape>: ViewModifier {
    let shape: Fill
    let past: CGFloat
    @State private var isOver = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .overlay {
                shape.fill(.primary)
                    .animation(.easeOut(duration: MacHover.duration)) {
                        $0.opacity(isOver && isEnabled ? MacHover.opacity : 0)
                    }
                    .padding(.horizontal, -past)
                    .allowsHitTesting(false)
            }
            .onHover { isOver = $0 }
    }
}

/// The same fill for a Settings form's rows. SwiftUI doesn't say which cell the
/// pointer is over, and a row's own content stops short of the cell's edges.
struct FormRowHover: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {}

    final class Probe: UIView {
        private let fill = UIView()
        private weak var list: UICollectionView?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            // The form's list is made a moment after its background.
            DispatchQueue.main.async { [weak self] in self?.follow() }
        }

        private func follow() {
            // Beside this background, under a common parent; not the sidebar's.
            var parent = superview
            while window != nil, list == nil, let view = parent {
                list = lists(in: view).first {
                    $0.convert($0.bounds, to: nil).contains(convert(CGPoint(x: bounds.midX, y: bounds.midY), to: nil))
                }
                parent = view.superview
            }
            guard let list, fill.superview == nil else { return }
            fill.backgroundColor = .label
            fill.alpha = 0
            fill.isUserInteractionEnabled = false
            fill.layer.cornerRadius = Radius.small
            fill.layer.zPosition = 1
            list.addSubview(fill)
            list.addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(moved)))
        }

        private func lists(in view: UIView) -> [UICollectionView] {
            (view as? UICollectionView).map { [$0] } ?? view.subviews.flatMap(lists)
        }

        @objc private func moved(_ pointer: UIHoverGestureRecognizer) {
            var isOver = false
            if let list, pointer.state == .began || pointer.state == .changed,
               let row = list.indexPathForItem(at: pointer.location(in: list)),
               list.delegate?.collectionView?(list, shouldHighlightItemAt: row) != false,
               let cell = list.cellForItem(at: row) {
                fill.frame = cell.frame.insetBy(dx: Space.xs, dy: Space.xxs)
                isOver = true
            }
            UIView.animate(withDuration: MacHover.duration) { self.fill.alpha = isOver ? MacHover.opacity : 0 }
        }
    }
}
#endif
