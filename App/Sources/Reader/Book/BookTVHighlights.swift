import SwiftUI
import UIKit
import MangaCore

#if os(tvOS)
/// Apple TV highlights on TextKit pages (docs/BOOKS-AND-PDF.md,
/// "Highlights"). With no finger to drag over the words, a highlight is
/// picked a sentence at a time:
///
/// - A click of Select on a page with text marks its first sentence.
/// - Left and right move the mark to the sentence before or after on the
///   page; Down takes in the next sentence too, Up lets the last one go.
/// - Select again highlights the marked words in the colour used last in
///   the chapter and opens its panel (colours, note, Remove). Words that
///   are already in a highlight open that highlight's panel instead, so a
///   highlight is changed or removed the same way.
/// - Back drops the mark, or closes the panel.
///
/// A highlight made here stays in the app: Kavita takes a highlight with
/// paths into its page, which only the web page (iPhone and iPad) can name.
struct BookHighlightPick: Equatable {
    var section: Int
    var page: Int
    /// The sentences on the page (`BookSectionLayout.sentences`).
    var sentences: [Range<Int>]
    var first = 0
    var last = 0

    /// The places marked.
    var range: Range<Int> { sentences[first].lowerBound..<sentences[last].upperBound }
}

extension BookReaderSession {
    /// A click of Select on the page: marks its first sentence.
    func startHighlightPick() {
        guard highlightPick == nil, openHighlightID == nil, !isMenuPresented,
              let (layout, page) = currentTextPage else { return }
        let sentences = layout.sentences(onPage: page)
        guard !sentences.isEmpty else {
            show(ReaderNotice(text: "No text to highlight on this page", systemImage: "highlighter"))
            return
        }
        BookReadAloud.shared.pause() // It would turn the page.
        highlightPick = BookHighlightPick(section: layout.section, page: page, sentences: sentences)
    }

    /// The marked words, as they read.
    var highlightPickText: String {
        guard let pick = highlightPick, let layout = layouts[pick.section] as? BookSectionLayout else { return "" }
        return layout.text(of: pick.range)
    }

    /// Left or right: the sentence before or after, alone.
    func moveHighlightPick(forward: Bool) {
        guard var pick = highlightPick else { return }
        let next = forward ? pick.last + 1 : pick.first - 1
        guard pick.sentences.indices.contains(next) else { return }
        (pick.first, pick.last) = (next, next)
        highlightPick = pick
    }

    /// Down takes in the next sentence; Up lets the last one go.
    func resizeHighlightPick(longer: Bool) {
        guard var pick = highlightPick else { return }
        let last = pick.last + (longer ? 1 : -1)
        guard last >= pick.first, last < pick.sentences.count else { return }
        pick.last = last
        highlightPick = pick
    }

    /// Select: highlights the marked words and opens the new highlight's
    /// panel, or the panel of the highlight they're already in.
    func confirmHighlightPick() {
        guard let pick = highlightPick, let layout = layouts[pick.section] as? BookSectionLayout else { return }
        highlightPick = nil
        let range = pick.range
        if let inside = shownHighlights(section: pick.section)
            .first(where: { $0.start <= range.lowerBound && range.upperBound <= $0.end }) {
            openHighlightID = inside.id
            return
        }
        let highlight = BookHighlight(series: series, chapterID: chapter.id, chapterTitle: chapter.title,
                                      section: pick.section, start: range.lowerBound, end: range.upperBound,
                                      text: layout.text(of: range), color: nextHighlightColor)
        model.setBookHighlight(highlight)
        openHighlightID = highlight.id
    }
}

/// What the remote does while a sentence is marked, along the bottom of
/// the page (where the position line goes).
struct BookTVHighlightHint: View {
    /// The marked words, for VoiceOver.
    let marked: String

    var body: some View {
        HStack(spacing: Space.l) {
            Label("Move", panelImage: "arrow.left.arrow.right")
            Label("Longer", panelImage: "arrow.down")
            Label("Shorter", panelImage: "arrow.up")
            Label("Select to Highlight", panelImage: "highlighter")
        }
        .bookRemoteHint()
        .padding(.bottom, 44)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityValue(marked)
        .accessibilityIdentifier("book.highlight.hint")
    }
}

extension View {
    /// The capsule along the bottom that says what the remote does.
    func bookRemoteHint() -> some View {
        font(AppFont.ui(.callout))
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
            .background(.regularMaterial, in: Capsule())
    }
}

/// A highlight's panel, sliding in from the right like a setting's
/// choices: the words, the five colours, a note and Remove. A colour
/// applies at once; Back closes it and keeps the note.
struct BookTVHighlightPanel: View {
    let session: BookReaderSession
    let highlight: BookHighlight
    @Environment(AppModel.self) private var model
    @State private var note = ""
    @FocusState private var focus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Highlight")
                .font(AppFont.ui(.headline))
                .accessibilityAddTraits(.isHeader)
            Text("\u{201C}\(highlight.text)\u{201D}")
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .lineLimit(4) // full-text: Collection > Bookmarks shows the whole passage
                .padding(.bottom, Space.xs)
                .accessibilityIdentifier("book.highlight.text")
            ForEach(BookHighlightColor.allCases, id: \.self) { color in
                let isSelected = color == highlight.color
                Button {
                    save(color: color)
                } label: {
                    HStack(spacing: Space.m) {
                        Circle()
                            .fill(color.swatch)
                            .frame(width: 28, height: 28)
                            .accessibilityHidden(true)
                        Text(color.title).lineLimit(1) // full-text: fixed label
                        Spacer(minLength: 0)
                        if isSelected {
                            Image(panelName: "checkmark")
                                .font(AppFont.ui(.body, weight: .semibold))
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.vertical, RowMetrics.textInset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .focused($focus, equals: color.rawValue)
                .accessibilityLabel(color.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("book.highlight.color.\(color.rawValue)")
            }
            TextField("Add a Note", text: $note)
                .font(SettingsFieldFont.text)
                .characterLimit(.bookmarkNote, text: $note, identifier: "book.highlight.note")
                .onSubmit { save() }
                .accessibilityIdentifier("book.highlight.note")
            Button("Remove Highlight", role: .destructive) {
                session.openHighlightID = nil
                model.removeBookHighlight(highlight)
            }
            .accessibilityIdentifier("book.highlight.remove")
            PanelFootnote("Press Menu to go back to the page.", leading: 0)
        }
        .tvFocusSection()
        .defaultFocus($focus, highlight.color.rawValue)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.highlight")
        .onAppear {
            note = highlight.note
            model.openNotes[highlight.id] = { save() }
            // tvOS drops a focus change made in the pass a view appears.
            DispatchQueue.main.async { focus = highlight.color.rawValue }
        }
        .onDisappear {
            save()
            model.openNotes[highlight.id] = nil
        }
    }

    /// Saves the note, and a colour when one is picked, while the highlight
    /// is still there (not after Remove).
    private func save(color: BookHighlightColor? = nil) {
        guard var saved = session.chapterHighlights.first(where: { $0.id == highlight.id }) else { return }
        let color = color ?? saved.color
        guard saved.color != color || saved.note != note else { return }
        saved.color = color
        saved.note = note
        model.setBookHighlight(saved)
    }
}
#endif
