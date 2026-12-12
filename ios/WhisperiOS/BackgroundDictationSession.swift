import AVFoundation
import Foundation
import SwiftUI

/// Keeps a lightweight background audio session (`UIBackgroundModes: audio`) armed so
/// WhisperKeyboard can stream live speech-to-text directly into your active text box as you talk,
/// automatically stop when you finish talking (VAD), and push the final polished text with zero taps.
@MainActor
final class BackgroundDictationSession: ObservableObject {
    @Published var phase: BackgroundSessionPhase = .inactive
    @Published var liveLevel: CGFloat = 0.08
    @Published var errorMessage: String? = nil
    @Published var idleTimeoutMinutes: Int {
        didSet { SharedBridge.saveIdleTimeoutMinutes(idleTimeoutMinutes) }
    }
    @Published var autoStopOnSilence: Bool {
        didSet { SharedBridge.saveAutoStopOnSilence(autoStopOnSilence) }
    }
    @Published var autoStopPauseSeconds: Double {
        didSet { SharedBridge.saveAutoStopPauseSeconds(autoStopPauseSeconds) }
    }

    var isArmedOrActive: Bool { phase != .inactive }

    private let whisperEngine: WhisperKitEngine
    private let audioEngine = AVAudioEngine()
    private let sampleStore = InMemoryAudioCapture()
    private var ipcServer: LoopbackIPCServer?

    private var heartbeatTimer: Timer?
    private var streamingTimer: Timer?
    private var lastActivityAt: Date = Date()
    private var recordingStartedAt: Date?

    // Live streaming & final transcript delivery
    private var currentSessionId: String?
    private var livePartialText: String?
    private var lastPartialSampleCount: Int = 0
    private var lastPartialTriggerAt: TimeInterval = 0
    private var partialTask: Task<Void, Never>?

    private var pendingId: String?
    private var pendingTranscript: String?
    private var lastTranscript: String?
    private var lastLevelPublishTime: TimeInterval = 0
    private var interruptionObserver: NSObjectProtocol?

    // End-of-speech Voice Activity Detection (VAD) state
    private var speechDetected = false
    private var consecutiveSpeechChunks = 0
    private var lastSpeechAt: Date?
    private var noiseFloorDb: Double = -50.0
    private var peakSpeechDb: Double = -50.0
    private var tapIgnoreChunks = 0
    private var calibrationSamples = 0

    init(whisperEngine: WhisperKitEngine) {
        self.whisperEngine = whisperEngine
        self.idleTimeoutMinutes = SharedBridge.loadIdleTimeoutMinutes()
        self.autoStopOnSilence = SharedBridge.loadAutoStopOnSilence()
        self.autoStopPauseSeconds = SharedBridge.loadAutoStopPauseSeconds()
        self.lastTranscript = whisperEngine.lastTranscript?.text
        installDarwinListeners()
        installInterruptionObserver()
    }

    deinit {
        DarwinNotify.removeAll(for: self)
        ipcServer?.stop()
        if let obs = interruptionObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    // MARK: - Session Lifecycle

    func armSession() {
        guard phase == .inactive else { return }
        errorMessage = nil

        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            startArmedEngine()
        case .undetermined:
            AVAudioApplication.requestRecordPermission { [weak self] granted in
                Task { @MainActor [weak self] in
                    if granted {
                        self?.startArmedEngine()
                    } else {
                        self?.errorMessage = "Microphone permission is required for in-place keyboard dictation."
                    }
                }
            }
        case .denied:
            errorMessage = "Enable Microphone access in Settings → Whisper."
        @unknown default:
            errorMessage = "Unable to access microphone."
        }
    }

    func disarmSession() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        stopStreamingTimer()
        partialTask?.cancel()
        partialTask = nil

        ipcServer?.stop()
        ipcServer = nil

