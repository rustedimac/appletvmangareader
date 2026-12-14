import SwiftUI
import MangaCore

/// Share Panel's crop screen (docs/LOOKUP.md, "Share Panel"): the page
/// around the held bubble, a frame around the bubble with room to spare (or
/// around its panel, once Vision finds the panel's border), and a handle on
/// each corner to change it, snapping to panel borders. Drag inside the
/// frame to move it.
/// Share makes the card (`ShareCard`) and opens the system share sheet.
struct SharePanelEditor: View {
    let draft: SharePanelDraft
    let text: LookupText
    var onClose: () -> Void

    @State private var crop: TextBox
    /// The crop when a drag began.
    @State private var dragStart: TextBox?
    /// Panel borders Vision found in the window, framed (`SharePanelCrop.framed`).
    @State private var borders: [TextBox] = []
    /// The person moved the frame: a late border search leaves it alone.
    @State private var touched = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsSentence = true
    @State private var showsWord = false
    @State private var shared: SharedCard?
    /// UI tests only (`-sharePanelCardPreview`): Share shows the card on
    /// screen instead of the share sheet, which screenshots can't capture.
    @State private var preview: SharedCard?
    private static let showsCardPreview = ProcessInfo.processInfo.arguments.contains("-sharePanelCardPreview")

    init(draft: SharePanelDraft, text: LookupText, onClose: @escaping () -> Void) {
        self.draft = draft
        self.text = text
        self.onClose = onClose
        _crop = State(initialValue: draft.initialCrop)
    }

