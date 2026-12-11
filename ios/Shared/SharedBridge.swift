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

/// Bridges state, live audio metering, and transcripts between the Main iOS App and WhisperKeyboard.
/// Uses an App Group container for zero-hop in-place dictation when provisioned,
/// and automatically falls back to URL scheme + UIPasteboard for Free Apple ID builds.
enum SharedBridge {
    /// Reads optional WhisperAppGroupID from Info.plist, defaulting to group.com.runyourluck.whisperios.
    static var appGroupID: String {
        (Bundle.main.object(forInfoDictionaryKey: "WhisperAppGroupID") as? String)
            ?? "group.com.runyourluck.whisperios"
    }

    static let dictateDeepLink = URL(string: "whisperios://dictate")!
    static let armDeepLink = URL(string: "whisperios://arm")!

    private enum Keys {
        static let pendingText = "whisper.pendingKeyboardText"
        static let pendingTimestamp = "whisper.pendingKeyboardTimestamp"
        static let lastText = "whisper.lastTranscriptText"
        static let history = "whisper.transcriptHistory"
        static let flavor = "whisper.catppuccinFlavor"
        static let selectedModel = "whisper.selectedModel"
        static let selectedLanguage = "whisper.selectedLanguage"
        static let sessionPhase = "whisper.bg.phase"
        static let sessionHeartbeat = "whisper.bg.heartbeat"
        static let sessionError = "whisper.bg.error"
        static let liveAudioLevel = "whisper.bg.liveLevel"
        static let recordingStartedAt = "whisper.bg.recordingStartedAt"
        static let idleTimeoutMinutes = "whisper.bg.idleTimeoutMinutes"
    }

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    static var isAppGroupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil
    }

    // MARK: - Live Background Session State (Zero-Hop IPC)

    static func publishSessionState(
        phase: BackgroundSessionPhase,
        error: String? = nil,
        recordingStartedAt: Date? = nil
    ) {
        let d = sharedDefaults
        d.set(phase.rawValue, forKey: Keys.sessionPhase)
        if phase == .inactive {
            d.removeObject(forKey: Keys.sessionHeartbeat)
        } else {
            d.set(Date().timeIntervalSince1970, forKey: Keys.sessionHeartbeat)
        }
        if let error {
            d.set(error, forKey: Keys.sessionError)
        } else {
            d.removeObject(forKey: Keys.sessionError)
        }
        if let recordingStartedAt {
            d.set(recordingStartedAt.timeIntervalSince1970, forKey: Keys.recordingStartedAt)
        } else if phase != .recording {
            d.removeObject(forKey: Keys.recordingStartedAt)
        }
        d.synchronize()
        DarwinNotify.post(DarwinNotify.evtStateChanged)
    }

    static func updateHeartbeat(liveLevel: Double? = nil) {
        let d = sharedDefaults
        d.set(Date().timeIntervalSince1970, forKey: Keys.sessionHeartbeat)
        if let liveLevel {
            d.set(liveLevel, forKey: Keys.liveAudioLevel)
        }
        d.synchronize()
    }

    static func readLiveSessionState() -> (phase: BackgroundSessionPhase, isAlive: Bool, level: Double, startedAt: Date?, error: String?) {
        guard isAppGroupAvailable else {
            return (.inactive, false, 0.08, nil, nil)
        }
        let d = sharedDefaults
        d.synchronize()
        let raw = d.string(forKey: Keys.sessionPhase) ?? BackgroundSessionPhase.inactive.rawValue
        let phase = BackgroundSessionPhase(rawValue: raw) ?? .inactive
        let hb = d.double(forKey: Keys.sessionHeartbeat)
        let age = Date().timeIntervalSince1970 - hb
        // Host updates heartbeat every 1.5s while armed, or may be transcribing for up to 25s.
        let maxAge: TimeInterval = (phase == .transcribing) ? 35.0 : 6.0
        let alive = phase != .inactive && hb > 0 && age <= maxAge

        let level = d.double(forKey: Keys.liveAudioLevel)
        let startTs = d.double(forKey: Keys.recordingStartedAt)
        let startedAt = startTs > 0 ? Date(timeIntervalSince1970: startTs) : nil
        let err = d.string(forKey: Keys.sessionError)

        return (alive ? phase : .inactive, alive, max(0.08, min(1.0, level)), startedAt, err)
    }

    // MARK: - Keyboard Transcript Handoff

    static func publishTranscriptForKeyboard(_ text: String, alsoCopyToClipboard: Bool = true) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let defaults = sharedDefaults
        defaults.set(trimmed, forKey: Keys.pendingText)
        defaults.set(Date().timeIntervalSince1970, forKey: Keys.pendingTimestamp)
        defaults.set(trimmed, forKey: Keys.lastText)
        defaults.synchronize()

        if alsoCopyToClipboard {
            UIPasteboard.general.string = trimmed
        }
        DarwinNotify.post(DarwinNotify.evtStateChanged)
    }

    static func consumePendingKeyboardTranscript(maxAgeSeconds: TimeInterval = 120) -> String? {
        let defaults = sharedDefaults
        defaults.synchronize()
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

    static func latestAvailableTranscript(hasFullAccess: Bool) -> String? {
        let d = sharedDefaults
        d.synchronize()
        if let saved = d.string(forKey: Keys.lastText), !saved.isEmpty {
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

    static func loadIdleTimeoutMinutes() -> Int {
        let v = sharedDefaults.integer(forKey: Keys.idleTimeoutMinutes)
        return v > 0 ? v : 15
    }

    static func saveIdleTimeoutMinutes(_ minutes: Int) {
        sharedDefaults.set(minutes, forKey: Keys.idleTimeoutMinutes)
    }
}
