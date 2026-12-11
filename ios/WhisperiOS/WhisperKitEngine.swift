import Foundation
import WhisperKit

struct IOSWhisperModel: Identifiable, Hashable {
    let id: String
    let label: String
    let size: String
    let note: String
    let speed: Double
    let accuracy: Double

    static let catalog: [IOSWhisperModel] = [
        IOSWhisperModel(
            id: "openai_whisper-tiny",
            label: "Tiny",
            size: "~40 MB",
            note: "Ultra-fast on Neural Engine",
            speed: 1.0,
            accuracy: 0.48
        ),
        IOSWhisperModel(
            id: "openai_whisper-base",
            label: "Base",
            size: "~75 MB",
            note: "Recommended daily keyboard speed",
            speed: 0.90,
            accuracy: 0.68
        ),
        IOSWhisperModel(
            id: "openai_whisper-small",
            label: "Small",
            size: "~250 MB",
            note: "Great accuracy on iPhone 14+",
            speed: 0.72,
            accuracy: 0.84
        ),
        IOSWhisperModel(
            id: "openai_whisper-large-v3_turbo",
            label: "Large v3 Turbo",
            size: "~630 MB",
            note: "Best accuracy (iPhone 15 Pro / 16+)",
            speed: 0.56,
            accuracy: 0.96
        ),
    ]
}

@MainActor
final class WhisperKitEngine: ObservableObject {
    @Published var selectedModel: String {
        didSet { SharedBridge.saveModel(selectedModel) }
    }
    @Published var selectedLanguage: String {
        didSet { SharedBridge.saveLanguage(selectedLanguage) }
    }
    @Published var isLoadingModel: Bool = false
    @Published var isTranscribing: Bool = false
    @Published var isModelLoaded: Bool = false
    @Published var loadedModelName: String? = nil
    @Published var statusMessage: String = "Tap to load local Whisper model"
    @Published var errorMessage: String? = nil
    @Published var history: [SavedTranscript] = SharedBridge.loadHistory()
    @Published var lastTranscript: SavedTranscript? = SharedBridge.loadHistory().first

    private var pipe: WhisperKit?

    init() {
        self.selectedModel = SharedBridge.loadModel()
        self.selectedLanguage = SharedBridge.loadLanguage()
    }

    func loadSelectedModelIfNeeded() async {
        if pipe != nil && loadedModelName == selectedModel {
            isModelLoaded = true
            return
        }
        await loadModel(selectedModel)
    }

    func loadModel(_ modelId: String) async {
        isLoadingModel = true
        isModelLoaded = false
        errorMessage = nil
        statusMessage = "Downloading & warming \(displayName(for: modelId)) on Neural Engine…"

        do {
            let config = WhisperKitConfig(
                model: modelId,
                verbose: false,
                prewarm: true,
                load: true,
                download: true
            )
            let instance = try await WhisperKit(config)
            self.pipe = instance
            self.loadedModelName = modelId
            self.isModelLoaded = true
            self.statusMessage = "\(displayName(for: modelId)) ready on-device"
        } catch {
            self.errorMessage = "Could not load Whisper model: \(error.localizedDescription)"
            self.statusMessage = "Model load failed"
        }

        isLoadingModel = false
    }

    func transcribe(audioURL: URL, duration: Double, publishToKeyboard: Bool) async -> String? {
        errorMessage = nil
        await loadSelectedModelIfNeeded()
        guard let pipe else { return nil }

        isTranscribing = true
        statusMessage = "Transcribing on Apple Neural Engine…"
        defer { isTranscribing = false }

        do {
            let options = DecodingOptions(
                task: .transcribe,
                language: selectedLanguage == "auto" ? nil : selectedLanguage
            )
            let results = try await pipe.transcribe(audioPath: audioURL.path, decodeOptions: options)
            return finalizeTranscription(results: results, duration: duration, publishToKeyboard: publishToKeyboard)
        } catch {
            errorMessage = "Transcription error: \(error.localizedDescription)"
            statusMessage = "Transcription failed"
            print("[WhisperKit] audioPath transcribe error: \(error)")
            return nil
        }
    }

