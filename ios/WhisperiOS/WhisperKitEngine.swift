import CoreML
import Foundation
import WhisperKit

struct IOSWhisperModel: Identifiable, Hashable {
    let id: String
    let label: String
    let params: String
    let size: String
    let memory: String
    let relativeSpeed: String
    let architecture: String
    let melBins: String
    let formatTag: String
    let note: String
    let speed: Double
    let accuracy: Double

    static let catalog: [IOSWhisperModel] = [
        IOSWhisperModel(
            id: "openai_whisper-tiny",
            label: "Tiny",
            params: "39M",
            size: "~40 MB",
            memory: "~250 MB",
            relativeSpeed: "~10×",
            architecture: "4L Enc / 4L Dec · 384d · 6H",
            melBins: "80",
            formatTag: "Core ML ANE",
            note: "Ultra-fast live streaming & low-latency notes",
            speed: 1.0,
            accuracy: 0.48
        ),
        IOSWhisperModel(
            id: "openai_whisper-base",
            label: "Base",
            params: "74M",
            size: "~75 MB",
            memory: "~350 MB",
            relativeSpeed: "~7×",
            architecture: "6L Enc / 6L Dec · 512d · 8H",
            melBins: "80",
            formatTag: "Core ML ANE",
            note: "Recommended daily keyboard speed & accuracy",
            speed: 0.90,
            accuracy: 0.68
        ),
        IOSWhisperModel(
            id: "openai_whisper-small",
            label: "Small",
            params: "244M",
            size: "~250 MB",
            memory: "~700 MB",
            relativeSpeed: "~4×",
            architecture: "12L Enc / 12L Dec · 768d · 12H",
            melBins: "80",
            formatTag: "Core ML ANE",
            note: "Strong accuracy for accents & technical terms",
            speed: 0.72,
            accuracy: 0.84
        ),
        IOSWhisperModel(
            id: "openai_whisper-large-v3-v20240930_626MB",
            label: "Large v3 Turbo",
            params: "809M",
            size: "~626 MB",
            memory: "~1.5 GB",
            relativeSpeed: "~5×",
            architecture: "32L Enc / 4L Dec · 1280d · 20H",
            melBins: "128",
            formatTag: "Quantized ANE",
            note: "Highest accuracy on iPhone 15 Pro / 16+ / 17 Pro",
            speed: 0.56,
            accuracy: 0.96
        ),
    ]
}

@MainActor
final class WhisperKitEngine: ObservableObject {
    @Published var selectedModel: String
    @Published var selectedLanguage: String {
        didSet { SharedBridge.saveLanguage(selectedLanguage) }
    }
    @Published var isLoadingModel: Bool = false
    @Published var loadingModelId: String? = nil
    @Published var downloadProgress: Double? = nil
    @Published var isTranscribing: Bool = false
    @Published var isModelLoaded: Bool = false
    @Published var loadedModelName: String? = nil
    @Published var statusMessage: String = "Loading local Whisper model…"
    @Published var errorMessage: String? = nil
    @Published var history: [SavedTranscript] = SharedBridge.loadHistory()
    @Published var lastTranscript: SavedTranscript? = SharedBridge.loadHistory().first

    private var pipe: WhisperKit?
    private var loadTask: Task<Void, Never>?
    private var activeLoadToken: UUID?

    private static let loadingGuardKey = "whisper.engine.loadingGuardModel"

    init() {
        var initialModel = SharedBridge.loadModel()

        // Auto-migrate legacy unquantized turbo ID that could OOM on iPhone
        if initialModel == "openai_whisper-large-v3_turbo" {
            initialModel = "openai_whisper-base"
            SharedBridge.saveModel(initialModel)
        }

        // Crash-loop guard: if the previous launch was killed (e.g. OOM) while loading a large model,
        // fall back safely to Base so the app is never stuck.
        if let stuck = UserDefaults.standard.string(forKey: Self.loadingGuardKey),
           stuck == initialModel,
           initialModel != "openai_whisper-base" {
            initialModel = "openai_whisper-base"
            SharedBridge.saveModel(initialModel)
        }
        UserDefaults.standard.removeObject(forKey: Self.loadingGuardKey)

        self.selectedModel = initialModel
        self.selectedLanguage = SharedBridge.loadLanguage()
    }

    func loadSelectedModelIfNeeded() async {
        if pipe != nil && loadedModelName == selectedModel {
            isModelLoaded = true
            return
        }
        // If we are already loading this exact model, await it instead of cancelling & restarting!
        if isLoadingModel, loadingModelId == selectedModel, let existingTask = loadTask {
            await existingTask.value
            return
        }
        startLoadingModel(selectedModel)
        await loadTask?.value
    }

