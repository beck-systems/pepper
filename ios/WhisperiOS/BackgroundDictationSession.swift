import AVFoundation
import Foundation
import SwiftUI

/// Keeps a lightweight background audio session (`UIBackgroundModes: audio`) armed and bridges
/// with WhisperKeyboard using dual on-device transports:
///   1) Private team-scoped named UIPasteboard + Darwin notifications (works on Free Apple IDs, zero network)
///   2) Strictly local 127.0.0.1 loopback TCP server
@MainActor
final class BackgroundDictationSession: ObservableObject {
    @Published var phase: BackgroundSessionPhase = .inactive
    @Published var liveLevel: CGFloat = 0.08
    @Published var errorMessage: String? = nil
    @Published var idleTimeoutMinutes: Int {
        didSet { SharedBridge.saveIdleTimeoutMinutes(idleTimeoutMinutes) }
    }

    var isArmedOrActive: Bool { phase != .inactive }

    private let whisperEngine: WhisperKitEngine
    private let audioEngine = AVAudioEngine()
    private let captureState = CaptureBufferState()
    private var ipcServer: LoopbackIPCServer?

    private var heartbeatTimer: Timer?
    private var lastActivityAt: Date = Date()
    private var recordingStartedAt: Date?
    private var pendingId: String?
    private var pendingTranscript: String?
    private var lastTranscript: String?
    private var lastLevelPublishTime: TimeInterval = 0
    private var interruptionObserver: NSObjectProtocol?

    init(whisperEngine: WhisperKitEngine) {
        self.whisperEngine = whisperEngine
        self.idleTimeoutMinutes = SharedBridge.loadIdleTimeoutMinutes()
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

        captureState.cancelRecording()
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

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16000,
            channels: 1,
            interleaved: false
        ), let converter = AVAudioConverter(from: hwFormat, to: targetFormat) else {
            errorMessage = "Could not initialize audio format converter."
            return
        }

        let stateBox = captureState
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: hwFormat) { [weak self] buffer, _ in
            guard stateBox.isCapturing else { return }

            let level = Self.computeNormalizedRMS(buffer: buffer)
            stateBox.write(inputBuffer: buffer, converter: converter, targetFormat: targetFormat)

            let now = CACurrentMediaTime()
            Task { @MainActor [weak self] in
                guard let self, self.phase == .recording else { return }
                self.liveLevel = CGFloat(level)
                if now - self.lastLevelPublishTime >= 0.10 {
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

        // Pre-warm WhisperKit Core ML model in background so first in-place dictation is snappy.
        Task {
            await whisperEngine.loadSelectedModelIfNeeded()
        }

        startHeartbeatTimer()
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

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("whisper-inplace-\(UUID().uuidString).wav")

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16000,
            channels: 1,
            interleaved: false
        ) else { return }

        do {
            try captureState.startRecording(to: fileURL, format: targetFormat)
            lastActivityAt = Date()
            recordingStartedAt = Date()
            errorMessage = nil
            phase = .recording
            publishState()
        } catch {
            errorMessage = "Capture start failed: \(error.localizedDescription)"
            publishState()
        }
    }

    private func cancelBackgroundCapture() {
        guard phase == .recording else { return }
        captureState.cancelRecording()
        recordingStartedAt = nil
        liveLevel = 0.08
        lastActivityAt = Date()
        phase = .armed
        publishState()
    }

    private func finishBackgroundCaptureAndTranscribe() {
        guard phase == .recording else { return }
        let duration = Date().timeIntervalSince(recordingStartedAt ?? Date())
        recordingStartedAt = nil
        liveLevel = 0.08
        lastActivityAt = Date()

        guard let capturedURL = captureState.finishRecording() else {
            phase = .armed
            publishState()
            return
        }

        phase = .transcribing
        publishState()

        Task {
            let text = await whisperEngine.transcribe(
                audioURL: capturedURL,
                duration: duration,
                publishToKeyboard: false
            )
            try? FileManager.default.removeItem(at: capturedURL)
            lastActivityAt = Date()

            if let text, !text.isEmpty {
                pendingId = UUID().uuidString
                pendingTranscript = text
                lastTranscript = text
                SharedBridge.publishTranscriptForKeyboard(text, alsoCopyToClipboard: false)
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

    nonisolated private static func computeNormalizedRMS(buffer: AVAudioPCMBuffer) -> Double {
        guard let channelData = buffer.floatChannelData?[0], buffer.frameLength > 0 else {
            return 0.08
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
        return max(0.08, min(1.0, pow(norm, 1.25)))
    }
}

/// Thread-safe audio file writer used by the AVAudioEngine input tap.
private final class CaptureBufferState: @unchecked Sendable {
    private let lock = NSLock()
    private var capturing = false
    private var audioFile: AVAudioFile?
    private var currentURL: URL?

    var isCapturing: Bool {
        lock.lock()
        let v = capturing
        lock.unlock()
        return v
    }

    func startRecording(to url: URL, format: AVAudioFormat) throws {
        let file = try AVAudioFile(
            forWriting: url,
            settings: format.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        lock.lock()
        self.audioFile = file
        self.currentURL = url
        self.capturing = true
        lock.unlock()
    }

    func write(inputBuffer: AVAudioPCMBuffer, converter: AVAudioConverter, targetFormat: AVAudioFormat) {
        lock.lock()
        guard capturing, let file = audioFile else {
            lock.unlock()
            return
        }

        let ratio = targetFormat.sampleRate / inputBuffer.format.sampleRate
        let outFrames = AVAudioFrameCount(Double(inputBuffer.frameLength) * ratio) + 64
        guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outFrames) else {
            lock.unlock()
            return
        }

        var error: NSError?
        var provided = false
        let status = converter.convert(to: converted, error: &error) { _, outStatus in
            if provided {
                outStatus.pointee = .noDataNow
                return nil
            }
            provided = true
            return inputBuffer
        }

        if status != .error && converted.frameLength > 0 {
            try? file.write(from: converted)
        }
        lock.unlock()
    }

    func finishRecording() -> URL? {
        lock.lock()
        capturing = false
        let url = currentURL
        audioFile = nil
        currentURL = nil
        lock.unlock()
        return url
    }

    func cancelRecording() {
        lock.lock()
        capturing = false
        let url = currentURL
        audioFile = nil
        currentURL = nil
        lock.unlock()
        if let url {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
