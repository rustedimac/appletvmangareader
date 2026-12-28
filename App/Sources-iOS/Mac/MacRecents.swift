#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// File > Open Recent and Continue Reading: the last read in History, each with
/// its chapter where this Mac knows the title (`RecentTitles`).
@MainActor
enum MacRecents {
    private static let key = "mac.recentTitles"
    /// Any window's: a menu's command has none of its own.
    static var openWindow: OpenWindowAction?

    private static var titles: RecentTitles {
        get { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(RecentTitles.self, from: $0) } ?? RecentTitles() }
        set { if newValue != titles { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) } }
    }

    static func opened(_ chapter: Chapter, of ref: SeriesRef, _ model: AppModel) {
        if !model.isGuest { titles.opened(chapter, of: ref, profile: model.activeProfile.id) }
        fillDock(model)
    }

    /// History lost something. The saved one, also while a guest reads, and
    /// without this profile's gates, which say nothing about the others.
    static func forget(_ model: AppModel) {
        let saved = model.savedState
        titles.keep(Dictionary(uniqueKeysWithValues: saved.profiles.map { profile in
            (profile.id, saved.history(profile: profile.id, gates: [:]).map(\.series.ref))
        }))
        fillDock(model)
    }

    /// The Dock menu shows an app's quick actions: here the first five.
    static func fillDock(_ model: AppModel) {
        UIApplication.shared.shortcutItems = model.isPickingProfile ? [] : targets(model).prefix(5).map {
            UIApplicationShortcutItem(type: $0.target.series.ref.storageKey, localizedTitle: $0.label)
        }
    }

    /// `isLaunching`: macOS makes the main window for it.
    static func open(_ item: UIApplicationShortcutItem, isLaunching: Bool = false) {
        guard let model = ShortcutRouter.shared.model, !model.isPickingProfile,
              let one = targets(model).first(where: { $0.target.series.ref.storageKey == item.type }) else { return }
        open(one.target, model, isLaunching: isLaunching)
    }

    static func targets(_ model: AppModel) -> [(target: ContinueTarget, label: String)] {
        let profile = model.activeProfile.id, titles = titles
        let entries = model.history.prefix(RecentTitles.limit), all = entries.map(\.series)
        return entries.map { entry in
            let target = ShortcutAnswers.target(entry, progress: model.state.progress(entry.series.ref, profile: profile))
            let server = all.hasTwin(of: entry.series) ? model.state.server(entry.series.ref.serverID)?.name : nil
            return (target, [titles.label(target, profile: profile), server].compactMap { $0 }.joined(separator: " · "))
        }
    }

    static func open(_ target: ContinueTarget, _ model: AppModel, isLaunching: Bool = false) {
        let reading = MacReading(profile: model.activeProfile.id, series: target.series.ref)
        if MacReaders.shared.isShowing(reading) { openWindow?(id: MacWindow.reading, value: reading); return }
        // The main window carries it out, and asks for a PIN.
        if !isLaunching { openWindow?(id: MacWindow.main, value: MacWindow.main) }
        ShortcutRouter.shared.send(.link(model.link(for: target)))
    }
}

/// Hears of the Dock menu. SwiftUI hands everything else on to its own.
final class MacSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem) async -> Bool {
        MacRecents.open(shortcutItem)
        return true
    }
}
#endif
