import Foundation
import UIKit

enum BackgroundSessionPhase: String {
    case inactive = "inactive"
    case armed = "armed"
    case recording = "recording"
    case transcribing = "transcribing"
    case error = "error"
}

struct SavedTranscript: Identifiable, Codable, Hashable {
    let id: String
    let text: String
    let model: String
    let language: String
    let duration: Double
    let createdAt: Date

    var wordCount: Int {
        text.split { $0.isWhitespace || $0.isNewline }.count
    }
}

/// Local storage & deep-link constants shared by WhisperiOS and WhisperKeyboard.
/// Live zero-hop IPC uses strictly local 127.0.0.1 loopback (LoopbackIPC.swift) so it works
/// on both Free Apple IDs and Paid Apple Developer accounts without requiring App Groups.
enum SharedBridge {
    static let dictateDeepLink = URL(string: "whisperios://dictate")!
    static let armDeepLink = URL(string: "whisperios://arm")!

    private enum Keys {
        static let lastText = "whisper.lastTranscriptText"
        static let history = "whisper.transcriptHistory"
        static let flavor = "whisper.catppuccinFlavor"
        static let selectedModel = "whisper.selectedModel"
        static let selectedLanguage = "whisper.selectedLanguage"
        static let idleTimeoutMinutes = "whisper.bg.idleTimeoutMinutes"
        static let autoStopOnSilence = "whisper.bg.autoStopOnSilence"
        static let autoStopPauseSeconds = "whisper.bg.autoStopPauseSeconds"
    }

    static var defaults: UserDefaults { .standard }

    static func publishTranscriptForKeyboard(_ text: String, alsoCopyToClipboard: Bool = false) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        defaults.set(trimmed, forKey: Keys.lastText)
        if alsoCopyToClipboard {
            UIPasteboard.general.string = trimmed
        }
        DarwinNotify.post(DarwinNotify.evtStateChanged)
    }

    static func loadHistory() -> [SavedTranscript] {
        guard let data = defaults.data(forKey: Keys.history),
              let decoded = try? JSONDecoder().decode([SavedTranscript].self, from: data) else {
            return []
        }
        return decoded
    }

    static func saveHistory(_ items: [SavedTranscript]) {
        let capped = Array(items.prefix(40))
        if let data = try? JSONEncoder().encode(capped) {
            defaults.set(data, forKey: Keys.history)
        }
    }

    static func loadFlavor() -> CatppuccinFlavor {
        let raw = defaults.string(forKey: Keys.flavor) ?? ""
        return CatppuccinFlavor(rawValue: raw) ?? .mocha
    }

    static func saveFlavor(_ flavor: CatppuccinFlavor) {
        defaults.set(flavor.rawValue, forKey: Keys.flavor)
    }

    static func loadModel() -> String {
        defaults.string(forKey: Keys.selectedModel) ?? "openai_whisper-base"
    }

    static func saveModel(_ model: String) {
        defaults.set(model, forKey: Keys.selectedModel)
    }

    static func loadLanguage() -> String {
        defaults.string(forKey: Keys.selectedLanguage) ?? "auto"
    }

    static func saveLanguage(_ language: String) {
        defaults.set(language, forKey: Keys.selectedLanguage)
    }

    static func loadIdleTimeoutMinutes() -> Int {
        let v = defaults.integer(forKey: Keys.idleTimeoutMinutes)
        return v > 0 ? v : 15
    }

    static func saveIdleTimeoutMinutes(_ minutes: Int) {
        defaults.set(minutes, forKey: Keys.idleTimeoutMinutes)
    }

    static func loadAutoStopOnSilence() -> Bool {
        if defaults.object(forKey: Keys.autoStopOnSilence) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.autoStopOnSilence)
    }

    static func saveAutoStopOnSilence(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.autoStopOnSilence)
    }

    static func loadAutoStopPauseSeconds() -> Double {
        let v = defaults.double(forKey: Keys.autoStopPauseSeconds)
        return v > 0 ? v : 1.2
    }

    static func saveAutoStopPauseSeconds(_ seconds: Double) {
        defaults.set(seconds, forKey: Keys.autoStopPauseSeconds)
    }
}
