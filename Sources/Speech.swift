import Foundation
import Speech
import AVFoundation

/// Thread-safe holder so the audio thread can feed whichever request is current.
final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func set(_ r: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock(); request = r; lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); let r = request; lock.unlock()
        r?.append(buffer)
    }
}

/// Listens through the microphone and reports the last few recognised words.
/// Recognition runs on this Mac when the language supports it.
@MainActor
final class SpeechFollower {
    var onWords: (([String]) -> Void)?
    var onStatus: ((String) -> Void)?
    private(set) var active = false

    private let audio = AVAudioEngine()
    private let box = RequestBox()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var restartTimer: Timer?
    private var tapInstalled = false

    func start(localeID: String) {
        guard !active else { return }
        active = true
        onStatus?("Asking for microphone access…")
        Self.requestPermissions { [weak self] ok in
            Task { @MainActor in self?.permissionsResolved(ok, localeID: localeID) }
        }
    }

    func stop() {
        active = false
        generation += 1
        restartTimer?.invalidate()
        restartTimer = nil
        if audio.isRunning { audio.stop() }
        if tapInstalled {
            audio.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        box.set(nil)
        request?.endAudio()
        request = nil
        task?.cancel()
        task = nil
    }

    private func permissionsResolved(_ ok: Bool, localeID: String) {
        guard active else { return }
        guard ok else {
            active = false
            onStatus?("Allow Microphone and Speech Recognition in System Settings")
            return
        }
        guard let rec = SFSpeechRecognizer(locale: Locale(identifier: localeID)) ?? SFSpeechRecognizer(),
              rec.isAvailable else {
            active = false
            onStatus?("Speech recognition isn’t available for \(localeID)")
            return
        }
        recognizer = rec

        let input = audio.inputNode
        if tapInstalled { input.removeTap(onBus: 0) }
        guard Self.installTap(on: input, box: box) else {
            active = false
            onStatus?("No microphone found")
            return
        }
        tapInstalled = true
        audio.prepare()
        do {
            try audio.start()
        } catch {
            stop()
            onStatus?("Couldn’t start the microphone")
            return
        }
        startTask()
        onStatus?(rec.supportsOnDeviceRecognition ? "Listening (on this Mac)" : "Listening")
    }

    private func startTask() {
        guard active, let rec = recognizer else { return }
        task?.cancel()
        generation += 1
        let gen = generation

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        request = req
        box.set(req)

        task = Self.makeTask(rec, req) { [weak self] text, ended in
            Task { @MainActor in self?.handle(text: text, ended: ended, gen: gen) }
        }

        // Recognition tasks have a time limit, so roll over to a fresh one regularly.
        restartTimer?.invalidate()
        restartTimer = Timer.scheduledTimer(withTimeInterval: 45, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.rollOver() }
        }
    }

    private func handle(text: String?, ended: Bool, gen: Int) {
        guard active, gen == generation else { return }
        if let text, !text.isEmpty {
            let words = text.split(whereSeparator: { $0.isWhitespace })
                .suffix(6)
                .map { ScriptParser.normalise(String($0)) }
            onWords?(words)
        }
        if ended {
            // Finished or gave up (often after a long silence): start a fresh task.
            restartTimer?.invalidate()
            restartTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.startTask() }
            }
        }
    }

    private func rollOver() {
        guard active else { return }
        request?.endAudio()
        startTask()
    }

    // MARK: - Helpers that run off the main thread

    nonisolated private static func requestPermissions(_ done: @escaping @Sendable (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else { done(false); return }
            AVCaptureDevice.requestAccess(for: .audio) { granted in done(granted) }
        }
    }

    nonisolated private static func installTap(on node: AVAudioInputNode, box: RequestBox) -> Bool {
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            box.append(buffer)
        }
        return true
    }

    nonisolated private static func makeTask(
        _ rec: SFSpeechRecognizer,
        _ req: SFSpeechAudioBufferRecognitionRequest,
        _ handler: @escaping @Sendable (String?, Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        rec.recognitionTask(with: req) { result, error in
            let ended = error != nil || (result?.isFinal ?? false)
            handler(result?.bestTranscription.formattedString, ended)
        }
    }
}
