import SwiftUI
import MangaCore

private struct ImagePipelineKey: EnvironmentKey {
    static let defaultValue: any ImageLoading = ImagePipeline.shared
}

// Apple TV Search hosts its page apart: a value read under it must also be
// passed in `TVSearchField.hosted` (that list is kept by hand).
extension EnvironmentValues {
    /// The image loader views use. Defaults to `ImagePipeline.shared`;
    /// override it in previews or tests with `.environment(\.imagePipeline, …)`.
    var imagePipeline: any ImageLoading {
        get { self[ImagePipelineKey.self] }
        set { self[ImagePipelineKey.self] = newValue }
    }
}

/// An image from a manga server: a cover or a page. Fills the space it's
/// given, downsampled to that size, with a placeholder while loading and an
/// icon if it fails.
///
/// ```swift
/// RemoteImage(url: series.coverURL, server: client, contentMode: .fill)
///     .frame(width: 240, height: 360)
/// ```
struct RemoteImage: View {
    let url: URL?
    let server: MangaServer?
    var contentMode: ContentMode = .fit
    /// A cover: no spinner while it loads, and one that had to be downloaded
    /// fades in instead of popping (iPhone and iPad; John, 2026-12-24).
    var fades = false
    /// Off where the title stands behind a cover that couldn't load.
    var showsFailure = true
    /// Called once with the original pixel size when the image loads.
    var onPixelSize: ((PageSize) -> Void)? = nil

    @Environment(\.imagePipeline) private var pipeline
    @Environment(\.displayScale) private var displayScale
    @State private var loaded: LoadedImage?
    @State private var loadedKey: LoadKey?
    @State private var failed = false

    init(url: URL?, server: MangaServer?, contentMode: ContentMode = .fit, fades: Bool = false, showsFailure: Bool = true, onPixelSize: ((PageSize) -> Void)? = nil) {
        self.url = url
        self.server = server
        self.contentMode = contentMode
        self.fades = fades
        self.showsFailure = showsFailure
        self.onPixelSize = onPixelSize
    }

    /// How long a size has to stay before a shown picture is made for it.
    static let settling = Duration.milliseconds(200)

    private struct LoadKey: Hashable {
        var url: URL?
        var width: Int
        var height: Int
    }

    var body: some View {
        GeometryReader { geo in
            let key = loadKey(for: geo.size)
            content(cached: cached(for: key))
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .task(id: key) { await load(key) }
        }
    }

    @ViewBuilder
    private func content(cached: LoadedImage?) -> some View {
        if let image = loaded ?? cached {
            Image(uiImage: image.image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: contentMode)
                .accessibilityIdentifier("remoteImage.loaded")
        } else if failed || url == nil || server == nil {
            ZStack {
                Rectangle().fill(showsFailure ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear))
                if showsFailure {
                    Image(panelName: url == nil ? "photo" : "exclamationmark.triangle")
                        .font(AppFont.ui(.title))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("remoteImage.failed")
        } else {
            ZStack {
                Rectangle().fill(.quaternary)
                if !fades { ProgressView() }
            }
            .accessibilityIdentifier("remoteImage.loading")
        }
    }

    private var scaling: ImageScaling { contentMode == .fill ? .fill : .fit }

    private func loadKey(for size: CGSize) -> LoadKey {
        LoadKey(url: url, width: Int((size.width * displayScale).rounded(.up)), height: Int((size.height * displayScale).rounded(.up)))
    }

    private func target(_ key: LoadKey) -> CGSize {
        CGSize(width: key.width, height: key.height)
    }

    private func cached(for key: LoadKey) -> LoadedImage? {
        guard loaded == nil, let url = key.url, key.width > 0 || key.height > 0 else { return nil }
        return pipeline.cachedImage(for: url, targetSize: target(key), scaling: scaling)
            // A page opens at once on the Mac, and its cover blinked grey.
            ?? (Platform.isMac ? pipeline.cachedImageAtAnySize(for: url) : nil)
    }

    private func load(_ key: LoadKey) async {
        guard let url = key.url, let server else { return }
        // Wait for a real layout before decoding.
        guard key.width > 0 || key.height > 0 else { return }
        if key.url != loadedKey?.url {
            loaded = nil
            failed = false
        }
        // The same picture at a new size: the one shown is stretched until the
        // window's edge rests, not decoded again at every pixel of the drag.
        if loaded != nil, (try? await Task.sleep(for: Self.settling)) == nil { return }
        let started = ContinuousClock.now
        do {
            let image = try await Signposts.asyncInterval("Cover load") {
                try await pipeline.load(url, server: server, targetSize: target(key), scaling: scaling)
            }
            if Task.isCancelled { return }
            let first = loadedKey?.url != key.url
            // From the device it's here at once, and just appears.
            let wasSlow = started.duration(to: .now) > .milliseconds(100)
            withAnimation(fades && first && wasSlow ? .easeOut(duration: 0.2) : nil) { loaded = image }
            loadedKey = key
            failed = false
            if first { onPixelSize?(image.pixelSize) }
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            if loaded == nil { failed = true }
        }
    }
}
