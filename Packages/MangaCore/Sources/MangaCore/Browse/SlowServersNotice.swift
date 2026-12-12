import Foundation

/// The note that comes in with the app when the launch splash stopped
/// waiting for a server (John 2026-12-07: the splash still plays and the
/// app comes in after `HomeLoader.serverTimeout`, and a notice names the
/// servers that didn't answer).
public enum SlowServersNotice {
    /// The servers whose Home load found no answer: a connection problem
    /// that wasn't just the request being cut off. A sign-in problem or
    /// Content Filters is an answer, so it isn't named.
    public static func servers(in sections: [HomeServerSection]) -> [ServerConfig] {
        sections.compactMap { section in
            guard let issue = section.issue, issue.kind == .connection, !issue.interrupted else { return nil }
            return section.server
        }
    }

    /// "Kavita didn't answer", "Kavita and Suwayomi didn't answer",
    /// "Kavita, Suwayomi and Komga didn't answer". Nil for none.
    public static func title(for names: [String]) -> String? {
        guard let last = names.last else { return nil }
        let list = names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " and " + last
        return "\(list) didn't answer"
    }

    /// The line under the title.
    public static let detail = "Library shows what's wrong."
}
