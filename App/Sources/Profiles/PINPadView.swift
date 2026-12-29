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

/// A four-digit PIN keypad, driven with the Siri Remote on Apple TV and by
/// touch on iPhone and iPad: four dots, a 3×4 grid of digit buttons and
/// delete. It submits as soon as the fourth digit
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
        #if os(tvOS)
        VStack(spacing: 44) {
            heading(.tv)
            dots(.tv)
            errorLine
            keypad(metrics: .tv)
                .readableButtons()
                .tvFocusSection()
        }
        .padding(60)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { focusedKey = "1" }
        // Back takes back the last digit; with none typed it leaves the
        // screen as before (John 2026-12-08).
        .onExitCommand(perform: entry.digits.isEmpty ? nil : {
            entry.deleteLast()
            error = nil
        })
        #else
        // iPhone and iPad: keys sized to the window, so all twelve fit on
        // the smallest iPhone (the Apple TV sizes ran off both sides and put
        // 0 and delete under the tab bar), and beside the heading when the
        // window is short (an iPhone on its side).
        GeometryReader { proxy in
            let metrics = PINPadMetrics.touch(in: proxy.size)
            Group {
                if metrics.sideBySide {
                    HStack(spacing: 24) {
                        VStack(spacing: metrics.blockSpacing) {
                            scrollingHeading(metrics)
                            dots(metrics)
                            errorLine
                        }
                        .frame(maxWidth: .infinity)
                        keypad(metrics: metrics)
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    VStack(spacing: metrics.blockSpacing) {
                        scrollingHeading(metrics)
                        dots(metrics)
                        errorLine
                        keypad(metrics: metrics)
                    }
                }
            }
            .padding(metrics.padding)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        #endif
    }

    /// Scrolls only where it doesn't fit (large text), so the keys stay on
    /// the screen.
    private func scrollingHeading(_ metrics: PINPadMetrics) -> some View {
        ViewThatFits(in: .vertical) {
            heading(metrics)
            ScrollView { heading(metrics).frame(maxWidth: .infinity) }
        }
    }

    private func heading(_ metrics: PINPadMetrics) -> some View {
        VStack(spacing: metrics.headingSpacing) {
            if metrics.showsLock {
                Image(panelName: "lock.fill")
                    .font(.system(size: metrics.lockSize))
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(AppFont.ui(.title2, weight: .semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("pin.title")
            if let message {
                Text(message)
                    .font(metrics.messageFont)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    // Wraps instead of running off the sides.
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 900)
            }
        }
    }

    private func dots(_ metrics: PINPadMetrics) -> some View {
        HStack(spacing: metrics.dotSpacing) {
            ForEach(0..<ProfilePIN.length, id: \.self) { i in
                Circle()
                    .strokeBorder(Color.primary.opacity(0.6), lineWidth: metrics.dotLine)
                    .background(Circle().fill(i < entry.digits.count ? Color.primary : Color.clear))
                    .frame(width: metrics.dotSize, height: metrics.dotSize)
            }
        }
        .accessibilityElement()
        .accessibilityIdentifier("pin.dots")
        .accessibilityLabel("PIN")
        .accessibilityValue("\(entry.digits.count)")
    }

    private var errorLine: some View {
        Text(error ?? " ")
            .foregroundStyle(AppColor.errorText)
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("pin.message")
            .opacity(error == nil ? 0 : 1)
    }

    private func keypad(metrics: PINPadMetrics) -> some View {
        SwiftUI.Grid(horizontalSpacing: metrics.keySpacing, verticalSpacing: metrics.keySpacing) {
            GridRow { key(1, metrics); key(2, metrics); key(3, metrics) }
            GridRow { key(4, metrics); key(5, metrics); key(6, metrics) }
            GridRow { key(7, metrics); key(8, metrics); key(9, metrics) }
            GridRow {
                Color.clear.frame(width: metrics.key.width, height: metrics.key.height)
                key(0, metrics)
                Button {
                    entry.deleteLast()
                } label: {
                    keyFace(metrics) { Image(panelName: "delete.left").font(AppFont.ui(.title2)) }
                }
                .pinKeyStyle()
                .accessibilityIdentifier("pin.delete")
                .accessibilityLabel("Delete")
                .focused($focusedKey, equals: "delete")
            }
        }
    }

    private func key(_ digit: Int, _ metrics: PINPadMetrics) -> some View {
        Button {
            press(digit)
        } label: {
            keyFace(metrics) { Text("\(digit)").font(AppFont.numbers(.title2)) }
        }
        .pinKeyStyle()
        .accessibilityIdentifier("pin.key.\(digit)")
        .focused($focusedKey, equals: "\(digit)")
    }

    /// One key's face. Apple TV buttons draw their own platter; on iPhone
    /// and iPad the key gets one here, so it reads as a key, not as a link.
    @ViewBuilder
    private func keyFace(_ metrics: PINPadMetrics, @ViewBuilder _ symbol: () -> some View) -> some View {
        #if os(tvOS)
        symbol().frame(width: metrics.key.width, height: metrics.key.height)
        #else
        symbol()
            .foregroundStyle(.primary)
            .frame(width: metrics.key.width, height: metrics.key.height)
            .background(Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: Radius.inner, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous))
        #endif
    }

    private func press(_ digit: Int) {
        error = nil
        entry.append(digit)
        guard entry.isComplete else { return }
        let pin = entry.digits
        entry.clear()
        if case .reject(let message) = onComplete(pin) {
            error = message
            AccessibilityNotification.Announcement(message).post()
        }
    }
}

/// An open `PINGate` with another page on top of it. The stack keeps that
/// page when the gate closes, so `AppModel.lockAll` closes it: the tab goes
/// back to its first screen.
@MainActor
final class CoveredPINGate {
    var close: () -> Void = {}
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
    /// Set where the gate is the first screen of a cover (a Top Shelf
    /// link): gives the PIN screen a way out (`modalExit`). Pushed gates
    /// leave it nil; Back closes them.
    var onCancel: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    @State private var visit = PINVisit()
    @State private var covered = CoveredPINGate()
    @Environment(NavigationReset.self) private var reset: NavigationReset?
    @Environment(\.navigationResetTab) private var tab

    var body: some View {
        Group {
            if visit.isOpen(hasPIN: model.hasParentalPIN, generation: model.lockGeneration) {
                content()
            } else {
                ParentalPINEntry(message: reason) { visit.open(generation: model.lockGeneration) }
                    .modalExit(identifier: "pin.cancel", perform: onCancel)
                    #if targetEnvironment(macCatalyst)
                    .modifier(MacSettingsPINPage())
                    #endif
            }
        }
        .onAppear {
            model.coveredGates.remove(covered)
            refreshVisit()
        }
        .onDisappear {
            // Also with no PIN yet: one may be set on the page on top.
            guard visit.isOpen(hasPIN: true, generation: model.lockGeneration), let reset, let tab else { return }
            covered.close = { reset.reset(tab) }
            model.coveredGates.add(covered)
        }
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
    /// False when the PIN couldn't be saved: the screen stays and says so.
    let onSet: (String, PINKind) -> Bool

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
                    let message = kind == .buttons ? "The two didn't match. Press your sequence again."
                                                   : "The PINs didn't match. Choose a PIN again."
                    notice = message
                    AccessibilityNotification.Announcement(message).post()
                    stage = .enter
                    return .accept
                }
                guard onSet(pin, kind) else {
                    return .reject("The PIN couldn't be saved. Try again.")
                }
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
                SettingsFooter(kind == .buttons ? Self.buttonsExplanation(length: length) : Self.digitsExplanation)
                    .accessibilityIdentifier("pinSetup.explanation")
            }
            Section {
                Button("Continue") { stage = .enter }
                    .accessibilityIdentifier("pinSetup.continue")
            }
        }
        .settingsPage("Choose a Parental PIN", systemImage: "lock")
    }

    static let digitsExplanation = "Anyone watching the TV can read this PIN as you enter it. Remote Buttons doesn't show it on screen."

    static func buttonsExplanation(length: Int) -> String {
        let count = ProfilePIN.buttonCombinations(length: length).formatted()
        return "Press Up, Down, Left, Right or the center button; the screen shows only dots. \(length) presses have \(count) possible sequences."
    }
}
