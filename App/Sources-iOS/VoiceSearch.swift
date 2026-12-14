import AVFoundation
import Speech
import SwiftUI
import MangaCore

/// Search's microphone button: one tap starts listening and what's said
/// fills the search field as it's heard, instead of tapping the field and
/// then the keyboard's microphone (John, 2026-12-01). Listening stops on a
/// second tap, after a pause in speech, or after `maxDuration`.
///
/// Uses the Speech framework on the device where the language supports it
/// (no audio leaves the phone); otherwise Apple's recognizer, the same one
/// keyboard dictation uses. The audio session goes back to the app's
/// ambient one (`AudioSessionSetup`) when listening ends, so other apps'
/// music resumes.
@MainActor @Observable
final class VoiceSearch {
    private(set) var isListening = false
    /// Why voice search can't run (permission off, recognizer missing);
    /// shown as an alert while set.
    var problem: VoiceSearchProblem?

    /// Silence after the last words before listening stops.
    static let pause: Duration = .seconds(1.6)
    /// Listening never runs longer than this.
    static let maxDuration: Duration = .seconds(30)

    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timer: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var session = 0

    /// Starts listening, or stops if it already is. `text` gets the words
    /// heard so far each time they change.
    func toggle(text: @escaping @MainActor (String) -> Void) {
        if isListening {
            stop()
        } else {
            Task { await start(text: text) }
        }
    }

    func stop() {
        guard isListening || engine != nil else { return }
        isListening = false
        timer?.cancel()
        deadline?.cancel()
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        engine = nil
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        AudioSessionSetup.configure()
    }

    private func start(text: @escaping @MainActor (String) -> Void) async {
        // The microphone takes the audio session: Read Aloud pauses first.
        BookReadAloud.shared.pause()
        guard await Self.authorize() else {
            problem = .permission
            return
        }
        let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer()
        guard let recognizer, recognizer.isAvailable else {
            problem = .unavailable
            return
        }
        let audio = AVAudioSession.sharedInstance()
        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .search
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        do {
            try audio.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceSearchError.noInput }
            Self.feed(input, format: format, to: request)
            engine.prepare()
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            AudioSessionSetup.configure()
            problem = .unavailable
            return
        }
        session += 1
        let current = session
        self.engine = engine
        self.request = request
        isListening = true
        task = Self.recognize(request, with: recognizer) { [weak self] words, done in
            Task { @MainActor in
                guard let self, self.session == current else { return }
                if let words, !words.isEmpty {
                    text(words)
                    self.restartPauseTimer()
                }
                if done { self.stop() }
            }
        }
        deadline = Task { [weak self] in
            try? await Task.sleep(for: Self.maxDuration)
            guard !Task.isCancelled else { return }
            self?.stop()
        }
        // Stops if nothing is said at all.
        restartPauseTimer(after: .seconds(6))
    }

    private func restartPauseTimer(after delay: Duration = VoiceSearch.pause) {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    // The audio tap and the recognizer call back on their own queues, so
    // their closures are made outside the main actor.
    private nonisolated static func feed(_ input: AVAudioInputNode, format: AVAudioFormat,
                                         to request: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
    }

    private nonisolated static func recognize(_ request: SFSpeechAudioBufferRecognitionRequest,
                                              with recognizer: SFSpeechRecognizer,
                                              update: @escaping @Sendable (String?, Bool) -> Void)
        -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            update(result?.bestTranscription.formattedString, error != nil || result?.isFinal == true)
        }
    }

    /// Asks for speech recognition, then the microphone, the first time.
    private nonisolated static func authorize() async -> Bool {
        let speech: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0) }
        }
        guard speech == .authorized else { return false }
        if #available(iOS 17.0, *) {
            return await AVAudioApplication.requestRecordPermission()
        }
        return await withCheckedContinuation { done in
            AVAudioSession.sharedInstance().requestRecordPermission { done.resume(returning: $0) }
        }
    }
}

private enum VoiceSearchError: Error { case noInput }

enum VoiceSearchProblem: String, Identifiable {
    case permission, unavailable
    var id: String { rawValue }

    var title: String {
        switch self {
        case .permission: "Voice Search Is Off"
        case .unavailable: "Voice Search Isn't Available"
        }
    }

    var message: String {
        switch self {
        case .permission: "Turn on Microphone and Speech Recognition for \(AppName.written) in Settings to search by voice."
        case .unavailable: "Speech recognition isn't available right now. Type your search instead."
        }
    }
}

extension View {
    /// The alert for a `VoiceSearch` problem, with a way to the app's
    /// page in Settings when a permission is off.
    func voiceSearchAlert(_ voice: VoiceSearch) -> some View {
        alert(voice.problem?.title ?? "", isPresented: Binding(
            get: { voice.problem != nil }, set: { if !$0 { voice.problem = nil } }
        ), presenting: voice.problem) { problem in
            if problem == .permission {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
            Button("OK", role: .cancel) {}
        } message: { problem in
            Text(problem.message)
        }
    }
}
