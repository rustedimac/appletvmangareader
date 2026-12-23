import MangaCore
import Observation
import UIKit
import UserNotifications

/// New-chapter notifications (docs/COLLECTION.md, "Notifications"): keeps
/// this device's settings and what it already announced, and hands iOS the
/// notifications. iOS decides when a closed app may check, so a grouped
/// notification is made ahead: every check replaces the one waiting, and
/// iOS delivers it on time.
@MainActor
@Observable
final class ChapterNotifier: NSObject {
    static let shared = ChapterNotifier()

    var settings: ChapterNotificationSettings {
        didSet { save(settings, "chapterNotifications.settings") }
    }
    /// iOS Settings doesn't let the app notify.
    private(set) var isBlocked = false

    @ObservationIgnored private var ledger: ChapterNotificationLedger {
        didSet { save(ledger, "chapterNotifications.ledger") }
    }

    /// UI tests start from the defaults, keep nothing and ask nothing.
    private static let isTesting = ProcessInfo.processInfo.arguments.contains("-uiTesting")

    private override init() {
        settings = Self.load("chapterNotifications.settings") ?? .init()
        ledger = Self.load("chapterNotifications.ledger") ?? .init()
        super.init()
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        guard !isTesting, let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func save(_ value: some Encodable, _ key: String) {
        guard !Self.isTesting else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }

    /// Asks iOS for permission the first time, and notes what it says.
    func checkPermission() async {
        guard settings.isOn, !Self.isTesting else { return }
        let granted = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        isBlocked = granted != true
    }

    /// After a check, a change of settings, and when the app leaves the
    /// screen: sends what arrived and replaces the waiting notification.
    /// `quietly` when the app leaves: what arrived showed in the app.
    func update(from model: AppModel, quietly: Bool = false) {
        guard !Self.isTesting, model.guestSession == nil else { return }
        let center = UNUserNotificationCenter.current()
        guard settings.isOn else {
            center.removeAllPendingNotificationRequests()
            _ = ledger.plan([], settings: settings, profile: model.activeProfile.id)
            return
        }
        let profile = model.activeProfile.id
        // A server out of reach can't say which series it hides or blurs:
        // its own wait, the rest go out.
        let updates = model.state.favoriteUpdates(profile: profile)
        let unknown = updates.filter { !model.knowsContentLevels(of: $0.series.ref.serverID) }
        let visible = updates.filter { model.contentLevel(of: $0.series) == .visible }
        let plan = ledger.plan(visible, unknown: unknown, settings: settings, profile: profile, names: !model.requiresPINToOpen(profile))
        // With the app on screen a new chapter shows there.
        if !quietly, UIApplication.shared.applicationState != .active {
            for notification in plan.now {
                center.add(UNNotificationRequest(identifier: UUID().uuidString,
                                                 content: content(notification, profile: profile), trigger: nil))
            }
        }
        let id = Self.identifier(profile)
        if let next = plan.next, let date = plan.nextAt {
            let parts = Calendar.current.dateComponents([.timeZone, .year, .month, .day, .hour, .minute], from: date)
            center.add(UNNotificationRequest(identifier: id, content: content(next, profile: profile),
                                             trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        } else {
            center.removePendingNotificationRequests(withIdentifiers: [id])
        }
    }

    /// A removed profile's waiting notification goes with it.
    func forget(profile: UUID) {
        ledger.removeProfile(profile)
        guard !Self.isTesting else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.identifier(profile)])
    }

    /// A removed server's chapters go, and the waiting notifications that may
    /// name them. The next `update` makes them again without it.
    func forget(server id: UUID) {
        let named = ledger.removeServer(id)
        guard !Self.isTesting else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: named.map(Self.identifier))
    }

    private static func identifier(_ profile: UUID) -> String { "chapters." + profile.uuidString }

    private func content(_ notification: ChapterNotification, profile: UUID) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default
        content.threadIdentifier = "chapters"
        if notification.rows.count == 1 {
            content.userInfo["link"] = DeepLink.series(notification.rows[0].series.ref, profile: profile).url.absoluteString
        }
        return content
    }
}

// With completion handlers: UIKit needs them called on the main thread,
// which the `async` forms don't promise.
extension ChapterNotifier: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list])
    }

    /// A tap opens the series, or Favorites for several.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let link = (response.notification.request.content.userInfo["link"] as? String)
            .flatMap(URL.init(string:)).flatMap(DeepLink.init(url:))
        MainActor.assumeIsolated {
            ShortcutRouter.shared.send(link.map { .link($0) } ?? .open(.favorites))
        }
        done()
    }
}

extension AppModel {
    /// The server has said which series it hides or blurs, or needn't.
    func knowsContentLevels(of server: UUID) -> Bool {
        !contentFilter(for: server).needsGate || contentGates[server] != nil
    }
}
