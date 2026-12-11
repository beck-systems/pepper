import AVFoundation
import Foundation
import SwiftUI

/// Keeps a lightweight background audio session (`UIBackgroundModes: audio`) armed so
/// WhisperKeyboard can dictate IN-PLACE with automatic end-of-speech silence detection (VAD)
/// and zero app hopping — works on Free Apple IDs via 127.0.0.1 loopback + private pasteboard.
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
    private var lastActivityAt: Date = Date()
    private var recordingStartedAt: Date?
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

    // MARK: - Smart End-of-Speech Voice Activity Detection (Auto-Stop)

    private func resetVAD() {
        speechDetected = false
        consecutiveSpeechChunks = 0
        lastSpeechAt = nil
        noiseFloorDb = -48.0
        calibrationSamples = 0
    }

    private func processVAD(db: Double) {
        guard autoStopOnSilence, phase == .recording, let startedAt = recordingStartedAt else {
            return
        }
        let now = Date()
        let elapsed = now.timeIntervalSince(startedAt)

        // Calibrate ambient noise floor over the initial ~0.25s (first 6 chunks)
        if calibrationSamples < 6 && !speechDetected {
            if calibrationSamples == 0 {
                noiseFloorDb = min(-32.0, db)
            } else {
                noiseFloorDb = noiseFloorDb * 0.7 + min(-32.0, db) * 0.3
            }
            calibrationSamples += 1
        }

        // Speech threshold: at least 9 dB above ambient noise floor and >= -38 dB
        let speechThreshold = max(-38.0, min(-22.0, noiseFloorDb + 9.0))

        if db >= speechThreshold {
            consecutiveSpeechChunks += 1
            if consecutiveSpeechChunks >= 2 {
                if !speechDetected {
                    speechDetected = true
                    print("[WhisperBG] Speech started (db=\(String(format: "%.1f", db)), floor=\(String(format: "%.1f", noiseFloorDb))).")
                }
                lastSpeechAt = now
            }
        } else {
            consecutiveSpeechChunks = 0
            // Slowly track lower noise floor while waiting for user to start speaking
            if !speechDetected && db < noiseFloorDb {
                noiseFloorDb = noiseFloorDb * 0.9 + db * 0.1
            }
        }

        if speechDetected, let lastSpeech = lastSpeechAt {
            let silenceDuration = now.timeIntervalSince(lastSpeech)
            if silenceDuration >= autoStopPauseSeconds {
                print("[WhisperBG] Auto-stopping after \(String(format: "%.2f", silenceDuration))s of silence.")
                finishBackgroundCaptureAndTranscribe()
                return
            }
        } else if !speechDetected && elapsed >= 6.5 {
            // No speech at all for 6.5s -> cancel cleanly instead of hanging forever
            print("[WhisperBG] No speech detected for 6.5s — auto-cancelling.")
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
        sampleStore.start()
        lastActivityAt = Date()
        recordingStartedAt = Date()
        errorMessage = nil
        phase = .recording
        publishState()
        print("[WhisperBG] Recording started.")
    }

    private func cancelBackgroundCapture() {
        guard phase == .recording else { return }
        sampleStore.cancel()
        resetVAD()
        recordingStartedAt = nil
        liveLevel = 0.08
        lastActivityAt = Date()
        phase = .armed
        publishState()
        print("[WhisperBG] Recording cancelled.")
    }

    private func finishBackgroundCaptureAndTranscribe() {
        guard phase == .recording else { return }
        let duration = Date().timeIntervalSince(recordingStartedAt ?? Date())
        let samples = sampleStore.finish()
        resetVAD()
        recordingStartedAt = nil
        liveLevel = 0.08
        lastActivityAt = Date()

        print("[WhisperBG] Recording stopped (\(String(format: "%.2f", duration))s, \(samples.count) 16kHz samples).")

        guard samples.count >= 2400 else {
            phase = .armed
            publishState()
            return
        }

        phase = .transcribing
        publishState()

        Task {
            let text = await whisperEngine.transcribe(
                audioArray: samples,
                duration: duration,
                publishToKeyboard: false
            )
            lastActivityAt = Date()

            if let text, !text.isEmpty {
                print("[WhisperBG] Transcribed: \"\(text)\"")
                pendingId = UUID().uuidString
                pendingTranscript = text
                lastTranscript = text
                SharedBridge.publishTranscriptForKeyboard(text, alsoCopyToClipboard: false)
            } else {
                print("[WhisperBG] Empty transcription result (error=\(whisperEngine.errorMessage ?? "none")).")
            }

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

/// Thread-safe in-memory 16 kHz mono Float32 resampler & buffer (zero disk I/O, zero AVAudioConverter state bugs).
private final class InMemoryAudioCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var capturing = false
    private var samples16k: [Float] = []
    private let targetRate: Double = 16000.0
    private let maxSamples = 16000 * 120 // Cap at 2 minutes per single dictation (~7.6 MB)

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
