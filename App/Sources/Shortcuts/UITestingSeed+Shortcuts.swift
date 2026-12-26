import Foundation
import MangaCore

extension UITestingSeed {
    /// `-uiTestingShortcut open:<screen>` (a `ShortcutScreen` raw value),
    /// `continue`, `unread`, `profile` or `profile:<name>` runs that Siri / Shortcuts command at launch,
    /// the way its intent hands it to `ShortcutRouter`.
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
        default:
            return nil
        }
    }
}
