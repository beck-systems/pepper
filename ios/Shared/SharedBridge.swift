import Foundation
import UIKit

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

/// Bridges data between the Main iOS App and the Custom Keyboard Extension.
/// Uses an App Group container when provisioned (paid Apple Developer account),
/// and automatically falls back to UIPasteboard + standard UserDefaults for Free Apple ID builds.
enum SharedBridge {
    /// Update this identifier to match your Apple Developer App Group if you enable App Groups in Xcode.
    static let appGroupID = "group.com.runyourluck.whisperios"
    static let dictateDeepLink = URL(string: "whisperios://dictate")!

    private enum Keys {
        static let pendingText = "whisper.pendingKeyboardText"
        static let pendingTimestamp = "whisper.pendingKeyboardTimestamp"
        static let lastText = "whisper.lastTranscriptText"
        static let history = "whisper.transcriptHistory"
        static let flavor = "whisper.catppuccinFlavor"
        static let selectedModel = "whisper.selectedModel"
        static let selectedLanguage = "whisper.selectedLanguage"
    }

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    static var isAppGroupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil
    }

    // MARK: - Keyboard Transcript Handoff

    /// Called by the Main App when a dictation finishes so the Keyboard Extension can insert it immediately.
    static func publishTranscriptForKeyboard(_ text: String, alsoCopyToClipboard: Bool = true) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let defaults = sharedDefaults
        defaults.set(trimmed, forKey: Keys.pendingText)
        defaults.set(Date().timeIntervalSince1970, forKey: Keys.pendingTimestamp)
        defaults.set(trimmed, forKey: Keys.lastText)
        defaults.synchronize()

        // Also mirror to UIPasteboard so Free Apple ID builds (without App Groups) work seamlessly.
        if alsoCopyToClipboard {
            UIPasteboard.general.string = trimmed
        }
    }

    /// Consumes any freshly transcribed text (within the last 2 minutes) for automatic insertion in the keyboard.
    static func consumePendingKeyboardTranscript(maxAgeSeconds: TimeInterval = 120) -> String? {
        let defaults = sharedDefaults
        guard let pending = defaults.string(forKey: Keys.pendingText), !pending.isEmpty else {
            return nil
        }
        let ts = defaults.double(forKey: Keys.pendingTimestamp)
        defaults.removeObject(forKey: Keys.pendingText)
        defaults.removeObject(forKey: Keys.pendingTimestamp)
        defaults.synchronize()

        if Date().timeIntervalSince1970 - ts <= maxAgeSeconds {
            return pending
        }
        return nil
    }

    /// Returns the most recent transcript from App Group storage, or clipboard fallback (when Full Access is on).
    static func latestAvailableTranscript(hasFullAccess: Bool) -> String? {
        if let saved = sharedDefaults.string(forKey: Keys.lastText), !saved.isEmpty {
            return saved
        }
        if hasFullAccess, let clip = UIPasteboard.general.string, !clip.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return clip
        }
        return nil
    }

    // MARK: - Shared History & Preferences

    static func loadHistory() -> [SavedTranscript] {
        guard let data = sharedDefaults.data(forKey: Keys.history),
              let decoded = try? JSONDecoder().decode([SavedTranscript].self, from: data) else {
            return []
        }
        return decoded
    }

    static func saveHistory(_ items: [SavedTranscript]) {
        let capped = Array(items.prefix(40))
        if let data = try? JSONEncoder().encode(capped) {
            sharedDefaults.set(data, forKey: Keys.history)
        }
    }

    static func loadFlavor() -> CatppuccinFlavor {
        let raw = sharedDefaults.string(forKey: Keys.flavor) ?? ""
        return CatppuccinFlavor(rawValue: raw) ?? .mocha
    }

    static func saveFlavor(_ flavor: CatppuccinFlavor) {
        sharedDefaults.set(flavor.rawValue, forKey: Keys.flavor)
    }

    static func loadModel() -> String {
        sharedDefaults.string(forKey: Keys.selectedModel) ?? "openai_whisper-base"
    }

    static func saveModel(_ model: String) {
        sharedDefaults.set(model, forKey: Keys.selectedModel)
    }

    static func loadLanguage() -> String {
        sharedDefaults.string(forKey: Keys.selectedLanguage) ?? "auto"
    }

    static func saveLanguage(_ language: String) {
        sharedDefaults.set(language, forKey: Keys.selectedLanguage)
    }
}
