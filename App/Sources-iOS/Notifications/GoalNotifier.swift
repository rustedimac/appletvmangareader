import MangaCore
import Observation
import SwiftUI
import UserNotifications

/// The daily goal's reminder (docs/COLLECTION.md, "Daily goal reminder"):
/// keeps each profile's time on this device and hands iOS the next ones.
/// They are made again each time the app leaves the screen, so a goal
/// reached meanwhile sends nothing.
@MainActor
@Observable
final class GoalNotifier {
    static let shared = GoalNotifier()

    /// iOS Settings doesn't let the app notify.
    private(set) var isBlocked = false
    /// Minutes past midnight by profile; none while it's off.
    private var times: [String: Int]

    nonisolated static let prefix = "goal."
    private static let key = "goalReminder.times"
    /// UI tests start with it off, keep nothing and ask nothing.
    private static let isTesting = ProcessInfo.processInfo.arguments.contains("-uiTesting")

    private init() {
        times = Self.isTesting ? [:] : UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
    }

    func time(for profile: UUID) -> Int? { times[profile.uuidString] }

    func setTime(_ minutes: Int?, for profile: UUID) {
        times[profile.uuidString] = minutes
        if !Self.isTesting { UserDefaults.standard.set(times, forKey: Self.key) }
    }

    /// Asks iOS for permission the first time, and notes what it says.
    func checkPermission() async {
        guard !Self.isTesting else { return }
        isBlocked = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) != true
    }

    /// Replaces the waiting reminders with the active profile's. A guest
    /// leaves the profile's as they are.
    func update(from model: AppModel, isUnlocked: Bool) {
        guard !Self.isTesting, !model.isGuest else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (0..<GoalReminder.days).map { Self.prefix + String($0) })
        let profile = model.activeProfile.id
        guard isUnlocked, let minutes = time(for: profile) else { return }
        for (index, reminder) in model.state.goalReminders(profile: profile, at: minutes).enumerated() {
            let content = UNMutableNotificationContent()
            content.title = "Daily Goal"
            content.body = reminder.body
            content.sound = .default
            content.threadIdentifier = "goal"
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
            center.add(UNNotificationRequest(identifier: Self.prefix + String(index), content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }
}

/// Settings > Reading Goals, under a daily goal: a switch, and its time.
struct GoalReminderSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var notifier = GoalNotifier.shared

    /// 8 PM until another time is picked.
    private static let firstTime = 20 * 60

    var body: some View {
        let profile = model.activeProfile.id
        let time = notifier.time(for: profile)
        Section {
            Toggle("Daily Goal Reminder", isOn: Binding(get: { time != nil },
                                                        set: { notifier.setTime($0 ? Self.firstTime : nil, for: profile) }))
                .accessibilityIdentifier("goals.reminder")
            if let time {
                if notifier.isBlocked { AllowNotificationsRow(identifier: "goals.reminder.allow") }
                TimeOfDayRow(title: "Time", minutes: Binding(get: { time }, set: { notifier.setTime($0, for: profile) }))
                    .accessibilityIdentifier("goals.reminder.time")
            }
        } footer: {
            SettingsFooter(notifier.isBlocked && time != nil
                ? "iOS Settings doesn't allow notifications from this app."
                : "A notification at the time you pick, only on days the goal isn't reached yet. It stops after \(GoalReminder.days) days without opening the app.")
        }
        // Again on return from iOS Settings.
        .task(id: "\(time != nil) \(scenePhase)") {
            if time != nil, scenePhase == .active { await notifier.checkPermission() }
        }
    }
}
