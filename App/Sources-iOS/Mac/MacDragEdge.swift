#if targetEnvironment(macCatalyst)
import SwiftUI

/// The line beside a panel, 8 pt wide to the pointer: dragged, the panel takes
/// another width; double-clicked, its usual one.
struct MacDragEdge: View {
    static let width: CGFloat = 8
    let label: String
    /// The panel is on the left: it widens to the right.
    var isTrailing = false
    let shown: () -> Double
    /// To this width, as far as there's room.
    let drag: (Double) -> Void
    let end: () -> Void
    let reset: () -> Void
    /// How wide the panel was when the drag began.
    @State private var from: Double?
    @State private var isOver = false

    var body: some View {
        Color.clear
            .frame(width: Self.width)
            .contentShape(Rectangle())
            .onContinuousHover { hover in
                if case .active = hover { isOver = true } else { isOver = false }
                point()
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { pull in
                    follow(pull)
                    point()
                }
                .onEnded { pull in
                    follow(pull) // a quick pull on a busy Mac has only this
                    from = nil
                    end()
                    point()
                })
            .gesture(MacDoubleClick { reset() })
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue("\(Int(shown())) points")
            .accessibilityAdjustableAction { direction in
                drag(shown() + (direction == .increment ? 40 : -40))
                end()
            }
    }

    private func follow(_ pull: DragGesture.Value) {
        let from = from ?? shown()
        self.from = from
        drag(from + (isTrailing ? 1 : -1) * pull.translation.width)
    }

    private func point() {
        if isOver || from != nil { MacBridge.shared?.setResizePointer() } else { MacBridge.shared?.setTextPointer(false) }
    }
}
#endif
