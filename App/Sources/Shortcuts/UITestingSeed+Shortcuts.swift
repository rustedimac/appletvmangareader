import MangaCore
import UIKit

extension UITestingSeed {
    /// `-uiTestingShortcut open:<screen>` (a `ShortcutScreen` raw value),
    /// `continue`, `unread`, `profile` or `profile:<name>` runs that Siri / Shortcuts command at launch,
    /// the way its intent hands it to `ShortcutRouter`; `readAloud` (iPhone and iPad) presses the Lock
    /// Screen's play button.
    @MainActor
    static func shortcut(in model: AppModel) -> ShortcutCommand.Action? {
        guard isUITesting, let spec = value(after: "-uiTestingShortcut") else { return nil }
        let parts = spec.split(separator: ":").map(String.init)
        switch parts.first {
        case "open":
            return parts.count > 1 ? ShortcutScreen(rawValue: parts[1]).map { ShortcutCommand.Action.open($0) } : nil
        case "continue":
            return model.continueTarget.map { .link(model.link(for: $0)) }
        case "unread":
            return .open(.favorites)
        case "profile":
            // `profile` shows Who's reading?; `profile:<name>` switches as
            // "Switch to <name>" does.
            let id = parts.count > 1 ? model.state.profiles.first(where: { $0.name == parts[1] })?.id : nil
            _ = ShortcutRouter.shared.switchProfile(to: id, in: model)
            return nil
        #if os(iOS)
        case "readAloud":
            // The Lock Screen's and the Live Activity's play button.
            Task { await BookReadAloud.shared.togglePlayPause() }
            return nil
        #endif
        default:
            return nil
        }
    }

    /// `-uiTestingShortcutWhenReading [<seconds>]`: `-uiTestingShortcut`
    /// runs that long (5 s) after the image reader shows its chapter or
    /// Read Aloud starts to speak, instead of at launch. An open book alone
    /// doesn't count. `-uiTestingShortcutOnReturn`: it runs when the app
    /// comes back from the Home Screen.
    @MainActor
    static func waitForReading() async {
        if isUITesting, arguments.contains("-uiTestingShortcutOnReturn") {
            for name in [UIApplication.didEnterBackgroundNotification, UIApplication.didBecomeActiveNotification] {
                for await _ in NotificationCenter.default.notifications(named: name) { break }
            }
            return
        }
        guard isUITesting, arguments.contains("-uiTestingShortcutWhenReading") else { return }
        while !isReading, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
        let seconds = value(after: "-uiTestingShortcutWhenReading").flatMap(Double.init) ?? 5
        try? await Task.sleep(for: .seconds(seconds))
    }

    @MainActor
    private static var isReading: Bool {
        #if os(iOS)
        if BookReadAloud.shared.speaking { return true }
        #endif
        return ShortcutRouter.shared.reader?.loadState == .loaded
    }
}
