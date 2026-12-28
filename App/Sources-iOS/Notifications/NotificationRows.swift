import SwiftUI
import UIKit

/// Rows the notification settings share: Settings > Notifications and the
/// daily goal's reminder.

/// Opens the app's page in iOS Settings, while it may not notify.
struct AllowNotificationsRow: View {
    let identifier: String
    /// The system's settings app.
    static let settings = Platform.isMac ? "System Settings" : "iOS Settings"
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Allow in \(Self.settings)") {
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        }
        .accessibilityIdentifier(identifier)
    }
}

/// A time of day, kept as minutes past midnight.
struct TimeOfDayRow: View {
    let title: String
    let minutes: Binding<Int>
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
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
        if typeSize.isAccessibilitySize {
            picker
        } else {
            Text(title).frame(maxWidth: .infinity, alignment: .leading).hidden().overlay { picker }
        }
    }
}
