/// Settings > Search > Search Filters (iPhone and iPad): every operator
/// with an example that works as typed.
public enum SearchCheatSheet {
    public struct Entry: Hashable, Sendable {
        public let example: String
        public let meaning: String
    }

    public static let groups: [(title: String, entries: [Entry])] = [
        ("Combine Words", [
            .init(example: "\"night train\"", meaning: "These whole words together, in this order"),
            .init(example: "lantern OR harbor", meaning: "Either one. OR and NOT only count in capitals"),
            .init(example: "-genre:horror", meaning: "Leaves these out. NOT genre:horror does the same"),
            .init(example: "(lantern OR harbor) is:unread", meaning: "Parentheses keep a choice together"),
        ]),
        ("Title and People", [
            .init(example: "title:lantern", meaning: "In the title. series: does the same"),
            .init(example: "author:sato", meaning: "Writer or artist, names in either order"),
            .init(example: "writer:sato", meaning: "Writer only"),
            .init(example: "artist:sato", meaning: "Artist only"),
        ]),
        ("Kind of Series", [
            .init(example: "genre:mystery", meaning: "In this genre"),
            .init(example: "tag:cooking", meaning: "With this tag"),
            .init(example: "format:epub", meaning: "epub, pdf, cbz or txt"),
            .init(example: "is:ongoing", meaning: "ongoing, completed, hiatus or cancelled"),
            .init(example: "no:genre", meaning: "The server names no genre. no:tag works too"),
        ]),
        ("Your Reading", [
            .init(example: "is:unread", meaning: "unread, reading, finished, favorite or downloaded"),
            .init(example: "progress:>50", meaning: "Percent read. Use >, <, >=, <= or just a number"),
            .init(example: "has:notes", meaning: "bookmarks, notes or highlights. no:notes finds the rest"),
            .init(example: "list:weekend", meaning: "In your list. no:list finds series on none"),
        ]),
        ("Dates", [
            .init(example: "updated:7d", meaning: "Last Updated in the past 7 days"),
            .init(example: "added:2w", meaning: "Date Added in the past 2 weeks"),
            .init(example: "lastread:6m", meaning: "Last Read in the past 6 months. 1y is a year"),
            .init(example: "lastread:>1y", meaning: "Last Read more than a year ago"),
            .init(example: "added:>=2026-03-01", meaning: "Date Added on March 1, 2026 or later. Use <, <=, > or no sign too"),
            .init(example: "before:2026-03-01", meaning: "Last Updated before this day. after: starts on the day"),
            .init(example: "older_than:1y", meaning: "Last Updated more than a year ago. newer_than: is the opposite"),
        ]),
        ("Length", [
            .init(example: "chapters:<50", meaning: "Fewer than 50 chapters"),
            .init(example: "volumes:>=10", meaning: "10 volumes or more"),
            .init(example: "pages:<200", meaning: "Fewer than 200 pages"),
        ]),
        ("Servers", [
            .init(example: "server:home", meaning: "Only servers with this in their name"),
            .init(example: "collection:classics", meaning: "A collection on Kavita or a category on Suwayomi, not your Collection tab"),
        ]),
    ]
}
