import SwiftUI
import MangaCore

/// The quick layer panel, from the Layers button on Apple's tool picker
/// (John, 2026-12-05): the layers top
/// first, each with its eye (hide or show) and a tap to draw on it (the
/// active one checked), then the manga page itself, which can be hidden
/// for tracing (back on the next page), then Add Layer and the full
/// layers page.
struct AnnotationLayersPanel: View {
    let annotations: ReaderAnnotations
    let dismiss: () -> Void

    private static let eyeWidth: CGFloat = 28
    static let width: CGFloat = 260

    var body: some View {
        let _ = annotations.revision
        let layers = annotations.layers
        VStack(alignment: .leading, spacing: 0) {
            Text("Layers")
                .font(AppFont.ui(.headline))
                .padding(.bottom, Space.s)
            if layers.isEmpty {
                Text("Your first stroke makes Layer 1.")
                    .font(AppFont.ui(.footnote))
                    .foregroundStyle(.secondary)
                    .frame(minHeight: Size.minTarget, alignment: .leading)
            }
            ForEach(layers.reversed()) { layer in
                layerRow(layer)
            }
            pageRow
            Divider()
                .padding(.vertical, Space.xs)
            Button {
                annotations.addLayer()
            } label: {
                Label("Add Layer", panelImage: "plus")
                    .frame(maxWidth: .infinity, minHeight: Size.minTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(annotations.canAddLayer ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .disabled(!annotations.canAddLayer)
            .accessibilityIdentifier("reader.annotations.addLayer")
            Button {
                dismiss()
                // After the popover has gone: on iPad the options can't
                // present while it is still dismissing.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    annotations.layersPageRequested = true
                }
            } label: {
                Label("Layers…", panelImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity, minHeight: Size.minTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .accessibilityLabel("Layers…")
        }
        .padding(Space.l)
        .frame(width: Self.width)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.annotations.layersPanel")
    }

    private func eye(shown: Bool, label: String, id: String, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            Image(panelName: shown ? "eye" : "eye.slash")
                .foregroundStyle(shown ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: Self.eyeWidth, height: Size.minTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shown ? "Hide \(label)" : "Show \(label)")
        .accessibilityValue(shown ? "Shown" : "Hidden")
        .accessibilityIdentifier(id)
    }

    private func layerRow(_ layer: AnnotationLayer) -> some View {
        let active = annotations.activeLayerID == layer.id
        return HStack(spacing: Space.s) {
            eye(shown: layer.isVisible, label: layer.name, id: "reader.annotations.layerEye.\(layer.name)") {
                annotations.setLayer(layer.id, visible: !layer.isVisible)
            }
            Button {
                annotations.setActiveLayer(layer.id)
                dismiss()
            } label: {
                HStack {
                    Text(layer.name)
                        .lineLimit(1) // full-text: long-press menu
                        .foregroundStyle(layer.isVisible ? .primary : .secondary)
                    Spacer(minLength: Space.s)
                    if active {
                        Image(panelName: "checkmark")
                            .font(AppFont.ui(.body, weight: .semibold))
                            .foregroundStyle(.tint)
                    }
                }
                .frame(minHeight: Size.minTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(layer.name)
            .accessibilityAddTraits(active ? .isSelected : [])
            .fullTextMenu(layer.name)
        }
    }

    /// The manga page: hidden shows plain paper under the ink, until the
    /// next page (`ReaderAnnotations.hidesPage`).
    private var pageRow: some View {
        let shown = !annotations.hidesPage
        return HStack(spacing: Space.s) {
            eye(shown: shown, label: "Page", id: "reader.annotations.pageEye") {
                annotations.hidesPage.toggle()
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("Page")
                    .foregroundStyle(shown ? .primary : .secondary)
                if !shown {
                    Text("Back on the next page")
                        .font(AppFont.ui(.footnote))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: Size.minTarget, alignment: .leading)
        }
    }
}
