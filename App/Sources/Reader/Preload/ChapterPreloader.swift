import SwiftUI
import Observation
import MangaCore

/// Loads every page and thumbnail of the open chapter in the background,
/// page on screen first and then outward in reading order, and the next
/// chapter once the open one is 70% read. Pages go to the pipeline's
/// `ChapterPageCache`, which keeps them until three other chapters have
/// been opened. See docs/PRELOADING.md.
///
/// One per `ReaderSession`; `stop()` when the reader closes. Downloads use
/// low-priority slots of the shared pipeline, at most
/// `PreloadPlan.concurrentDownloads` at a time, so pages on screen always
/// load first and the server isn't flooded.
@MainActor
@Observable
final class ChapterPreloader {
    struct Item: Equatable {
        var key: ChapterCacheKey
        var page: Int
        var url: URL
        var isNext: Bool
    }

    /// Pages of the open chapter preloaded so far, and how many it has.
    /// Shown to UI tests through `reader.preloadStatus`.
    private(set) var loadedPages = 0
    private(set) var totalPages = 0
    /// Pages of the next chapter planned and loaded (0 until it starts).
    private(set) var nextPlanned = 0
    private(set) var nextLoaded = 0

    @ObservationIgnored private let pipeline: ImagePipeline
    @ObservationIgnored private let cache: ChapterPageCache
    @ObservationIgnored private let server: MangaServer
    @ObservationIgnored private let thumbnailSize: CGSize
    @ObservationIgnored private let conditions: () -> PreloadConditions
    /// Called with each preloaded page's original size (spread pairing and
    /// webtoon heights know it before the page is shown).
    @ObservationIgnored var onSize: ((_ chapterID: String, _ page: Int, _ size: PageSize) -> Void)?

    @ObservationIgnored private var chapter: Chapter?
    @ObservationIgnored private var pages: [PageDescriptor] = []
    @ObservationIgnored private var anchor = 0
    @ObservationIgnored private var queue: [Item] = []
    @ObservationIgnored private var inFlight: Set<URL> = []
    @ObservationIgnored private var done: Set<URL> = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var nextTask: Task<Void, Never>?
    @ObservationIgnored private var nextChapterID: String?
    /// Page lists fetched for the next chapter, so opening it needs no request.
    @ObservationIgnored private var pageLists: [String: [PageDescriptor]] = [:]
    @ObservationIgnored private var stopped = false

    init(pipeline: ImagePipeline, cache: ChapterPageCache, server: MangaServer, thumbnailSize: CGSize,
         conditions: @escaping () -> PreloadConditions = { PreloadConditionsMonitor.shared.current }) {
        self.pipeline = pipeline
        self.cache = cache
        self.server = server
        self.thumbnailSize = thumbnailSize
        self.conditions = conditions
    }

    /// The size thumbnails are decoded at: what the scrubber (tvOS) or the
    /// slider preview (iPhone, iPad) draws, so they come straight from memory.
    static func thumbnailSize(displayScale: CGFloat) -> CGSize {
        #if os(tvOS)
        CGSize(width: 0, height: PageScrubberView.thumbnailHeight * max(1, displayScale))
        #else
        CGSize(width: 300, height: 450)
        #endif
    }

    private func key(_ chapterID: String) -> ChapterCacheKey {
        ChapterCacheKey(serverID: server.config.id.uuidString, chapterID: chapterID)
    }

    // MARK: Reader events

    /// A chapter opened (or the webtoon strip moved into one).
    func open(_ chapter: Chapter, pages: [PageDescriptor], at page: Int) {
        stopped = false
        let key = key(chapter.id)
        if self.chapter?.id != chapter.id {
            if nextChapterID != chapter.id { nextTask?.cancel() }
            nextTask = nil
            nextChapterID = nil
            nextPlanned = 0
            nextLoaded = 0
        }
        self.chapter = chapter
        self.pages = pages.sorted { $0.index < $1.index }
        anchor = page
        // A downloaded chapter (iPhone, iPad) is already on the device:
        // nothing to load, and it never goes into the preload cache.
        if self.pages.contains(where: \.url.isFileURL) {
            totalPages = self.pages.count
            loadedPages = self.pages.count
            queue = []
            moved(to: page)
            return
        }
        cache.open(key, pages: self.pages.map(\.url))
        // Pages dropped from the cache since (size limit) load again.
        done = done.filter { cache.contains($0) }
        totalPages = self.pages.count
        loadedPages = self.pages.filter { cache.contains($0.url) && done.contains($0.url) }.count
        queue = []
        if PreloadPlan.preloadsOpenChapter(conditions()) {
            queue = PreloadOrder.pages(from: page, count: self.pages.count).map {
                Item(key: key, page: $0, url: self.pages[$0].url, isNext: false)
            }
        }
        run()
        moved(to: page)
    }

