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
        .glassChrome(in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .modifier(ReaderBarSideInset())
        .padding(.bottom, Space.s)
        .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height > 60 { session.note = nil } })
        .accessibilityAction(.escape) { session.note = nil }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.note")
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
