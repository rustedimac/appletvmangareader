import Foundation
import Observation
import MangaCore

/// The Korean dictionary on this device (docs/LOOKUP.md, "Korean pages"):
/// the base file (every word, with its Korean definitions) and one
/// meanings file per language, each a download from the release index
/// (`LookupModel.fetchManifest(for:)`). Nothing Korean is in the app.
@MainActor
@Observable
final class KoreanLookupModel {
    static let shared = KoreanLookupModel()

    /// The base file's state.
    private(set) var state: LookupDictionaryState = .notInstalled
    @ObservationIgnored private(set) var finder: KoreanWordFinder?
    /// Meanings by KRDict code ("eng").
    private(set) var glossStates: [String: LookupDictionaryState] = [:]
    @ObservationIgnored private var glosses: [String: KoreanGlossDictionary] = [:]
    /// Running downloads, by file name ("korean.sqlite").
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    /// Files this launch already tried to fetch without a tap.
    @ObservationIgnored private var triedOnce: Set<String> = []
    @ObservationIgnored private let lookup: LookupModel

    init(lookup: LookupModel = .shared) {
        self.lookup = lookup
        #if DEBUG
        if openFixture() { return }
        #endif
        let base = files(.korean)
        if let manifest = base.installed, let dictionary = try? KoreanDictionary(path: base.database.path) {
            finder = KoreanWordFinder(dictionary: dictionary)
            state = .installed(manifest)
        }
        for code in KoreanDictionaryRelease.languages {
            let files = files(.koreanGlosses(code))
            guard let manifest = files.installed, let dictionary = try? KoreanGlossDictionary(path: files.database.path) else { continue }
            glosses[code] = dictionary
            glossStates[code] = .installed(manifest)
        }
    }

    #if DEBUG
    /// `-koreanDictionary <learner-ko.sqlite>` and `-koreanGlosses <learner-ko-eng.sqlite>`
    /// (simulator runs, UI tests): those files, without the network.
    private func openFixture() -> Bool {
        let defaults = UserDefaults.standard
        guard let path = defaults.string(forKey: "koreanDictionary"), let dictionary = try? KoreanDictionary(path: path) else { return false }
        finder = KoreanWordFinder(dictionary: dictionary)
        state = .installed(Self.localManifest(path, schema: KoreanDictionarySchema.version))
        if let path = defaults.string(forKey: "koreanGlosses"), let meanings = try? KoreanGlossDictionary(path: path) {
            glosses[meanings.language] = meanings
            glossStates[meanings.language] = .installed(Self.localManifest(path, schema: KoreanGlossSchema.version))
        }
        return true
    }

    private static func localManifest(_ path: String, schema: String) -> LookupDictionaryManifest {
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        return LookupDictionaryManifest(schema: schema, version: "local file", file: "local", compressedBytes: size,
                                        bytes: size, sha256: "", entries: nil)
    }
    #endif

    private func files(_ kind: LookupDictionaryFiles.Kind) -> LookupDictionaryFiles {
        LookupDictionaryFiles(directory: lookup.directory, kind: kind)
    }

    /// Read from `state`, which is observed and set after `finder`, so a view
    /// waiting on it hears the download finish.
    var isReady: Bool { state.isInstalled }

    /// A language's meanings, when downloaded.
    func glosses(for code: String) -> KoreanGlossDictionary? { glosses[code] }

    func glossState(_ code: String) -> LookupDictionaryState { glossStates[code] ?? .notInstalled }

    /// What a file weighs to download, once the release index is known.
    func downloadSize(_ kind: LookupDictionaryFiles.Kind) -> Int? {
        (try? lookup.index?.manifest(for: files(kind)))?.compressedBytes
    }

    // MARK: Downloads

    func download() {
        guard !state.isBusy else { return }
        install(.korean) { [weak self] path in
            self?.finder = KoreanWordFinder(dictionary: try KoreanDictionary(path: path))
        }
    }

    func downloadGlosses(_ code: String) {
        guard !glossState(code).isBusy else { return }
        install(.koreanGlosses(code)) { [weak self] path in
            self?.glosses[code] = try KoreanGlossDictionary(path: path)
        }
    }

    /// The base file and the language's meanings a Korean page needs, without
    /// a tap, at most once a launch each: a failed try leaves their buttons.
    func downloadOnce(meanings code: String?) {
        if finder == nil, !state.isBusy, triedOnce.insert("korean").inserted { download() }
        if let code, glosses[code] == nil, !glossState(code).isBusy, triedOnce.insert("korean-\(code)").inserted {
            downloadGlosses(code)
        }
    }

    func cancel(_ kind: LookupDictionaryFiles.Kind) {
        let stem = files(kind).database.lastPathComponent
        tasks[stem]?.cancel()
        tasks[stem] = nil
    }

    /// Deletes the base file and every language's meanings: they only work with it.
    func delete() {
        cancel(.korean)
        finder = nil
        files(.korean).remove()
        state = .notInstalled
        for code in KoreanDictionaryRelease.languages { deleteGlosses(code) }
    }

    func deleteGlosses(_ code: String) {
        cancel(.koreanGlosses(code))
        glosses[code] = nil
        files(.koreanGlosses(code)).remove()
        glossStates[code] = .notInstalled
    }

    private func current(_ kind: LookupDictionaryFiles.Kind) -> LookupDictionaryState {
        if case .koreanGlosses(let code) = kind { return glossState(code) }
        return state
    }

    private func set(_ kind: LookupDictionaryFiles.Kind, _ value: LookupDictionaryState) {
        if case .koreanGlosses(let code) = kind { glossStates[code] = value } else { state = value }
    }

    /// Fetches, checks and installs one file; `open` opens the installed
    /// file (and throws when it won't).
    private func install(_ kind: LookupDictionaryFiles.Kind, open: @escaping (String) throws -> Void) {
        let files = files(kind)
        set(kind, .downloading(0))
        tasks[files.database.lastPathComponent] = Task { [weak self] in
            guard let self else { return }
            do {
                let manifest = try await self.lookup.fetchManifest(for: files)
                guard let url = LookupDictionaryRelease.fileURL(for: manifest) else { throw LookupDictionaryInstallError.badManifest }
                let file = try await self.lookup.downloadFile(url) { fraction in
                    Task { @MainActor in
                        if case .downloading = self.current(kind) { self.set(kind, .downloading(fraction)) }
                    }
                }
                defer { try? FileManager.default.removeItem(at: file) }
                try Task.checkCancellation()
                self.set(kind, .installing)
                try await Task.detached(priority: .userInitiated) { try files.install(compressed: file, manifest: manifest) }.value
                // Deleted while the install ran: take back what it put in place.
                if Task.isCancelled { files.remove(); throw CancellationError() }
                try open(files.database.path)
                self.set(kind, .installed(manifest))
            } catch is CancellationError {
                self.set(kind, .notInstalled)
            } catch let error as LookupDictionaryInstallError {
                self.set(kind, .failed(error))
            } catch {
                self.set(kind, (error as? URLError)?.code == .cancelled ? .notInstalled : .failed(.badDownload))
            }
            self.tasks[files.database.lastPathComponent] = nil
        }
    }
}