        sampleStore.cancel()
        audioEngine.inputNode.removeTap(onBus: 0)
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        phase = .inactive
        liveLevel = 0.08
        recordingStartedAt = nil
        currentSessionId = nil
        livePartialText = nil
        PrivatePasteboardIPC.clear()
        DarwinNotify.post(DarwinNotify.evtStateChanged)
        print("[WhisperBG] Disarmed background session.")
    }

    private func startArmedEngine() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.defaultToSpeaker, .allowBluetoothHFP, .mixWithOthers]
            )
            try session.setActive(true)
        } catch {
            errorMessage = "Could not activate background audio session: \(error.localizedDescription)"
            return
        }

        let inputNode = audioEngine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0 && hwFormat.channelCount > 0 else {
            errorMessage = "No active audio input device detected."
            return
        }

        let store = sampleStore
        let hwRate = hwFormat.sampleRate

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: hwFormat) { [weak self] buffer, _ in
            guard store.isCapturing else { return }

            let (db, normalizedLevel) = Self.measureAudio(buffer: buffer)
            store.append(buffer: buffer, sourceSampleRate: hwRate)

            let now = CACurrentMediaTime()
            Task { @MainActor [weak self] in
                guard let self, self.phase == .recording else { return }
                self.liveLevel = CGFloat(normalizedLevel)
                self.processVAD(db: db)

                // Drive live streaming directly from the active audio tap (more reliable than RunLoop Timers in background)
                if now - self.lastPartialTriggerAt >= 0.85 {
                    self.lastPartialTriggerAt = now
                    self.triggerLivePartialDecodeIfNeeded()
                }

                if now - self.lastLevelPublishTime >= 0.12 {
                    self.lastLevelPublishTime = now
                    PrivatePasteboardIPC.writeState(self.makeIPCResponse())
                }
            }
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            errorMessage = "Could not start background audio engine: \(error.localizedDescription)"
            return
        }

        startLoopbackIPCServer()

        lastActivityAt = Date()
        phase = .armed
        publishState()
        print("[WhisperBG] Armed background audio engine (\(Int(hwRate)) Hz) + loopback IPC on 127.0.0.1:\(LoopbackIPCConfig.port).")

        Task {
            await whisperEngine.loadSelectedModelIfNeeded()
        }

        startHeartbeatTimer()
    }

    // MARK: - Live Partial Streaming Loop

    private func startStreamingTimer() {
        stopStreamingTimer()
        streamingTimer = Timer.scheduledTimer(withTimeInterval: 0.85, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.triggerLivePartialDecodeIfNeeded()
            }
        }
    }

    private func stopStreamingTimer() {
        streamingTimer?.invalidate()
        streamingTimer = nil
    }

    private func triggerLivePartialDecodeIfNeeded() {
        // Do NOT gate on `speechDetected`: let WhisperKit itself decode as soon as >= 0.65s of audio arrives!
        guard phase == .recording, partialTask == nil else { return }
        let snapshot = sampleStore.snapshot()
        guard snapshot.count >= 10400, snapshot.count - lastPartialSampleCount >= 6400 else { return }

        let sessionIdForPass = currentSessionId
        lastPartialSampleCount = snapshot.count

        partialTask = Task { [weak self] in
            guard let self else { return }
            let partial = await self.whisperEngine.transcribePartial(audioArray: snapshot)
            guard !Task.isCancelled else {
                self.partialTask = nil
                return
            }
            if self.phase == .recording, self.currentSessionId == sessionIdForPass, let partial, !partial.isEmpty {
                if partial != self.livePartialText {
                    self.livePartialText = partial
                    // Neural speech confirmation: if Whisper produced new words, speech is definitely active!
                    if !self.speechDetected {
                        self.speechDetected = true
                        self.lastSpeechAt = Date()
                    }
                    self.publishState()
                    print("[WhisperBG] Live stream -> \"\(partial)\"")
                }
            }
            self.partialTask = nil
        }
    }

    // MARK: - Peak-Adaptive Voice Activity Detection (Auto-Stop on Pause)

    private func resetVAD() {
        speechDetected = false
        consecutiveSpeechChunks = 0
        lastSpeechAt = nil
        noiseFloorDb = -50.0
        peakSpeechDb = -50.0
        tapIgnoreChunks = 0
        calibrationSamples = 0
        lastPartialTriggerAt = CACurrentMediaTime()
    }

    private func processVAD(db: Double) {
        guard autoStopOnSilence, phase == .recording, let startedAt = recordingStartedAt else {
            return
        }
        let now = Date()
        let elapsed = now.timeIntervalSince(startedAt)

        // Ignore initial ~0.20s (5 chunks) right after tapping "Speak" so finger-tap glass thump never poisons noise floor
        if tapIgnoreChunks < 5 {
            tapIgnoreChunks += 1
            return
        }

        // Calibrate room noise floor over next 4 chunks, capped at -40 dB so noisy tap/breath can't block onset
        if calibrationSamples < 4 && !speechDetected {
            let safeSample = min(-40.0, db)
            if calibrationSamples == 0 {
                noiseFloorDb = safeSample
            } else {
                noiseFloorDb = noiseFloorDb * 0.6 + safeSample * 0.4
            }
            calibrationSamples += 1
            return
        }

        // Clean, bounded onset & silence thresholds:
        // - Onset: 6 dB above room floor (clamped between -42 dB and -32 dB) — reliably catches normal & soft speech
        // - Silence once speaking: bounded at most -28 dB so pausing ALWAYS drops into silence!
        let onsetThreshold = max(-42.0, min(-32.0, noiseFloorDb + 6.0))
        let activeThreshold = speechDetected
            ? max(-44.0, min(-28.0, max(noiseFloorDb + 4.5, peakSpeechDb - 12.0)))
            : onsetThreshold

        if db >= activeThreshold {
            consecutiveSpeechChunks += 1
            if db > peakSpeechDb {
                peakSpeechDb = db
            }
            if speechDetected || consecutiveSpeechChunks >= 2 {
                if !speechDetected {
                    speechDetected = true
                    peakSpeechDb = db
                    print("[WhisperBG] Speech onset (db=\(String(format: "%.1f", db)), floor=\(String(format: "%.1f", noiseFloorDb))).")
                }
                lastSpeechAt = now
            }
        } else {
            consecutiveSpeechChunks = 0
            if db < noiseFloorDb {
                noiseFloorDb = noiseFloorDb * 0.90 + db * 0.10
            }
        }

        if speechDetected, let lastSpeech = lastSpeechAt {
            let silenceDuration = now.timeIntervalSince(lastSpeech)
            if silenceDuration >= autoStopPauseSeconds {
                print("[WhisperBG] Auto-stopping after \(String(format: "%.2f", silenceDuration))s pause (floor=\(String(format: "%.1f", noiseFloorDb)), peak=\(String(format: "%.1f", peakSpeechDb))).")
                finishBackgroundCaptureAndTranscribe()
                return
            }
        } else if !speechDetected && elapsed >= 20.0 {
            print("[WhisperBG] No speech detected for 20s — returning to ready.")
            cancelBackgroundCapture()
        }
    }

    private func publishState() {
        PrivatePasteboardIPC.writeState(makeIPCResponse())
        DarwinNotify.post(DarwinNotify.evtStateChanged)
    }

    private func installDarwinListeners() {
        DarwinNotify.observe(DarwinNotify.cmdStartRecording, observer: self) { [weak self] in
            Task { @MainActor [weak self] in
                self?.beginBackgroundCapture()
            }
        }
        DarwinNotify.observe(DarwinNotify.cmdStopRecording, observer: self) { [weak self] in
            Task { @MainActor [weak self] in
                self?.finishBackgroundCaptureAndTranscribe()
            }
        }
        DarwinNotify.observe(DarwinNotify.cmdCancelRecording, observer: self) { [weak self] in
            Task { @MainActor [weak self] in
                self?.cancelBackgroundCapture()
            }
        }
        DarwinNotify.observe(DarwinNotify.cmdConsumePending, observer: self) { [weak self] in
            Task { @MainActor [weak self] in
                self?.clearPendingTranscript()
            }
        }
    }

    private func startLoopbackIPCServer() {
        ipcServer?.stop()
        let server = LoopbackIPCServer { [weak self] command, reply in
            Task { @MainActor [weak self] in
                guard let self else {
                    reply(
                        LoopbackIPCResponse(
                            phase: BackgroundSessionPhase.inactive.rawValue,
                            level: 0.08,
                            elapsed: 0,
                            sessionId: nil,
                            liveText: nil,
                            pendingId: nil,
                            pendingText: nil,
                            lastText: nil,
                            flavor: CatppuccinFlavor.mocha.rawValue,
                            error: nil,
                            heartbeat: 0
                        )
                    )
                    return
                }
                let response = self.handleIPCCommand(command)
                reply(response)
            }
        }
        server.start()
        ipcServer = server
    }

    private func handleIPCCommand(_ command: String) -> LoopbackIPCResponse {
        switch command {
        case "start":
            beginBackgroundCapture()
        case "stop":
            finishBackgroundCaptureAndTranscribe()
        case "cancel":
            cancelBackgroundCapture()
        case "consume":
            let snapshot = makeIPCResponse()
            clearPendingTranscript()
            return snapshot
        default:
            break
        }
        return makeIPCResponse()
    }

    private func clearPendingTranscript() {
        pendingId = nil
        pendingTranscript = nil
        PrivatePasteboardIPC.writeState(makeIPCResponse())
    }

    private func makeIPCResponse() -> LoopbackIPCResponse {
        let elapsed: Double
        if phase == .recording, let start = recordingStartedAt {
            elapsed = max(0, Date().timeIntervalSince(start))
        } else {
            elapsed = 0
        }
        return LoopbackIPCResponse(
            phase: phase.rawValue,
            level: Double(liveLevel),
            elapsed: elapsed,
            sessionId: currentSessionId,
            liveText: livePartialText,
            pendingId: pendingId,
            pendingText: pendingTranscript,
            lastText: lastTranscript ?? whisperEngine.lastTranscript?.text,
            flavor: SharedBridge.loadFlavor().rawValue,
            error: errorMessage,
            heartbeat: Date().timeIntervalSince1970
        )
    }

    private func startHeartbeatTimer() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.phase != .inactive else { return }
                PrivatePasteboardIPC.writeState(self.makeIPCResponse())

                if self.phase == .armed {
                    let idleSeconds = Date().timeIntervalSince(self.lastActivityAt)
                    if idleSeconds >= TimeInterval(self.idleTimeoutMinutes * 60) {
                        self.disarmSession()
                    }
                }
            }
        }
    }

    // MARK: - Background Capture & WhisperKit Pipeline

    private func beginBackgroundCapture() {
        guard phase == .armed else { return }

        if !audioEngine.isRunning {
            try? audioEngine.start()
        }

        resetVAD()
        currentSessionId = UUID().uuidString
        livePartialText = nil
        lastPartialSampleCount = 0
        sampleStore.start()
        lastActivityAt = Date()
        recordingStartedAt = Date()
        errorMessage = nil
        phase = .recording
        startStreamingTimer()
        publishState()
        print("[WhisperBG] Recording started (session=\(currentSessionId ?? "")).")
    }

    private func cancelBackgroundCapture() {
        guard phase == .recording else { return }
        stopStreamingTimer()
        partialTask?.cancel()
        partialTask = nil
        sampleStore.cancel()
        resetVAD()
        recordingStartedAt = nil
        liveLevel = 0.08
        livePartialText = nil
        currentSessionId = nil
        lastActivityAt = Date()
        phase = .armed
        publishState()
        print("[WhisperBG] Recording cancelled.")
    }

    private func finishBackgroundCaptureAndTranscribe() {
        guard phase == .recording else { return }
        stopStreamingTimer()

        let sessionIdToFinalize = currentSessionId ?? UUID().uuidString
        let duration = Date().timeIntervalSince(recordingStartedAt ?? Date())
        let samples = sampleStore.finish()
        let fallbackPartial = livePartialText
        resetVAD()
        recordingStartedAt = nil
        liveLevel = 0.08
        lastActivityAt = Date()

        print("[WhisperBG] Recording stopped (\(String(format: "%.2f", duration))s, \(samples.count) 16kHz samples).")

        guard samples.count >= 2400 else {
            livePartialText = nil
            currentSessionId = nil
            phase = .armed
            publishState()
            return
        }

        phase = .transcribing
        publishState()

        let runningPartial = partialTask
        Task {
            // Wait briefly for any in-flight partial Core ML pass to finish so WhisperKit never collides.
            if let runningPartial {
                await runningPartial.value
            }

            let finalText = await whisperEngine.transcribe(
                audioArray: samples,
                duration: duration,
                publishToKeyboard: false
            ) ?? fallbackPartial

            lastActivityAt = Date()

            if let finalText, !finalText.isEmpty {
                print("[WhisperBG] Finalized: \"\(finalText)\"")
                pendingId = sessionIdToFinalize
                pendingTranscript = finalText
                lastTranscript = finalText
                SharedBridge.publishTranscriptForKeyboard(finalText, alsoCopyToClipboard: false)
            } else {
                print("[WhisperBG] Empty transcription result.")
            }

            livePartialText = nil
            currentSessionId = nil
            if phase == .transcribing {
                phase = .armed
                publishState()
            }
        }
    }

    private func installInterruptionObserver() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let info = note.userInfo,
                  let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
            Task { @MainActor [weak self] in
                guard let self, self.phase != .inactive else { return }
                if type == .ended {
                    try? AVAudioSession.sharedInstance().setActive(true)
                    try? self.audioEngine.start()
                    self.publishState()
                }
            }
        }
    }

    nonisolated private static func measureAudio(buffer: AVAudioPCMBuffer) -> (db: Double, normalized: Double) {
        guard let channelData = buffer.floatChannelData?[0], buffer.frameLength > 0 else {
            return (-60.0, 0.08)
        }
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<count {
            let s = channelData[i]
            sum += s * s
        }
        let rms = sqrt(sum / Float(count))
        let db = 20.0 * log10(max(Double(rms), 1e-6))
        let clamped = max(-52.0, min(-4.0, db))
        let norm = (clamped + 52.0) / 48.0
        return (db, max(0.08, min(1.0, pow(norm, 1.25))))
    }
}

