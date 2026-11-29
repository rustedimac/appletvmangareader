import SwiftUI
import MangaCore

/// What happens after four digits are entered.
enum PINPadFeedback {
    case accept
    /// Clears the dots and shows this message.
    case reject(String)
}

extension PINPadFeedback {
    /// What the entry screen says after a try at the parental PIN.
    static func from(_ result: ProfileLocks.Result) -> PINPadFeedback {
        switch result {
        case .unlocked: return .accept
        case .wrong(let left):
            return .reject(left > 0 && left <= 3 ? "Wrong PIN. \(left) \(left == 1 ? "try" : "tries") left." : "Wrong PIN.")
        case .lockedOut(let seconds):
            return .reject("Too many tries. Wait \(duration(seconds)).")
        }
    }

    static func duration(_ seconds: Int) -> String {
        seconds < 60 ? "\(seconds) seconds" : "\((seconds + 59) / 60) minutes"
    }
}

/// The one screen that takes a PIN, whichever kind it is: the number pad
/// for a number PIN, the blind remote-press screen for a button PIN. Every
/// place that asks for a PIN goes through this (directly when choosing one,
/// through `ParentalPINEntry` when checking it), so a new kind of PIN only
/// has to be added here.
struct PINEntryView: View {
    let kind: PINKind
    /// How many presses a button PIN has. Ignored for a number PIN.
    var length: Int = ProfilePIN.defaultButtonLength
    let title: String
    var message: String? = nil
    let onComplete: (String) -> PINPadFeedback

    var body: some View {
        switch kind {
        case .digits:
            PINPadView(title: title, message: message, onComplete: onComplete)
        case .buttons:
            BlindPINPadView(title: title, message: message, slots: length, onComplete: onComplete)
        }
    }
}

/// Asks for the parental PIN the way it was set (number pad or remote
/// buttons) and checks it, with the shared wrong-PIN limit and lockout.
/// `onUnlocked` runs when it matched. Used by every prompt: settings gates
/// (`PINGate`), opening a profile, and Top Shelf links.
struct ParentalPINEntry: View {
    @Environment(AppModel.self) private var model
    var title: String = "Enter the Parental PIN"
    let message: String
    /// The profile this opens for the session, if it's opening one.
    var opening: UUID? = nil
    let onUnlocked: () -> Void

    var body: some View {
        PINEntryView(kind: model.parentalPINKind, length: model.parentalPINLength,
                     title: title, message: message) { pin in
            let result = model.attemptPIN(pin, opening: opening)
            if case .unlocked = result { onUnlocked() }
            return .from(result)
        }
    }
}

/// A four-digit PIN keypad driven with the Siri Remote: four dots, a 3×4
/// grid of digit buttons and delete. It submits as soon as the fourth digit
/// is in. Keys are `pin.key.<digit>` and `pin.delete`; the dots report how
/// many digits are in as their value (`pin.dots`).
struct PINPadView: View {
    let title: String
    var message: String? = nil
    let onComplete: (String) -> PINPadFeedback

    @State private var entry = PINEntry()
    @State private var error: String?
    @FocusState private var focusedKey: String?

    var body: some View {
        VStack(spacing: 44) {
            VStack(spacing: 14) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 50))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("pin.title")
                if let message {
                    Text(message)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 900)
                }
            }

            HStack(spacing: 30) {
                ForEach(0..<ProfilePIN.length, id: \.self) { i in
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.6), lineWidth: 3)
                        .background(Circle().fill(i < entry.digits.count ? Color.primary : Color.clear))
                        .frame(width: 34, height: 34)
                }
            }
            .accessibilityElement()
            .accessibilityIdentifier("pin.dots")
            .accessibilityLabel("PIN")
            .accessibilityValue("\(entry.digits.count)")

            Text(error ?? " ")
                .foregroundStyle(.red)
                .accessibilityIdentifier("pin.message")
                .opacity(error == nil ? 0 : 1)

            SwiftUI.Grid(horizontalSpacing: 28, verticalSpacing: 28) {
                GridRow { key(1); key(2); key(3) }
                GridRow { key(4); key(5); key(6) }
                GridRow { key(7); key(8); key(9) }
                GridRow {
                    Color.clear.frame(width: 140, height: 100)
                    key(0)
                    Button {
                        entry.deleteLast()
                    } label: {
                        Image(systemName: "delete.left").font(.title2).frame(width: 140, height: 100)
                    }
                    .accessibilityIdentifier("pin.delete")
                    .accessibilityLabel("Delete")
                    .focused($focusedKey, equals: "delete")
                }
            }
            .tvFocusSection()
        }
        .padding(60)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { focusedKey = "1" }
    }

    private func key(_ digit: Int) -> some View {
        Button {
            press(digit)
        } label: {
            Text("\(digit)")
                .font(.title2.monospacedDigit())
                .frame(width: 140, height: 100)
        }
        .accessibilityIdentifier("pin.key.\(digit)")
        .focused($focusedKey, equals: "\(digit)")
    }

    private func press(_ digit: Int) {
        error = nil
        entry.append(digit)
        guard entry.isComplete else { return }
        let pin = entry.digits
        entry.clear()
        if case .reject(let message) = onComplete(pin) {
            error = message
        }
    }
}