    /// The reader is on `page` of the open chapter.
    func moved(to page: Int) {
        guard let chapter else { return }
        if stopped {
            // Reading again after `stop()` (the reader view came back):
            // pick up where it left off.
            stopped = false
            open(chapter, pages: pages, at: page)
            return
        }
        // A jump (scrubber, bookmark, slider): load around the new page first.
        if abs(page - anchor) > 2 {
            anchor = page
            let key = key(chapter.id)
            let order = PreloadOrder.pages(from: page, count: pages.count)
            let ahead = queue.filter { $0.key == key && !$0.isNext }
            if !ahead.isEmpty {
                let pending = Set(ahead.map(\.page))
                let rest = queue.filter { !($0.key == key && !$0.isNext) }
                queue = order.filter(pending.contains).map { Item(key: key, page: $0, url: pages[$0].url, isNext: false) } + rest
            }
        }
        startNextChapterIfDue(page: page)
    }

    /// The page list fetched while preloading `chapterID`, if any.
    func pageList(for chapterID: String) -> [PageDescriptor]? { pageLists[chapterID] }

    func stop() {
        stopped = true
        worker?.cancel()
        nextTask?.cancel()
        worker = nil
        nextTask = nil
        nextChapterID = nil
        queue = []
        inFlight = []
    }

    // MARK: Next chapter

    /// Once 70% of the open chapter is read, fetches the next chapter's page
    /// list and queues its opening pages, or all of it when the device,
    /// network and cache allow (`PreloadPlan.nextChapterPages`).
    private func startNextChapterIfDue(page: Int) {
        guard nextTask == nil, nextChapterID == nil, let chapter, let next = nextChapter(chapter),
              PreloadPlan.shouldPreloadNext(page: page, count: pages.count) else { return }
        let now = conditions()
        guard !now.isConstrained else { return }
        nextChapterID = next.id
        let server = self.server
        let currentKey = key(chapter.id)
        let known = pageLists[next.id]
        nextTask = Task { [weak self] in
            var fetched = known
            if fetched == nil { fetched = try? await RetryPolicy.pageLists.run({ _ in try await server.pages(for: next) }) }
            guard let list = fetched,
                  !Task.isCancelled, let self, !self.stopped, self.nextChapterID == next.id else { return }
            let sorted = list.sorted { $0.index < $1.index }
            self.pageLists[next.id] = sorted
            // Downloaded: opens from the device with nothing to preload.
            guard !sorted.contains(where: \.url.isFileURL) else { return }
            let key = self.key(next.id)
            self.cache.setUpcoming(key, pages: sorted.map(\.url))
            let count = PreloadPlan.nextChapterPages(count: sorted.count, conditions: self.conditions(),
                                                     averagePageBytes: self.cache.averagePageBytes(currentKey),
                                                     freeBytes: self.cache.freeBytes)
            self.nextPlanned = count
            self.queue += sorted.prefix(count).map { Item(key: key, page: $0.index, url: $0.url, isNext: true) }
            self.run()
        }
    }

    /// Set by the session: the chapter after this one in reading order.
    @ObservationIgnored var nextChapter: (Chapter) -> Chapter? = { _ in nil }

    // MARK: Worker

    private func run() {
        guard worker == nil, !queue.isEmpty, !stopped else { return }
        // Holds the preloader until the queue is empty or `stop()` cancels it.
        worker = Task { [self] in
            await withTaskGroup(of: Void.self) { group in
                var running = 0
                while !Task.isCancelled {
                    while running < PreloadPlan.concurrentDownloads, let item = dequeue() {
                        running += 1
                        group.addTask { await self.load(item) }
                    }
                    if running == 0 { break }
                    await group.next()
                    running -= 1
                }
                group.cancelAll()
            }
            worker = nil
            // Items queued while the last ones finished.
            if !queue.isEmpty, !Task.isCancelled { run() }
        }
    }

    private func dequeue() -> Item? {
        while !queue.isEmpty {
            let item = queue.removeFirst()
            if item.url.isFileURL || done.contains(item.url) || inFlight.contains(item.url) { continue }
            inFlight.insert(item.url)
            return item
        }
        return nil
    }

    private func load(_ item: Item) async {
        let pipeline = self.pipeline
        let server = self.server
        let thumb = thumbnailSize
        let size = try? await pipeline.preloadPage(item.url, server: server, thumbnailSize: thumb)
        inFlight.remove(item.url)
        guard let size else { return }
        done.insert(item.url)
        if item.key.chapterID == chapter?.id {
            loadedPages += 1
            onSize?(item.key.chapterID, item.page, size)
        } else if item.key.chapterID == nextChapterID {
            nextLoaded += 1
        }
    }
}

/// UI tests only: how far preloading got, as "open 6/6 · next 4/4".
struct PreloadStatusProbe: View {
    let preloader: ChapterPreloader

    var body: some View {
        Text("open \(preloader.loadedPages)/\(preloader.totalPages) · next \(preloader.nextLoaded)/\(preloader.nextPlanned)")
            .font(TextStyle.badge)
            .opacity(0.02)
            .allowsHitTesting(false)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityIdentifier("reader.preloadStatus")
    }
}
