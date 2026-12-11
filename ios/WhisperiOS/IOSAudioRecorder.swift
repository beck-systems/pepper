import AVFoundation
import Foundation
import SwiftUI

@MainActor
final class IOSAudioRecorder: NSObject, ObservableObject {
    @Published var isRecording: Bool = false
    @Published var elapsedTime: TimeInterval = 0
    @Published var levels: [CGFloat] = Array(repeating: 0.1, count: 24)
    @Published var permissionError: String? = nil

    private var recorder: AVAudioRecorder?
    private var meterTimer: Timer?
    private var startDate: Date?

    func startRecording() {
        permissionError = nil

        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            beginCapture()
        case .undetermined:
            AVAudioApplication.requestRecordPermission { [weak self] granted in
                Task { @MainActor [weak self] in
                    if granted {
                        self?.beginCapture()
                    } else {
                        self?.permissionError = "Microphone access denied. Enable it in Settings → Whisper."
                    }
                }
            }
        case .denied:
            permissionError = "Microphone access is disabled. Enable it in Settings → Whisper."
        @unknown default:
            permissionError = "Unable to access microphone."
        }
    }

    private func beginCapture() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
        } catch {
            permissionError = "Audio session error: \(error.localizedDescription)"
            return
        }

        let dir = FileManager.default.temporaryDirectory
        let fileURL = dir.appendingPathComponent("whisper-ios-\(UUID().uuidString).wav")

        // 16 kHz mono PCM WAV — native Whisper input format, zero conversion overhead.
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]

        do {
            let rec = try AVAudioRecorder(url: fileURL, settings: settings)
            rec.isMeteringEnabled = true
            rec.prepareToRecord()
            guard rec.record() else {
                permissionError = "Could not start recording."
                return
            }

            recorder = rec
            startDate = Date()
            elapsedTime = 0
            levels = Array(repeating: 0.1, count: 24)
            isRecording = true

            meterTimer?.invalidate()
            meterTimer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.sampleMeters()
                }
            }
        } catch {
            permissionError = "Recorder error: \(error.localizedDescription)"
        }
    }

    func stopRecording() -> (url: URL, duration: Double)? {
        meterTimer?.invalidate()
        meterTimer = nil

        let duration = elapsedTime
        let url = recorder?.url
        recorder?.stop()
        recorder = nil
        isRecording = false
        levels = Array(repeating: 0.1, count: 24)

        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        guard let url, FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return (url, duration)
    }

    private func sampleMeters() {
        guard let recorder, recorder.isRecording else { return }
        recorder.updateMeters()
        if let startDate {
            elapsedTime = Date().timeIntervalSince(startDate)
        }
        let power = recorder.averagePower(forChannel: 0)
        let clamped = max(-55.0, min(0.0, Double(power)))
        let normalized = CGFloat((clamped + 55.0) / 55.0)
        let level = max(0.08, pow(normalized, 1.3))
        levels.removeFirst()
        levels.append(level)
    }
}
