import SwiftUI

/// Draws `content` for where `focus` is, without redrawing the view that
/// owns the `@FocusState`.
///
/// On Apple TV, any `focus.wrappedValue` in a body, a small child's too,
/// redraws the owner (a whole page or grid) at every press of the remote.
/// So this reads it only outside of drawing, after each move of the focus
/// engine (docs/PERFORMANCE.md).
struct FocusReader<Value: Hashable, Content: View>: View {
    let focus: FocusState<Value?>.Binding
    let content: (Value?) -> Content
    @State private var now: Value?

    init(_ focus: FocusState<Value?>.Binding, @ViewBuilder content: @escaping (Value?) -> Content) {
        self.focus = focus
        self.content = content
    }

    var body: some View {
        #if os(tvOS)
        content(now)
            .onAppear(perform: readSoon)
            .onReceive(NotificationCenter.default.publisher(for: UIFocusSystem.didUpdateNotification)) { _ in
                // Still where focus was: catches a start that was missed,
                // so the move is seen from the right place.
                read()
                readSoon()
            }
        #else
        content(focus.wrappedValue)
        #endif
    }

    #if os(tvOS)
    private func read() {
        let value = focus.wrappedValue
        if now != value { now = value }
    }

    /// The binding changes just after the focus engine's notice, and later
    /// still when a page opens.
    private func readSoon() {
        DispatchQueue.main.async { read() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { read() }
    }
    #endif
}
