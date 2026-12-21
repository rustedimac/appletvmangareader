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
    func update(from model: AppModel) {
        guard !Self.isTesting, model.guestSession == nil else { return }
        let center = UNUserNotificationCenter.current()
        guard settings.isOn else {
            center.removeAllPendingNotificationRequests()
            _ = ledger.plan([], settings: settings, profile: model.activeProfile.id)
            return
        }
        // Without a server's content levels its series count as hidden: a
        // server out of reach must not empty the waiting notification.
        guard model.knowsContentLevels else { return }
        let profile = model.activeProfile.id
        let updates = model.state.favoriteUpdates(profile: profile).filter { model.contentLevel(of: $0.series) == .visible }
        let plan = ledger.plan(updates, settings: settings, profile: profile, names: !model.requiresPINToOpen(profile))
        // With the app on screen a new chapter shows there.
        if UIApplication.shared.applicationState != .active {
            for notification in plan.now {
                center.add(UNNotificationRequest(identifier: UUID().uuidString,
                                                 content: content(notification, profile: profile), trigger: nil))
            }
        }
        let id = "chapters." + profile.uuidString
        if let next = plan.next, let date = plan.nextAt {
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            center.add(UNNotificationRequest(identifier: id, content: content(next, profile: profile),
                                             trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        } else {
            center.removePendingNotificationRequests(withIdentifiers: [id])
        }
    }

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
    /// Every server that hides or blurs series has said which.
    var knowsContentLevels: Bool {
        servers.allSatisfy { !contentFilter(for: $0.id).needsGate || contentGates[$0.id] != nil }
    }
}
