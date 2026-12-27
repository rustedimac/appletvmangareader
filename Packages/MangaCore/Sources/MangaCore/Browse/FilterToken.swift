/// One choice of a library's filter, as the Mac shows it under the page's title
/// with a cross (docs/MAC.md, "Filter").
public enum FilterToken: Hashable, Sendable {
    case read(ReadProgressFilter)
    case status(PublicationStatus)
    case genre(String)

    public var title: String {
        switch self {
        case .read(let read): read.title
        case .status(let status): status.title
        case .genre(let name): name
        }
    }
}

public extension LibraryFilter {
    /// What is on, in the Filter menu's order.
    var tokens: [FilterToken] {
        (readProgress == .any ? [] : [.read(readProgress)])
            + PublicationStatus.allCases.filter(statuses.contains).map(FilterToken.status)
            + Self.genreList(genres).map(FilterToken.genre)
    }

    /// Turned off with its cross, or on and off in the menu.
    mutating func toggle(_ token: FilterToken) {
        switch token {
        case .read(let read): readProgress = readProgress == read ? .any : read
        case .status(let status): statuses.formSymmetricDifference([status])
        case .genre(let name): toggle(genre: name)
        }
    }

    func includes(genre: String) -> Bool { genres.contains { Self.fold($0) == Self.fold(genre) } }

    mutating func toggle(genre: String) {
        if includes(genre: genre) {
            genres = genres.filter { Self.fold($0) != Self.fold(genre) }
        } else {
            genres.insert(genre)
        }
    }
}
