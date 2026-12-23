import Foundation
import MangaCore

/// UI tests of offline downloads, with `-uiTesting -demoServers`:
///
/// - `-downloadsDemo`: downloads draw the demo servers' pages on the device
///   (`https://demo.invalid/page/<chapter>/<n>.png`), `-downloadsDemoPageDelay
///   <ms>` apart (default 60). With `-downloadsDemoOfflineAfter <n>` the demo
///   servers stop answering once n chapters have finished downloading.
/// - `-downloadsDemoStates`: the queue holds still, for screenshots. At
///   launch Demo Kavita's series 5, 2 and 3 get downloads (series 5: two
///   downloaded, one at 45%, one queued, one failed; series 2: three
///   downloaded; series 3: one, the newest), and the first series page
///   opened gets one chapter in each state.
/// - `-downloadsDemoUnreachable` / `-downloadsDemoNoNetwork`: Home's offline
///   modes (a server unreachable, or no network at all), after seeding.
/// - `-downloadsDemoCellular`: the network is cellular.
enum DownloadsDemo {
    static var isEnabled: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-downloadsDemo") || args.contains("-downloadsDemoStates") || servesBooks
    }

    /// `-downloadsDemoBooks`: every demo chapter is an EPUB handed out as
    /// one file (`SampleBookFile`), for book download tests; with
    /// `-downloadsDemoLongBook` its chapters have several pages each.
    static var servesBooks: Bool { ProcessInfo.processInfo.arguments.contains("-downloadsDemoBooks") }

    /// `-downloadsBackgroundSession`: downloads go through the real
    /// background URLSession even under `-uiTesting` (the background check
    /// in docs/DOWNLOADS.md §6d). Pair it with `-downloadsDemoPageHost`.
    static var usesBackgroundSession: Bool { ProcessInfo.processInfo.arguments.contains("-downloadsBackgroundSession") }

    /// `-downloadsDemoPageHost http://127.0.0.1:8765`: demo pages from an
    /// HTTP server on the Mac.
    static var pageHost: URL? { UITestingSeed.value(after: "-downloadsDemoPageHost").flatMap(URL.init(string:)) }

    /// `-downloadsDemoQueue 20`: queues that many chapters of Demo Kavita's
    /// series 11 and 10 at launch.
    static var queueCount: Int? { UITestingSeed.value(after: "-downloadsDemoQueue").flatMap { Int($0) } }

    /// Applies the flags that change the demo servers, then queues.
    @MainActor
    static func prepareServers(model: AppModel) {
        for server in model.servers {
            guard let demo = model.client(for: server).unfiltered as? SampleLibraryServer else { continue }
            if servesBooks {
                demo.servesBooks = true
                SampleBookFile.isLong = ProcessInfo.processInfo.arguments.contains("-downloadsDemoLongBook")
            }
            if let pageHost { demo.pageBase = pageHost }
        }
        guard let count = queueCount, let downloads = model.downloads,
              let server = model.servers.first(where: { $0.kind == .kavita }) else { return }
        let client = model.client(for: server)
        Task { @MainActor in
            var left = count
            for id in ["11", "10", "9"] where left > 0 {
                guard let detail = try? await client.seriesDetail(id) else { continue }
                let picked = Array(detail.chapters.prefix(left))
                left -= picked.count
                downloads.download(picked, of: detail)
            }
        }
    }

    /// `-downloadsDemoOfflineAfter <n>`: chapters to download before the
    /// demo servers go unreachable.
    static var offlineAfter: Int? { UITestingSeed.value(after: "-downloadsDemoOfflineAfter").flatMap { Int($0) } }

    static var seedsStates: Bool { ProcessInfo.processInfo.arguments.contains("-downloadsDemoStates") }

    /// `-downloadsDemoUnreachable`: the demo servers stop answering once the
    /// seeded downloads are in (Home's partly offline mode).
    static var startsUnreachable: Bool {
        ProcessInfo.processInfo.arguments.contains("-downloadsDemoUnreachable") || hasNoNetwork
    }

    /// `-downloadsDemoNoNetwork`: no network at all (and the demo servers
    /// unreachable): Home's fully offline mode.
    static var hasNoNetwork: Bool { ProcessInfo.processInfo.arguments.contains("-downloadsDemoNoNetwork") }

    /// `-downloadsDemoCellular`: online, on cellular.
    static var isCellular: Bool { ProcessInfo.processInfo.arguments.contains("-downloadsDemoCellular") }

    /// After seeding (or at once without it): the demo servers go away
    /// and Home reloads to show it.
    @MainActor
    static func goUnreachableIfAsked(model: AppModel) async {
        guard startsUnreachable else { return }
        model.setDemoServersUnreachable(true)
        await model.reloadHome()
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var _unreachable = false
    nonisolated(unsafe) private static var seeded = false

    static var isUnreachable: Bool {
        get { lock.withLock { _unreachable } }
        set { lock.withLock { _unreachable = newValue } }
    }

    static let pipeline = ImagePipeline(transport: Transport(), diskDirectory: nil, chapterCache: nil,
                                        retryPolicy: RetryPolicy(maxAttempts: 2, attemptTimeout: 5, initialDelay: 0.2, maxDelay: 0.2))

    /// Draws `https://demo.invalid/page/<series>-<chapter>/<page>.png`.
    struct Transport: HTTPTransport {
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            guard let url = request.url else { throw MangaError.notFound }
            if DownloadsDemo.isUnreachable { throw URLError(.cannotConnectToHost) }
            if url.pathComponents.contains("book") {
                return (SampleBookFile.epub(title: "Alice's Adventures in Wonderland"),
                        HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            let delay = Int(UITestingSeed.value(after: "-downloadsDemoPageDelay") ?? "") ?? 60
            if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
            let parts = url.pathComponents
            let chapter = parts.count >= 2 ? Int(parts[parts.count - 2].split(separator: "-").last ?? "") ?? 0 : 0
            let page = Int(url.deletingPathExtension().lastPathComponent) ?? 0
            let drawn = URL(string: "\(DemoPageRenderer.scheme)://page?w=500&h=750&page=\(page)&chapter=\(chapter)")!
            return (DemoPageRenderer.pngData(for: drawn), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    /// `-downloadsDemoStates`: downloads of Demo Kavita's series 5, 2 and
    /// 3 for the Downloads screen, series 3 the newest.
    @MainActor
    static func seedLibrary(model: AppModel) {
        guard seedsStates, let downloads = model.downloads,
              let server = model.servers.first(where: { $0.kind == .kavita }) else {
            Task { @MainActor in await goUnreachableIfAsked(model: model) }
            return
        }
        let client = model.client(for: server)
        Task { @MainActor in
            let base = Date().addingTimeInterval(-3600)
            for (n, id) in ["5", "2", "3"].enumerated() {
                guard let detail = try? await client.seriesDetail(id) else { continue }
                let owner = model.activeProfile.id
                let chapters = detail.chapters
                downloads.store.saveSeries(detail)
                downloads.store.mutate { index in
                    let picked = id == "5" ? Array(chapters.prefix(5)) : Array(chapters.prefix(id == "2" ? 3 : 1))
                    index.enqueue(picked, seriesTitle: detail.summary.title, owner: owner,
                                  now: base.addingTimeInterval(Double(n) * 600))
                    for (i, key) in picked.map(DownloadKey.init).enumerated() {
                        index.update(key) { $0.pageCount = 20 }
                        let state: DownloadState = id != "5" || i < 2 ? .complete
                            : i == 2 ? .downloading : i == 3 ? .queued : .failed
                        if state == .complete {
                            index.update(key) { $0.pagesDone = 20; $0.bytes = 36_000_000 + i * 3_000_000 + n * 1_000_000 }
                        } else if state == .downloading {
                            index.update(key) { $0.pagesDone = 9; $0.bytes = 17_000_000 }
                        }
                        index.setState(state, for: key, error: state == .failed ? "Couldn't reach the server." : nil)
                    }
                }
            }
            downloads.reload()
            await goUnreachableIfAsked(model: model)
        }
    }

    /// `-downloadsDemoStates`: every state on one series page.
    @MainActor
    static func seedStatesIfNeeded(_ detail: SeriesDetail, model: AppModel) {
        guard seedsStates, !seeded, let downloads = model.downloads,
              downloads.entries(of: detail.summary.ref).isEmpty else { return }
        seeded = true
        let owner = model.activeProfile.id
        // Books download too (one file each) when the demo serves them
        // (`-downloadsDemoBooks`); otherwise text chapters have no control.
        let chapters = detail.chapters.filter { servesBooks || !($0.format?.isText ?? false) }
        guard chapters.count >= 2 else { return }
        downloads.store.saveSeries(detail)
        downloads.store.mutate { index in
            index.enqueue(Array(chapters.prefix(5)), seriesTitle: detail.summary.title, owner: owner)
            for (i, chapter) in chapters.prefix(5).enumerated() {
                let key = DownloadKey(chapter)
                // A book is one file: one "page", a book-sized download.
                let isBook = chapter.format?.isText ?? false
                let pages = isBook ? 1 : 20
                index.update(key) { $0.pageCount = pages }
                switch i {
                case 0, 1:
                    index.update(key) { $0.pagesDone = pages; $0.bytes = isBook ? 900_000 + i * 150_000 : 38_000_000 + i * 4_000_000 }
                    index.setState(.complete, for: key)
                case 2:
                    index.update(key) { $0.pagesDone = isBook ? 0 : 9; $0.bytes = isBook ? 0 : 17_000_000 }
                    index.setState(.downloading, for: key)
                case 3:
                    index.setState(.queued, for: key)
                default:
                    index.setState(.failed, for: key, error: "Couldn't reach the server.")
                }
            }
        }
        downloads.reload()
    }
}
