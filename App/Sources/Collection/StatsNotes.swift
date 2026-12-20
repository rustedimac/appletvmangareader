import Foundation

/// One line on how each Stats tile is counted, by the tile's id. iPhone
/// and iPad show it when the tile is tapped (`StatTile`); Apple TV's tiles
/// take no focus, so they have none.
enum StatsNotes {
    static func note(for tile: String) -> String? { notes[tile] }

    private static let notes: [String: String] = [
        // Now.
        "today": "Time with a page on screen today.",
        "streak": "Days in a row with any reading. It holds until a whole day passes without reading.",
        "chapters": "Chapters marked read, by reading them or by hand.",
        "series": "Series you have read from.",
        "caughtUp": "Series you have read with no unread chapters left.",
        "favorites": "Series in your Favorites.",
        "bookmarks": "Bookmarks you have saved.",
        "reading": "Series read in the last 90 days that still have chapters left.",
        "paused": "Series with chapters left that you haven't read for 90 days.",
        "finished": "Series with every chapter read. A new chapter moves one back to Reading.",
        // The open range.
        "time": "Time with a page on screen in this range.",
        "pages": "Pages turned in this range.",
        "days": "Days with any reading in this range.",
        "best": "The day with the most reading time in this range.",
        "longestStreak": "The most days in a row with reading in this range.",
        "sittings": "Stretches of reading one series. A break of 10 minutes starts a new one.",
        "average": "Reading time divided by the number of sittings.",
        "longest": "The longest single sitting in this range.",
        "pace": "Pages turned for each minute of reading.",
        // Hidden stats, over the whole log.
        "nightOwl": "All your time in sittings that began from 10 PM to 5 AM.",
        "earlyBird": "All your time in sittings that began from 5 to 7 AM.",
        "marathon": "Your longest single sitting.",
        "bingeDay": "The most chapters you finished in one day.",
        "couchTime": "All your reading on this Apple TV.",
        "webtoonDistance": "How far you've scrolled in the vertical reader, as it would measure on this screen.",
    ]
}
