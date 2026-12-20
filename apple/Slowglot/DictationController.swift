import AVFoundation
import CoreGraphics
import Foundation
import Observation
import Speech

/// What the screen tells the user dictation is doing.
///
/// `finishing` exists because Apple's recognizer answers with one last result
/// after the audio has already stopped: the bar stays mounted for that beat
/// instead of folding away and popping back with the final word.
enum DictationPhase: Sendable, Equatable {
    case idle
    case preparing
    case recording
    case finishing
}

/// The ways dictation can refuse to start. Each one needs a different sentence,
/// because "turn the microphone on" and "this language has no recognizer" are
/// not the same problem.
enum DictationFailure: Error, Sendable, Equatable {
    case microphoneDenied
    case speechDenied
    case unavailable
    case audio(String)

    var message: String {
        switch self {
        case .microphoneDenied:
            "Microphone access is off. Allow Slowglot to use the microphone in Settings."
        case .speechDenied:
            "Speech recognition is off. Allow Slowglot to use it in Settings."
        case .unavailable:
            "Dictation is not available for this language right now."
        case .audio(let detail):
            detail
        }
    }
}

/// Live dictation: microphone in, text out, levels for the bar.
///
/// The controller owns the whole session — permissions, the audio session, the
/// tap and the recognition request — so the screen only decides when to start,
/// stop and cancel. Everything it publishes is main-actor state; the only work
/// that leaves the main actor is measuring buffers on the audio thread and the
/// recognizer's callbacks, and both hop back with `Sendable` values only.
@MainActor
@Observable
final class DictationController {
    private(set) var phase: DictationPhase = .idle
    /// Everything recognized in this session, committed segments included.
    private(set) var transcript: String = ""
    /// Thirty-two bars, oldest first. Always this length so the view can index.
    private(set) var levels: [CGFloat] = Array(repeating: 0, count: DictationLevels.count)
    private(set) var elapsed: TimeInterval = 0
    private(set) var failure: DictationFailure?

    /// False on the Mac, where the bar is never offered. The screen may lower it
    /// further on a device with no usable input.
    var isAvailable: Bool

    @ObservationIgnored private var sessionID = 0
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var segment = UUID()
    @ObservationIgnored private var segmentStarted = Date()
    @ObservationIgnored private var started = Date()
    /// Finished transcripts from earlier requests in this session.
    @ObservationIgnored private var committed = ""
    /// The current request's best transcription. Speech reports it cumulatively,
    /// so it is merged with `committed`, never appended to the old value.
    @ObservationIgnored private var live = ""

    #if os(iOS)
    private let engine = AVAudioEngine()
    private let relay = DictationTapRelay()
    @ObservationIgnored private var tapInstalled = false
    /// The recognizer closes a request after roughly a minute; rotating at fifty
    /// seconds leaves room for the last result to arrive.
    private let rotationInterval: TimeInterval = 50
    #endif

    init(isAvailable: Bool = DictationController.platformHasDictation) {
        self.isAvailable = isAvailable
    }

