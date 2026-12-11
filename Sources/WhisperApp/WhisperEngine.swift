import Foundation
import SwiftUI

@MainActor
final class WhisperEngine: ObservableObject {
    @Published var isReady: Bool = false
    @Published var isBusy: Bool = false
    @Published var whisperVersion: String = ""
    @Published var mpsAvailable: Bool = false
    @Published var models: [WhisperModelInfo] = [
        WhisperModelInfo(id: "tiny", label: "Tiny", size: "75 MB", note: "Fastest, lowest accuracy"),
        WhisperModelInfo(id: "base", label: "Base", size: "142 MB", note: "Fast, good everyday accuracy"),
        WhisperModelInfo(id: "small", label: "Small", size: "466 MB", note: "Balanced speed & accuracy"),
        WhisperModelInfo(id: "medium", label: "Medium", size: "1.5 GB", note: "High accuracy"),
        WhisperModelInfo(id: "turbo", label: "Turbo", size: "1.5 GB", note: "Large-v3 speed-optimized"),
        WhisperModelInfo(id: "large-v3", label: "Large v3", size: "2.9 GB", note: "Highest accuracy"),
    ]
    @Published var downloadedModels: Set<String> = []
    @Published var statusStage: String = ""
    @Published var statusMessage: String = "Starting Whisper engine..."
    @Published var progress: Double? = nil
    @Published var errorMessage: String? = nil
    @Published var currentResult: TranscriptionResult? = nil
    @Published var history: [TranscriptionResult] = []

    private var process: Process?
    private var stdinPipe: Pipe?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?
    private var stdoutBuffer = Data()
    private var activeJobId: String?
    private var activeSourceName: String = ""
    private var activeSourceURL: URL?
    private var activeCompletion: ((Result<TranscriptionResult, Error>) -> Void)?
    private var isShuttingDown = false
    var onEngineReady: (() -> Void)?

    private let pythonPath: String
    private let workerScriptPath: String

    init(autoStart: Bool = true) {
        let info = Bundle.main.infoDictionary ?? [:]
        let configuredPython = info["WhisperPythonPath"] as? String
        let bundledWorker = Bundle.main.path(forResource: "whisper_worker", ofType: "py")

        let cwd = FileManager.default.currentDirectoryPath
        let appSupportVenv = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("WhisperApp/.venv/bin/python").path

        let pythonCandidates: [String] = [
            configuredPython,
            "\(cwd)/.venv/bin/python",
            appSupportVenv,
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/usr/bin/python3",
        ].compactMap { $0 }

        self.pythonPath = pythonCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
            ?? "\(cwd)/.venv/bin/python"

        if let w = bundledWorker, FileManager.default.fileExists(atPath: w) {
            self.workerScriptPath = w
        } else {
            self.workerScriptPath = "\(cwd)/backend/whisper_worker.py"
        }

        if autoStart {
            startWorker()
        }
    }

