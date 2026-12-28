import Foundation

/// Search operator autocomplete (iPhone and iPad): field names while a
/// word is typed (`au` → `author:`), then values once a field is typed
/// (`genre:ro` → `genre:Romance`). Picking one rewrites the last word of
/// the query; it never runs the search.
public struct OperatorSuggestion: Hashable, Sendable {
    /// What the row shows, such as `author:` or `genre:Romance`.
    public var label: String
    /// What it means, such as "Writer or artist".
    public var detail: String
    /// The whole query once picked.
    public var completion: String
}

public enum OperatorSuggestions {
    public static let limit = 6

    /// - Parameters:
    ///   - text: the query as typed so far.
    ///   - tagNames: genre and tag names the profile may see.
    ///   - people: authors and artists found for the text so far.
    ///   - listNames: the profile's lists.
    ///   - collectionNames: the servers' collections.
    /// - Returns: the suggestions, and whether they are values of a field
    ///   being typed (then they come before the other suggestions).
    public static func build(text: String, tagNames: [String], serverNames: [String],
                             people: [String], listNames: [String] = [],
                             collectionNames: [String] = []) -> (items: [OperatorSuggestion], isValue: Bool) {
        let (head, word) = lastWord(of: text)
        guard !word.isEmpty else { return ([], false) }
        let sign = word.hasPrefix("-") ? "-" : ""
        let token = String(word.dropFirst(sign.count))

        if let colon = token.firstIndex(of: ":"), colon != token.startIndex {
            let name = String(token[..<colon]).lowercased()
            guard SearchQuery.fieldTarget(name) != nil else { return ([], false) }
            let value = String(token[token.index(after: colon)...]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            let options = values(for: name, tagNames: tagNames, serverNames: serverNames, people: people,
                                 listNames: listNames, collectionNames: collectionNames)
            let v = SearchMatch.fold(value)
            var seen = Set<String>()
            let picked = options
                .filter { v.isEmpty || SearchMatch.fold($0.value).contains(v) }
                .filter { SearchMatch.fold($0.value) != v && seen.insert(SearchMatch.fold($0.value)).inserted }
                .sorted { a, b in
                    let ap = SearchMatch.fold(a.value).hasPrefix(v), bp = SearchMatch.fold(b.value).hasPrefix(v)
                    return ap != bp ? ap : false
                }
                .prefix(limit)
                .map { option in
                    let shown = "\(name):\(quoted(option.value))"
                    return OperatorSuggestion(label: sign + shown, detail: option.detail, completion: head + sign + shown + " ")
                }
            return (Array(picked), true)
        }

        // A field name being typed: at least two letters, not inside quotes.
        let t = token.lowercased()
        guard t.count >= 2, !token.contains("\"") else { return ([], false) }
        var out: [OperatorSuggestion] = []
        for field in fields where field.name.hasPrefix(t) && field.name != t {
            out.append(OperatorSuggestion(label: sign + field.name, detail: field.detail, completion: head + sign + field.name))
        }
        for state in SearchQuery.State.allCases where state.rawValue.hasPrefix(t) {
            let shown = state.typed
            out.append(OperatorSuggestion(label: sign + shown, detail: stateDetail(state), completion: head + sign + shown + " "))
        }
        return (Array(out.prefix(limit)), false)
    }

    /// The word to match genre and tag names against when other words come
    /// before it (`lantern myst` gives "myst"), or nil when the query is one
    /// word, ends in a space, or its last word is already a field
    /// (`genre:myst` gets the field's own values).
    public static func facetWord(of text: String) -> String? {
        let (head, word) = lastWord(of: text)
        let token = word.hasPrefix("-") ? String(word.dropFirst()) : word
        guard !head.trimmingCharacters(in: .whitespaces).isEmpty, !token.isEmpty,
              !token.contains(":"), !token.contains("\"") else { return nil }
        return token
    }

    /// The query with a picked genre or tag in place of its last word:
    /// `lantern myst` and Mystery give `lantern genre:Mystery `. A leading
    /// minus stays. A genre picked mid-query adds to the query rather than
    /// opening the genre's page (John, 2026-12-15). Nil when `facetWord`
    /// is nil.
    public static func facetCompletion(text: String, name: String, kind: GenreVocabulary.Kind) -> String? {
        guard facetWord(of: text) != nil else { return nil }
        let (head, word) = lastWord(of: text)
        let sign = word.hasPrefix("-") ? "-" : ""
        let field = kind == .tag ? "tag:" : "genre:"
        return head + sign + field + quoted(name) + " "
    }

    /// The query before its last word, and the last word. A word with an
    /// open quote (`author:"le gu`) runs to the end.
    static func lastWord(of text: String) -> (String, String) {
        var start = text.startIndex
        var inQuote = false
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i]
            if c == "\"" || c == "“" || c == "”" { inQuote.toggle() }
            if c.isWhitespace, !inQuote { start = text.index(after: i) }
            i = text.index(after: i)
        }
        return (String(text[..<start]), String(text[start...]))
    }

    private static func quoted(_ value: String) -> String {
        value.contains(where: { $0.isWhitespace }) ? "\"\(value)\"" : value
    }

    static let fields: [(name: String, detail: String)] = [
        ("title:", "Title contains"), ("author:", "Writer or artist"), ("writer:", "Writer"), ("artist:", "Artist"), ("series:", "Series name"),
        ("genre:", "Genre"), ("tag:", "Tag"), ("format:", "EPUB, PDF, CBZ or text"),
        ("server:", "Only this server"), ("is:", "Favorite, unread, reading, finished…"),
        ("list:", "In your list"), ("has:", "Bookmarks, notes or highlights"),
        ("no:", "No genre, tag, list, bookmarks…"),
        ("added:", "Added to the server within, like 30d"), ("updated:", "New chapter within, like 7d"),
        ("lastread:", "You read it within, like 7d"),
        ("before:", "Updated before a day, like 2026-03-01"), ("after:", "Updated since a day, like 2026-03-01"),
        ("older_than:", "Updated longer ago than, like 1y"), ("newer_than:", "Updated within, like 7d"),
        ("progress:", "Percent read, like >50"),
        ("chapters:", "How many, like <50"), ("volumes:", "How many, like >10"), ("pages:", "How many, like <200"),
        ("collection:", "In a server's collection"),
    ]

    static func stateDetail(_ state: SearchQuery.State) -> String {
        switch state {
        case .favorite: return "Your favorites"
        case .downloaded: return DeviceName.words("Downloaded to this device")
        case .unread: return "Not started"
        case .reading: return "Started, not finished"
        case .finished: return "Every chapter read"
        case .ongoing: return "Still being published"
        case .completed: return "No longer being published"
        case .hiatus: return "On a publishing break"
        case .cancelled: return "Stopped before the end"
        case .bookmarks: return "You bookmarked a page"
        case .notes: return "You wrote a note"
        case .highlights: return "You highlighted a passage"
        }
    }

    private static func values(for name: String, tagNames: [String], serverNames: [String],
                               people: [String], listNames: [String],
                               collectionNames: [String]) -> [(value: String, detail: String)] {
        switch name {
        case "is", "has":
            return SearchQuery.State.allCases.filter { $0.isHas == (name == "has") }.map { ($0.rawValue, stateDetail($0)) }
        case "no":
            return [("genre", "The server names no genre"), ("tag", "The server names no tag"), ("list", "On none of your lists"),
                    ("bookmarks", "You bookmarked no page"), ("notes", "You wrote no note"),
                    ("highlights", "You highlighted nothing")]
        case "progress": return [("<50", "Under half read"), (">50", "Over half read"), (">90", "Almost finished")]
        case "chapters": return [("<10", "Fewer than 10"), ("<50", "Fewer than 50"), (">100", "More than 100")]
        case "volumes": return [("<5", "Fewer than 5"), (">10", "More than 10")]
        case "pages": return [("<200", "Fewer than 200"), (">1000", "More than 1,000")]
        case "collection": return collectionNames.map { ($0, "Collection") }
        case "older_than": return [("30d", "Over a month ago"), ("6m", "Over 6 months ago"), ("1y", "Over a year ago")]
        case "added", "updated", "lastread", "newer_than": return [("7d", "Past week"), ("30d", "Past month"), ("1y", "Past year")]
        case "list", "shelf": return listNames.map { ($0, "Your list") }
        case "format", "ext", "type":
            return [("epub", "EPUB books"), ("pdf", "PDFs"), ("cbz", "Comic archives and folders"), ("txt", "Text files")]
        case "genre", "tag", "label":
            return tagNames.map { ($0, GenreVocabulary.kind(of: $0) == .tag ? "Tag" : "Genre") }
        case "server": return serverNames.map { ($0, "Server") }
        case "author", "by": return people.map { ($0, "Writer or artist") }
        case "writer", "story": return people.map { ($0, "Writer") }
        case "artist", "art": return people.map { ($0, "Artist") }
        default: return []
        }
    }
}
