import SwiftUI
#if os(iOS)
import UIKit
#endif

// Cut-off text always has a way to the whole of it, on every screen
// (John, 2026-12-08: "when something got cut short, there should always
// be a way to see the full info on any screen"). One pattern, per platform
// (docs/DESIGN_GUIDE.md, "Cut-off text"):
//
// - iPhone and iPad: long press. A row, card, poster or label whose text
//   can be cut has a long-press menu whose title is the whole text, with
//   Copy Text under it, which copies only the first line (the name). A
//   view that already has a long-press menu puts `FullTextSection` first
//   in it; one that has none gets `.fullTextMenu(...)`.
// - Apple TV: focus. Text inside something focusable uses
//   `.fullTextOnFocus(n)` in place of `.lineLimit(n)`: cut to n lines,
//   whole while it has focus. Information text isn't focusable on tvOS
//   ("Information isn't focusable"), so it wraps rather than cutting:
//   `.fullTextWraps(n)`.
// - Long passages (a synopsis, a collection summary): `ExpandableText`.
// - A poster, card or row that opens a page where the text is whole (the
//   series page title) needs nothing more on Apple TV.
//
// `tools/check_full_text.py` makes every `.lineLimit(` say which of these
// it relies on, with a `// full-text:` note on the line or the one above.

/// The whole text, as the first section of a long-press menu (iPhone and
/// iPad): its title is the text, wrapped, and Copy Text copies its first
/// line. Nothing on Apple TV, where focus shows the text instead.
struct FullTextSection: View {
    let text: String
    private var copy: String?

    /// Empty and nil parts are left out; the rest go on their own lines.
    /// `copy` is what Copy Text copies, when not the first line.
    init(_ parts: String?..., copy: String? = nil) {
        text = FullText.join(parts)
        self.copy = copy
    }

    init(lines: [String?]) {
        text = FullText.join(lines)
    }

    /// Only the first line, the name: never the detail lines under it
    /// (server, place, status). John, 2026-12-20.
    private var copied: String { copy ?? String(text.prefix { $0 != "\n" }) }

    var body: some View {
        #if os(iOS)
        if !text.isEmpty {
            Section(text) {
                Button {
                    UIPasteboard.general.string = copied
                } label: {
                    // "Copy Text", not "Copy": iOS 27 adds Ask Siri to menus with a plain Copy.
                    Label("Copy Text", panelImage: "doc.on.doc")
                }
                .accessibilityIdentifier("fullText.copy")
            }
        }
        #endif
    }
}

enum FullText {
    /// The non-empty parts, one per line.
    static func join(_ parts: [String?]) -> String {
        parts.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}

extension View {
    /// A long-press menu that shows the whole text (iPhone and iPad), for a
    /// view with no long-press menu of its own. Nothing on Apple TV.
    func fullTextMenu(_ parts: String?...) -> some View {
        modifier(FullTextMenu(text: FullText.join(parts)))
    }

    /// `.lineLimit(lines)`, except on Apple TV while the nearest focusable
    /// view (the row's button) has focus: then the whole text shows.
    func fullTextOnFocus(_ lines: Int) -> some View {
        modifier(FocusLineLimit(lines: lines))
    }

    /// `.lineLimit(lines)` on iPhone and iPad (pair it with a long-press
    /// menu), never cut on Apple TV: information text there can't take
    /// focus, so it wraps instead.
    func fullTextWraps(_ lines: Int) -> some View {
        #if os(tvOS)
        fixedSize(horizontal: false, vertical: true)
        #else
        lineLimit(lines) // full-text: the caller's long-press menu
        #endif
    }
}

private struct FullTextMenu: ViewModifier {
    let text: String

    func body(content: Content) -> some View {
        #if os(iOS)
        if text.isEmpty {
            content
        } else {
            content.contextMenu { FullTextSection(text) }
        }
        #else
        content
        #endif
    }
}

private struct FocusLineLimit: ViewModifier {
    let lines: Int
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        #if os(tvOS)
        content.lineLimit(isFocused ? nil : lines) // full-text: focus
        #else
        content.lineLimit(lines) // full-text: the caller's long-press menu
        #endif
    }
}
