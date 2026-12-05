import SwiftUI

extension View {
    /// Asks before an action that can't be put back (remove a server, clear
    /// history, delete downloads), naming the action, with Cancel on every
    /// device. iPhone and iPad use an alert: a confirmation dialog shows
    /// there as a small popover with only the red button. Apple TV keeps
    /// the system dialog, which has Cancel. Actions that can be put back
    /// exactly use `UndoCenter` instead of asking (audit 2026-12-04).
    func confirmDestructive(_ title: String, isPresented: Binding<Bool>, action: String,
                            actionID: String, message: String? = nil,
                            perform: @escaping @MainActor () -> Void) -> some View {
        #if os(tvOS)
        confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible) {
            Button(action, role: .destructive, action: perform)
                .accessibilityIdentifier(actionID)
        } message: {
            if let message { Text(message) }
        }
        #else
        alert(title, isPresented: isPresented) {
            Button(action, role: .destructive, action: perform)
                .accessibilityIdentifier(actionID)
            Button("Cancel", role: .cancel) {}
        } message: {
            if let message { Text(message) }
        }
        #endif
    }
}
