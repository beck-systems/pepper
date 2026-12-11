import AppKit
import Foundation
import UniformTypeIdentifiers

enum TranscriptExporter {
    static func formatContent(result: TranscriptionResult, format: ExportFormat) -> String {
        switch format {
        case .txt:
            return result.text + "\n"
        case .srt:
            return formatSRT(segments: result.segments, fallbackText: result.text)
        case .vtt:
            return formatVTT(segments: result.segments, fallbackText: result.text)
        case .json:
            return formatJSON(result: result)
        }
    }

    static func formatSRT(segments: [TranscriptSegment], fallbackText: String) -> String {
        if segments.isEmpty {
            return "1\n00:00:00,000 --> 00:00:05,000\n\(fallbackText)\n"
        }
        return segments.enumerated().map { idx, seg in
            let start = srtTimestamp(seg.start)
            let end = srtTimestamp(seg.end)
            return "\(idx + 1)\n\(start) --> \(end)\n\(seg.text)"
        }.joined(separator: "\n\n") + "\n"
    }

    static func formatVTT(segments: [TranscriptSegment], fallbackText: String) -> String {
        if segments.isEmpty {
            return "WEBVTT\n\n00:00:00.000 --> 00:00:05.000\n\(fallbackText)\n"
        }
        let body = segments.map { seg in
            let start = vttTimestamp(seg.start)
            let end = vttTimestamp(seg.end)
            return "\(start) --> \(end)\n\(seg.text)"
        }.joined(separator: "\n\n")
        return "WEBVTT\n\n\(body)\n"
    }

    static func formatJSON(result: TranscriptionResult) -> String {
        struct ExportPayload: Codable {
            let source: String
            let model: String
            let task: String
            let language: String
            let language_name: String
            let duration: Double
            let text: String
            let segments: [TranscriptSegment]
        }
        let payload = ExportPayload(
            source: result.sourceName,
            model: result.model,
            task: result.task,
            language: result.language,
            language_name: result.languageName,
            duration: result.duration,
            text: result.text,
            segments: result.segments
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(payload), let str = String(data: data, encoding: .utf8) {
            return str + "\n"
        }
        return "{}\n"
    }

    static func srtTimestamp(_ seconds: Double) -> String {
        let msTotal = max(0, Int((seconds * 1000.0).rounded()))
        let hours = msTotal / 3_600_000
        let mins = (msTotal % 3_600_000) / 60_000
        let secs = (msTotal % 60_000) / 1000
        let ms = msTotal % 1000
        return String(format: "%02d:%02d:%02d,%03d", hours, mins, secs, ms)
    }

    static func vttTimestamp(_ seconds: Double) -> String {
        let msTotal = max(0, Int((seconds * 1000.0).rounded()))
        let hours = msTotal / 3_600_000
        let mins = (msTotal % 3_600_000) / 60_000
        let secs = (msTotal % 60_000) / 1000
        let ms = msTotal % 1000
        return String(format: "%02d:%02d:%02d.%03d", hours, mins, secs, ms)
    }

    @MainActor
    static func saveWithPanel(result: TranscriptionResult, format: ExportFormat) -> URL? {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.title = "Export Transcript (\(format.rawValue))"

        let baseName = (result.sourceName as NSString).deletingPathExtension
        let safeBase = baseName.isEmpty ? "transcript" : baseName
        panel.nameFieldStringValue = "\(safeBase).\(format.fileExtension)"

        if let utType = UTType(filenameExtension: format.fileExtension) {
            panel.allowedContentTypes = [utType]
        }

        guard panel.runModal() == .OK, let destination = panel.url else {
            return nil
        }

        let content = formatContent(result: result, format: format)
        do {
            try content.write(to: destination, atomically: true, encoding: .utf8)
            return destination
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Could not save transcript"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return nil
        }
    }
}
