// Not on the Mac: Mac Catalyst has Live Activities only from macOS 27.3.
#if !targetEnvironment(macCatalyst)
import ActivityKit
import AppIntents

/// Read Aloud's Live Activity (Lock Screen, Dynamic Island): built by the
/// app (`BookReadAloud`), drawn by the widget extension (App/Widgets-iOS).
/// This file is in both targets (docs/READ_ALOUD.md, "Live Activity").
struct ReadAloudActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Nil for a Blurred book (`ReadAloudCard`). Here, not beside
        /// `chapterID`, because it can change while the card is up.
        var series: String?
        /// The chapter, or the book's own chapter in an EPUB.
        var title: String
        /// How far through the chapter, 0...1, in steps of 1%.
        var progress: Double
        var isPlaying: Bool
        /// The series cover, a small JPEG (60 px wide, at most 1.5 KB), once it's loaded.
        var cover: Data?
    }

    /// A new book or chapter starts a new activity.
    var chapterID: String
}

// The Live Activity's buttons. They run in the app (LiveActivityIntent);
// the widget extension only needs their types.

struct ReadAloudPlayPauseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Play or Pause Read Aloud"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await BookReadAloud.shared.togglePlayPause()
        #endif
        return .result()
    }
}

struct ReadAloudBackIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Read Aloud Back"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await BookReadAloud.shared.back()
        #endif
        return .result()
    }
}

struct ReadAloudForwardIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Read Aloud Forward"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await BookReadAloud.shared.nextSentence()
        #endif
        return .result()
    }
}
#endif
