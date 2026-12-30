import SwiftUI
import MangaCore

/// The open chapter's annotation layers (docs/ANNOTATIONS.md), pushed from
/// the Layers row of the reader options on iPhone and iPad.
///
/// Top layer first, as in drawing apps (later layers draw on top). Each row
/// has an eye that shows or hides the layer and a checkmark on the active
/// layer, the one new ink goes to; a tap on a row makes it active. Swipe a
/// row, or touch and hold it, to rename or delete it. Below: Add Layer (up
/// to `AnnotationBook.layerLimit`), Export Annotated Pages (a PDF of every
/// page with ink on a shown layer, through the share sheet) and Clear This
/// Page for the active layer on the spread on screen. Deleting and clearing
/// ask first: neither can be undone.
///
/// Every change goes through `ReaderAnnotations`, which saves waiting ink
/// first and reloads the overlays. Settings apply as they change, so there
/// is no Save button anywhere (docs/DESIGN_GUIDE.md).
struct ReaderLayersPage: View {
    let annotations: ReaderAnnotations
    let session: ReaderSession

    /// The layer whose name page is open.
    @State private var renaming: LayerID?
    /// The layer waiting for its delete confirmation.
    @State private var deleting: AnnotationLayer?
    @State private var confirmsClear = false
    /// Export Annotated Pages: where it is, and the finished PDF to share.
    @State private var export: ExportState = .idle
    @State private var exported: ExportedFile?
    /// The newest export's file name: the Export button's accessibility
    /// value, so UI tests can check the PDF without reading the share sheet.
    @State private var lastExportName: String?
    @Environment(\.imagePipeline) private var pipeline
    /// One width for "eye" and "eye.slash", so the names line up; grows
    /// with the text size.
    @ScaledMetric(relativeTo: .body) private var eyeWidth: CGFloat = 28

    struct LayerID: Identifiable, Hashable {
        let id: UUID
    }

    /// `.secondary`; on the Mac a footer dims that a second time, to 2.3:1.
    static let footer = Platform.isMac ? AnyShapeStyle(Color(uiColor: .supportingLabel)) : AnyShapeStyle(.secondary)

    /// The spread on screen: what Clear This Page erases.
    private var pages: [Int] { session.visiblePages }

