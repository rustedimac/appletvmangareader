#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// A small dialog with one field: what it's for, the field with the cursor in it,
/// Cancel and the action. A system alert puts the buttons over each other when
/// it has a field.
struct MacFieldDialog: View {
    let title: String
    var subject: String?
    var message: String?
    let prompt: String
    /// In the field at first.
    var start = ""
    /// A note: a few lines, where Return makes a new one. Closed by anything but
    /// Cancel (the app locks, someone else is picked) it's kept.
    var isNote = false
    let action: String
    /// Prefix of the accessibility identifiers.
    let identifier: String
    var canAct: (String) -> Bool = { _ in true }
    /// Asked first, with the button's word for yes.
    var question: (String) -> (text: String, yes: String)? = { _ in nil }
    let act: (String) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTyping: Bool
    // Its own: from the reader's options, what the page under it keeps didn't
    // reach a second dialog.
    @State private var text = ""
    /// The text `question` was asked about.
    @State private var asked: String?
    @State private var isAnswered = false
    /// This one in `AppModel.openNotes`.
    @State private var openID = UUID()

    var body: some View {
        let question = asked == text ? question(text) : nil
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).font(AppFont.ui(.headline))
                if let subject { Text(subject).rowLines(2) }
            }
            field
                .textFieldStyle(.plain)
                .padding(.horizontal, Space.s)
                .padding(.vertical, Space.xs)
                .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: Radius.small))
                .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color(uiColor: .separator)) } // chrome-ok: a text field's edge
                .focused($isTyping)
                // In the field neither key reaches its button.
                .onSubmit(confirm)
                .onKeyPress(.escape) {
                    cancel()
                    return .handled
                }
                .accessibilityIdentifier("\(identifier).field")
            if let message = question?.text ?? message {
                Text(message).font(TextStyle.detail).foregroundStyle(Color(uiColor: .supportingLabel))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Space.s) {
                Spacer(minLength: 0)
                Button(role: .cancel, action: cancel) {
                    Text("Cancel")
                        .padding(.horizontal, Space.l)
                        .padding(.vertical, Space.s)
                        .background(Color(uiColor: .secondarySystemFill), in: Capsule())
                        .hoverFill(Capsule())
                        .contentShape(Capsule())
                }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("\(identifier).cancel")
                Button(question?.yes ?? action, action: confirm)
                    .filledButtonStyle()
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAct(text))
                    .accessibilityIdentifier("\(identifier).confirm")
            }
        }
        .padding(Space.l)
        .frame(width: 360)
        .presentationSizing(.fitted)
        .interactiveDismissDisabled() // Escape is Cancel's
        .onAppear {
            text = start
            isTyping = true
            if isNote { model.openNotes[openID] = keep }
        }
        .onDisappear {
            keep()
            model.openNotes[openID] = nil
        }
    }

    private func cancel() {
        isAnswered = true
        dismiss()
    }

    private func keep() {
        guard isNote, !isAnswered else { return }
        isAnswered = true
        act(text)
    }

    @ViewBuilder private var field: some View {
        if isNote {
            TextField(prompt, text: $text, axis: .vertical)
                .font(SettingsFieldFont.text)
                .lineLimit(3...8) // full-text: editable field, scrolls
                .characterLimit(.bookmarkNote, text: $text, identifier: "\(identifier).field")
        } else {
            TextField(prompt, text: $text)
                .font(SettingsFieldFont.text)
        }
    }

    private func confirm() {
        guard canAct(text) else { return }
        if asked != text, question(text) != nil {
            asked = text
            // Return took the cursor out: the next one answers.
            return DispatchQueue.main.async { isTyping = true }
        }
        isAnswered = true
        act(text)
        dismiss()
    }
}
#endif
