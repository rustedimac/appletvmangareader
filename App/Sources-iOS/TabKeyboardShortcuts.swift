import SwiftUI

extension View {
    /// ⌘F opens Search and ⌘, opens Settings from any tab, with a hardware
    /// keyboard on iPad or iPhone and on the Mac (HIG Keyboards: the
    /// shortcuts people know from Apple's own apps; docs/IOS.md §6). Holding
    /// ⌘ lists both in the system's shortcut overlay.
    ///
    /// Invisible buttons carry the shortcuts, as `closesOnEscape` does
    /// (CloseGestures.swift). A reader, sheet or cover in front keeps the
    /// keys to itself, so the tabs never change behind one.
    func tabKeyboardShortcuts(_ tab: Binding<String>) -> some View {
        background {
            Group {
                Button("Search") { tab.wrappedValue = "search" }
                    .keyboardShortcut("f", modifiers: .command)
                Button("Settings") { tab.wrappedValue = "settings" }
                    .keyboardShortcut(",", modifiers: .command)
            }
            // Invisible and out of VoiceOver's way (the tabs are right
            // there); `.hidden()` would also drop the shortcuts.
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }
}
