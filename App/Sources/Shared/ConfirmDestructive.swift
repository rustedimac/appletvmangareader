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
        .returnCancels(isPresented.wrappedValue)
        #endif
    }
}

extension View {
    /// For a question whose other button removes something. The Mac: Return is
    /// Cancel's. UIKit gave it to the first button where nothing else had the
    /// keys, as in Settings, and to the page under the question elsewhere.
    /// SwiftUI's alert takes no shortcut.
    func returnCancels(_ isPresented: Bool) -> some View { returnPresses(.cancel, isPresented) }

    /// The first button of this kind, or Cancel without one.
    func returnPresses(_ button: UIAlertAction.Style, _ isPresented: Bool) -> some View {
        #if targetEnvironment(macCatalyst)
        onChange(of: isPresented) { _, isUp in
            guard isUp else { return }
            Task {
                // It comes a moment later.
                for _ in 0..<20 {
                    try? await Task.sleep(for: .milliseconds(20))
                    guard let alert = UIAlertController.newQuestion else { continue }
                    return await alert.takeKeys(for: button)
                }
            }
        }
        #else
        self
        #endif
    }
}

#if targetEnvironment(macCatalyst)
private extension UIAlertController {
    /// Until it's answered. Asked here: the page that asked may be gone by then,
    /// with the server it showed.
    func takeKeys(for button: UIAlertAction.Style) async {
        preferredAction = actions.first { $0.style == button } ?? actions.first { $0.style == .cancel }
        weak var before = UIResponder.withTheKeys
        before?.resignFirstResponder()
        MacFront.shared.questions += 1
        // Or its window closed.
        while presentingViewController?.viewIfLoaded?.window?.windowScene != nil { try? await Task.sleep(for: .milliseconds(50)) }
        MacFront.shared.questions -= 1
        before?.becomeFirstResponder()
    }

    /// The one just asked: another window may have one up.
    static var newQuestion: UIAlertController? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).lazy.compactMap { window in
            sequence(first: window.rootViewController, next: { $0?.presentedViewController }).lazy.compactMap { $0 as? UIAlertController }.first
        }.first { $0.preferredAction == nil && $0.actions.contains { $0.style == .destructive } }
    }
}
#endif
