import Foundation

/// Siri and Shortcuts commands for the open reader (docs/SHORTCUTS.md), and
/// what Siri says back.
public enum ReaderCommand: String, CaseIterable, Sendable {
    case nextChapter, previousChapter, bookmarkPage, nightModeOn, nightModeOff, startAnnotating, stopAnnotating

    public static let noReader = "Open a chapter first, then ask again."
    public static let lastChapter = "This is the last chapter."
    public static let firstChapter = "This is the first chapter."
    public static let noPage = "There's no page to bookmark here."
    public static let alreadyBookmarked = "This page is already bookmarked."
    public static let nightOn = "Night mode is on."
    public static let nightOff = "Night mode is off."
    public static let noAnnotations = "This chapter can't be annotated."
    public static let annotationsNotHere = "Annotating is on iPhone and iPad."
    public static let annotating = "Annotating. Draw on the page."
    public static let doneAnnotating = "Stopped annotating."

    public static func opened(_ chapterTitle: String) -> String {
        chapterTitle.isEmpty ? "Opening the chapter." : "Opening \(chapterTitle)."
    }

    public static func bookmarked(page: Int) -> String {
        "Bookmarked page \(page)."
    }
}
