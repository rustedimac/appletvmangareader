import Foundation
import Observation
import MangaCore

/// App-wide state for Japanese Look Up (docs/LOOKUP.md): the dictionary on
/// this device (download, delete, monthly check) and the page text scanner.
@MainActor
@Observable
final class LookupModel {
    static let shared = LookupModel()

    private(set) var state: LookupDictionaryState = .notInstalled
    /// Every published pack (`LookupPackIndex`): the last index fetched,
    /// kept on the device so the lists show offline too.
    private(set) var index: LookupPackIndex?
    @ObservationIgnored private var indexFetched = false
    /// What the next download will fetch, once known (for the size in the button's row).
    var available: LookupDictionaryManifest? { overridePath == nil ? try? index?.manifest(for: files) : nil }
    /// A newer dictionary than the installed one has been published.
    var update: LookupDictionaryManifest? {
        guard case .installed(let installed) = state, let available, available.isNewer(than: installed) else { return nil }
        return available
    }
    @ObservationIgnored private(set) var finder: WordFinder?
    @ObservationIgnored private var downloadTask: Task<Void, Never>?
    @ObservationIgnored private let files: LookupDictionaryFiles
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private let defaults: UserDefaults
    /// A dictionary file named on the command line (Debug builds: simulator runs and UI tests).
    @ObservationIgnored private let overridePath: String?

    /// Meanings in other languages, by JMdict code ("ger"): optional
    /// downloads next to the dictionary (`LookupGlosses.swift`).
    private(set) var glossStates: [String: LookupDictionaryState] = [:]
    @ObservationIgnored private var glossDictionaries: [String: LookupGlossDictionary] = [:]
    @ObservationIgnored private var glossTasks: [String: Task<Void, Never>] = [:]
    /// Languages whose meanings this launch already tried to fetch on its own.
    @ObservationIgnored private var glossesTriedOnce: Set<String> = []
    @ObservationIgnored let directory: URL

    /// KanjiVG stroke order for the kanji page (`LookupStrokes.swift`): its
    /// own small download, fetched the first time a kanji page opens.
    private(set) var strokeState: LookupDictionaryState = .notInstalled
    private var strokeDictionary: LookupStrokeDictionary?
    @ObservationIgnored private var strokeTask: Task<Void, Never>?

    @ObservationIgnored private let recognizer: PageTextRecognizer
    /// A guest's page text stays in memory only.
    @ObservationIgnored private let guestRecognizer = PageTextRecognizer(cache: PageTextCache(directory: nil))

    private static let lastCheckKey = "lookup.dictionary.lastCheck"

