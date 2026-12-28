#if BOOK_BENCH
import SwiftUI
import UIKit
import ImageIO
import MangaCore

/// Engine benchmark for EPUB text (docs/BOOK_ENGINE_BENCH.md, plan decision
/// 9). Only compiled with the `BOOK_BENCH` condition, which
/// `tools/book-bench/run.sh` sets; it is never part of a shipped build.
///
/// Launch: `-bookBench -bookBenchEngine native|textkit2|webkit`. Reads the
/// unpacked EPUBs in `Documents/BookBench/<name>/` (Apple TV:
/// `Library/Caches/BookBench/`), runs one engine over each, writes
/// `results-<engine>.json` next to them and prints
/// `BOOKBENCH_DONE`. One engine per launch, so memory numbers don't mix.
enum BookBench {
    static var arguments: [String] { ProcessInfo.processInfo.arguments }
    static var isEnabled: Bool { arguments.contains("-bookBench") }

    static var engineName: String {
        UserDefaults.standard.string(forKey: "bookBenchEngine") ?? "native"
    }

    static var folder: URL {
        // A real Apple TV keeps no Documents folder (the system removes it):
        // there the books and results live in Library/Caches/BookBench.
        #if os(tvOS)
        let base = FileManager.SearchPathDirectory.cachesDirectory
        #else
        let base = FileManager.SearchPathDirectory.documentDirectory
        #endif
        return FileManager.default.urls(for: base, in: .userDomainMask)[0]
            .appendingPathComponent("BookBench", isDirectory: true)
    }

    /// Page turns timed per book.
    static let turnCount = 40
    /// Times the long chapter is opened from scratch (the median is reported).
    static let openRuns = 3

    struct RootView: UIViewControllerRepresentable {
        func makeUIViewController(context: Context) -> BookBenchController { BookBenchController() }
        func updateUIViewController(_ controller: BookBenchController, context: Context) {}
    }
}

// MARK: Results

struct BookBenchStats: Codable {
    var median: Double
    var p95: Double
    var max: Double

    init(_ values: [Double]) {
        let sorted = values.sorted()
        median = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
        p95 = sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int((Double(sorted.count) * 0.95).rounded(.up)) - 1)]
        max = sorted.last ?? 0
    }
}

/// Opening one section (spine item) with one engine. Times in ms.
struct BookBenchOpen: Codable {
    var section: Int
    var bytes: Int
    var characters: Int
    var pages: Int
    /// HTML to blocks (native engines). WebKit parses inside `layout`.
    var parse: Double
    var images: Double
    /// Building text and paginating; for WebKit, load + column layout.
    var layout: Double
    /// First page on screen (through the next display frame).
    var draw: Double
    var total: Double
}

struct BookBenchBook: Codable {
    var name: String
    var title: String
    var sections: Int
    /// Reading container.xml, the OPF and the contents (shared by engines).
    var package: Double
    /// The first section with real text: what "opening the book" costs.
    /// For WebKit the first book's value includes starting the web process.
    var first: BookBenchOpen?
    /// The biggest section, opened `openRuns` times (median by total).
    var largest: BookBenchOpen?
    /// One page turn until the next display frame.
    var turn: BookBenchStats?
    /// Main-thread work inside a turn (native engines only).
    var turnWork: BookBenchStats?
    /// Laying the biggest section out again after a text size change.
    var relayout: Double?
    var memoryBeforeMB: Double
    var memoryPeakMB: Double
    var error: String?
}

struct BookBenchReport: Codable {
    var engine: String
    var device: String
    var system: String
    var screen: String
    var configuration: String
    var simulator: Bool
    var commit: String
    var date: String
    var books: [BookBenchBook]
    var note: String
}

// MARK: Measuring

enum BookBenchClock {
    static func now() -> Double { CACurrentMediaTime() * 1000 }

    /// Resident memory the system charges the app for (what Xcode's gauge
    /// shows). A WKWebView's web process is a separate process and isn't
    /// in this number; the runner script samples it from outside.
    static func memoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / 1_048_576
    }
}

/// Waits for display frames, so "on screen" means the same for every engine.
@MainActor
final class BookBenchFrames: NSObject {
    static let shared = BookBenchFrames()
    private var link: CADisplayLink?
    private var waiters: [(remaining: Int, resume: () -> Void)] = []

