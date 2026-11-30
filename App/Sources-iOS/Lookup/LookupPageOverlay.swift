import SwiftUI
import MangaCore

/// Sits over one page in the readers while Look Up is on (docs/LOOKUP.md):
/// an invisible tap target over each bubble of Japanese text, and the
/// highlight of the tapped bubble and the selected word. Bubbles get no
/// decoration until one is tapped.
struct LookupPageOverlay: View {
    let lookup: LookupSession
    /// The page's identity (its image address).
    let page: String
    /// The frame the page (or its half) is drawn in, in points.
    let size: CGSize
    var crop: CropInsets = .zero
    var half: PageHalf? = nil

    /// Extra points around a bubble that still count as a tap on it.
    static let slop: CGFloat = 6

    var body: some View {
        if let text = lookup.texts[page], !text.bubbles.isEmpty {
            let placement = InkPlacement(frame: Extent(width: Double(size.width), height: Double(size.height)), crop: crop, half: half)
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    highlights(text, placement)
                    ForEach(text.bubbles) { bubble in
                        let rect = Self.rect(bubble.box, placement).insetBy(dx: -Self.slop, dy: -Self.slop)
                        Color.clear
                            .contentShape(Rectangle())
                            .frame(width: rect.width, height: rect.height)
                            .onTapGesture(coordinateSpace: .local) { point in
                                let x = (Double(rect.minX + point.x) - placement.originX) / placement.width
                                let y = (Double(rect.minY + point.y) - placement.originY) / placement.height
                                lookup.select(page: page, bubble: bubble, x: x, y: y,
                                              frame: Self.onScreen(rect, in: geo.frame(in: .global), size: size))
                            }
                            .accessibilityElement()
                            .accessibilityLabel(bubble.text)
                            .accessibilityHint("Looks up the words")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("reader.lookup.bubble.\(bubble.id)")
                            .offset(x: rect.minX, y: rect.minY)
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                // The tap targets on screen, so the reader's double-tap zoom
                // layer (above the pages) leaves them their taps.
                .preference(key: LookupBubbleFramesKey.self, value: text.bubbles.map { bubble in
                    Self.onScreen(Self.rect(bubble.box, placement).insetBy(dx: -Self.slop, dy: -Self.slop),
                                  in: geo.frame(in: .global), size: size)
                })
            }
            .frame(width: size.width, height: size.height)
        }
    }

    @ViewBuilder
    private func highlights(_ text: PageText, _ placement: InkPlacement) -> some View {
        if let selection = lookup.selection, selection.page == page {
            let bubble = Self.rect(selection.bubble.box, placement).insetBy(dx: -Space.xs, dy: -Space.xs)
            RoundedRectangle(cornerRadius: Radius.small)
                .fill(Color.accentColor.opacity(0.16))
                .overlay {
                    RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color.accentColor, lineWidth: 2) // chrome-ok: marks the tapped bubble, which takes taps
                }
                .frame(width: bubble.width, height: bubble.height)
                .offset(x: bubble.minX, y: bubble.minY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if let range = lookup.selectedRange {
                ForEach(Array(selection.bubble.boxes(forCharacters: range).enumerated()), id: \.offset) { _, box in
                    let word = Self.rect(box, placement)
                    Rectangle()
                        .fill(Color.yellow.opacity(0.45))
                        .blendMode(.multiply)
                        .frame(width: word.width, height: word.height)
                        .offset(x: word.minX, y: word.minY)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    /// A box in page fractions as a rectangle in the page's frame.
    static func rect(_ box: TextBox, _ placement: InkPlacement) -> CGRect {
        CGRect(x: box.x * placement.width + placement.originX, y: box.y * placement.height + placement.originY,
               width: box.width * placement.width, height: box.height * placement.height)
    }

    /// A rectangle in the page's frame as it sits on screen (the frame may be zoomed and panned).
    static func onScreen(_ rect: CGRect, in global: CGRect, size: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return global }
        let sx = global.width / size.width, sy = global.height / size.height
        return CGRect(x: global.minX + rect.minX * sx, y: global.minY + rect.minY * sy, width: rect.width * sx, height: rect.height * sy)
    }
}

/// The Look Up tap targets of the pages on screen, in global coordinates.
struct LookupBubbleFramesKey: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
}
