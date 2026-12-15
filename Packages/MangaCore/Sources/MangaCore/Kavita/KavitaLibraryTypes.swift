import Foundation

/// Kavita library types by library id, kept by `KavitaClient` once it has
/// listed the libraries, so summaries made afterwards know how their
/// series read (`ServerReadingStyle.kavita`).
final class KavitaLibraryTypes: @unchecked Sendable {
    private let lock = NSLock()
    private var types: [Int: Int] = [:]
    private var loaded = false

    var isLoaded: Bool { lock.withLock { loaded } }

    func store(_ libraries: [KavitaLibraryDTO]) {
        lock.withLock {
            for library in libraries { if let type = library.type { types[library.id] = type } }
            loaded = true
        }
    }

    func type(of libraryID: Int) -> Int? { lock.withLock { types[libraryID] } }
}