    func wait(frames: Int = 1) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            waiters.append((frames, { continuation.resume() }))
            if link == nil {
                let link = CADisplayLink(target: self, selector: #selector(tick))
                link.add(to: .main, forMode: .common)
                self.link = link
            }
        }
    }

    @objc private func tick() {
        var still: [(remaining: Int, resume: () -> Void)] = []
        for waiter in waiters {
            if waiter.remaining <= 1 { waiter.resume() } else { still.append((waiter.remaining - 1, waiter.resume)) }
        }
        waiters = still
        if waiters.isEmpty {
            link?.invalidate()
            link = nil
        }
    }
}

/// One engine under test. All work happens on the main thread, as in the
/// reader.
@MainActor
protocol BookBenchEngine: AnyObject {
    var name: String { get }
    /// Opens a section from nothing and shows its first page in `host`.
    func open(_ item: EPUBPackage.Item, index: Int, package: EPUBPackage, folder: URL,
              settings: BookSettings, host: UIView) async throws -> BookBenchOpen
    /// Pages of the section now open.
    var pageCount: Int { get }
    /// Shows `page` of the open section; returns main-thread work in ms
    /// (nil when the engine can't tell). The caller waits for the frame.
    func show(page: Int) async -> Double?
    /// Lays the open section out again with other settings and shows it.
    func relayout(settings: BookSettings) async
    func close()
}

// MARK: Runner

