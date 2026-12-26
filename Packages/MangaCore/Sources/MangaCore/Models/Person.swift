import Foundation

/// A writer or artist named on a server, for Search's Authors and Artists
/// list. The same name on two servers is one person.
public struct Person: Hashable, Identifiable, Sendable {
    public enum Role: String, Hashable, Sendable, CaseIterable {
        case writer, artist
    }

    public var name: String
    public var roles: Set<Role>

    public init(name: String, roles: Set<Role>) {
        self.name = name
        self.roles = roles
    }

    public var id: String { LibraryFilter.fold(name) }

    /// Lists from several servers as one: each name once (first spelling
    /// wins, roles combined), sorted by name.
    public static func merged<S: Sequence>(_ lists: S) -> [Person] where S.Element == [Person] {
        var byID: [String: Person] = [:]
        for person in lists.joined() {
            let name = person.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            byID[LibraryFilter.fold(name), default: Person(name: name, roles: [])].roles.formUnion(person.roles)
        }
        return byID.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The names in a credit line such as "Ana Lee, Bo Kim & Cy Moss".
    public static func names(inCredit credit: String?) -> [String] {
        (credit ?? "").components(separatedBy: CharacterSet(charactersIn: ",&;/"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