/// Thread-safe in-memory 16 kHz mono Float32 resampler & buffer with non-destructive snapshotting for live streaming.
private final class InMemoryAudioCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var capturing = false
    private var samples16k: [Float] = []
    private let targetRate: Double = 16000.0
    private let maxSamples = 16000 * 120

    var isCapturing: Bool {
        lock.lock()
        let v = capturing
        lock.unlock()
        return v
    }

    func start() {
        lock.lock()
        samples16k.removeAll(keepingCapacity: true)
        samples16k.reserveCapacity(16000 * 10)
        capturing = true
        lock.unlock()
    }

    func append(buffer: AVAudioPCMBuffer, sourceSampleRate: Double) {
        guard let channelData = buffer.floatChannelData?[0], buffer.frameLength > 0, sourceSampleRate > 0 else {
            return
        }
        let frameCount = Int(buffer.frameLength)
        let ratio = sourceSampleRate / targetRate
        let outCount = max(1, Int(Double(frameCount) / ratio))

        var chunk = [Float](repeating: 0, count: outCount)
        if abs(ratio - 1.0) < 0.001 {
            for i in 0..<outCount {
                chunk[i] = channelData[i]
            }
        } else {
            for i in 0..<outCount {
                let srcPos = Double(i) * ratio
                let idx0 = min(frameCount - 1, Int(srcPos))
                let idx1 = min(frameCount - 1, idx0 + 1)
                let frac = Float(srcPos - Double(idx0))
                chunk[i] = channelData[idx0] * (1.0 - frac) + channelData[idx1] * frac
            }
        }

        lock.lock()
        if capturing && samples16k.count < maxSamples {
            samples16k.append(contentsOf: chunk)
        }
        lock.unlock()
    }

    func snapshot() -> [Float] {
        lock.lock()
        let copy = samples16k
        lock.unlock()
        return copy
    }

    func finish() -> [Float] {
        lock.lock()
        capturing = false
        let out = samples16k
        samples16k.removeAll(keepingCapacity: false)
        lock.unlock()
        return out
    }

    func cancel() {
        lock.lock()
        capturing = false
        samples16k.removeAll(keepingCapacity: false)
        lock.unlock()
    }
}
