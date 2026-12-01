import Foundation
import MangaCore

/// UI tests of offline downloads, with `-uiTesting -demoServers`:
///
/// - `-downloadsDemo`: downloads draw the demo servers' pages on the device
///   (`https://demo.invalid/page/<chapter>/<n>.png`), `-downloadsDemoPageDelay
///   <ms>` apart (default 60). With `-downloadsDemoOfflineAfter <n>` the demo
///   servers stop answering once n chapters have finished downloading.
/// - `-downloadsDemoStates`: the first series page opened gets one
///   chapter in each download state (two downloaded, one at 45%, one
///   queued, one failed) and the queue holds still, for screenshots.
enum DownloadsDemo {
    static var isEnabled: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-downloadsDemo") || args.contains("-downloadsDemoStates")
    }

    /// `-downloadsDemoOfflineAfter <n>`: chapters to download before the
    /// demo servers go unreachable.
    static var offlineAfter: Int? { UITestingSeed.value(after: "-downloadsDemoOfflineAfter").flatMap { Int($0) } }

    static var seedsStates: Bool { ProcessInfo.processInfo.arguments.contains("-downloadsDemoStates") }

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
            let delay = Int(UITestingSeed.value(after: "-downloadsDemoPageDelay") ?? "") ?? 60
            if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
            let parts = url.pathComponents
            let chapter = parts.count >= 2 ? Int(parts[parts.count - 2].split(separator: "-").last ?? "") ?? 0 : 0
            let page = Int(url.deletingPathExtension().lastPathComponent) ?? 0
            let drawn = URL(string: "\(DemoPageRenderer.scheme)://page?w=500&h=750&page=\(page)&chapter=\(chapter)")!
            return (DemoPageRenderer.pngData(for: drawn), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    /// `-downloadsDemoStates`: every state on one series page.
    @MainActor
    static func seedStatesIfNeeded(_ detail: SeriesDetail, model: AppModel) {
        guard seedsStates, !seeded, let downloads = model.downloads else { return }
        seeded = true
        let owner = model.activeProfile.id
        let chapters = detail.chapters.filter { !($0.format?.isText ?? false) }
        guard chapters.count >= 2 else { return }
        downloads.store.saveSeries(detail)
        downloads.store.mutate { index in
            index.enqueue(Array(chapters.prefix(5)), seriesTitle: detail.summary.title, owner: owner)
            let keys = chapters.prefix(5).map(DownloadKey.init)
            for (i, key) in keys.enumerated() {
                index.update(key) { $0.pageCount = 20 }
                switch i {
                case 0, 1:
                    index.update(key) { $0.pagesDone = 20; $0.bytes = 38_000_000 + i * 4_000_000 }
                    index.setState(.complete, for: key)
                case 2:
                    index.update(key) { $0.pagesDone = 9; $0.bytes = 17_000_000 }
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
