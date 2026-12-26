import SwiftUI
import UIKit
import MangaCore

/// A highlight's card over the page, from Highlight in the text menu or a
/// tap on a mark: the five colours, the note, Copy and Remove (with Undo).
/// Glass at the bottom, as wide as the bars, like a footnote's card. A tap
/// outside, Escape or a swipe down closes it and keeps the note.
struct BookHighlightCard: View {
    let highlight: BookHighlight
    /// Closes the card (the reader drops its open highlight).
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @State private var note = ""
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                Text("Highlight").font(AppFont.ui(.headline))
                Spacer(minLength: Space.s)
                Button("Copy") {
                    UIPasteboard.general.string = highlight.text
                    close()
                }
                .frame(minHeight: Size.minTarget)
                .accessibilityIdentifier("book.highlight.copy")
                Button("Remove", role: .destructive) {
                    onClose()
                    model.removeBookHighlight(highlight)
                }
                .frame(minHeight: Size.minTarget)
                .accessibilityIdentifier("book.highlight.remove")
            }
            .font(AppFont.ui(.subheadline, weight: .semibold))
            HStack(spacing: Space.xs) {
                ForEach(BookHighlightColor.allCases, id: \.self) { color in
                    swatch(color)
                }
            }
            TextField("Add a Note", text: $note, axis: .vertical)
                .lineLimit(1...4) // full-text: editable field, scrolls
                .font(SettingsFieldFont.text)
                .focused($editing)
                .characterLimit(.bookmarkNote, text: $note, identifier: "book.highlight.note")
                .onSubmit { save() }
                // While it's typed in, the reader doesn't get the key.
                .onKeyPress(.escape) {
                    close()
                    return .handled
                }
                .accessibilityIdentifier("book.highlight.note")
        }
        .padding(.horizontal, Space.l)
        .padding(.bottom, Space.l)
        .padding(.top, Space.xs)
        // Inside the glass, as on the note card: on the glass view itself,
        // in the slot's glass group, dragging down stopped closing it.
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height > 60 { close() } })
        .glassChrome(in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .modifier(ReaderBarSideInset())
        .accessibilityAction(.escape) { close() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.highlight")
        .onAppear {
            note = highlight.note
            model.openNotes[highlight.id] = { save() }
        }
        .onDisappear {
            save()
            model.openNotes[highlight.id] = nil
        }
    }

    private func swatch(_ color: BookHighlightColor) -> some View {
        let picked = color == highlight.color
        return Button {
            var changed = highlight
            changed.color = color
            changed.note = note
            model.setBookHighlight(changed)
        } label: {
            Circle()
                .fill(color.swatch)
                .frame(width: 28, height: 28)
                .overlay(Circle().strokeBorder(.white, lineWidth: picked ? 3 : 0))
                .frame(width: Size.minTarget, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.title)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("book.highlight.color.\(color.rawValue)")
    }

    /// Keeps the note as typed (a blank note is none).
    private func save() {
        guard let current = model.bookHighlights(for: highlight.series.ref, chapterID: highlight.chapterID)
            .first(where: { $0.id == highlight.id }),
              current.note != note else { return }
        var changed = current
        changed.note = note
        model.setBookHighlight(changed)
    }

    private func close() {
        save()
        onClose()
    }
}
