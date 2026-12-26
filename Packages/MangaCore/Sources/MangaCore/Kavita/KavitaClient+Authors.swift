import Foundation

/// `PersonDto` in a people list. Kavita 0.7 sent each person's `role`;
/// 0.8 dropped it (`api/Metadata/people-by-role` lists one role instead).
struct KavitaPersonRefDTO: Decodable {
    var id: Int
    var name: String
    var role: Int?
}

extension KavitaClient {
    /// Kavita's `PersonRole.Writer`.
    static let writerRole = 3
    /// Writer queries in flight at once.
    static let authorLookupConcurrency = 6
    /// Series per writer query; a writer with more gets more pages.
    static let authorLookupPageSize = 500

    /// Kavita series listings name no writers and FilterV2 can't sort by
    /// them. The library's writers come from one call (two on 0.8), then
    /// one FilterV2 query per writer lists that writer's series in this
    /// library. A library without writer metadata costs just those first
    /// calls, and a writer of many series costs one query, not one per
    /// series. Series with no writer get an empty list.
    public func withAuthors(_ series: [SeriesSummary], in category: MangaCategory) async throws -> [SeriesSummary] {
        guard series.contains(where: { $0.authors == nil }) else { return series }
        let writers = try await libraryWriters(category)
        // Series id -> indexes into `writers`, so several writers of one
        // series keep Kavita's order whichever query answers first.
        var credits: [String: [Int]] = [:]
        try await withThrowingTaskGroup(of: (Int, [Int]).self) { group in
            var next = 0
            func addNext() {
                guard next < writers.count else { return }
                let index = next
                next += 1
                group.addTask { (index, try await self.seriesIDs(byWriter: writers[index].id, in: category)) }
            }
            for _ in 0..<Self.authorLookupConcurrency { addNext() }
            while let (index, ids) = try await group.next() {
                for id in ids { credits[String(id), default: []].append(index) }
                addNext()
            }
        }
        return series.map { s in
            guard s.authors == nil else { return s }
            var s = s
            s.authors = (credits[s.ref.seriesID] ?? []).sorted().map { writers[$0].name }
            return s
        }
    }

    /// The people credited as writers in `category`, in Kavita's order.
    func libraryWriters(_ category: MangaCategory) async throws -> [KavitaPersonRefDTO] {
        let people: [KavitaPersonRefDTO] = try await withAuth {
            try await $0.get("api/Metadata/people", query: ["libraryIds": category.id])
        }
        if people.contains(where: { $0.role != nil }) {
            return people.filter { $0.role == Self.writerRole }
        }
        // 0.8+: intersect with every writer on the server. If that call
        // fails, ask about everyone; a non-writer's query finds nothing.
        guard let writers: [KavitaPersonRefDTO] = try? await withAuth({
            try await $0.get("api/Metadata/people-by-role", query: ["role": String(Self.writerRole)])
        }) else { return people }
        let ids = Set(writers.map(\.id))
        return people.filter { ids.contains($0.id) }
    }

    /// Ids of the series in `category` with `writerID` as a writer.
    func seriesIDs(byWriter writerID: Int, in category: MangaCategory) async throws -> [Int] {
        var filter = KavitaFilterV2()
        filter.statements = [
            .init(comparison: KavitaFilterV2.Comparison.equal, field: KavitaFilterV2.Field.libraries, value: category.id),
            .init(comparison: KavitaFilterV2.Comparison.contains, field: KavitaFilterV2.Field.writers, value: String(writerID)),
        ]
        filter.sortOptions = .init(sortField: KavitaFilterV2.Sort.sortName, isAscending: true)
        var ids: [Int] = []
        var page = 1
        while true {
            try Task.checkCancellation()
            let items: [KavitaSeriesDTO] = try await withAuth {
                try await $0.post("api/Series/v2",
                                  query: ["libraryId": category.id, "pageNumber": String(page),
                                          "pageSize": String(Self.authorLookupPageSize)],
                                  body: filter)
            }
            ids += items.map(\.id)
            guard items.count >= Self.authorLookupPageSize, page < 20 else { return ids }
            page += 1
        }
    }
}

extension KavitaClient {
    /// Kavita's `PersonRole.Penciller` and `PersonRole.Artist`.
    static let artistRoles = [4, 2]

    /// Kavita's `PersonRole.Publisher`.
    static let publisherRole = 10

    /// Publishers in the libraries the profile uses.
    public func publishers() async throws -> [String] {
        try await publisherRefs(libraryIDs: scopedLibraryIDs).map(\.name)
    }

    /// Languages in the libraries the profile uses.
    public func languages() async throws -> [String] {
        let libraries = scopedLibraryIDs
        if libraries?.isEmpty == true { return [] }
        let scope = libraries?.map(String.init).joined(separator: ",")
        let found: [KavitaLanguageDTO] = try await withAuth {
            try await $0.get("api/Metadata/languages", query: ["libraryIds": scope])
        }
        return found.map(\.isoCode)
    }

    func publisherRefs(libraryIDs: [Int]?) async throws -> [KavitaPersonRefDTO] {
        if libraryIDs?.isEmpty == true { return [] }
        let scope = libraryIDs?.map(String.init).joined(separator: ",")
        return try await withAuth {
            try await $0.get("api/Metadata/people-by-role", query: ["role": String(Self.publisherRole), "libraryIds": scope])
        }
    }

    /// Writers and artists (pencillers) on the server: one people-by-role
    /// call per role on 0.8+, else 0.7's people list, which names roles.
    public func people() async throws -> [Person] {
        let libraries = scopedLibraryIDs
        if libraries?.isEmpty == true { return [] }
        let scope = libraries?.map(String.init).joined(separator: ",")
        var lists: [[Person]] = []
        for (role, kind) in [(Self.writerRole, Person.Role.writer)] + Self.artistRoles.map({ ($0, .artist) }) {
            guard let found: [KavitaPersonRefDTO] = try? await withAuth({
                try await $0.get("api/Metadata/people-by-role", query: ["role": String(role), "libraryIds": scope])
            }) else { break }
            lists.append(found.map { Person(name: $0.name, roles: [kind]) })
        }
        if lists.isEmpty {
            let all: [KavitaPersonRefDTO] = try await withAuth { try await $0.get("api/Metadata/people", query: ["libraryIds": scope]) }
            lists = [all.compactMap { p in
                if p.role == Self.writerRole { return Person(name: p.name, roles: [.writer]) }
                if let role = p.role, Self.artistRoles.contains(role) { return Person(name: p.name, roles: [.artist]) }
                return nil
            }]
        }
        return Person.merged(lists)
    }
}
