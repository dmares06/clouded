import AVFoundation
import os
import Speech

/// Live dictation for quick capture and Brain Dump: tap the mic, talk, and the words appear as text.
@MainActor
final class SpeechCapture: ObservableObject {
    @Published private(set) var transcript = ""
    @Published private(set) var isRecording = false
    @Published private(set) var errorMessage: String?

    private let recognizer = SFSpeechRecognizer()
    private let engine = AVAudioEngine()
    private let logger = Logger(subsystem: "com.kimberlymares.Cloud", category: "Speech")
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var isStarting = false
    /// Goes up with every session, so a late callback from an earlier one is ignored.
    private var generation = 0

    func toggle() {
        if isRecording {
            stop()
        } else {
            Task { await start() }
        }
    }

    func start() async {
        guard !isRecording, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }

        errorMessage = nil
        guard await Self.requestPermissions() else {
            errorMessage = "Turn on Microphone and Speech Recognition for Clouded in Settings to dictate."
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "Dictation isn't available right now. You can still type."
            return
        }

        // Finish off any earlier session before starting a new one.
        endRecognition()
        generation += 1
        let session = generation

        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audio.setActive(true, options: .notifyOthersOnDeactivation)

            let format = engine.inputNode.outputFormat(forBus: 0)
            // No usable microphone (some Simulators): installing a tap would crash.
            guard format.sampleRate > 0, format.channelCount > 0 else {
                errorMessage = "No microphone was found."
                releaseAudioSession()
                return
            }

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            // Keep audio on the phone when the on-device model is installed.
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition

            Self.installTap(on: engine.inputNode, format: format, feeding: request)
            engine.prepare()
            try engine.start()

            transcript = ""
            self.request = request
            isRecording = true
            task = Self.recognize(request, with: recognizer) { [weak self] text, isDone in
                Task { @MainActor in
                    guard let self, self.generation == session else { return }
                    if let text { self.transcript = text }
                    if isDone { self.endRecognition() }
                }
            }
        } catch {
            logger.error("Couldn't start dictation: \(error.localizedDescription, privacy: .public)")
            errorMessage = "Couldn't start listening. Please try again."
            endRecognition()
        }
    }

    /// Stops listening and gives the microphone back. The last few words may still arrive a moment later.
    func stop() {
        guard isRecording else { return }
        stopAudio()
        request?.endAudio()
        isRecording = false
        releaseAudioSession()
    }

    // MARK: - Teardown

    private func stopAudio() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }

    private func endRecognition() {
        let wasActive = isRecording
        stopAudio()
        task?.cancel()
        task = nil
        request = nil
        isRecording = false
        if wasActive { releaseAudioSession() }
    }

    private func releaseAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            logger.info("Audio session stayed active: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Off the main actor

    // The audio tap and the recognizer call back on their own threads. These helpers are
    // `nonisolated` so those closures aren't tied to the main actor.

    private nonisolated static func installTap(
        on input: AVAudioInputNode,
        format: AVAudioFormat,
        feeding request: SFSpeechAudioBufferRecognitionRequest
    ) {
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { buffer, _ in
            request.append(buffer)
        }
    }

    private nonisolated static func recognize(
        _ request: SFSpeechAudioBufferRecognitionRequest,
        with recognizer: SFSpeechRecognizer,
        onUpdate: @escaping @Sendable (_ text: String?, _ isDone: Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            onUpdate(result?.bestTranscription.formattedString, (result?.isFinal ?? false) || error != nil)
        }
    }

    private nonisolated static func requestPermissions() async -> Bool {
        let speechAllowed = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard speechAllowed else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
}
