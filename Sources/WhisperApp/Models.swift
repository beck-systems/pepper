import Foundation

struct WhisperModelInfo: Identifiable, Codable, Hashable {
    let id: String
    let label: String
    let size: String
    let note: String
}

struct TranscriptSegment: Identifiable, Codable, Hashable {
    let id: Int
    let start: Double
    let end: Double
    let text: String
}

struct TranscriptionResult: Identifiable, Codable, Hashable {
    let id: String
    let sourceName: String
    let sourceURL: URL?
    let createdAt: Date
    var text: String
    let language: String
    let languageName: String
    let duration: Double
    let elapsed: Double
    let deviceUsed: String
    let model: String
    let task: String
    let segments: [TranscriptSegment]

    var wordCount: Int {
        text.split { $0.isWhitespace || $0.isNewline }.count
    }
}

enum InputMode: String, CaseIterable, Identifiable {
    case file = "Audio / Video"
    case microphone = "Microphone"
    var id: String { rawValue }
}

enum WhisperTask: String, CaseIterable, Identifiable {
    case transcribe = "transcribe"
    case translate = "translate"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .transcribe: return "Transcribe"
        case .translate: return "Translate to English"
        }
    }
}

enum TranscriptViewMode: String, CaseIterable, Identifiable {
    case plainText = "Plain Text"
    case timestamps = "Timestamps"
    var id: String { rawValue }
}

enum ExportFormat: String, CaseIterable, Identifiable {
    case txt = "TXT"
    case srt = "SRT"
    case vtt = "VTT"
    case json = "JSON"

    var id: String { rawValue }
    var fileExtension: String { rawValue.lowercased() }
    var description: String {
        switch self {
        case .txt: return "Plain Text (.txt)"
        case .srt: return "SubRip Subtitles (.srt)"
        case .vtt: return "WebVTT Subtitles (.vtt)"
        case .json: return "Structured JSON (.json)"
        }
    }
}

struct WhisperLanguage: Identifiable, Hashable {
    let code: String
    let name: String
    var id: String { code }

    static let all: [WhisperLanguage] = [
        WhisperLanguage(code: "auto", name: "Auto-detect"),
        WhisperLanguage(code: "en", name: "English"),
        WhisperLanguage(code: "es", name: "Spanish"),
        WhisperLanguage(code: "fr", name: "French"),
        WhisperLanguage(code: "de", name: "German"),
        WhisperLanguage(code: "it", name: "Italian"),
        WhisperLanguage(code: "pt", name: "Portuguese"),
        WhisperLanguage(code: "nl", name: "Dutch"),
        WhisperLanguage(code: "ru", name: "Russian"),
        WhisperLanguage(code: "zh", name: "Chinese"),
        WhisperLanguage(code: "ja", name: "Japanese"),
        WhisperLanguage(code: "ko", name: "Korean"),
        WhisperLanguage(code: "ar", name: "Arabic"),
        WhisperLanguage(code: "hi", name: "Hindi"),
        WhisperLanguage(code: "tr", name: "Turkish"),
        WhisperLanguage(code: "pl", name: "Polish"),
        WhisperLanguage(code: "uk", name: "Ukrainian"),
        WhisperLanguage(code: "vi", name: "Vietnamese"),
        WhisperLanguage(code: "sv", name: "Swedish"),
        WhisperLanguage(code: "da", name: "Danish"),
        WhisperLanguage(code: "no", name: "Norwegian"),
        WhisperLanguage(code: "fi", name: "Finnish"),
        WhisperLanguage(code: "id", name: "Indonesian"),
        WhisperLanguage(code: "th", name: "Thai"),
        WhisperLanguage(code: "he", name: "Hebrew"),
        WhisperLanguage(code: "el", name: "Greek"),
        WhisperLanguage(code: "cs", name: "Czech"),
    ]
}

func formatDisplayTimestamp(_ seconds: Double) -> String {
    let total = max(0, seconds)
    let hours = Int(total) / 3600
    let mins = (Int(total) % 3600) / 60
    let secs = total.truncatingRemainder(dividingBy: 60)
    if hours > 0 {
        return String(format: "%02d:%02d:%05.2f", hours, mins, secs)
    }
    return String(format: "%02d:%05.2f", mins, secs)
}

func formatDurationShort(_ seconds: Double) -> String {
    let total = max(0, Int(seconds.rounded()))
    let hours = total / 3600
    let mins = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, mins, secs)
    }
    return String(format: "%d:%02d", mins, secs)
}