    /// The text read on pages, in files named by hashes of the pages' addresses.
    nonisolated static let pageTextFolder =
        (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("LookUpPageText", isDirectory: true)

    init(defaults: UserDefaults = .standard, session: URLSession = .shared) {
        self.defaults = defaults
        self.session = session
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        directory = support.appendingPathComponent("LookUp", isDirectory: true)
        files = LookupDictionaryFiles(directory: directory)
        let pageText = PageTextCache(directory: Self.pageTextFolder)
        recognizer = PageTextRecognizer(cache: pageText)
        Task.detached(priority: .utility) { pageText.trimDisk() }
        #if DEBUG
        overridePath = Self.debugDictionaryPath(defaults)
        #else
        overridePath = nil
        #endif
        index = (try? Data(contentsOf: indexFile)).flatMap { try? LookupPackIndex.verified($0) }
        #if DEBUG
        // `-lookupPackIndex <index.json>` (UI tests): the published packs, without the network.
        if let path = defaults.string(forKey: "lookupPackIndex"), let data = FileManager.default.contents(atPath: path) {
            index = try? LookupPackIndex.verified(data)
            indexFetched = true
        }
        #endif
        open()
        openGlosses()
        openStrokes()
    }

    #if DEBUG
    /// `-lookupDictionary <file.sqlite>` uses that dictionary file;
    /// `-lookupDictionaryFixture <fixture.json>` builds one from the test
    /// fixture (UI tests). Debug builds only; the simulator can read the Mac's files.
    /// `-lookupDictionaryRelease unpublished` fakes a release that isn't out yet.
    private static func debugDictionaryPath(_ defaults: UserDefaults) -> String? {
        if let path = defaults.string(forKey: "lookupDictionary") { return path }
        guard let fixture = defaults.string(forKey: "lookupDictionaryFixture"),
              let json = FileManager.default.contents(atPath: fixture) else { return nil }
        let path = NSTemporaryDirectory() + "lookup-fixture.sqlite"
        do { try LookupDictionaryWriter.write(fixtureJSON: json, to: path) } catch { return nil }
        return path
    }
    #endif

    var isReady: Bool { finder != nil }

    /// True for a dictionary given on the command line: nothing to download or delete.
    var usesLocalFile: Bool { overridePath != nil }

    func recognizer(guest: Bool) -> PageTextRecognizer { guest ? guestRecognizer : recognizer }

    private func open() {
        if let overridePath {
            if let dictionary = try? LookupDictionary(path: overridePath) {
                finder = WordFinder(dictionary: dictionary)
                let size = (try? FileManager.default.attributesOfItem(atPath: overridePath)[.size] as? Int) ?? 0
                state = .installed(LookupDictionaryManifest(schema: LookupDictionarySchema.version,
                                                            version: dictionary.meta("built") ?? "local file",
                                                            file: "local", compressedBytes: size, bytes: size, sha256: "",
                                                            entries: dictionary.meta("entries").flatMap(Int.init)))
            } else {
                state = .failed(.notADictionary)
            }
            return
        }
        guard let manifest = files.installed, let dictionary = try? LookupDictionary(path: files.database.path) else {
            finder = nil
            if !state.isBusy, !isFailed { state = .notInstalled }
            return
        }
        finder = WordFinder(dictionary: dictionary)
        state = .installed(manifest)
    }

    private var isFailed: Bool { if case .failed = state { return true }; return false }

    // MARK: Download

    /// Downloads and installs the dictionary (or the newer one).
    func download() {
        guard overridePath == nil, !state.isBusy else { return }
        state = .downloading(0)
        downloadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let manifest = try await self.fetchManifest(for: self.files)
                guard let url = LookupDictionaryRelease.fileURL(for: manifest) else { throw LookupDictionaryInstallError.badManifest }
                let file = try await self.downloadFile(url) { fraction in
                    Task { @MainActor in
                        if case .downloading = self.state { self.state = .downloading(fraction) }
                    }
                }
                defer { try? FileManager.default.removeItem(at: file) }
                try Task.checkCancellation()
                self.state = .installing
                let files = self.files
                try await Task.detached(priority: .userInitiated) { try files.install(compressed: file, manifest: manifest) }.value
                self.defaults.set(Date(), forKey: Self.lastCheckKey)
                self.open()
            } catch is CancellationError {
                self.open()
                if !self.state.isInstalled { self.state = .notInstalled }
            } catch let error as LookupDictionaryInstallError {
                self.failed(error)
            } catch {
                self.failed((error as? URLError)?.code == .cancelled ? nil : .badDownload)
            }
        }
    }

    /// A failed update keeps the installed dictionary working.
    private func failed(_ error: LookupDictionaryInstallError?) {
        open()
        guard let error else { if !state.isInstalled { state = .notInstalled }; return }
        if !state.isInstalled { state = .failed(error) } else { lastUpdateError = error }
    }

    /// Why the last update didn't install (the installed dictionary still works).
    private(set) var lastUpdateError: LookupDictionaryInstallError?

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
    }

    func delete() {
        guard overridePath == nil else { return }
        cancelDownload()
        finder = nil
        files.remove()
        deleteStrokes()
        // Meanings in other languages only work with the dictionary: they go with it.
        for code in Set(glossTasks.keys).union(glossStates.keys).union(glossDictionaries.keys) { deleteGlosses(code) }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where name.hasPrefix("glosses-") {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
        lastUpdateError = nil
        state = .notInstalled
    }

    /// Once a month, while Look Up is in use: is there a newer dictionary?
    func checkForUpdateIfDue(now: Date = Date()) {
        guard overridePath == nil, state.isInstalled,
              LookupDictionaryRelease.isCheckDue(lastCheck: defaults.object(forKey: Self.lastCheckKey) as? Date, now: now) else { return }
        defaults.set(now, forKey: Self.lastCheckKey)
        Task { [weak self] in _ = try? await self?.fetchIndex() }
    }

    /// Gets the list of packs and their sizes, once a launch. Quiet on failure.
    func refreshIndex() {
        guard !indexFetched else { return }
        Task { [weak self] in _ = try? await self?.fetchIndex() }
    }

    // MARK: Meanings in other languages

    private func glossFiles(_ code: String) -> LookupDictionaryFiles {
        LookupDictionaryFiles(directory: directory, kind: .glosses(code))
    }

    /// Opens the meaning languages already on this device.
    private func openGlosses() {
        for code in Set(LookupLanguage.jmdictCodes.values) where code != "eng" {
            let files = glossFiles(code)
            guard let manifest = files.installed, let glosses = try? LookupGlossDictionary(path: files.database.path) else { continue }
            glossDictionaries[code] = glosses
            glossStates[code] = .installed(manifest)
        }
    }

    /// A language's meanings, when downloaded.
    func glosses(for code: String) -> LookupGlossDictionary? { glossDictionaries[code] }

    func glossState(_ code: String) -> LookupDictionaryState { glossStates[code] ?? .notInstalled }

    /// Downloads one language's meanings.
    func downloadGlosses(_ code: String) {
        guard code != "eng", !glossState(code).isBusy else { return }
        glossStates[code] = .downloading(0)
        let files = glossFiles(code)
        glossTasks[code] = Task { [weak self] in
            guard let self else { return }
            do {
                let manifest = try await self.fetchManifest(for: files)
                guard let url = LookupDictionaryRelease.fileURL(for: manifest) else { throw LookupDictionaryInstallError.badManifest }
                let file = try await self.downloadFile(url) { fraction in
                    Task { @MainActor in
                        if case .downloading = self.glossStates[code] { self.glossStates[code] = .downloading(fraction) }
                    }
                }
                defer { try? FileManager.default.removeItem(at: file) }
                try Task.checkCancellation()
                self.glossStates[code] = .installing
                try await Task.detached(priority: .userInitiated) { try files.install(compressed: file, manifest: manifest) }.value
                // Deleted while the install ran: the install doesn't stop,
                // so take back what it put in place.
                if Task.isCancelled { files.remove(); throw CancellationError() }
                let glosses = try LookupGlossDictionary(path: files.database.path)
                self.glossDictionaries[code] = glosses
                self.glossStates[code] = .installed(manifest)
            } catch is CancellationError {
                self.glossStates[code] = .notInstalled
            } catch let error as LookupDictionaryInstallError {
                self.glossStates[code] = .failed(error)
            } catch {
                self.glossStates[code] = (error as? URLError)?.code == .cancelled ? .notInstalled : .failed(.badDownload)
            }
            self.glossTasks[code] = nil
        }
    }

    /// Starts a language's meanings download without a tap, at most once a
    /// launch: a failed try leaves the Download button and the translation.
    func downloadGlossesOnce(_ code: String) {
        guard code != "eng", glosses(for: code) == nil, !glossState(code).isBusy,
              glossesTriedOnce.insert(code).inserted else { return }
        downloadGlosses(code)
    }

    func cancelGlosses(_ code: String) {
        glossTasks[code]?.cancel()
        glossTasks[code] = nil
    }

    func deleteGlosses(_ code: String) {
        cancelGlosses(code)
        glossDictionaries[code] = nil
        glossFiles(code).remove()
        glossStates[code] = .notInstalled
    }

    /// What a language's download weighs, once the index is known.
    func glossDownloadSize(_ code: String) -> Int? {
        (try? index?.manifest(for: glossFiles(code)))?.compressedBytes
    }

    // MARK: Stroke order

    private var strokeFiles: LookupDictionaryFiles { LookupDictionaryFiles(directory: directory, kind: .strokes) }

    private func openStrokes() {
        #if DEBUG
        // `-lookupStrokesFixture <strokes.json>` (UI tests): {"猫": ["M…", …]} made into a stroke file.
        if let fixture = defaults.string(forKey: "lookupStrokesFixture") {
            let path = NSTemporaryDirectory() + "lookup-strokes-fixture.sqlite"
            if let json = FileManager.default.contents(atPath: fixture),
               let rows = try? JSONDecoder().decode([String: [String]].self, from: json),
               let writer = try? LookupStrokeWriter(path: path) {
                for (literal, strokes) in rows { try? writer.add(literal, strokes: strokes) }
                try? writer.finish()
                strokeDictionary = try? LookupStrokeDictionary(path: path)
            }
            return
        }
        #endif
        let files = strokeFiles
        guard let manifest = files.installed, let strokes = try? LookupStrokeDictionary(path: files.database.path) else { return }
        strokeDictionary = strokes
        strokeState = .installed(manifest)
    }

    /// True once the stroke file is open: the kanji page asks again then.
    var hasStrokes: Bool { strokeDictionary != nil }

    /// True while the stroke file is on its way (the kanji page shows a spinner).
    var strokesLoading: Bool { strokeDictionary == nil && strokeState.isBusy }

    /// A character's strokes in writing order, or nil while the file isn't
    /// here or KanjiVG has none. Without the file, starts its download.
    func strokes(for character: Character) -> [String]? {
        guard let strokeDictionary else { downloadStrokes(); return nil }
        return strokeDictionary.strokes(character)
    }

    private func downloadStrokes() {
        // Once per launch: a failed or unpublished file isn't asked for again
        // on every page. A dictionary from the command line (UI tests) means no network.
        guard overridePath == nil, strokeTask == nil, case .notInstalled = strokeState else { return }
        strokeState = .downloading(0)
        let files = strokeFiles
        strokeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let manifest = try await self.fetchManifest(for: files)
                guard let url = LookupDictionaryRelease.fileURL(for: manifest) else { throw LookupDictionaryInstallError.badManifest }
                let file = try await self.downloadFile(url) { _ in }
                defer { try? FileManager.default.removeItem(at: file) }
                try Task.checkCancellation()
                self.strokeState = .installing
                try await Task.detached(priority: .userInitiated) { try files.install(compressed: file, manifest: manifest) }.value
                self.strokeDictionary = try LookupStrokeDictionary(path: files.database.path)
                self.strokeState = .installed(manifest)
            } catch let error as LookupDictionaryInstallError {
                self.strokeState = .failed(error)
            } catch {
                self.strokeState = .failed(.badDownload)
            }
        }
    }

    private func deleteStrokes() {
        strokeTask?.cancel()
        strokeTask = nil
        strokeDictionary = nil
        strokeFiles.remove()
        strokeState = .notInstalled
    }

    // MARK: The index of packs

    private var indexFile: URL { directory.appendingPathComponent("index.json") }

    /// Always from the network: a file published since the last index has a new checksum.
    func fetchManifest(for files: LookupDictionaryFiles) async throws -> LookupDictionaryManifest {
        try await fetchIndex().manifest(for: files)
    }

    private func fetchIndex() async throws -> LookupPackIndex {
        #if DEBUG
        // `-lookupDictionaryRelease unpublished`: answer as if no dictionary
        // has been published yet, without the network (UI tests).
        if defaults.string(forKey: "lookupDictionaryRelease") == "unpublished" { throw LookupDictionaryInstallError.notPublished }
        #endif
        var request = URLRequest(url: LookupPackIndex.url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LookupDictionaryInstallError.badDownload }
        if http.statusCode == 404 { throw LookupDictionaryInstallError.notPublished }
        guard http.statusCode == 200 else { throw LookupDictionaryInstallError.badDownload }
        let index = try LookupPackIndex.verified(data)
        self.index = index
        indexFetched = true
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: indexFile, options: .atomic)
        return index
    }

    func downloadFile(_ url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let delegate = DownloadProgress(progress)
        let (file, response) = try await session.download(from: url, delegate: delegate)
        guard let http = response as? HTTPURLResponse else { throw LookupDictionaryInstallError.badDownload }
        if http.statusCode == 404 { throw LookupDictionaryInstallError.notPublished }
        guard http.statusCode == 200 else { throw LookupDictionaryInstallError.badDownload }
        // The system removes the file when this call returns its caller's scope; keep our own copy.
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent("learner-dict-\(UUID().uuidString).gz")
        try FileManager.default.moveItem(at: file, to: kept)
        return kept
    }
}

private final class DownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let report: @Sendable (Double) -> Void

    init(_ report: @escaping @Sendable (Double) -> Void) { self.report = report }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        report(min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
