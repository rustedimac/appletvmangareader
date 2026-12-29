import SwiftUI
import UIKit
import MangaCore

/// What a hold on book text picked: the lines tinted, and once the finger
/// lifts, a small glass menu above them (below when they're near the top):
/// Highlight (opens the mark's card), Copy, Look Up (the app's own panel,
/// as from the Word List) and Share. A tap anywhere else,
/// a page turn or a new hold drops the pick.
struct BookSelectionOverlay: View {
    let session: BookReaderSession
    let selection: BookTextSelection
    /// The reader's size.
    let size: CGSize
    /// Half the menu's width, measured, to keep it on screen.
    @State private var menuHalfWidth: CGFloat = 120

    var body: some View {
        ZStack {
            ForEach(Array(selection.rects.enumerated()), id: \.offset) { _, rect in
                Rectangle()
                    .fill(Color.accentColor.opacity(0.3))
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            // On the Mac a right-click has these (`MacPageMenu`).
            if !session.isSelectingText, !Platform.isMac {
                menu
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width / 2 } action: { menuHalfWidth = $0 }
                    .position(menuCenter)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: session.isSelectingText)
        #if targetEnvironment(macCatalyst)
        .macWordCard(isPresented: asksLookUp, at: selection.bounds) {
            if let text = session.textLookUp { MacFittedCard { BookLookupSheet(text: text) } }
        }
        #else
        .sheet(isPresented: asksLookUp) {
            if let text = session.textLookUp { BookLookupSheet(text: text) }
        }
        #endif
    }

    private var asksLookUp: Binding<Bool> {
        Binding(get: { session.textLookUp != nil }, set: { if !$0 { session.textLookUp = nil } })
    }

    private var menu: some View {
        HStack(spacing: 0) {
            if selection.start != nil {
                button("Highlight", id: "book.selection.highlight") { session.highlightSelection() }
                Divider().frame(height: Size.minTarget / 2)
            }
            button("Copy", id: "book.selection.copy") {
                UIPasteboard.general.string = selection.text
                session.clearTextSelection()
            }
            Divider().frame(height: Size.minTarget / 2)
            button("Look Up", id: "book.selection.lookUp") { session.textLookUp = selection.text }
            Divider().frame(height: Size.minTarget / 2)
            ShareLink(item: selection.text) { label("Share") }
                .buttonStyle(.plain)
                .accessibilityIdentifier("book.selection.share")
        }
        .font(AppFont.ui(.subheadline, weight: .semibold))
        .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
        .readerPlate(in: Capsule())
        .glassChrome(in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.selection.menu")
    }

    private func button(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { label(title) }
            .buttonStyle(.plain)
            .accessibilityIdentifier(id)
    }

    private func label(_ title: String) -> some View {
        Text(title)
            .padding(.horizontal, Space.m)
            .frame(minHeight: Size.minTarget)
            .contentShape(Rectangle())
    }

    /// Above the pick, or below it when there's no room; kept on screen.
    private var menuCenter: CGPoint {
        let bounds = selection.bounds
        let half = Size.minTarget / 2
        let gap = Space.s + half
        let above = bounds.minY - gap
        let y = above - half > Space.xl ? above : bounds.maxY + gap
        let edge = menuHalfWidth + Space.s
        let x = min(max(bounds.midX, edge), max(edge, size.width - edge))
        return CGPoint(x: x, y: min(y, size.height - Space.xl - half))
    }
}

/// Look Up on book text: the panel the image readers and the Word List
/// use (readings, translation, Add to Word List), in a sheet. PDF text
/// uses it too (`PDFSelectionOverlay`).
struct BookLookupSheet: View {
    let text: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var lookup: LookupSession?
    @State private var dictionary = LookupModel.shared

    var body: some View {
        Group {
            if let lookup {
                LookupPanel(lookup: lookup, onClose: Platform.isMac ? nil : { dismiss() })
            } else {
                Color.clear
            }
        }
        .background(Color(.systemGroupedBackground))
        .presentationDetents([.medium, .large]) // sheet-ok: Look Up on book text, as the Word List's
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("book.selection.lookUpPanel")
        .task {
            let session = LookupSession.ofBook(model)
            session.show(text: text)
            lookup = session
        }
        // The dictionary finished downloading from the panel's prompt.
        .onChange(of: dictionary.isReady) { _, ready in
            if ready, let lookup, lookup.selection == nil { lookup.show(text: text) }
        }
        .onDisappear { lookup?.dismiss() }
    }
}

extension LookupSession {
    /// For text picked in a book.
    static func ofBook(_ model: AppModel) -> LookupSession {
        let session = LookupSession(isGuest: model.isGuest)
        session.languageSetting = model.defaultReaderSettings.lookUpLanguage
        session.onChooseLanguage = { [model] language in
            model.setDefaultReaderSettings(model.defaultReaderSettings.with(\.lookUpLanguage, language))
        }
        return session
    }
}
