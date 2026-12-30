#if targetEnvironment(macCatalyst)
import SwiftUI
import UIKit

/// What the pointer is over gets a faint fill: rows, chips and icons. A tint
/// only; nothing moves (John, 2026-12-21).
enum MacHover {
    static let opacity = 0.06
    static let duration = 0.1
}

extension EnvironmentValues {
    /// More on the reader's black bars, for a light as clear as elsewhere.
    @Entry var hoverOpacity = MacHover.opacity
}

struct HoverFill<Fill: Shape>: ViewModifier {
    let shape: Fill
    let edge: EdgeInsets
    @State private var isOver = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.hoverOpacity) private var opacity

    func body(content: Content) -> some View {
        content
            // Where it lights up it answers.
            .contentShape(Reach(edge: edge))
            .overlay {
                shape.fill(.primary)
                    .animation(.easeOut(duration: MacHover.duration)) {
                        $0.opacity(isOver && isEnabled ? opacity : 0)
                    }
                    .padding(edge)
                    .allowsHitTesting(false)
            }
            .onHover { isOver = $0 }
    }
}

/// A view and what its fill has past its sides.
private struct Reach: Shape {
    let edge: EdgeInsets

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX + min(0, edge.leading), y: rect.minY + min(0, edge.top),
                    width: rect.width - min(0, edge.leading) - min(0, edge.trailing),
                    height: rect.height - min(0, edge.top) - min(0, edge.bottom)))
    }
}

/// A button that is a form's row, as it draws on iPad, answering a click anywhere
/// in the row. One of several controls in a row sets `.borderless` itself.
struct FormRowButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(Look()).background { FormRowClick(act: configuration.trigger) }
    }

    private struct Look: ButtonStyle {
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(!isEnabled ? AnyShapeStyle(.tertiary) : configuration.role == .destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.tint))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .pressDim(configuration.isPressed)
        }
    }
}

/// Marks a row's content where a click anywhere in the row works. SwiftUI hears
/// none in the row's margins; `FormRowHover` passes those on.
struct FormRowClick: UIViewRepresentable {
    /// nil opens the row's menu.
    var act: (() -> Void)?

    final class Mark: UIView {
        var act: (() -> Void)?
    }

    func makeUIView(context: Context) -> Mark {
        let mark = Mark()
        mark.isUserInteractionEnabled = false
        return mark
    }

    func updateUIView(_ mark: Mark, context: Context) {
        mark.isHidden = !context.environment.isEnabled
        mark.act = act
    }
}

/// The same fill for a form's rows, over the whole row in its own shape, and the
/// clicks in a row's margins (`FormRowClick`). SwiftUI
/// doesn't say which cell the pointer is over, and a row's own content stops
/// short of the cell's edges.
struct FormRowHover: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {}

    final class Probe: UIView, UIGestureRecognizerDelegate {
        private let fill = UIView()
        private weak var list: UICollectionView?
        private var isFollowing = false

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
            guard let list, !isFollowing else { return }
            isFollowing = true
            fill.backgroundColor = .label
            fill.alpha = 0
            fill.isUserInteractionEnabled = false
            list.addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(moved)))
            let click = UITapGestureRecognizer(target: self, action: #selector(clicked))
            click.delegate = self
            list.addGestureRecognizer(click)
        }

        private func lists(in view: UIView) -> [UICollectionView] {
            (view as? UICollectionView).map { [$0] } ?? view.subviews.flatMap(lists)
        }

        @objc private func moved(_ pointer: UIHoverGestureRecognizer) {
            var isOver = false
            if pointer.state == .began || pointer.state == .changed, let list, let (row, cell) = row(under: pointer.location(in: list)),
               mark(in: cell) != nil || list.delegate?.collectionView?(list, shouldHighlightItemAt: row) != false {
                // Under what's in the row: a switch keeps its colours.
                cell.insertSubview(fill, belowSubview: cell.contentView)
                fill.frame = cell.bounds
                fill.cornerConfiguration = cell.cornerConfiguration // round at a group's ends
                isOver = true
            }
            UIView.animate(withDuration: MacHover.duration) { self.fill.alpha = isOver ? MacHover.opacity : 0 }
        }

        /// Only in the margins: the content answers its own clicks.
        func gestureRecognizer(_ click: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let (_, cell) = row(under: touch.location(in: list)), let mark = mark(in: cell) else { return false }
            return !mark.bounds.contains(touch.location(in: mark)) && !(touch.view is UIControl)
        }

        @objc private func clicked(_ click: UITapGestureRecognizer) {
            guard let (_, cell) = row(under: click.location(in: list)), let mark = mark(in: cell) else { return }
            if let act = mark.act { act() } else { first(UIButton.self, in: cell)?.performPrimaryAction() }
        }

        private func row(under point: CGPoint) -> (IndexPath, UICollectionViewCell)? {
            guard let list, let row = list.indexPathForItem(at: point), let cell = list.cellForItem(at: row) else { return nil }
            return (row, cell)
        }

        /// None in a greyed row.
        private func mark(in cell: UIView) -> FormRowClick.Mark? {
            first(FormRowClick.Mark.self, in: cell).flatMap { $0.isHidden ? nil : $0 }
        }

        private func first<V: UIView>(_ kind: V.Type, in view: UIView) -> V? {
            view as? V ?? view.subviews.lazy.compactMap { self.first(kind, in: $0) }.first
        }
    }
}
#endif
