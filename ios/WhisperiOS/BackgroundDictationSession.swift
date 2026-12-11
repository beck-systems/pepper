import AVFoundation
import Foundation
import SwiftUI

/// Keeps a lightweight background audio session armed (`UIBackgroundModes: audio`) so
/// WhisperKeyboard can start/stop recording and receive WhisperKit transcripts IN-PLACE
/// without ever hopping back and forth to the main app.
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

    private var heartbeatTimer: Timer?
    private var lastActivityAt: Date = Date()
    private var recordingStartedAt: Date?
    private var lastLevelPublishTime: TimeInterval = 0
    private var interruptionObserver: NSObjectProtocol?

    init(whisperEngine: WhisperKitEngine) {
        self.whisperEngine = whisperEngine
        self.idleTimeoutMinutes = SharedBridge.loadIdleTimeoutMinutes()
        installDarwinListeners()
        installInterruptionObserver()
    }

    deinit {
        DarwinNotify.removeAll(for: self)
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
                        SharedBridge.publishSessionState(phase: .error, error: self?.errorMessage)
                    }
                }
            }
        case .denied:
            errorMessage = "Enable Microphone access in Settings → Whisper."
            SharedBridge.publishSessionState(phase: .error, error: errorMessage)
        @unknown default:
            errorMessage = "Unable to access microphone."
        }
    }

    func disarmSession() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil

        captureState.cancelRecording()
        audioEngine.inputNode.removeTap(onBus: 0)
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        phase = .inactive
        liveLevel = 0.08
        SharedBridge.publishSessionState(phase: .inactive)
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
            SharedBridge.publishSessionState(phase: .error, error: errorMessage)
            return
        }

        let inputNode = audioEngine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0 && hwFormat.channelCount > 0 else {
            errorMessage = "No active audio input device detected."
            return
        }

        // Target format: 16 kHz mono Float32 PCM (Whisper's native sample rate).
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
                if now - self.lastLevelPublishTime >= 0.08 {
                    self.lastLevelPublishTime = now
                    SharedBridge.updateHeartbeat(liveLevel: level)
                }
            }
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            errorMessage = "Could not start background audio engine: \(error.localizedDescription)"
            SharedBridge.publishSessionState(phase: .error, error: errorMessage)
            return
        }

        lastActivityAt = Date()
        phase = .armed
        SharedBridge.publishSessionState(phase: .armed)

        // Pre-warm WhisperKit model in the background so first in-place dictation is fast.
        Task {
            await whisperEngine.loadSelectedModelIfNeeded()
        }

        startHeartbeatTimer()
    }

    private func startHeartbeatTimer() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.phase != .inactive else { return }
                SharedBridge.updateHeartbeat()

                // Auto-sleep after idle timeout when not actively recording or transcribing.
                if self.phase == .armed {
                    let idleSeconds = Date().timeIntervalSince(self.lastActivityAt)
                    if idleSeconds >= TimeInterval(self.idleTimeoutMinutes * 60) {
                        self.disarmSession()
                    }
                }
            }
        }
    }

    // MARK: - Remote Keyboard Commands (Zero-Hop)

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
    }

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
            phase = .recording
            SharedBridge.publishSessionState(phase: .recording, recordingStartedAt: recordingStartedAt)
        } catch {
            errorMessage = "Capture start failed: \(error.localizedDescription)"
            SharedBridge.publishSessionState(phase: .error, error: errorMessage)
        }
    }

    private func cancelBackgroundCapture() {
        guard phase == .recording else { return }
        captureState.cancelRecording()
        recordingStartedAt = nil
        liveLevel = 0.08
        lastActivityAt = Date()
        phase = .armed
        SharedBridge.publishSessionState(phase: .armed)
    }

    private func finishBackgroundCaptureAndTranscribe() {
        guard phase == .recording else { return }
        let duration = Date().timeIntervalSince(recordingStartedAt ?? Date())
        recordingStartedAt = nil
        liveLevel = 0.08
        lastActivityAt = Date()

        guard let capturedURL = captureState.finishRecording() else {
            phase = .armed
            SharedBridge.publishSessionState(phase: .armed)
            return
        }

        phase = .transcribing
        SharedBridge.publishSessionState(phase: .transcribing)

        Task {
            _ = await whisperEngine.transcribe(
                audioURL: capturedURL,
                duration: duration,
                publishToKeyboard: true
            )
            try? FileManager.default.removeItem(at: capturedURL)
            lastActivityAt = Date()

            if phase == .transcribing {
                phase = .armed
                SharedBridge.publishSessionState(phase: .armed)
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
                    SharedBridge.publishSessionState(phase: self.phase)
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
            outStatus.pointee = .haveData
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
        audioFile = nil
        let url = currentURL
        currentURL = nil
        lock.unlock()
        return url
    }

    func cancelRecording() {
        lock.lock()
        capturing = false
        audioFile = nil
        let url = currentURL
        currentURL = nil
        lock.unlock()
        if let url {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
