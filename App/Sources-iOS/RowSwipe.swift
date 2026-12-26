import SwiftUI
import UIKit

// A row's swipe with one action, like Mail's read swipe: a full swipe does
// it, a short one shows the button. The series page's chapter rows (to the
// right) and a library's list rows (to the left) use it in place of List's
// `.swipeActions`: inside a system List, iOS 27 adds Ask Siri to every
// long-press menu and lifts the whole cell (a chapter grid shrank to fit)
// (John, 2026-12-20).

extension View {
    /// Swipe right (`edge` .trailing: left) to reveal `title`; a full swipe
    /// runs `action`. One row stays open at a time: `openRow` holds its `id`, and setting it to
    /// anything else (another row, nil on scroll) closes this one.
    func rowSwipe(_ title: String, symbol: String, identifier: String, enabled: Bool,
                  id: String, openRow: Binding<String?>, edge: HorizontalEdge = .leading,
                  action: @escaping () -> Void) -> some View {
        modifier(RowSwipe(title: title, symbol: symbol, identifier: identifier, enabled: enabled,
                          id: id, openRow: openRow, edge: edge, action: action))
    }
}

private struct RowSwipe: ViewModifier {
    let title: String
    let symbol: String
    let identifier: String
    let enabled: Bool
    let id: String
    @Binding var openRow: String?
    let edge: HorizontalEdge
    let action: () -> Void

    /// How far the row is open, whichever way it goes.
    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 0
    /// Where a short swipe leaves the row: the button's width.
    private let button: CGFloat = 88

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(offset == 0)
            .offset(x: edge == .leading ? offset : -offset)
            .background(alignment: edge == .leading ? .leading : .trailing) {
                if offset > 0 {
                    Button(action: run) {
                        Label(title, panelImage: symbol)
                            .labelStyle(.iconOnly)
                            .font(AppFont.ui(.title3))
                            .foregroundStyle(.white)
                            .frame(width: offset)
                            .frame(maxHeight: .infinity)
                            .background(AppColor.tintFill)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title)
                    .accessibilityIdentifier(identifier)
                }
            }
            // An open row closes on a tap anywhere on it.
            .overlay {
                if offset > 0 {
                    Color.clear.contentShape(Rectangle())
                        .padding(edge == .leading ? .leading : .trailing, offset)
                        .onTapGesture { settle(0) }
                }
            }
            // The Mac's pointer tint reaches past the row's sides (`hoverFill`).
            .clipShape(Rectangle().inset(by: Platform.isMac ? -Space.s : 0))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .gesture(RowSwipeRecognizer(enabled: enabled, isOpen: offset > 0, edge: edge, changed: { dx in
                if openRow != id { openRow = id }
                offset = max(0, (offset > 0 ? button : 0) + dx)
            }, ended: { dx, velocity in
                if offset > width * 0.5 || (velocity > 900 && offset > button) {
                    run()
                } else {
                    settle(offset > button * 0.6 && velocity > -300 ? button : 0)
                }
            }))
            .accessibilityAction(named: title, action)
            .onChange(of: openRow) { if $1 != id, offset > 0 { settle(0) } }
    }

    private func run() {
        action()
        settle(0)
    }

    private func settle(_ to: CGFloat) {
        if to > 0 { openRow = id } else if openRow == id { openRow = nil }
        withMotion(.snappy(duration: 0.25)) { offset = to }
    }
}

/// A horizontal pan on the row that starts only when the finger moves
/// sideways (away from `edge`, or either way on an open row) and not at the
/// screen's left edge, where Back's swipe starts. A vertical drag still
/// scrolls. Distances and speeds count away from `edge`.
private struct RowSwipeRecognizer: UIGestureRecognizerRepresentable {
    let enabled: Bool
    let isOpen: Bool
    let edge: HorizontalEdge
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        context.coordinator.parent = self
        pan.isEnabled = enabled
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let way: CGFloat = edge == .leading ? 1 : -1
        let dx = pan.translation(in: nil).x * way
        switch pan.state {
        case .began, .changed: changed(dx)
        case .ended, .cancelled: ended(dx, pan.velocity(in: nil).x * way)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: RowSwipeRecognizer?

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer, let parent else { return false }
            let v = pan.velocity(in: nil)
            guard abs(v.x) > abs(v.y) * 1.5 else { return false }
            if parent.isOpen { return true }
            guard parent.edge == .leading else { return v.x < 0 }
            return v.x > 0 && pan.location(in: nil).x - pan.translation(in: nil).x > 24
        }
    }
}