    /// Starts loading a model cleanly — cancels any in-flight download/load first so the user
    /// is never locked out of switching back to Tiny or Base.
    func startLoadingModel(_ modelId: String) {
        loadTask?.cancel()
        loadTask = nil

        let token = UUID()
        activeLoadToken = token
        loadingModelId = modelId
        isLoadingModel = true
        isModelLoaded = false
        downloadProgress = 0.0
        errorMessage = nil
        statusMessage = "Downloading \(displayName(for: modelId))…"

        // Release previous model memory before loading the new one to avoid iOS OOM kills.
        pipe = nil
        loadedModelName = nil

        UserDefaults.standard.set(modelId, forKey: Self.loadingGuardKey)

        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let modelFolder = try await WhisperKit.download(
                    variant: modelId,
                    from: "argmaxinc/whisperkit-coreml",
                    progressCallback: { [weak self] progress in
                        let frac = progress.fractionCompleted
                        Task { @MainActor [weak self] in
                            guard let self, self.activeLoadToken == token else { return }
                            self.downloadProgress = min(1.0, max(0.0, frac))
                            let pct = Int((frac * 100).rounded())
                            self.statusMessage = "Downloading \(self.displayName(for: modelId))… \(pct)%"
                        }
                    }
                )

                guard !Task.isCancelled, self.activeLoadToken == token else { return }

                self.downloadProgress = nil
                self.statusMessage = "Warming \(self.displayName(for: modelId)) on Neural Engine…"

                // Background-safe compute options: avoid Metal GPU (.cpuAndGPU) which iOS blocks
                // while an app is backgrounded; run Mel & Prefill on CPU and Encoder/Decoder on Neural Engine!
                let bgSafeCompute = ModelComputeOptions(
                    melCompute: .cpuOnly,
                    audioEncoderCompute: .cpuAndNeuralEngine,
                    textDecoderCompute: .cpuAndNeuralEngine,
                    prefillCompute: .cpuOnly
                )
                let config = WhisperKitConfig(
                    modelFolder: modelFolder.path,
                    computeOptions: bgSafeCompute,
                    verbose: false,
                    prewarm: true,
                    load: true,
                    download: true
                )
                let instance = try await WhisperKit(config)

                guard !Task.isCancelled, self.activeLoadToken == token else { return }

                self.pipe = instance
                self.loadedModelName = modelId
                self.selectedModel = modelId
                SharedBridge.saveModel(modelId)
                UserDefaults.standard.removeObject(forKey: Self.loadingGuardKey)

                self.isModelLoaded = true
                self.isLoadingModel = false
                self.loadingModelId = nil
                self.downloadProgress = nil
                self.statusMessage = "\(self.displayName(for: modelId)) ready on-device"
                print("[WhisperKit] Loaded \(modelId) cleanly.")
            } catch {
                guard !Task.isCancelled, self.activeLoadToken == token else { return }
                UserDefaults.standard.removeObject(forKey: Self.loadingGuardKey)
                self.isLoadingModel = false
                self.loadingModelId = nil
                self.downloadProgress = nil
                self.errorMessage = "Could not load \(self.displayName(for: modelId)): \(error.localizedDescription)"
                self.statusMessage = "Model load failed — tap another model"
                print("[WhisperKit] Model load error for \(modelId): \(error)")
            }
        }
    }

    func cancelModelLoad() {
        loadTask?.cancel()
        loadTask = nil
        activeLoadToken = nil
        UserDefaults.standard.removeObject(forKey: Self.loadingGuardKey)
        isLoadingModel = false
        loadingModelId = nil
        downloadProgress = nil
        statusMessage = loadedModelName != nil
            ? "\(displayName(for: loadedModelName!)) ready on-device"
            : "Cancelled — choose a model"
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
        guard audioArray.count >= 6400, let pipe else { return nil }
        do {
            let options = DecodingOptions(
                task: .transcribe,
                language: selectedLanguage == "auto" ? nil : selectedLanguage,
                temperature: 0.0,
                temperatureFallbackCount: 0
            )
            let results = try await pipe.transcribe(audioArray: audioArray, decodeOptions: options)
            let raw = results
                .map(\.text)
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let cleaned = Self.cleanWhisperArtifacts(raw, stripTrailingEllipsis: true)
            return cleaned.isEmpty ? nil : cleaned
        } catch {
            print("[WhisperKit] partial decode error: \(error)")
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
            "(speaking in foreign language)",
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
