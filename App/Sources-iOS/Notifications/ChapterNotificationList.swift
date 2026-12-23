import Foundation

/// What a new-chapters notification lists when it is held: made by the app
/// (`ChapterNotifier`), drawn by the notification extension
/// (App/Notification-iOS). This file is in both targets; the list travels in
/// the notification, because the two share no storage.
struct ChapterNotificationList: Codable {
    struct Row: Codable {
        var server: UUID
        var series: String
        var title: String
        /// "2 new · Ch. 74–75"
        var line: String
        /// Ids of the new chapters.
        var chapters: [String]
    }

    static let category = "newChapters"
    static let maxRows = 20

    var profile: UUID
    var title: String
    var detail: String
    var rows: [Row]
    /// Series past `maxRows`.
    var more: Int
}