    /// Room around the picture for the corner handles.
    private static let margin: CGFloat = Space.xl
    /// The handles' drawn length and stroke, like Photos' crop corners.
    private static let handleLength: CGFloat = 22
    private static let handleStroke: CGFloat = 4
    private static let space = "sharePanel.page"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GeometryReader { proxy in
                    let rect = pictureRect(in: proxy.size)
                    ZStack(alignment: .topLeading) {
                        Image(decorative: draft.regionPicture, scale: 1)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: rect.width, height: rect.height)
                            .offset(x: rect.minX, y: rect.minY)
                            .accessibilityHidden(true)
                        cropOverlay(rect)
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                    .coordinateSpace(.named(Self.space))
                }
                options
                    .padding(.vertical, Space.m)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle(text(.sharePanel))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(text(.cancel), action: onClose)
                        .accessibilityIdentifier("sharePanel.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(text(.share), action: share)
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("sharePanel.share")
                }
            }
        }
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("sharePanel.editor")
        .task { await findPanel() }
        .sheet(item: $shared) { card in
            SharePanelActivity(items: [card.file]) { completed in
                shared = nil
                if completed { onClose() }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $preview) { card in
            CardPreview(card: card) { preview = nil }
        }
    }

    // MARK: Crop frame

    /// The window's picture fitted inside the screen, with room for the handles.
    private func pictureRect(in size: CGSize) -> CGRect {
        let room = CGSize(width: max(1, size.width - 2 * Self.margin), height: max(1, size.height - 2 * Self.margin))
        let pw = CGFloat(draft.regionPicture.width), ph = CGFloat(draft.regionPicture.height)
        guard pw > 0, ph > 0 else { return .zero }
        let scale = min(room.width / pw, room.height / ph)
        let w = pw * scale, h = ph * scale
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    /// A box in page fractions as a rectangle on screen.
    private func onScreen(_ box: TextBox, _ rect: CGRect) -> CGRect {
        let r = draft.region
        return CGRect(x: rect.minX + (box.x - r.x) / r.width * rect.width,
                      y: rect.minY + (box.y - r.y) / r.height * rect.height,
                      width: box.width / r.width * rect.width,
                      height: box.height / r.height * rect.height)
    }

    /// A point on screen as page fractions.
    private func onPage(_ point: CGPoint, _ rect: CGRect) -> (x: Double, y: Double) {
        let r = draft.region
        guard rect.width > 0, rect.height > 0 else { return (r.x, r.y) }
        return (r.x + (point.x - rect.minX) / rect.width * r.width,
                r.y + (point.y - rect.minY) / rect.height * r.height)
    }

    private func cropOverlay(_ rect: CGRect) -> some View {
        let frame = onScreen(crop, rect)
        return ZStack(alignment: .topLeading) {
            // The page outside the crop is dimmed.
            Path { p in
                p.addRect(rect)
                p.addRect(frame)
            }
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)
            Rectangle()
                .path(in: frame)
                .stroke(Color.white, lineWidth: 1)
                .allowsHitTesting(false)
            // Drag inside the frame to move it.
            Color.clear
                .contentShape(Rectangle())
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
                .gesture(moveGesture(rect))
                .accessibilityElement()
                .accessibilityLabel(text(.sharePanel))
                .accessibilityIdentifier("sharePanel.crop")
            ForEach(SharePanelCrop.Corner.allCases, id: \.self) { corner in
                handle(corner, frame: frame, rect: rect)
            }
        }
    }

    /// Looks for drawn panel borders; when one holds the bubble and the
    /// frame hasn't been moved, the frame moves onto that panel.
    private func findPanel() async {
        let picture = draft.regionPicture, region = draft.region
        let rects = await Task.detached(priority: .userInitiated) {
            await SharePanelBorders.rectangles(in: picture, region: region)
        }.value
        guard !Task.isCancelled else { return }
        let w = Double(draft.pixelWidth), h = Double(draft.pixelHeight)
        borders = rects.map { SharePanelCrop.framed($0, region: draft.region, pixelWidth: w, pixelHeight: h) }
        guard !touched, let panel = SharePanelCrop.panel(around: draft.bubble, among: rects, region: draft.region) else { return }
        withAnimation(reduceMotion ? nil : .snappy) {
            crop = SharePanelCrop.framed(panel, region: draft.region, pixelWidth: w, pixelHeight: h).union(draft.bubble)
        }
    }

    private func moveGesture(_ rect: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space))
            .onChanged { value in
                let start = dragStart ?? crop
                if dragStart == nil { dragStart = crop; touched = true }
                let r = draft.region
                let dx = rect.width > 0 ? value.translation.width / rect.width * r.width : 0
                let dy = rect.height > 0 ? value.translation.height / rect.height * r.height : 0
                crop = SharePanelCrop.moved(start, dx: dx, dy: dy, region: r)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func handle(_ corner: SharePanelCrop.Corner, frame: CGRect, rect: CGRect) -> some View {
        let leading = corner == .topLeading || corner == .bottomLeading
        let top = corner == .topLeading || corner == .topTrailing
        let point = CGPoint(x: leading ? frame.minX : frame.maxX, y: top ? frame.minY : frame.maxY)
        return HandleShape(leading: leading, top: top, length: Self.handleLength)
            .stroke(Color.white, style: StrokeStyle(lineWidth: Self.handleStroke, lineCap: .round, lineJoin: .round))
            .frame(width: Size.minTarget, height: Size.minTarget)
            .contentShape(Rectangle())
            .position(point)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        // The corner as it was when the drag began, moved by the finger.
                        let start = dragStart ?? crop
                        if dragStart == nil { dragStart = crop; touched = true }
                        let from = onScreen(start, rect)
                        let origin = CGPoint(x: leading ? from.minX : from.maxX, y: top ? from.minY : from.maxY)
                        let p = onPage(CGPoint(x: origin.x + value.translation.width, y: origin.y + value.translation.height), rect)
                        crop = SharePanelCrop.moving(start, corner: corner, to: p.x, y: p.y, region: draft.region,
                                                     pixelWidth: Double(draft.pixelWidth), pixelHeight: Double(draft.pixelHeight),
                                                     borders: borders)
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .accessibilityHidden(true)
    }

    // MARK: Options

    /// What the card carries under the picture: the sentence and the word.
    private var options: some View {
        HStack(spacing: Space.m) {
            Toggle(isOn: $showsSentence) { Text(text(.shareSentence)) }
                .accessibilityIdentifier("sharePanel.sentence")
            if draft.word != nil {
                Toggle(isOn: $showsWord) { Text(text(.shareWord)) }
                    .accessibilityIdentifier("sharePanel.word")
            }
        }
        .toggleStyle(.button)
        .buttonStyle(.bordered)
        .controlSize(.regular)
    }

    // MARK: Share

    private func share() {
        guard let picture = draft.picture(crop) else { return }
        let card = ShareCard(picture: picture, sentence: showsSentence ? draft.sentence : nil,
                             word: showsWord ? draft.word : nil, source: draft.source)
        guard let file = card.file() else { return }
        if Self.showsCardPreview {
            preview = SharedCard(file: file)
        } else {
            shared = SharedCard(file: file)
        }
    }
}

private struct SharedCard: Identifiable {
    let id = UUID()
    let file: URL
}

/// The shared card shown as it was written, for UI test screenshots only.
private struct CardPreview: View {
    let card: SharedCard
    var onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image = UIImage(contentsOfFile: card.file.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(Space.xl)
                    .accessibilityIdentifier("sharePanel.cardPreview")
            }
        }
        .onTapGesture(perform: onClose)
    }
}

/// A crop corner: two short strokes meeting at the handle's centre.
private struct HandleShape: Shape {
    var leading: Bool
    var top: Bool
    var length: CGFloat

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let dx: CGFloat = leading ? length : -length, dy: CGFloat = top ? length : -length
        var p = Path()
        p.move(to: CGPoint(x: c.x + dx, y: c.y))
        p.addLine(to: c)
        p.addLine(to: CGPoint(x: c.x, y: c.y + dy))
        return p
    }
}

/// The system share sheet for the card; closes the crop screen once shared.
struct SharePanelActivity: UIViewControllerRepresentable {
    let items: [Any]
    var onFinish: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in onFinish(completed) }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
