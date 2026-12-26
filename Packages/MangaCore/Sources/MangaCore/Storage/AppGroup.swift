import Foundation

/// The App Group the app shares with its Top Shelf (Apple TV) and widget
/// (iPhone, iPad, Mac) extensions. Also compiled into the widget extension.
public enum AppGroup {
    public static let identifier = "group.com.rustedimac.MangaReader"

    /// The shared container, or nil when the app isn't signed with the App
    /// Group (CI simulator builds). Top Shelf and widget content is skipped then.
    public static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }
}