    /// Direct in-memory 16 kHz mono Float32 transcription — avoids temp WAV I/O issues in background mode.
    func transcribe(audioArray: [Float], duration: Double, publishToKeyboard: Bool) async -> String? {
        guard audioArray.count >= 1600 else {
            statusMessage = "Audio too short"
            return nil
        }
        errorMessage = nil
        await loadSelectedModelIfNeeded()
        guard let pipe else { return nil }

        isTranscribing = true
        statusMessage = "Transcribing on Apple Neural Engine…"
        defer { isTranscribing = false }

        do {
            let options = DecodingOptions(
                task: .transcribe,
                language: selectedLanguage == "auto" ? nil : selectedLanguage
            )
            let results = try await pipe.transcribe(audioArray: audioArray, decodeOptions: options)
            return finalizeTranscription(results: results, duration: duration, publishToKeyboard: publishToKeyboard)
        } catch {
            errorMessage = "Transcription error: \(error.localizedDescription)"
            statusMessage = "Transcription failed"
            print("[WhisperKit] audioArray transcribe error: \(error)")
            return nil
        }
    }

    /// Fast partial decode for live streaming text into the keyboard while the user is still talking.
    func transcribePartial(audioArray: [Float]) async -> String? {
        guard audioArray.count >= 4800, let pipe else { return nil }
        do {
            let options = DecodingOptions(
                task: .transcribe,
                language: selectedLanguage == "auto" ? nil : selectedLanguage,
                temperature: 0.0,
                temperatureFallbackCount: 0,
                usePrefillPrompt: true,
                detectLanguage: selectedLanguage == "auto"
            )
            let results = try await pipe.transcribe(audioArray: audioArray, decodeOptions: options)
            let raw = results
                .map(\.text)
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let cleaned = Self.cleanWhisperArtifacts(raw, stripTrailingEllipsis: true)
            return cleaned.isEmpty ? nil : cleaned
        } catch {
            return nil
        }
    }

    private func finalizeTranscription(
        results: [TranscriptionResult],
        duration: Double,
        publishToKeyboard: Bool
    ) -> String? {
        let raw = results
            .map(\.text)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let cleaned = Self.cleanWhisperArtifacts(raw, stripTrailingEllipsis: false)

        guard !cleaned.isEmpty else {
            statusMessage = "No speech detected"
            return nil
        }

        let detectedLang = results.first?.language ?? (selectedLanguage == "auto" ? "en" : selectedLanguage)
        let item = SavedTranscript(
            id: UUID().uuidString,
            text: cleaned,
            model: displayName(for: selectedModel),
            language: detectedLang.uppercased(),
            duration: duration,
            createdAt: Date()
        )
        lastTranscript = item
        history.insert(item, at: 0)
        SharedBridge.saveHistory(history)

        if publishToKeyboard {
            SharedBridge.publishTranscriptForKeyboard(cleaned, alsoCopyToClipboard: false)
        }

        statusMessage = "Ready on-device"
        return cleaned
    }

    private static func cleanWhisperArtifacts(_ raw: String, stripTrailingEllipsis: Bool) -> String {
        let artifacts = [
            "[BLANK_AUDIO]", "[SILENCE]", "(silence)", "[Music]", "(music)",
            "[inaudible]", "(inaudible)", "[laughter]", "(laughter)", "[applause]",
        ]
        var s = raw
        for token in artifacts {
            s = s.replacingOccurrences(of: token, with: "", options: .caseInsensitive)
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if stripTrailingEllipsis {
            while s.hasSuffix("...") {
                s = String(s.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return s
    }

    func displayName(for modelId: String) -> String {
        IOSWhisperModel.catalog.first(where: { $0.id == modelId })?.label ?? modelId
    }
}
