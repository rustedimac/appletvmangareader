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
    /// `-uiTestingNotify`: notifications are on, and what is new counts as
    /// just found and comes after a few seconds (`ChapterNotificationUITests`).
    private static let sendsInTests = isTesting && ProcessInfo.processInfo.arguments.contains("-uiTestingNotify")

    /// Which update is the newest: an older one still loading covers stops.
    @ObservationIgnored private var updateCount = 0
    /// The newest update's sending, which ends after those before it.
    @ObservationIgnored private var sending: Task<Void, Never>?

    private override init() {
        settings = Self.load("chapterNotifications.settings") ?? .init()
        ledger = Self.load("chapterNotifications.ledger") ?? .init()
        super.init()
        if Self.sendsInTests { settings.isOn = true }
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
        guard settings.isOn, !Self.isTesting || Self.sendsInTests else { return }
        let granted = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        isBlocked = granted != true
    }

    /// After a check, a change of settings, and when the app leaves the
    /// screen: sends what arrived and replaces the waiting notification.
    /// `quietly` when the app leaves: what arrived showed in the app.
    /// Returns at once: the task ends when everything is with iOS, which can
    /// take the seconds the covers need.
    @discardableResult
    func update(from model: AppModel, quietly: Bool = false) -> Task<Void, Never>? {
        guard !Self.isTesting || Self.sendsInTests, model.guestSession == nil else { return nil }
        updateCount += 1 // an older one still loading covers stops, also when they were just turned off
        let center = UNUserNotificationCenter.current()
        guard settings.isOn else {
            center.removePendingNotificationRequests(withIdentifiers: model.state.profiles.map { Self.identifier($0.id) })
            _ = ledger.plan([], settings: settings, profile: model.activeProfile.id)
            return nil
        }
        let profile = model.activeProfile.id
        if Self.sendsInTests, ledger == .init() {
            _ = ledger.plan([], settings: settings, profile: profile, now: Date(timeIntervalSinceNow: -86_400))
        }
        // A server out of reach can't say which series it hides or blurs:
        // its own wait, the rest go out.
        let updates = model.state.favoriteUpdates(profile: profile)
        let unknown = updates.filter { !model.knowsContentLevels(of: $0.series.ref.serverID) }
        let visible = updates.filter { model.contentLevel(of: $0.series) == .visible }
        let named = !model.requiresPINToOpen(profile)
        let plan = ledger.plan(visible, unknown: unknown, settings: settings, profile: profile, names: named)

        if plan.next == nil {
            center.removePendingNotificationRequests(withIdentifiers: [Self.identifier(profile)])
        }
        // With the app on screen a new chapter shows there.
        let now = quietly || UIApplication.shared.applicationState == .active ? [] : plan.now
        guard plan.next != nil || !now.isEmpty else { return sending }

        // Time for the covers when the app is on its way out.
        let time = UIApplication.shared.beginBackgroundTask()
        let count = updateCount, earlier = sending
        let task = Task {
            if Self.sendsInTests { await checkPermission() }
            if let next = plan.next, let date = plan.nextAt {
                await schedule(next, at: date, since: plan.since, named: named, profile: profile, count: count, model: model)
            }
            await send(now, named: named, profile: profile, model: model)
            UIApplication.shared.endBackgroundTask(time)
            await earlier?.value
        }
        sending = task
        return task
    }

    /// At once, then again with the covers: a request with the same
    /// identifier replaces the one waiting.
    private func schedule(_ next: ChapterNotification, at date: Date, since: Date?, named: Bool, profile: UUID, count: Int,
                          model: AppModel) async {
        let list = named ? ChapterNotificationList(next, since: since, sentAt: date, profile: profile) : nil
        func add(_ covers: [UNNotificationAttachment]) async {
            guard count == updateCount else { return }
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(
                identifier: Self.identifier(profile), content: content(next, list, covers, profile), trigger: Self.trigger(date)))
        }
        await add([])
        guard named else { return }
        let covers = await self.covers([next], model: model)[0]
        if !covers.isEmpty { await add(covers) }
    }

    private func send(_ notifications: [ChapterNotification], named: Bool, profile: UUID, model: AppModel) async {
        let covers = named ? await self.covers(notifications, model: model) : notifications.map { _ in [] }
        for (notification, covers) in zip(notifications, covers) {
            let list = named ? ChapterNotificationList(notification, since: nil, sentAt: Date(), profile: profile) : nil
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(
                identifier: UUID().uuidString, content: content(notification, list, covers, profile), trigger: nil))
        }
    }

    /// A removed profile's waiting notification goes with it.
    func forget(profile: UUID) {
        ledger.removeProfile(profile)
        updateCount += 1 // covers still loading must not bring it back
        guard !Self.isTesting || Self.sendsInTests else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.identifier(profile)])
    }

    /// A removed server's chapters go, and the waiting notifications that may
    /// name them. The next `update` makes them again without it.
    func forget(server id: UUID) {
        let named = ledger.removeServer(id)
        updateCount += 1 // covers still loading must not bring it back
        guard !Self.isTesting || Self.sendsInTests else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: named.map(Self.identifier))
    }

    private static func identifier(_ profile: UUID) -> String { "chapters." + profile.uuidString }

    private static func trigger(_ date: Date) -> UNNotificationTrigger {
        if sendsInTests { return UNTimeIntervalNotificationTrigger(timeInterval: 8, repeats: false) }
        let parts = Calendar.current.dateComponents([.timeZone, .year, .month, .day, .hour, .minute], from: date)
        return UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
    }

    /// Without a `list` (no names) there is nothing to hold for.
    private func content(_ notification: ChapterNotification, _ list: ChapterNotificationList?,
                         _ covers: [UNNotificationAttachment], _ profile: UUID) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default
        content.threadIdentifier = "chapters"
        content.attachments = covers
        if let list, let data = try? JSONEncoder().encode(list) {
            content.categoryIdentifier = ChapterNotificationList.category
            content.userInfo["list"] = data
        }
        if notification.rows.count == 1 {
            content.userInfo["link"] = DeepLink.series(notification.rows[0].series.ref, profile: profile).url.absoluteString
        }
        return content
    }

    /// Small covers for each notification's list, as many as load in 8
    /// seconds, all together. iOS moves each file into its own store, and
    /// one it can't read stops the whole notification, so a cover that
    /// doesn't load is left out.
    private func covers(_ notifications: [ChapterNotification], model: AppModel) async -> [[UNNotificationAttachment]] {
        var wanted: [(place: [Int], url: URL, server: any MangaServer)] = []
        for (n, notification) in notifications.enumerated() {
            for (row, update) in notification.rows.prefix(ChapterNotificationList.maxRows).enumerated() {
                guard let server = model.client(for: update.series.ref), let url = update.series.coverURL else { continue }
                wanted.append(([n, row], url, server))
            }
        }
        guard !wanted.isEmpty else { return notifications.map { _ in [] } }
        let jpegs = await withTaskGroup(of: ([Int]?, Data?).self) { group in
            for (place, url, server) in wanted {
                group.addTask {
                    let image = try? await ImagePipeline.shared.load(url, server: server, targetSize: CGSize(width: 120, height: 180),
                                                                     scaling: .fill)
                    return (place, image.flatMap { UIImage(cgImage: $0.cgImage).jpegData(compressionQuality: 0.8) })
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(8))
                return (nil, nil)
            }
            var done = 0
            var found: [[Int]: Data] = [:]
            for await (place, jpeg) in group {
                done += 1
                if let place { found[place] = jpeg }
                if place == nil || done == wanted.count { group.cancelAll() }
            }
            return found
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("covers-" + UUID().uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return notifications.indices.map { n in
            (0..<ChapterNotificationList.maxRows).compactMap { row in
                guard let jpeg = jpegs[[n, row]] else { return nil }
                let file = folder.appendingPathComponent("\(n)-\(row).jpg")
                try? jpeg.write(to: file)
                return try? UNNotificationAttachment(identifier: String(row), url: file)
            }
        }
    }

    // MARK: Download All New

    /// The button under the list, for `UNUserNotificationCenter`.
    static let category = UNNotificationCategory(
        identifier: ChapterNotificationList.category,
        actions: [UNNotificationAction(identifier: downloadAction, title: "Download All New")], intentIdentifiers: [])
    fileprivate nonisolated static let downloadAction = "downloadAllNew"

    /// Set at launch (`MangaReaderApp`).
    @ObservationIgnored weak var model: AppModel?

    /// Queues the list's chapters that are still unread, for the profile
    /// they were found for.
    fileprivate func download(_ list: ChapterNotificationList) async {
        guard let model, let downloads = model.downloads, model.activeProfile.id == list.profile else { return }
        for row in list.rows {
            guard let detail = try? await model.seriesDetail(SeriesRef(serverID: row.server, seriesID: row.series)) else { continue }
            downloads.download(detail.chapters.filter { row.chapters.contains($0.id) && !$0.isRead }, of: detail)
        }
    }
}

extension ChapterNotificationList {
    /// The rows of `notification`, sent at `sentAt`.
    init(_ notification: ChapterNotification, since: Date?, sentAt: Date, profile: UUID) {
        let checked = "Checked " + Date().formatted(date: .omitted, time: .shortened)
        self.init(profile: profile, title: notification.headline,
                  detail: since.map { "Since \(Self.moment($0, seenFrom: sentAt)) · \(checked)" } ?? checked,
                  rows: notification.rows.prefix(Self.maxRows).map {
                      Row(server: $0.series.ref.serverID, series: $0.series.ref.seriesID, title: $0.series.title, line: $0.summaryLine, chapters: $0.chapters.map(\.id))
                  },
                  more: max(0, notification.rows.count - Self.maxRows))
    }

    /// "8:00 AM", "yesterday, 8:00 PM", "Sunday, 6:00 PM" or a date.
    private static func moment(_ date: Date, seenFrom now: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        let time = date.formatted(date: .omitted, time: .shortened)
        switch days {
        case ...0: return time
        case 1: return "yesterday, " + time
        case 2...7: return date.formatted(.dateTime.weekday(.wide)) + ", " + time
        default: return date.formatted(.dateTime.month(.wide).day()) + ", " + time
        }
    }
}

// With completion handlers: UIKit needs them called on the main thread,
// which the `async` forms don't promise.
extension ChapterNotifier: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        // With the app open the goal shows in it.
        done(notification.request.identifier.hasPrefix(GoalNotifier.prefix) ? [] : [.banner, .list])
    }

    /// A tap opens the series, or Updates for several, and Home from the
    /// goal's reminder; Download All New works without opening the app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if response.actionIdentifier == Self.downloadAction {
            let list = (info["list"] as? Data).flatMap { try? JSONDecoder().decode(ChapterNotificationList.self, from: $0) }
            Task { @MainActor in
                if let list { await self.download(list) }
                done()
            }
            return
        }
        let link = (info["link"] as? String).flatMap(URL.init(string:)).flatMap(DeepLink.init(url:))
        let isGoal = response.notification.request.identifier.hasPrefix(GoalNotifier.prefix)
        MainActor.assumeIsolated {
            ShortcutRouter.shared.send(link.map { .link($0) } ?? .open(isGoal ? .home : .updates))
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