    private static var platformHasDictation: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }

    // MARK: Session

    /// Begins a session. A session that is already running is dropped first.
    /// - Parameter locale: a BCP-47 identifier such as `en-US`, which is what
    ///   `Language.speechLocale` returns. Dictation cannot auto-detect.
    func start(locale: String) {
        guard isAvailable else {
            failure = .unavailable
            return
        }
        // A start while finishing is a restart: the old session is dropped
        // before its last callback can land in the new transcript.
        if phase != .idle { cancel() }

        failure = nil
        transcript = ""
        committed = ""
        live = ""
        elapsed = 0
        levels = Array(repeating: 0, count: DictationLevels.count)
        sessionID &+= 1
        let id = sessionID
        phase = .preparing

        #if os(iOS)
        Task { [weak self] in await self?.prepare(locale: locale, id: id) }
        #else
        failure = .unavailable
        phase = .idle
        #endif
    }

    /// Keeps what was said. The view reads `transcript` right away; the last
    /// result only refines it, so nothing has to wait for the recognizer.
    func stop() {
        #if os(iOS)
        switch phase {
        case .recording:
            break
        case .preparing:
            cancel()
            return
        case .idle, .finishing:
            return
        }

        phase = .finishing
        elapsed = Date().timeIntervalSince(started)
        ticker?.cancel()
        ticker = nil
        stopAudio()
        request?.endAudio()
        task?.finish()
        awaitFinish()
        #endif
    }

    /// Throws the session away. Safe in every phase, including idle.
    func cancel() {
        sessionID &+= 1
        watchdog?.cancel()
        watchdog = nil
        ticker?.cancel()
        ticker = nil
        #if os(iOS)
        stopAudio()
        #endif
        task?.cancel()
        request?.endAudio()
        task = nil
        request = nil
        recognizer = nil
        committed = ""
        live = ""
        transcript = ""
        elapsed = 0
        levels = Array(repeating: 0, count: DictationLevels.count)
        phase = .idle
        failure = nil
    }

    /// Clears what the screen has already consumed and drops any live audio.
    func reset() {
        cancel()
    }

    #if DEBUG
    /// Puts the bar into a recording state without opening the microphone.
    /// Screenshots and layout review use it; release builds have no such path.
    func simulateRecording(elapsed: TimeInterval, levels: [CGFloat]) {
        phase = .recording
        self.elapsed = elapsed
        self.levels = Array(levels.prefix(DictationLevels.count))
        if self.levels.count < DictationLevels.count {
            self.levels += Array(repeating: 0, count: DictationLevels.count - self.levels.count)
        }
        failure = nil
    }
    #endif

    // MARK: Preparation

    #if os(iOS)
    private func prepare(locale: String, id: Int) async {
        guard id == sessionID, phase == .preparing else { return }

        guard await microphoneGranted() else {
            fail(.microphoneDenied, id: id)
            return
        }
        guard id == sessionID else { return }

        guard await speechAuthorization() == .authorized else {
            fail(.speechDenied, id: id)
            return
        }
        guard id == sessionID else { return }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)) else {
            fail(.unavailable, id: id)
            return
        }
        // `isAvailable` can be false for a moment at launch; a recognizer that
        // works on device is still a recognizer.
        guard recognizer.isAvailable || recognizer.supportsOnDeviceRecognition else {
            fail(.unavailable, id: id)
            return
        }

        self.recognizer = recognizer
        do {
            try beginAudio(with: recognizer, id: id)
        } catch let error as DictationFailure {
            fail(error, id: id)
        } catch {
            fail(.audio(error.localizedDescription), id: id)
        }
    }

    private func microphoneGranted() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        case .undetermined:
            return await AVAudioApplication.requestRecordPermission()
        @unknown default:
            return false
        }
    }

    private func speechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        let status = SFSpeechRecognizer.authorizationStatus()
        guard status == .notDetermined else { return status }
        // The SDK exposes no async form of this one; the block may run on any
        // thread, which resuming a continuation tolerates.
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }

    private func beginAudio(with recognizer: SFSpeechRecognizer, id: Int) throws {
        let session = AVAudioSession.sharedInstance()
        do {
            // `.record` with `.measurement` keeps the system's input processing
            // out of the way, so the bars show the microphone, not an AGC curve.
            try session.setCategory(.record, mode: .measurement, options: [])
            try session.setActive(true)
        } catch {
            throw DictationFailure.audio(error.localizedDescription)
        }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw DictationFailure.audio("No microphone input is available.")
        }

        let request = makeRequest(recognizer)
        self.request = request
        relay.attach(request)

        let relay = relay
        // `@Sendable` is what keeps this closure off the main actor. Without it
        // Swift 6 inherits the isolation of `beginAudio` and inserts a dynamic
        // actor check at the tap's entry; the tap runs on Core Audio's real-time
        // thread, so that check traps and takes the app down the first time the
        // microphone opens.
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable [weak self] buffer, _ in
            guard let decibels = relay.handle(buffer) else { return }
            Task { @MainActor [weak self] in
                self?.ingest(decibels: decibels)
            }
        }
        tapInstalled = true
        engine.prepare()
        beginRecognition(with: recognizer, request: request, id: id)

        do {
            try engine.start()
        } catch {
            stopAudio()
            throw DictationFailure.audio(error.localizedDescription)
        }

        phase = .recording
        started = Date()
        startTicker(id: id)
    }

    private func makeRequest(_ recognizer: SFSpeechRecognizer) -> SFSpeechAudioBufferRecognitionRequest {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.addsPunctuation = true
        // On device when the recognizer can: dictation keeps working offline and
        // the voice does not leave the phone. Left false, Speech uses the server.
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        return request
    }

    private func beginRecognition(
        with recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        id: Int
    ) {
        let segment = UUID()
        self.segment = segment
        segmentStarted = Date()

        let task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            // Only values, never the result object: the hop into the main actor
            // would otherwise carry a non-Sendable reference across threads.
            let text = result?.bestTranscription.formattedString ?? ""
            let isFinal = result?.isFinal ?? false
            let message = error?.localizedDescription
            Task { @MainActor [weak self] in
                self?.receive(text: text, isFinal: isFinal, error: message, segment: segment, id: id)
            }
        }
        self.task = task
    }

    private func receive(text: String, isFinal: Bool, error: String?, segment: UUID, id: Int) {
        guard id == sessionID, segment == self.segment else { return }

        switch phase {
        case .recording:
            if !text.isEmpty {
                live = text
                transcript = DictationTranscript.merge(committed: committed, partial: live)
            }
            if let error {
                // While recording, a failure is only worth showing when it left
                // us with nothing; otherwise the words already spoken survive.
                finishSession(failure: transcript.isEmpty ? .audio(error) : nil)
            } else if isFinal {
                // The recognizer ends the request on its own at its limit. The
                // tap is still running, so a new request picks up mid-sentence.
                commit()
                restartRecognition()
            } else if Date().timeIntervalSince(segmentStarted) >= rotationInterval {
                commit()
                restartRecognition()
            }
        case .finishing:
            // The last result after `finish()` is the best one: it is the only
            // place the recognizer fixes the final word.
            if !text.isEmpty {
                live = text
                transcript = DictationTranscript.merge(committed: committed, partial: live)
            }
            if isFinal || error != nil { finishSession() }
        case .idle, .preparing:
            break
        }
    }

    /// Swaps the recognition request while the tap keeps running. Buffers are
    /// pointed at the new request before the old one is closed, so the boundary
    /// loses no audio; the old task's late callbacks are ignored by `segment`.
    private func restartRecognition() {
        guard phase == .recording, let recognizer else { return }
        let previousRequest = request
        let previousTask = task

        let request = makeRequest(recognizer)
        self.request = request
        relay.attach(request)
        beginRecognition(with: recognizer, request: request, id: sessionID)

        previousRequest?.endAudio()
        previousTask?.finish()
    }

    private func commit() {
        committed = DictationTranscript.merge(committed: committed, partial: live)
        live = ""
        transcript = committed
    }

    private func ingest(decibels: Float) {
        guard phase == .recording else { return }
        let target = DictationLevels.normalize(decibels: decibels)
        let smoothed = DictationLevels.smooth(previous: levels.last ?? 0, next: target)
        levels.removeFirst()
        levels.append(smoothed)
    }

    private func startTicker(id: Int) {
        ticker?.cancel()
        let started = started
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                guard self.sessionID == id, self.phase == .recording else { return }
                // The clock shows whole seconds; publishing a new value ten
                // times a second would redraw the row for nothing.
                let now = Date().timeIntervalSince(started)
                if Int(now) != Int(self.elapsed) { self.elapsed = now }
                // Dictation is for a thought, not a podcast. Cap a session so a
                // locked phone left in the background cannot record forever.
                if now >= 300 {
                    self.stop()
                    return
                }
                if Date().timeIntervalSince(self.segmentStarted) >= self.rotationInterval {
                    self.commit()
                    self.restartRecognition()
                }
            }
        }
    }

    /// Waiting for the final result is a courtesy, not a requirement: the live
    /// transcript is already published, so the bar is freed after a beat even if
    /// the recognizer never answers.
    private func awaitFinish() {
        let id = sessionID
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard let self, !Task.isCancelled else { return }
            guard self.sessionID == id, self.phase == .finishing else { return }
            self.finishSession()
        }
    }

    private func finishSession(failure newFailure: DictationFailure? = nil) {
        guard phase != .idle else { return }
        watchdog?.cancel()
        watchdog = nil
        ticker?.cancel()
        ticker = nil
        stopAudio()
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        recognizer = nil
        // Any callback still in flight belongs to the session that just ended.
        sessionID &+= 1
        phase = .idle
        if let newFailure { failure = newFailure }
    }

    private func fail(_ failure: DictationFailure, id: Int) {
        guard id == sessionID else { return }
        stopAudio()
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        recognizer = nil
        sessionID &+= 1
        phase = .idle
        self.failure = failure
    }

    private func stopAudio() {
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        if engine.isRunning { engine.stop() }
        relay.attach(nil)
        try? AVAudioSession.sharedInstance()
            .setActive(false, options: .notifyOthersOnDeactivation)
    }
    #endif
}