    func startWorker() {
        stopWorker()
        isShuttingDown = false
        isReady = false
        errorMessage = nil
        statusMessage = "Starting OpenAI Whisper engine..."

        guard FileManager.default.isExecutableFile(atPath: pythonPath) else {
            errorMessage = "Python runtime not found at \(pythonPath)."
            statusMessage = "Engine unavailable"
            return
        }
        guard FileManager.default.fileExists(atPath: workerScriptPath) else {
            errorMessage = "Whisper worker script not found at \(workerScriptPath)."
            statusMessage = "Engine unavailable"
            return
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: pythonPath)
        proc.arguments = ["-u", workerScriptPath]

        var env = ProcessInfo.processInfo.environment
        let venvBin = (pythonPath as NSString).deletingLastPathComponent
        let basePath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = "\(venvBin):/opt/homebrew/bin:/usr/local/bin:\(basePath)"
        env["PYTHONUNBUFFERED"] = "1"
        proc.environment = env

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        self.process = proc
        self.stdinPipe = inPipe
        self.stdoutPipe = outPipe
        self.stderrPipe = errPipe
        self.stdoutBuffer = Data()

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            Task { @MainActor [weak self] in
                self?.consumeStdout(data)
            }
        }

        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty, let str = String(data: data, encoding: .utf8) {
                #if DEBUG
                fputs("[whisper-worker] \(str)", stderr)
                #endif
            }
        }

        proc.terminationHandler = { [weak self] terminatedProc in
            Task { @MainActor [weak self] in
                guard let self else { return }
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                if !self.isShuttingDown {
                    self.isReady = false
                    if self.isBusy {
                        self.isBusy = false
                        self.progress = nil
                        if terminatedProc.terminationStatus != 0 {
                            self.errorMessage = "Whisper worker stopped unexpectedly (exit \(terminatedProc.terminationStatus))."
                        }
                    }
                    self.statusMessage = "Engine stopped"
                }
            }
        }

        do {
            try proc.run()
        } catch {
            errorMessage = "Failed to launch Whisper worker: \(error.localizedDescription)"
            statusMessage = "Engine failed to start"
        }
    }

    func stopWorker() {
        isShuttingDown = true
        if let proc = process, proc.isRunning {
            sendCommand(["cmd": "quit"])
            proc.terminate()
        }
        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        stderrPipe?.fileHandleForReading.readabilityHandler = nil
        process = nil
        stdinPipe = nil
        stdoutPipe = nil
        stderrPipe = nil
        isReady = false
    }

    func transcribe(
        fileURL: URL,
        displayName: String? = nil,
        model: String,
        language: String,
        task: WhisperTask,
        onComplete: ((Result<TranscriptionResult, Error>) -> Void)? = nil
    ) {
        if process == nil || process?.isRunning == false {
            startWorker()
        }

        let jobId = UUID().uuidString
        activeJobId = jobId
        activeSourceName = displayName ?? fileURL.lastPathComponent
        activeSourceURL = fileURL
        activeCompletion = onComplete
        isBusy = true
        errorMessage = nil
        progress = nil
        statusStage = "starting"
        statusMessage = "Preparing transcription..."

        var payload: [String: Any] = [
            "cmd": "transcribe",
            "id": jobId,
            "audio_path": fileURL.path,
            "model": model,
            "task": task.rawValue,
            "device": "auto",
        ]
        if language != "auto" {
            payload["language"] = language
        }
        sendCommand(payload)
    }

    func preload(model: String) {
        guard isReady, !isBusy else { return }
        sendCommand(["cmd": "preload", "model": model, "device": "auto"])
    }

    func cancelCurrentJob() {
        guard isBusy else { return }
        let cb = activeCompletion
        activeCompletion = nil
        activeJobId = nil
        isBusy = false
        progress = nil
        statusStage = ""
        statusMessage = "Transcription cancelled"
        cb?(.failure(NSError(domain: "WhisperEngine", code: -999, userInfo: [NSLocalizedDescriptionKey: "Transcription cancelled"])))
        // Cleanly restart the background worker to abort blocking PyTorch inference immediately.
        startWorker()
    }

    func deleteCachedModel(_ modelId: String) {
        sendCommand(["cmd": "delete_model", "model": modelId])
    }

    private func sendCommand(_ dict: [String: Any]) {
        guard let pipe = stdinPipe else { return }
        guard let data = try? JSONSerialization.data(withJSONObject: dict) else { return }
        var frame = data
        frame.append(0x0A)
        do {
            try pipe.fileHandleForWriting.write(contentsOf: frame)
        } catch {
            errorMessage = "Failed to communicate with Whisper engine: \(error.localizedDescription)"
            isBusy = false
        }
    }

    private func consumeStdout(_ chunk: Data) {
        stdoutBuffer.append(chunk)
        let newline = Data([0x0A])
        while let range = stdoutBuffer.range(of: newline) {
            let lineData = stdoutBuffer.subdata(in: 0..<range.lowerBound)
            stdoutBuffer.removeSubrange(0..<range.upperBound)
            guard !lineData.isEmpty else { continue }
            handleEventLine(lineData)
        }
    }

    private func handleEventLine(_ data: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = obj["event"] as? String else {
            return
        }

        switch event {
        case "ready":
            isReady = true
            whisperVersion = obj["version"] as? String ?? ""
            mpsAvailable = obj["mps_available"] as? Bool ?? false
            parseModels(from: obj)
            if !isBusy {
                statusMessage = "Ready"
            }
            onEngineReady?()

        case "preloaded":
            break

        case "models", "pong":
            parseModels(from: obj)

        case "status":
            guard matchesActiveJob(obj) else { return }
            statusStage = obj["stage"] as? String ?? ""
            statusMessage = obj["message"] as? String ?? "Working..."
            if statusStage == "loading" {
                progress = nil
            }

        case "progress":
            guard matchesActiveJob(obj) else { return }
            statusStage = obj["stage"] as? String ?? ""
            if let pct = obj["percent"] as? Double {
                progress = min(1.0, max(0.0, pct))
            }
            if let msg = obj["message"] as? String {
                statusMessage = msg
            }

        case "result":
            guard matchesActiveJob(obj) else { return }
            isBusy = false
            progress = nil
            statusStage = "done"

            let rawSegments = obj["segments"] as? [[String: Any]] ?? []
            let segments: [TranscriptSegment] = rawSegments.enumerated().map { idx, seg in
                TranscriptSegment(
                    id: seg["id"] as? Int ?? idx,
                    start: seg["start"] as? Double ?? 0,
                    end: seg["end"] as? Double ?? 0,
                    text: seg["text"] as? String ?? ""
                )
            }

            let result = TranscriptionResult(
                id: obj["id"] as? String ?? UUID().uuidString,
                sourceName: activeSourceName,
                sourceURL: activeSourceURL,
                createdAt: Date(),
                text: obj["text"] as? String ?? "",
                language: obj["language"] as? String ?? "unknown",
                languageName: obj["language_name"] as? String ?? "Unknown",
                duration: obj["duration"] as? Double ?? 0,
                elapsed: obj["elapsed"] as? Double ?? 0,
                deviceUsed: obj["device_used"] as? String ?? "cpu",
                model: obj["model"] as? String ?? "base",
                task: obj["task"] as? String ?? "transcribe",
                segments: segments
            )

            currentResult = result
            history.insert(result, at: 0)
            if history.count > 25 {
                history = Array(history.prefix(25))
            }
            if let dl = obj["downloaded"] as? [String] {
                downloadedModels = Set(dl)
            }
            statusMessage = "Completed in \(String(format: "%.1fs", result.elapsed))"
            let cb = activeCompletion
            activeCompletion = nil
            activeJobId = nil
            cb?(.success(result))

        case "error":
            if activeJobId == nil || matchesActiveJob(obj) {
                isBusy = false
                progress = nil
                statusStage = "error"
                let msg = obj["message"] as? String ?? "Unknown Whisper error"
                errorMessage = msg
                statusMessage = "Error"
                let cb = activeCompletion
                activeCompletion = nil
                activeJobId = nil
                cb?(.failure(NSError(domain: "WhisperEngine", code: 1, userInfo: [NSLocalizedDescriptionKey: msg])))
            }

        default:
            break
        }
    }

    private func matchesActiveJob(_ obj: [String: Any]) -> Bool {
        guard let active = activeJobId else { return false }
        let incoming = obj["id"] as? String ?? ""
        return incoming.isEmpty || incoming == active
    }

    private func parseModels(from obj: [String: Any]) {
        if let rawModels = obj["models"] as? [[String: Any]] {
            let parsed = rawModels.compactMap { m -> WhisperModelInfo? in
                guard let id = m["id"] as? String,
                      let label = m["label"] as? String,
                      let size = m["size"] as? String,
                      let note = m["note"] as? String else { return nil }
                return WhisperModelInfo(id: id, label: label, size: size, note: note)
            }
            if !parsed.isEmpty {
                models = parsed
            }
        }
        if let dl = obj["downloaded"] as? [String] {
            downloadedModels = Set(dl)
        }
    }
}
