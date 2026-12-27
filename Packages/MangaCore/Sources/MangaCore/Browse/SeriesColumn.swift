import Foundation

/// A column of a page of series shown as a table on the Mac (docs/MAC.md,
/// "Tables"), in the order they stand. Without room the last goes first.
public enum SeriesColumn: CaseIterable, Hashable, Sendable {
    /// The place in a list's own order.
    case number
    case title, author, unread, lastRead, added, type, server

    public var title: String {
        switch self {
        case .number: "#"
        case .title: "Title"
        case .author: "Author"
        case .unread: "Unread"
        case .lastRead: "Last Read"
        case .added: "Added"
        case .type: "Type"
        case .server: "Server"
        }
    }

    /// The gap to the next column is part of it.
    var minimum: CGFloat {
        switch self {
        case .number: 36
        case .title: 200
        case .author: 120
        case .unread: 72
        case .lastRead, .added: 112
        case .type: 88
        case .server: 120
        }
    }

    /// The columns that fit and how wide each is, for the header and the rows
    /// alike. `held`: those with something in them. The number and the title
    /// always stay; the title and the author share what's left.
    public static func layout(_ held: Set<SeriesColumn>, in width: CGFloat) -> [(column: SeriesColumn, width: CGFloat)] {
        var shown = allCases.filter { $0 == .title || held.contains($0) }
        while let last = shown.last, last != .title, shown.reduce(0, { $0 + $1.minimum }) > width { shown.removeLast() }
        let spare = max(0, width - shown.reduce(0) { $0 + $1.minimum })
        let toAuthor = shown.contains(.author) ? spare * 0.3 : 0
        return shown.map { ($0, $0.minimum + ($0 == .title ? spare - toAuthor : $0 == .author ? toAuthor : 0)) }
    }
}
