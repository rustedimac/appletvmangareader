import MangaCore
import SwiftUI

/// Settings > Notifications: new chapters of favorites, one notification
/// per series or grouped at set times (docs/COLLECTION.md,
/// "Notifications"). Every row applies at once.
struct NotificationSettingsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var notifier = ChapterNotifier.shared

    var body: some View {
        Form {
            Section {
                Toggle("New Chapters of Favorites", isOn: $notifier.settings.isOn)
                    .accessibilityIdentifier("settings.notifications.on")
                if notifier.settings.isOn { // rows-above-ok: the day toggles are inside a menu
                    if notifier.isBlocked { blockedRow }
                    rows
                }
            } header: {
                SettingsHeader("New Chapters")
            } footer: {
                SettingsFooter(footer)
                    .accessibilityIdentifier("settings.notifications.footer")
            }
        }
        .settingsPage("Notifications", systemImage: "bell")
        .onChange(of: notifier.settings) {
            Task { await notifier.update(from: model) }
            NewChaptersRefresh.schedule(model: model)
        }
        // Again on return from iOS Settings.
        .task(id: "\(notifier.settings.isOn) \(scenePhase)") {
            if scenePhase == .active { await notifier.checkPermission() }
        }
    }

    private var blockedRow: some View {
        Button("Allow in iOS Settings") {
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        }
        .accessibilityIdentifier("settings.notifications.allow")
    }

    @ViewBuilder
    private var rows: some View {
        SettingsPicker("Send", selection: $notifier.settings.mode, options: ChapterNotificationSettings.Mode.allCases) { $0.title }
            .accessibilityIdentifier("settings.notifications.mode")
        if notifier.settings.mode != .arrive { daysRow }
        switch notifier.settings.mode {
        case .arrive:
            EmptyView()
        case .times:
            ForEach(notifier.settings.times.indices, id: \.self) { timeRow($0) }
            if notifier.settings.times.count < ChapterNotificationSettings.maxTimes {
                Button("Add Time") { notifier.settings.addTime() }
                    .accessibilityIdentifier("settings.notifications.addTime")
            }
        case .hours:
            SettingsPicker("Every", selection: $notifier.settings.everyHours,
                           options: ChapterNotificationSettings.hourChoices) { "\($0) Hours" }
                .accessibilityIdentifier("settings.notifications.every")
            timePicker("From", minutes: $notifier.settings.from)
            timePicker("Until", minutes: $notifier.settings.until)
        }
    }

    /// Like a `MenuValueRow`, but several days can be checked, so the menu
    /// stays open. The whole row opens it.
    private var daysRow: some View {
        let row = HStack(spacing: Space.xs) {
            Text("Days")
                .foregroundStyle(Color.primary)
            Spacer(minLength: Space.s)
            Text(notifier.settings.daysTitle)
                .lineLimit(1) // full-text: menu lists it
            Image(panelName: "chevron.up.chevron.down")
                .font(AppFont.ui(.footnote, weight: .semibold))
                .padding(.trailing, -MenuValueRowMetrics.chevronBearing)
        }
        .foregroundStyle(.tint)
        return row.hidden().overlay {
            Menu {
                Button("Every Day") { notifier.settings.days = ChapterNotificationSettings.everyDay }
                Button("Weekdays") { notifier.settings.days = ChapterNotificationSettings.weekdays }
                Button("Weekends") { notifier.settings.days = ChapterNotificationSettings.weekends }
                Divider()
                ForEach(ChapterNotificationSettings.mondayFirst, id: \.self) { day in
                    Toggle(ChapterNotificationSettings.dayName(day),
                           isOn: Binding(get: { notifier.settings.days.contains(day) },
                                         set: { _ in notifier.settings.toggle(day: day) }))
                }
                // The form's switch style breaks up into three menu items.
                .toggleStyle(.automatic)
            } label: {
                row.frame(maxWidth: .infinity, minHeight: Size.minTarget)
                    .contentShape(Rectangle())
                    .transaction { $0.animation = nil }
            }
            .menuActionDismissBehavior(.disabled)
            .accessibilityLabel("Days")
            .accessibilityValue(notifier.settings.daysTitle)
            .accessibilityIdentifier("settings.notifications.days")
        }
    }

    private func timeRow(_ index: Int) -> some View {
        // Read through the bounds: a removed row draws once more as it leaves.
        let minutes = Binding(get: { notifier.settings.times.indices.contains(index) ? notifier.settings.times[index] : 0 },
                              set: { notifier.settings.times[index] = $0 })
        return HStack(spacing: Space.m) {
            timePicker(index == 0 ? "Time" : "Time \(index + 1)", minutes: minutes)
            if index > 0 {
                Button {
                    notifier.settings.times.remove(at: index)
                } label: {
                    Image(panelName: "trash").formRowTouchTarget()
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove Time \(index + 1)")
            }
        }
    }

    private func timePicker(_ title: String, minutes: Binding<Int>) -> some View {
        let start = Calendar.current.startOfDay(for: Date())
        let date = Binding(
            get: {
                Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60,
                                      second: 0, of: start) ?? start
            },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
        let picker = DatePicker(title, selection: date, displayedComponents: .hourAndMinute)
        // The name sets the row's height: the picker's capsule made its rows
        // 66 pt beside 52 pt ones. At the largest text sizes the picker may
        // go under the name, so there it takes the height it needs.
        return Group {
            if typeSize.isAccessibilitySize {
                picker
            } else {
                Text(title).frame(maxWidth: .infinity, alignment: .leading).hidden().overlay { picker }
            }
        }
    }

    private var footer: String {
        let settings = notifier.settings
        guard settings.isOn else { return "Off. Nothing is sent." }
        if notifier.isBlocked { return "iOS Settings doesn't allow notifications from this app." }
        guard let next = settings.nextSend(after: Date()) else {
            return "One notification for each series, when a check finds a new chapter. iOS decides when a closed app may check."
        }
        let calendar = Calendar.current
        let day = calendar.isDateInToday(next) ? "today" : calendar.isDateInTomorrow(next) ? "tomorrow"
            : ChapterNotificationSettings.dayName(calendar.component(.weekday, from: next))
        return "Next: \(day) at \(next.formatted(date: .omitted, time: .shortened)), if anything is new. "
            + "iOS decides when a closed app may check, so a late chapter can wait for the one after."
    }
}

/// The Settings root's row, with how it sends as its value.
struct NotificationSettingsRow: View {
    @State private var notifier = ChapterNotifier.shared

    var body: some View {
        NavigationLink {
            NotificationSettingsPage()
        } label: {
            SettingsValueLabel("Notifications", panelImage: "bell",
                               value: notifier.settings.isOn ? notifier.settings.mode.title : "Off")
        }
        .accessibilityIdentifier("settings.notifications")
    }
}