@MainActor
final class BookBenchController: UIViewController {
    private let status = UILabel()
    private let host = UIView()
    private var started = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = BookTheme.dark.backgroundColor
        host.frame = view.bounds
        host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host)
        status.textColor = BookTheme.dark.textColor
        status.font = .preferredFont(forTextStyle: .body)
        status.numberOfLines = 2
        status.accessibilityIdentifier = "bookBench.status"
        status.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(status)
        NSLayoutConstraint.activate([
            status.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            status.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        Task { await run() }
    }

    private func makeEngine() -> BookBenchEngine? {
        switch BookBench.engineName {
        case "native": return BookBenchNativeEngine(textKit2: false)
        case "textkit2": return BookBenchNativeEngine(textKit2: true)
        #if os(iOS)
        case "webkit": return BookBenchWebKitEngine()
        #endif
        default: return nil
        }
    }

    private func run() async {
        // Let the launch settle so its work isn't charged to the first book.
        try? await Task.sleep(for: .seconds(2))
        let fm = FileManager.default
        let folders = ((try? fm.contentsOfDirectory(at: BookBench.folder, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var books: [BookBenchBook] = []
        if let engine = makeEngine() {
            for folder in folders {
                status.text = "\(engine.name): \(folder.lastPathComponent)"
                books.append(await measure(folder, engine: engine))
                engine.close()
                host.subviews.forEach { $0.removeFromSuperview() }
                await BookBenchFrames.shared.wait(frames: 2)
            }
        }
        let size = view.bounds.size
        let info = Bundle.main.infoDictionary ?? [:]
        #if DEBUG
        let configuration = "Debug"
        #else
        let configuration = "Release"
        #endif
        #if targetEnvironment(simulator)
        let simulator = true
        let device = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? UIDevice.current.model
        #else
        let simulator = false
        var system = utsname()
        uname(&system)
        let device = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        #endif
        let report = BookBenchReport(
            engine: BookBench.engineName, device: device,
            system: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
            screen: "\(Int(size.width))x\(Int(size.height)) @\(Int(view.window?.screen.scale ?? 1))x",
            configuration: configuration, simulator: simulator,
            commit: info["MRGitCommit"] as? String ?? "",
            date: ISO8601DateFormatter().string(from: Date()), books: books,
            note: makeEngine() == nil ? "Engine \(BookBench.engineName) isn't available on this platform." : "")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(report) {
            try? fm.createDirectory(at: BookBench.folder, withIntermediateDirectories: true)
            try? data.write(to: BookBench.folder.appendingPathComponent("results-\(BookBench.engineName).json"))
        }
        status.text = "Done: \(books.count) books"
        status.accessibilityValue = "done"
        print("BOOKBENCH_DONE \(BookBench.engineName) \(books.count)")
    }

    private func measure(_ folder: URL, engine: BookBenchEngine) async -> BookBenchBook {
        var book = BookBenchBook(name: folder.lastPathComponent, title: "", sections: 0, package: 0,
                                 memoryBeforeMB: BookBenchClock.memoryMB(), memoryPeakMB: 0)
        var peak = book.memoryBeforeMB
        func sample() { peak = max(peak, BookBenchClock.memoryMB()) }
        do {
            let t0 = BookBenchClock.now()
            let package = try EPUBPackage(folder: folder)
            book.package = BookBenchClock.now() - t0
            book.title = package.title
            book.sections = package.sections.count
            let settings = BookSettings.default
            let sizes = package.sections.map { item in
                ((try? item.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize) ?? 0
            }
            let text = package.sections.indices.filter { !package.sections[$0].mediaType.hasPrefix("image/") }
            // "Opening the book": the first section a reader would stop on
            // (skips covers, title pages and the like).
            if let first = text.first(where: { sizes[$0] >= 6_000 }) ?? text.first {
                book.first = try await engine.open(package.sections[first], index: first, package: package,
                                                   folder: folder, settings: settings, host: host)
                sample()
                engine.close()
                host.subviews.forEach { $0.removeFromSuperview() }
            }
            // The long chapter: opening, turning and re-laying out.
            if let largest = text.max(by: { sizes[$0] < sizes[$1] }) {
                var runs: [BookBenchOpen] = []
                for run in 0..<BookBench.openRuns {
                    if run > 0 {
                        engine.close()
                        host.subviews.forEach { $0.removeFromSuperview() }
                        await BookBenchFrames.shared.wait(frames: 2)
                    }
                    runs.append(try await engine.open(package.sections[largest], index: largest, package: package,
                                                      folder: folder, settings: settings, host: host))
                    sample()
                }
                runs.sort { $0.total < $1.total }
                book.largest = runs[runs.count / 2]

                var turns: [Double] = []
                var work: [Double] = []
                let pages = engine.pageCount
                if pages > 1 {
                    var page = 0
                    var step = 1
                    for _ in 0..<BookBench.turnCount {
                        if page + step >= pages || page + step < 0 { step = -step }
                        page += step
                        let start = BookBenchClock.now()
                        if let w = await engine.show(page: page) { work.append(w) }
                        await BookBenchFrames.shared.wait()
                        turns.append(BookBenchClock.now() - start)
                        // A reader looks at the page before turning again.
                        try? await Task.sleep(for: .milliseconds(120))
                    }
                    sample()
                }
                if !turns.isEmpty { book.turn = BookBenchStats(turns) }
                if !work.isEmpty { book.turnWork = BookBenchStats(work) }

                let start = BookBenchClock.now()
                await engine.relayout(settings: settings.larger())
                await BookBenchFrames.shared.wait()
                book.relayout = BookBenchClock.now() - start
                sample()
            }
        } catch {
            book.error = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
        }
        book.memoryPeakMB = peak
        return book
    }
}

// MARK: Shared pieces for the two TextKit engines

@MainActor
enum BookBenchContent {
    struct Parsed {
        var section: BookSection
        var images: [URL: UIImage]
        var bytes: Int
        var characters: Int
        var parse: Double
        var imageTime: Double
    }

    /// Parses a spine item and decodes its pictures the way the reader
    /// does (at most 1600 pt on the long side).
    static func parse(index: Int, package: EPUBPackage, item: EPUBPackage.Item) throws -> Parsed {
        let bytes = ((try? item.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize) ?? 0
        let t0 = BookBenchClock.now()
        let section = try package.section(index)
        let t1 = BookBenchClock.now()
        var images: [URL: UIImage] = [:]
        for url in Set(section.imageURLs) where url.isFileURL {
            if let image = downsampled(url, longSide: 1600) { images[url] = image }
        }
        let t2 = BookBenchClock.now()
        let characters = section.blocks.reduce(0) { $0 + $1.plainText.count }
        return Parsed(section: section, images: images, bytes: bytes, characters: characters,
                      parse: t1 - t0, imageTime: t2 - t1)
    }

    static func downsampled(_ url: URL, longSide: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longSide,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}
#endif