// MARK: - Pure pieces

/// The arithmetic behind the bar, kept out of the controller so it can be tested
/// without a microphone.
enum DictationLevels {
    static let count = 32
    /// Below this the room is silent; above it a voice is shouting.
    static let floorDecibels: Float = -55
    static let ceilingDecibels: Float = -5

    /// Decibels to 0...1. Decibels are already logarithmic, so a straight map is
    /// what makes quiet speech visible instead of pinned to the floor.
    static func normalize(decibels: Float) -> CGFloat {
        guard decibels.isFinite else { return 0 }
        let clamped = min(max(decibels, floorDecibels), ceilingDecibels)
        return CGFloat((clamped - floorDecibels) / (ceilingDecibels - floorDecibels))
    }

    /// Fast attack, slow release. A bar that drops the instant a syllable ends
    /// reads as noise; one that lingers reads as a voice.
    static func smooth(previous: CGFloat, next: CGFloat) -> CGFloat {
        let attack: CGFloat = 0.55
        let release: CGFloat = 0.18
        let factor = next > previous ? attack : release
        let value = previous + (next - previous) * factor
        return min(max(value, 0), 1)
    }

    /// One buffer's loudness in dBFS. The tap's buffers are float and
    /// non-interleaved, which is the format the input node hands out.
    static func decibels(of buffer: AVAudioPCMBuffer) -> Float {
        guard buffer.format.commonFormat == .pcmFormatFloat32,
              !buffer.format.isInterleaved,
              let channels = buffer.floatChannelData,
              buffer.format.channelCount > 0 else { return floorDecibels }

        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return floorDecibels }