    var body: some View {
        // Read so the page follows every layer change.
        let _ = annotations.revision
        let layers = annotations.layers
        List {
            Section {
                if layers.isEmpty {
                    Text("No layers yet. Your first stroke makes Layer 1, or add one below.")
                        .foregroundStyle(Self.footer)
                        .accessibilityIdentifier("reader.layers.empty")
                }
                // Top layer first.
                ForEach(Array(layers.enumerated()).reversed(), id: \.element.id) { index, layer in
                    row(layer, index: index)
                }
                // Under every layer: the page itself. Hidden only until the
                // page turns; it can't be renamed, deleted or made active.
                pageRow
            } footer: {
                if !layers.isEmpty {
                    Text(annotations.showsAnnotations
                         ? "New ink goes to the checked layer. Higher layers draw on top."
                         : "Show Annotations is off, so no layer is on the page. Drawing turns it back on.")
                        .font(TextStyle.fineDetail)
                        .foregroundStyle(ReaderLayersPage.footer)
                        .accessibilityIdentifier("reader.layers.footer")
                }
            }

            Section {
                Button("Add Layer") { annotations.addLayer() }
                    .disabled(!annotations.canAddLayer)
                    .accessibilityIdentifier("reader.layers.add")
            } footer: {
                Text("Up to \(AnnotationBook.layerLimit) layers.")
                    .font(TextStyle.fineDetail)
                    .foregroundStyle(ReaderLayersPage.footer)
                    .accessibilityIdentifier("reader.layers.limit")
            }

            exportSection

            if let active = annotations.session?.book.activeLayer {
                Section {
                    Button(clearTitle, role: .destructive) { confirmsClear = true }
                        .disabled(!annotations.activeLayerHasInk(on: pages))
                        .accessibilityIdentifier("reader.layers.clearPage")
                } footer: {
                    Text("Erases \(active.name) on \(pageLabel). Other layers and pages keep their ink.")
                        .font(TextStyle.fineDetail)
                        .foregroundStyle(ReaderLayersPage.footer)
                }
            }

            Section {
                Button("Show Annotation Gestures") { annotations.showsDemo = true }
                    .accessibilityIdentifier("reader.layers.gestures")
            }
        }
        .readerMenuPageBackground()
        .navigationTitle("Layers")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $renaming) { layer in
            ReaderLayerNamePage(annotations: annotations, layerID: layer.id)
        }
        .alert(deleting.map { "Delete “\($0.name)”?" } ?? "",
               isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { layer in
            Button("Delete Layer", role: .destructive) { annotations.deleteLayer(layer.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its ink on every page of this chapter is deleted. This can't be undone.")
        }
        .returnCancels(deleting != nil || confirmsClear)
        .alert("\(clearTitle)?", isPresented: $confirmsClear) {
            Button(pages.count > 1 ? "Clear Pages" : "Clear Page", role: .destructive) {
                annotations.clearActiveLayer(pages: pages)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(annotations.layersSummary) on \(pageLabel) is erased. This can't be undone.")
        }
        .sheet(item: $exported) { file in
            ActivitySheet(items: [file.url])
                .presentationDetents([.medium, .large]) // sheet-ok: the share sheet draws its own header; a tap outside still closes it
        }
        .accessibilityIdentifier("reader.layers")
    }

    // MARK: Export

    enum ExportState: Equatable {
        case idle
        /// Loading and drawing page `done + 1` of `total`.
        case working(done: Int, total: Int)
        case failed(page: Int)
    }

    struct ExportedFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    /// Pages with ink on a shown layer, in book order.
    private var exportPages: [Int] { annotations.pagesWithVisibleInk.sorted() }

    private var exportSection: some View {
        let pages = exportPages
        let working: Bool = if case .working = export { true } else { false }
        return Section {
            Button {
                Task { await exportPDF(pages) }
            } label: {
                HStack(spacing: Space.s) {
                    Text("Export Annotated Pages")
                    Spacer(minLength: 0)
                    if working {
                        ProgressView()
                            .accessibilityHidden(true)
                    }
                }
            }
            .disabled(working || pages.isEmpty)
            .accessibilityValue(lastExportName ?? "")
            .accessibilityIdentifier("reader.layers.export")
        } footer: {
            Text(exportFooter(pages))
                .font(TextStyle.fineDetail)
                .foregroundStyle(ReaderLayersPage.footer)
                .accessibilityIdentifier("reader.layers.export.footer")
        }
    }

    private func exportFooter(_ pages: [Int]) -> String {
        switch export {
        case .working(let done, let total):
            return "Loading page \(done + 1) of \(total)…"
        case .failed(let page):
            return "Couldn't load page \(page + 1), so nothing was exported. Try again."
        case .idle:
            if pages.isEmpty { return "Nothing to export yet: no shown layer has ink in this chapter." }
            let count = pages.count == 1 ? "the page" : "the \(pages.count) pages"
            return "A PDF of \(count) with ink, each with its shown layers on top."
        }
    }

    /// Loads each page through the reader's pipeline at sharing size,
    /// draws its shown layers on it and writes one PDF page per book page.
    private func exportPDF(_ pages: [Int]) async {
        guard !pages.isEmpty else { return }
        let images = PageImages(pipeline: pipeline, server: session.server,
                                targetSize: CGSize(width: 2048, height: 2048))
        var rendered: [UIImage] = []
        for (done, page) in pages.enumerated() {
            export = .working(done: done, total: pages.count)
            guard let url = session.page(page)?.url, let loaded = try? await images.load(url) else {
                export = .failed(page: page)
                return
            }
            rendered.append(AnnotatedPageRenderer.image(page: loaded.cgImage,
                                                        drawings: annotations.visibleDrawings(page: page)))
        }
        let book = annotations.session?.book
        let name = AnnotationExport.fileName(seriesTitle: book?.seriesTitle ?? session.series.title,
                                             chapterTitle: book?.chapterTitle ?? session.chapter.title)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AnnotationExport", isDirectory: true)
        // Only the newest export is kept.
        try? FileManager.default.removeItem(at: folder)
        let file = folder.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try AnnotatedPageRenderer.writePDF(rendered, to: file)
        } catch {
            export = .failed(page: pages.last ?? 0)
            return
        }
        export = .idle
        lastExportName = name
        exported = ExportedFile(url: file)
    }

    private var clearTitle: String { pages.count > 1 ? "Clear These Pages" : "Clear This Page" }

    /// "page 3", "pages 2–3".
    private var pageLabel: String {
        guard let first = pages.first else { return "this page" }
        if pages.count > 1, let last = pages.last { return "pages \(first + 1)–\(last + 1)" }
        return "page \(first + 1)"
    }

    /// The page's own row: the same eye as the layers, then "Page".
    private var pageRow: some View {
        let shown = !annotations.hidesPage
        return HStack(spacing: Space.m) {
            Button {
                annotations.hidesPage.toggle()
            } label: {
                Image(panelName: shown ? "eye" : "eye.slash")
                    .foregroundStyle(shown ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: eyeWidth, alignment: .leading)
                    .tallTarget()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(shown ? "Hide Page" : "Show Page")
            .accessibilityValue(shown ? "Shown" : "Hidden")
            .accessibilityIdentifier("reader.layers.page")
            VStack(alignment: .leading, spacing: 0) {
                Text("Page")
                    .foregroundStyle(shown ? .primary : .secondary)
                if !shown {
                    Text("Shows again when the page turns.")
                        .font(AppFont.ui(.caption))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
        }
    }

    /// Eye, name, checkmark. The eye and the name are separate targets, so
    /// hiding a layer doesn't also make it active.
    private func row(_ layer: AnnotationLayer, index: Int) -> some View {
        let isActive = layer.id == annotations.activeLayerID
        return HStack(spacing: Space.m) {
            Button {
                annotations.setLayer(layer.id, visible: !layer.isVisible)
            } label: {
                Image(panelName: layer.isVisible ? "eye" : "eye.slash")
                    .foregroundStyle(layer.isVisible ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .frame(width: eyeWidth, alignment: .leading)
                    .tallTarget()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(layer.isVisible ? "Hide \(layer.name)" : "Show \(layer.name)")
            .accessibilityValue(layer.isVisible ? "visible" : "hidden")
            .accessibilityIdentifier("reader.layers.visibility.\(index)")

            Button {
                annotations.setActiveLayer(layer.id)
            } label: {
                HStack(spacing: Space.s) {
                    Text(layer.name)
                        .lineLimit(1) // full-text: long-press menu
                        .foregroundStyle(layer.isVisible ? .primary : .secondary)
                    Spacer(minLength: 0)
                    if isActive {
                        Image(panelName: "checkmark")
                            .font(AppFont.ui(.body, weight: .semibold))
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                    }
                }
                .tallTarget()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(layer.name)
            .accessibilityValue(isActive ? "active" : "")
            .accessibilityAddTraits(isActive ? .isSelected : [])
            .accessibilityIdentifier("reader.layers.layer.\(index)")
            #if targetEnvironment(macCatalyst)
            .help(layer.name) // the row has a menu
            #else
            .fullTextMenu(layer.name)
            #endif
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // No destructive role: that removes the row before the
            // confirmation has been answered.
            Button { deleting = layer } label: { Label("Delete", panelImage: "trash") }
                .tint(.red)
                .accessibilityIdentifier("reader.layers.delete.\(index)")
            Button { renaming = LayerID(id: layer.id) } label: { Label("Rename", panelImage: "pencil") }
                .tint(.gray)
                .accessibilityIdentifier("reader.layers.rename.\(index)")
        }
        .contextMenu {
            Button { renaming = LayerID(id: layer.id) } label: { Label("Rename", panelImage: "pencil") }
            Button(role: .destructive) { deleting = layer } label: { Label("Delete", panelImage: "trash") }
        }
    }
}

/// A layer's name, pushed from the layers page. Applies as you type (an
/// empty name keeps the old one) and stops at `AnnotationLayer.nameLimit`
/// with the app's character counter (`TextLimit.layerName`).
struct ReaderLayerNamePage: View {
    let annotations: ReaderAnnotations
    let layerID: UUID

    @State private var name = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { dismiss() }
                    .accessibilityIdentifier("reader.layers.name")
                    .characterLimit(.layerName, text: $name, identifier: "reader.layers.name")
                    .settingsTextFieldRow()
            } footer: {
                Text("Up to \(AnnotationLayer.nameLimit) characters. An empty name keeps the old one.")
                    .font(TextStyle.fineDetail)
                    .foregroundStyle(ReaderLayersPage.footer)
            }
        }
        .readerMenuPageBackground()
        .navigationTitle("Rename Layer")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            name = annotations.layers.first { $0.id == layerID }?.name ?? ""
            focused = true
        }
        .onChange(of: name) { _, new in annotations.renameLayer(layerID, to: new) }
    }
}

private extension View {
    /// A 44 pt tall touch target that doesn't make the list row taller.
    func tallTarget() -> some View {
        let extra = (Size.minTarget - 22) / 2
        return padding(.vertical, extra)
            .contentShape(Rectangle())
            .padding(.vertical, -extra)
    }

    /// Footers are `.secondary` by hand: the options popover sets
    /// `.foregroundStyle(.primary)` on everything inside it, which made
    /// them as bright as the rows.
    ///
    /// Pages pushed over the reader options show the options' own
    /// background: the system glass on iOS 26, else the solid grouped color.
    func readerMenuPageBackground() -> some View {
        scrollContentBackground(.hidden)
            .containerBackground(.clear, for: .navigation)
            .formRowTrailingLine() // the Mac: a click anywhere in a row
    }
}
