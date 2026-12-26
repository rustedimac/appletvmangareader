import Foundation

/// Save as Smart List on search results: the typed filters as rules.
public extension SearchQuery {
    /// The rules that find what the query finds in the whole library, and
    /// whether some of it was left out: a rule can't look for words in a
    /// title, or for what only Search knows (`has:notes`, `list:`). Nil
    /// when nothing in it can be a rule.
    ///
    /// Search takes part of an author's or a server's name, a rule whole
    /// ones, so they are looked up in `people` and `servers`. An author not
    /// found there can't be a rule; without `people` the name stays as typed.
    func smartListRules(people: [String]? = nil, servers: [String] = []) -> (rules: SmartListRules, isPartial: Bool)? {
        guard let root else { return nil }
        let names = RuleNames(people: people, servers: servers)
        var parts = [root], match = SmartListRules.Match.all
        if names.rules(root) == nil {
            if case .or(let nodes) = root { (parts, match) = (nodes, .any) }
            if case .and(let nodes) = root { parts = nodes }
        }
        // is:favorite is the list's own switch, where it holds for all of it.
        let onlyFavorites = match == .all && parts.contains(.state(.favorite))
        if onlyFavorites { parts.removeAll { $0 == .state(.favorite) } }
        // Any Rule can't hold a part that takes two rules (`progress:50`).
        let found = parts.map { names.rules($0).flatMap { match == .any && $0.count > 1 ? nil : $0 } }
        let rules = found.compactMap { $0 }.flatMap { $0 }
        guard !rules.isEmpty else { return nil }
        return (SmartListRules(match: match, rules: rules, limit: 100, onlyFavorites: onlyFavorites), found.contains { $0 == nil })
    }

    private struct RuleNames {
        let people: [String]?
        let servers: [String]
        /// More authors than this is no longer a name someone typed.
        static let limit = 50

        /// The rules, all of which must hold, that say what `node` says.
        func rules(_ node: Node) -> [SmartListRule]? {
            switch node {
            case .filter(let field, let value, let quoted):
                switch field {
                case .genre: return [SmartListRule(field: .genre, values: [value])]
                case .tag: return [SmartListRule(field: .tag, values: [value])]
                case .author, .writer:
                    guard let people else { return [SmartListRule(field: .author, values: [value])] }
                    let names = people.filter { SearchQuery.personMatches($0, value, whole: quoted) }
                    guard !names.isEmpty, names.count <= Self.limit else { return nil }
                    return [SmartListRule(field: .author, values: names)]
                case .server:
                    let names = servers.filter { SearchMatch.fold($0).contains(SearchMatch.fold(value)) }
                    return [SmartListRule(field: .server, values: names.isEmpty ? [value] : names)]
                case .title, .series, .artist, .list, .collection: return nil
                }
            case .format(let format):
                return [SmartListRule(field: .format, values: [format.browseTitle])]
            case .state(let state):
                switch state {
                case .unread: return number(.progress, .atMost, 0)
                case .reading: return [SmartListRule(field: .progress, comparison: .atLeast, number: 1),
                                       SmartListRule(field: .progress, comparison: .atMost, number: 99)]
                case .finished: return number(.progress, .atLeast, 100)
                case .ongoing: return [SmartListRule(field: .status, values: ["Ongoing"])]
                case .completed: return [SmartListRule(field: .status, values: ["Completed"])]
                case .hiatus: return [SmartListRule(field: .status, values: ["Hiatus"])]
                case .cancelled: return [SmartListRule(field: .status, values: ["Cancelled"])]
                case .favorite, .downloaded, .bookmarks, .notes, .highlights: return nil
                }
            case .since(let field, let days):
                let date: SmartListField = switch field {
                case .added: .dateAdded
                case .updated: .lastUpdated
                case .lastread: .lastRead
                }
                return [SmartListRule(field: date, comparison: .inLast, number: Double(days))]
            case .number(let field, let comparison, let n):
                guard field == .progress || field == .chapters else { return nil }
                return number(field == .progress ? .progress : .chapters, comparison, n)
            case .not(let child):
                // Only one rule can be turned round: not both of two is
                // either of their opposites.
                guard let rules = rules(child), rules.count == 1, let rule = rules.first else { return nil }
                return opposite(rule)
            case .and(let nodes):
                let parts = nodes.compactMap(rules)
                return parts.count == nodes.count ? parts.flatMap { $0 } : nil
            case .or(let nodes):
                // Names of one field are one rule: any of them counts.
                let parts = nodes.compactMap(rules)
                guard parts.count == nodes.count, var rule = parts.first?.first,
                      parts.allSatisfy({ $0.count == 1 && $0[0].field == rule.field && $0[0].comparison == .isAny })
                else { return nil }
                rule.values = parts.flatMap { $0[0].values }
                return [rule]
            // A rule's Not in the Last also finds series without a date.
            case .term, .missing, .older, .dated: return nil
            }
        }

        private func number(_ field: SmartListField, _ comparison: Comparison, _ n: Int) -> [SmartListRule]? {
            func rule(_ c: SmartListComparison, _ n: Int) -> SmartListRule { SmartListRule(field: field, comparison: c, number: Double(n)) }
            switch comparison {
            case .atLeast: return [rule(.atLeast, n)]
            case .more: return [rule(.atLeast, n + 1)]
            case .atMost: return [rule(.atMost, n)]
            case .less: return n > 0 ? [rule(.atMost, n - 1)] : nil
            case .equal: return [rule(.atLeast, n), rule(.atMost, n)]
            }
        }

        private func opposite(_ rule: SmartListRule) -> [SmartListRule]? {
            var rule = rule
            switch rule.comparison {
            case .isAny: rule.comparison = .isNone
            case .isNone: rule.comparison = .isAny
            case .inLast: rule.comparison = .notInLast
            case .notInLast: rule.comparison = .inLast
            case .atLeast: return number(rule.field, .less, Int(rule.number ?? 0))
            case .atMost: return number(rule.field, .more, Int(rule.number ?? 0))
            default: return nil
            }
            return [rule]
        }
    }
}