        let samples = channels[0]
        var sum: Float = 0
        for frame in 0..<frames {
            let sample = samples[frame]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(frames))
        guard rms > 0 else { return floorDecibels }
        return 20 * log10(rms)
    }
}

/// Joining the committed transcript with the request in flight. Speech restates
/// the whole request each time, so the two are merged, not concatenated.
enum DictationTranscript {
    static func merge(committed: String, partial: String) -> String {
        let left = committed.trimmingCharacters(in: .whitespacesAndNewlines)
        let right = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !left.isEmpty else { return right }
        guard !right.isEmpty else { return left }
        return left + (needsSpace(between: left, and: right) ? " " : "") + right
    }

    /// A space is right for most scripts and wrong for the ones that do not use
    /// it, and punctuation attaches to the word before it.
    private static func needsSpace(between left: String, and right: String) -> Bool {
        guard let last = left.unicodeScalars.last, let first = right.unicodeScalars.first else {
            return true
        }
        if CharacterSet(charactersIn: ",.;:!?…%)]}").contains(first) { return false }
        return !isScriptWithoutSpaces(last) && !isScriptWithoutSpaces(first)
    }

    private static func isScriptWithoutSpaces(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0E00...0x0E7F,   // Thai
             0x3000...0x30FF,   // CJK punctuation, kana
             0x3400...0x9FFF,   // Han
             0xF900...0xFAFF,   // compatibility ideographs
             0xFF00...0xFFEF:   // full-width forms
            true
        default:
            false
        }
    }
}

/// The tap runs on a real-time thread and may not touch the main actor, so the
/// two things it needs — the request and the level gate — sit behind a lock in
/// this box. `@unchecked` is honest: the lock is the only access.
private final class DictationTapRelay: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var lastEmission: CFAbsoluteTime = 0
    /// The view animates at 80 ms; measuring faster only burns wakeups.
    private let emissionInterval: CFAbsoluteTime = 0.05

    func attach(_ request: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        self.request = request
        if request == nil { lastEmission = 0 }
        lock.unlock()
    }

    /// Appends the buffer and, at most twenty times a second, returns its level.
    func handle(_ buffer: AVAudioPCMBuffer) -> Float? {
        lock.lock()
        request?.append(buffer)
        let now = CFAbsoluteTimeGetCurrent()
        let due = now - lastEmission >= emissionInterval
        if due { lastEmission = now }
        lock.unlock()

        guard due else { return nil }
        return DictationLevels.decibels(of: buffer)
    }
}

extension DictationController {
    /// `mm:ss` with the minute count unbounded, so a long session never wraps.
    static func clock(_ elapsed: TimeInterval) -> String {
        let total = max(0, Int(elapsed))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