/// Shows `content` once the parental PIN is entered here, or right away
/// when no parental PIN is set. There's one parental PIN for every profile
/// (`ParentalPIN`) and no admin profile.
///
/// Every gate is a settings screen (Content & PIN, choosing libraries,
/// servers, a profile's details, adding a profile, sync and backup), so the
/// PIN is asked each time one opens and again after the app was in the
/// background (`PINVisit`). Opening a profile with the PIN, entering it on
/// another screen, or having just set it doesn't open these, so whoever
/// picks up the remote next can't change what a profile shows.
struct PINGate<Content: View>: View {
    @Environment(AppModel.self) private var model
    var reason: String = "Enter the parental PIN to continue."
    @ViewBuilder let content: () -> Content

    @State private var visit = PINVisit()

    var body: some View {
        Group {
            if visit.isOpen(hasPIN: model.hasParentalPIN, generation: model.lockGeneration) {
                content()
            } else {
                ParentalPINEntry(message: reason) { visit.open(generation: model.lockGeneration) }
            }
        }
        .onAppear(perform: refreshVisit)
        .onChange(of: model.pinRevision) { refreshVisit() }
        .onChange(of: model.lockGeneration) { refreshVisit() }
    }

    private func refreshVisit() {
        visit.refresh(hasPIN: model.hasParentalPIN, generation: model.lockGeneration)
    }

    static func feedback(_ result: ProfileLocks.Result) -> PINPadFeedback { .from(result) }

    static func duration(_ seconds: Int) -> String { PINPadFeedback.duration(seconds) }
}

extension PINKind {
    var title: String {
        switch self {
        case .digits: return "Number Pad"
        case .buttons: return "Remote Buttons"
        }
    }
}

/// Choosing a new parental PIN. On Apple TV it starts with how the PIN is
/// entered: the number pad (the default), or a blind sequence of remote
/// buttons that nobody watching the screen can read, and how long that
/// sequence is. Then enter it, and enter it again. iPhone and iPad have no
/// remote, so they go straight to the number pad.
struct PINSetupView: View {
    @Environment(\.dismiss) private var dismiss
    let onSet: (String, PINKind) -> Void

    private enum Stage: Hashable { case options, enter, confirm(String) }

    @State private var stage: Stage = Platform.isTV ? .options : .enter
    @State private var kind: PINKind = .digits
    @State private var length = ProfilePIN.defaultButtonLength
    @State private var notice: String?

    var body: some View {
        switch stage {
        case .options:
            options
        case .enter:
            PINEntryView(kind: kind, length: length, title: "Choose a Parental PIN",
                         message: notice ?? enterMessage) { pin in
                notice = nil
                stage = .confirm(pin)
                return .accept
            }
            .id("choose")
            .onRemoteExit(perform: Platform.isTV ? { stage = .options } : nil)
        case .confirm(let first):
            PINEntryView(kind: kind, length: length, title: "Enter it again",
                         message: "Confirm the new parental PIN.") { pin in
                guard pin == first else {
                    notice = kind == .buttons ? "The two didn't match. Press your sequence again."
                                              : "The PINs didn't match. Choose a PIN again."
                    stage = .enter
                    return .accept
                }
                onSet(pin, kind)
                dismiss()
                return .accept
            }
            .id("confirm")
            .onRemoteExit(perform: Platform.isTV ? { stage = .options } : nil)
        }
    }

    private var enterMessage: String {
        switch kind {
        case .digits:
            return "Four digits, for every profile on this \(Platform.deviceName). You'll need it to change what any profile can see."
        case .buttons:
            return "Press \(length) buttons in an order you'll remember. It's for every profile on this \(Platform.deviceName)."
        }
    }

    private var options: some View {
        Form {
            Section {
                SettingsPicker("PIN Type", selection: $kind, options: PINKind.allCases, systemImage: "lock") { $0.title }
                    .accessibilityIdentifier("pinSetup.type")
                if kind == .buttons {
                    SettingsPicker("Length", selection: $length, options: Array(ProfilePIN.buttonLengths),
                                   systemImage: "ellipsis.rectangle",
                                   footnote: "A longer sequence is harder to guess.") { "\($0) Presses" }
                        .accessibilityIdentifier("pinSetup.length")
                }
            } footer: {
                Text(kind == .buttons ? Self.buttonsExplanation(length: length) : Self.digitsExplanation)
                    .accessibilityIdentifier("pinSetup.explanation")
            }
            Section {
                Button("Continue") { stage = .enter }
                    .accessibilityIdentifier("pinSetup.continue")
            }
        }
        .settingsPage("Choose a Parental PIN", systemImage: "lock")
    }

    static let digitsExplanation = "Four digits on a number pad on screen. Anyone watching the TV can follow the highlight and read it. Choose Remote Buttons for a PIN that doesn't show on screen."

    static func buttonsExplanation(length: Int) -> String {
        let count = ProfilePIN.buttonCombinations(length: length).formatted()
        return "Your PIN is a sequence of presses on the remote: Up, Down, Left, Right and the center button. The screen shows only dots, so nobody watching the TV can read it. Keep the remote out of sight while you press. A longer sequence is harder to guess: \(length) presses have \(count) possible sequences."
    }
}
