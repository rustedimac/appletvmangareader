import SwiftUI
import MangaCore

/// A footnote over the page, tapped from its reference: the note's text
/// in a glass card at the bottom, as wide as the bars, and Go to Note,
/// which opens it in the book with ↩ back. A tap outside, Escape or a
/// swipe down closes it.
struct BookNoteCard: View {
    let session: BookReaderSession
    let note: BookNote
    /// Taller notes scroll inside the card.
    static let maxTextHeight: CGFloat = 260
    @State private var drag: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                Text("Note").font(AppFont.ui(.headline))
                Spacer(minLength: Space.s)
                Button("Go to Note") {
                    Task { await session.go(toSection: note.section, anchor: note.anchor) }
                }
                .font(AppFont.ui(.subheadline, weight: .semibold))
                .frame(minHeight: Size.minTarget)
                .accessibilityIdentifier("book.note.go")
            }
            ViewThatFits(in: .vertical) {
                noteText
                ScrollView { noteText }
            }
            .frame(maxHeight: Self.maxTextHeight)
        }
        .padding(.horizontal, Space.l)
        .padding(.bottom, Space.l)
        .padding(.top, Space.xs)
        // Inside the glass: on the glass view itself, in the slot's glass
        // group, dragging the card down stopped closing it (2026-12-16).
        .contentShape(Rectangle())
        .gesture(dismissDrag)
        .glassChrome(in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .modifier(ReaderBarSideInset())
        .offset(y: drag)
        .accessibilityAction(.escape) { session.note = nil }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.note")
    }

    /// Follows the finger down, like the reader's panels, and closes the
    /// card past 60 pt or on a flick.
    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { drag = max(0, $0.translation.height) }
            .onEnded {
                if $0.translation.height > 60 || $0.predictedEndTranslation.height > 220 {
                    session.note = nil
                } else {
                    withAnimation(.spring(duration: 0.25, bounce: 0)) { drag = 0 }
                }
            }
    }

    private var noteText: some View {
        Text(note.text)
            .font(AppFont.ui(.body))
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .accessibilityIdentifier("book.note.text")
    }
}
