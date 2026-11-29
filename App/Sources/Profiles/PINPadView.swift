import SwiftUI
import MangaCore

/// What happens after four digits are entered.
enum PINPadFeedback {
    case accept
    /// Clears the dots and shows this message.
    case reject(String)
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
                PINPadView(title: "Enter the Parental PIN", message: reason) { pin in
                    let result = model.attemptPIN(pin)
                    if case .unlocked = result { visit.open(generation: model.lockGeneration) }
                    return PINGate.feedback(result)
                }
            }
        }
        .onAppear(perform: refreshVisit)
        .onChange(of: model.pinRevision) { refreshVisit() }
        .onChange(of: model.lockGeneration) { refreshVisit() }
    }

    private func refreshVisit() {
        visit.refresh(hasPIN: model.hasParentalPIN, generation: model.lockGeneration)
    }

    static func feedback(_ result: ProfileLocks.Result) -> PINPadFeedback {
        switch result {
        case .unlocked: return .accept
        case .wrong(let left):
            return .reject(left > 0 && left <= 3 ? "Wrong PIN. \(left) \(left == 1 ? "try" : "tries") left." : "Wrong PIN.")
        case .lockedOut(let seconds):
            return .reject("Too many tries. Wait \(PINGate.duration(seconds)).")
        }
    }

    static func duration(_ seconds: Int) -> String {
        seconds < 60 ? "\(seconds) seconds" : "\((seconds + 59) / 60) minutes"
    }
}

/// Choosing a new PIN: enter it, then enter it again.
struct PINSetupView: View {
    @Environment(\.dismiss) private var dismiss
    let onSet: (String) -> Void

    @State private var first: String?
    @State private var notice: String?

    var body: some View {
        Group {
            if let first {
                PINPadView(title: "Enter it again", message: "Confirm the new parental PIN.") { pin in
                    guard pin == first else {
                        notice = "The PINs didn't match. Choose a PIN again."
                        self.first = nil
                        return .accept
                    }
                    onSet(pin)
                    dismiss()
                    return .accept
                }
                .id("confirm")
            } else {
                PINPadView(title: "Choose a Parental PIN",
                           message: notice ?? "Four digits, for every profile on this \(Platform.deviceName). You'll need it to change what any profile can see.") { pin in
                    notice = nil
                    first = pin
                    return .accept
                }
                .id("choose")
            }
        }
    }
}
