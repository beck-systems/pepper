import AVFoundation
import Foundation
import SwiftUI

@MainActor
final class AudioRecorder: NSObject, ObservableObject {
    @Published var isRecording: Bool = false
    @Published var elapsedTime: TimeInterval = 0
    @Published var levels: [CGFloat] = Array(repeating: 0.08, count: 28)
    @Published var lastRecordingURL: URL? = nil
    @Published var permissionError: String? = nil

    private var recorder: AVAudioRecorder?
    private var meterTimer: Timer?
    private var startDate: Date?

    func toggleRecording(onFinished: @escaping (URL) -> Void) {
        if isRecording {
            if let url = stopRecording() {
                onFinished(url)
            }
        } else {
            startRecording()
        }
    }

    func startRecording() {
        permissionError = nil

        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            beginCapture()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                Task { @MainActor [weak self] in
                    if granted {
                        self?.beginCapture()
                    } else {
                        self?.permissionError = "Microphone access was denied. Enable Whisper in System Settings → Privacy & Security → Microphone."
                    }
                }
            }
        case .denied, .restricted:
            permissionError = "Microphone access is blocked. Enable Whisper in System Settings → Privacy & Security → Microphone."
        @unknown default:
            permissionError = "Unable to check microphone permission."
        }
    }

    private func beginCapture() {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WhisperApp", isDirectory: true)
            .appendingPathComponent("recordings", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            permissionError = "Could not create recordings directory: \(error.localizedDescription)"
            return
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let fileURL = dir.appendingPathComponent("Recording-\(formatter.string(from: Date())).m4a")

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]

        do {
            let rec = try AVAudioRecorder(url: fileURL, settings: settings)
            rec.isMeteringEnabled = true
            rec.prepareToRecord()
            guard rec.record() else {
                permissionError = "Failed to start audio recording."
                return
            }
            self.recorder = rec
            self.lastRecordingURL = fileURL
            self.startDate = Date()
            self.elapsedTime = 0
            self.levels = Array(repeating: 0.08, count: 28)
            self.isRecording = true

            meterTimer?.invalidate()
            meterTimer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.sampleMeters()
                }
            }
        } catch {
            permissionError = "Could not start recording: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func stopRecording() -> URL? {
        meterTimer?.invalidate()
        meterTimer = nil

        let url = recorder?.url
        recorder?.stop()
        recorder = nil
        isRecording = false
        levels = Array(repeating: 0.08, count: 28)
        if let url, FileManager.default.fileExists(atPath: url.path) {
            lastRecordingURL = url
            return url
        }
        return nil
    }

    private func sampleMeters() {
        guard let recorder, recorder.isRecording else { return }
        recorder.updateMeters()
        if let startDate {
            elapsedTime = Date().timeIntervalSince(startDate)
        }
        let power = recorder.averagePower(forChannel: 0) // -160 dB to 0 dB
        let clamped = max(-55.0, min(0.0, Double(power)))
        let normalized = CGFloat((clamped + 55.0) / 55.0)
        let level = max(0.08, pow(normalized, 1.35))
        levels.removeFirst()
        levels.append(level)
    }
}
