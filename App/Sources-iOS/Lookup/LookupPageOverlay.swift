import SwiftUI
import MangaCore

/// Sits over one page in the readers (docs/LOOKUP.md). It takes no touches:
/// taps turn pages as always, and a hold on text opens Look Up
/// (`ReaderPageMenu`, `LookupSession.spot(atScreen:)`). Nothing on the page
/// is read ahead and nothing is drawn (John, 2026-12-01 and 2026-12-02:
/// Look Up is there on demand, like text selection in Photos): a hold reads
/// the text under the finger, the bubble fills in, and once Look Up opens,
/// the selected bubble and word show.
struct LookupPageOverlay: View {
    let lookup: LookupSession
    /// The page's identity (its image address).
    let page: String
    /// The frame the page (or its half) is drawn in, in points.
    let size: CGSize
    var crop: CropInsets = .zero
    var half: PageHalf? = nil
    /// The paged reader reports where the page is on screen for hit-testing
    /// a hold; the vertical reader finds it from UIKit (`WebtoonStripController`).
    var reportsPlacement = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Extra points around a bubble that still count as a hold on it.
    static let slop: CGFloat = 6

    private var key: String { "\(page)#\(half?.rawValue ?? "")" }

    var body: some View {
        let placement = InkPlacement(frame: Extent(width: Double(size.width), height: Double(size.height)), crop: crop, half: half)
        ZStack(alignment: .topLeading) {
            pdfHighlights(placement)
            spokenMarks(placement)
            pressHighlight(placement)
            highlights(placement)
            // VoiceOver only (the page is read whole while it runs): each
            // bubble is an element that looks up its words.
            ForEach(lookup.texts[page]?.bubbles ?? []) { bubble in
                let rect = Self.rect(bubble.box, placement)
                Color.clear
                    .frame(width: rect.width, height: rect.height)
                    .accessibilityElement()
                    .accessibilityLabel(bubble.text)
                    .accessibilityHint("Looks up the words")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction {
                        lookup.select(page: page, bubble: bubble, x: 0, y: 0, frame: nil)
                    }
                    .accessibilityIdentifier("reader.lookup.bubble.\(bubble.id)")
                    .offset(x: rect.minX, y: rect.minY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
            if reportsPlacement { lookup.place(page: page, key: key, frame: frame, size: size, crop: crop, half: half) }
        }
        .onDisappear { lookup.unplace(key: key) }
    }

    /// A PDF page's saved highlights, under the words like a marker pen.
    private func pdfHighlights(_ placement: InkPlacement) -> some View {
        ForEach(Array((lookup.pdfMarks[page] ?? []).enumerated()), id: \.offset) { _, mark in
            ForEach(Array(mark.boxes.enumerated()), id: \.offset) { _, box in
                let line = Self.rect(box, placement)
                Rectangle()
                    .fill(mark.color.swatch.opacity(0.45))
                    .blendMode(.multiply)
                    .frame(width: line.width, height: line.height)
                    .offset(x: line.minX, y: line.minY)
                    .accessibilityHidden(true)
            }
        }
    }

    /// The sentence and word Read Aloud says, as strong as on a light book
    /// page (`BookWebSection`'s read layer).
    private func spokenMarks(_ placement: InkPlacement) -> some View {
        ForEach(Array((lookup.spokenMarks[page] ?? []).enumerated()), id: \.offset) { _, mark in
            ForEach(Array(mark.boxes.enumerated()), id: \.offset) { _, box in
                let line = Self.rect(box, placement)
                Rectangle()
                    .fill(Color.accentColor.opacity(mark.isWord ? 0.36 : 0.22))
                    .blendMode(.multiply)
                    .frame(width: line.width, height: line.height)
                    .offset(x: line.minX, y: line.minY)
                    .accessibilityHidden(true)
            }
        }
        // The page is paper in Dark Mode too.
        .environment(\.colorScheme, .light)
    }

    /// The held bubble fills in over the hold's length, so it's clear what
    /// will be looked up and when.
    @ViewBuilder
    private func pressHighlight(_ placement: InkPlacement) -> some View {
        if let pressing = lookup.pressing, pressing.page == page {
            let rect = Self.rect(pressing.bubble.box, placement).insetBy(dx: -Space.xs, dy: -Space.xs)
            LookupPressFill(duration: lookup.pressDuration, start: lookup.pressStart, reduceMotion: reduceMotion)
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func highlights(_ placement: InkPlacement) -> some View {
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
            // Hold then drag: the characters the finger covers, lightly, while
            // the word the card shows is marked in full below.
            if let dragged = selection.dragged, dragged != lookup.selectedRange {
                ForEach(Array(selection.bubble.boxes(forCharacters: dragged).enumerated()), id: \.offset) { _, box in
                    let run = Self.rect(box, placement)
                    Rectangle()
                        .fill(Color.yellow.opacity(0.2))
                        .blendMode(.multiply)
                        .frame(width: run.width, height: run.height)
                        .offset(x: run.minX, y: run.minY)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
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

/// The hold's progress over a bubble: a tint rising from the bottom over
/// the hold's length (a plain tint with Reduce Motion).
struct LookupPressFill: View {
    let duration: Double
    /// How full it starts (0...1): the part of the hold that passed while
    /// its text was read.
    var start: Double = 0
    let reduceMotion: Bool
    @State private var progress: Double?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: Radius.small)
                    .fill(Color.accentColor.opacity(0.12))
                Rectangle()
                    .fill(Color.accentColor.opacity(0.28))
                    .frame(height: geo.size.height * (reduceMotion ? 1 : progress ?? start))
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color.accentColor, lineWidth: 2) // chrome-ok: the held bubble, takes no touches
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            progress = start
            withAnimation(.linear(duration: duration)) { progress = 1 }
        }
    }
}
