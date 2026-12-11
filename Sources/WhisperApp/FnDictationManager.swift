import AppKit
import AVFoundation
import Carbon
import Foundation
import SwiftUI

enum FnTriggerMode: String, CaseIterable, Identifiable {
    case hold = "hold"
    case doubleTap = "doubleTap"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .hold: return "Hold Fn"
        case .doubleTap: return "Double-tap Fn"
        }
    }

    var shortHint: String {
        switch self {
        case .hold: return "Release Fn to paste"
        case .doubleTap: return "Tap Fn to stop · Esc cancels"
        }
    }
}

enum DictationPhase: Equatable {
    case idle
    case listening
    case transcribing
}

@MainActor
final class FnDictationManager: ObservableObject {
    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
            updateMonitors()
            if isEnabled {
                preloadIfReady()
            }
            onStateChange?()
        }
    }

    @Published var triggerMode: FnTriggerMode {
        didSet {
            UserDefaults.standard.set(triggerMode.rawValue, forKey: Keys.triggerMode)
            resetKeyState()
            onStateChange?()
        }
    }

    @Published var autoPaste: Bool {
        didSet {
            UserDefaults.standard.set(autoPaste, forKey: Keys.autoPaste)
            onStateChange?()
        }
    }

    @Published var restoreClipboard: Bool {
        didSet {
            UserDefaults.standard.set(restoreClipboard, forKey: Keys.restoreClipboard)
        }
    }

    @Published var selectedModel: String {
        didSet {
            UserDefaults.standard.set(selectedModel, forKey: Keys.model)
            preloadIfReady()
        }
    }

    @Published var selectedLanguage: String {
        didSet {
            UserDefaults.standard.set(selectedLanguage, forKey: Keys.language)
        }
    }

    @Published var phase: DictationPhase = .idle {
        didSet { onStateChange?() }
    }
    @Published var accessibilityGranted: Bool = TextInjector.isAccessibilityTrusted
    @Published var microphoneGranted: Bool = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized

    var onStateChange: (() -> Void)?

    private let engine: WhisperEngine
    private let recorder: AudioRecorder
    private let hud: DictationHUDController

    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var permissionTimer: Timer?

    // Fn key state machine
    private var isFnPhysicallyDown = false
    private var otherKeyPressedDuringFn = false
    private var holdStartTask: Task<Void, Never>?
    private var recordingStartedAt: Date?
    private var lastCleanFnTapAt: Date?

    private enum Keys {
        static let enabled = "Whisper.FnDictation.enabled"
        static let triggerMode = "Whisper.FnDictation.triggerMode"
        static let autoPaste = "Whisper.FnDictation.autoPaste"
        static let restoreClipboard = "Whisper.FnDictation.restoreClipboard"
        static let model = "Whisper.Settings.model"
        static let language = "Whisper.Settings.language"
    }

    init(engine: WhisperEngine, recorder: AudioRecorder, theme: ThemeManager) {
        self.engine = engine
        self.recorder = recorder
        self.hud = DictationHUDController(recorder: recorder, theme: theme)

        let defaults = UserDefaults.standard
        if defaults.object(forKey: Keys.enabled) == nil {
            defaults.set(true, forKey: Keys.enabled)
        }
        if defaults.object(forKey: Keys.autoPaste) == nil {
            defaults.set(true, forKey: Keys.autoPaste)
        }
        if defaults.object(forKey: Keys.restoreClipboard) == nil {
            defaults.set(true, forKey: Keys.restoreClipboard)
        }

        self.isEnabled = defaults.bool(forKey: Keys.enabled)
        self.triggerMode = FnTriggerMode(rawValue: defaults.string(forKey: Keys.triggerMode) ?? "") ?? .hold
        self.autoPaste = defaults.bool(forKey: Keys.autoPaste)
        self.restoreClipboard = defaults.bool(forKey: Keys.restoreClipboard)
        self.selectedModel = defaults.string(forKey: Keys.model) ?? "base"
        self.selectedLanguage = defaults.string(forKey: Keys.language) ?? "auto"

        self.hud.onCancel = { [weak self] in
            self?.cancelActiveDictation()
        }
        self.hud.onStop = { [weak self] in
            self?.finishDictationRecording()
        }

        updateMonitors()
        startPermissionPolling()
    }

    func refreshPermissions() {
        let ax = TextInjector.isAccessibilityTrusted
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        if ax != accessibilityGranted {
            accessibilityGranted = ax
            if ax && isEnabled {
                // Re-attach global monitors immediately once Accessibility is granted.
                updateMonitors()
            }
            onStateChange?()
        }
        if mic != microphoneGranted {
            microphoneGranted = mic
        }
    }

    func preloadIfReady() {
        guard isEnabled, engine.isReady, !engine.isBusy else { return }
        engine.preload(model: selectedModel)
    }

    func shutdown() {
        permissionTimer?.invalidate()
        permissionTimer = nil
        removeMonitors()
        hud.hide()
    }

    private func startPermissionPolling() {
        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshPermissions()
            }
        }
    }

    private func updateMonitors() {
        removeMonitors()
        resetKeyState()

        guard isEnabled else { return }

        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleFlagsChanged(event)
            }
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleFlagsChanged(event)
            }
            return event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleKeyDown(event)
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleKeyDown(event)
            }
            return event
        }
    }

    private func removeMonitors() {
        if let m = globalFlagsMonitor { NSEvent.removeMonitor(m) }
        if let m = localFlagsMonitor { NSEvent.removeMonitor(m) }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m) }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m) }
        globalFlagsMonitor = nil
        localFlagsMonitor = nil
        globalKeyMonitor = nil
        localKeyMonitor = nil
    }

    private func resetKeyState() {
        holdStartTask?.cancel()
        holdStartTask = nil
        isFnPhysicallyDown = false
        otherKeyPressedDuringFn = false
        lastCleanFnTapAt = nil
    }

    // MARK: - Key Event Handling

    private func handleKeyDown(_ event: NSEvent) {
        // Any non-Fn key pressed while holding Fn indicates a combo (e.g., Fn+Delete, Fn+Arrow).
        if isFnPhysicallyDown {
            otherKeyPressedDuringFn = true
            holdStartTask?.cancel()
            holdStartTask = nil
        }

        // Escape cancels an active dictation recording.
        if event.keyCode == UInt16(kVK_Escape), phase == .listening {
            cancelActiveDictation()
        }
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        // Only react to the physical Fn / Globe key (keyCode 63), never arrow keys or other modifiers.
        guard event.keyCode == UInt16(kVK_Function) else { return }

        let fnNowDown = event.modifierFlags.contains(.function)
        if fnNowDown == isFnPhysicallyDown { return }
        isFnPhysicallyDown = fnNowDown

        switch triggerMode {
        case .hold:
            handleHoldModeTransition(fnDown: fnNowDown)
        case .doubleTap:
            handleDoubleTapModeTransition(fnDown: fnNowDown)
        }
    }

    private func handleHoldModeTransition(fnDown: Bool) {
        if fnDown {
            otherKeyPressedDuringFn = false
            guard phase == .idle else { return }

            holdStartTask?.cancel()
            holdStartTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 220_000_000) // 220ms prevents accidental single-tap triggers
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.isFnPhysicallyDown, !self.otherKeyPressedDuringFn, self.phase == .idle else {
                        return
                    }
                    self.startDictationRecording()
                }
            }
        } else {
            holdStartTask?.cancel()
            holdStartTask = nil

            if phase == .listening {
                let elapsed = Date().timeIntervalSince(recordingStartedAt ?? Date())
                if otherKeyPressedDuringFn || elapsed < 0.25 {
                    cancelActiveDictation()
                } else {
                    finishDictationRecording()
                }
            }
        }
    }

    private func handleDoubleTapModeTransition(fnDown: Bool) {
        if fnDown {
            otherKeyPressedDuringFn = false
            return
        }

        // Key-up for Fn
        guard !otherKeyPressedDuringFn else {
            lastCleanFnTapAt = nil
            return
        }

        if phase == .listening {
            // Single clean tap of Fn stops active recording immediately.
            lastCleanFnTapAt = nil
            finishDictationRecording()
            return
        }

        guard phase == .idle else { return }

        let now = Date()
        if let prev = lastCleanFnTapAt, now.timeIntervalSince(prev) <= 0.45 {
            lastCleanFnTapAt = nil
            startDictationRecording()
        } else {
            lastCleanFnTapAt = now
        }
    }

    // MARK: - Recording & Transcription Lifecycle

    func startDictationRecording() {
        guard phase == .idle else { return }
        guard engine.isReady else {
            hud.show(.notice(message: "Whisper engine is still starting…"), autoHideAfter: 2.2)
            return
        }
        guard !engine.isBusy else {
            hud.show(.notice(message: "Whisper is busy transcribing another file."), autoHideAfter: 2.2)
            return
        }

        let authStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if authStatus == .denied || authStatus == .restricted {
            hud.show(.notice(message: "Enable Microphone access for Whisper in System Settings."), autoHideAfter: 3.0)
            return
        }

        recorder.startRecording()

        // If permission prompt just appeared (notDetermined), recording won't be active synchronously yet.
        if authStatus == .notDetermined {
            hud.show(.notice(message: "Allow Microphone permission, then press Fn again."), autoHideAfter: 3.0)
            return
        }

        if let err = recorder.permissionError {
            hud.show(.notice(message: err), autoHideAfter: 3.0)
            return
        }

        recordingStartedAt = Date()
        phase = .listening
        hud.show(.listening(hint: triggerMode.shortHint))
    }

    func cancelActiveDictation() {
        holdStartTask?.cancel()
        holdStartTask = nil
        if recorder.isRecording {
            if let url = recorder.stopRecording() {
                try? FileManager.default.removeItem(at: url)
            }
        }
        phase = .idle
        hud.hide()
    }

    func finishDictationRecording() {
        guard phase == .listening else { return }
        guard let audioURL = recorder.stopRecording() else {
            phase = .idle
            hud.hide()
            return
        }

        phase = .transcribing
        hud.show(.transcribing(message: "Transcribing…"))

        engine.transcribe(
            fileURL: audioURL,
            displayName: "Fn Dictation (\(shortTimeStamp()))",
            model: selectedModel,
            language: selectedLanguage,
            task: .transcribe
        ) { [weak self] outcome in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.phase = .idle
                switch outcome {
                case .success(let result):
                    let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if text.isEmpty {
                        self.hud.show(.notice(message: "No speech detected."), autoHideAfter: 1.8)
                        return
                    }
                    let injection = TextInjector.injectText(
                        text,
                        autoPaste: self.autoPaste,
                        restoreClipboard: self.restoreClipboard
                    )
                    switch injection {
                    case .pasted:
                        self.hud.show(.done(badge: "Pasted", snippet: text), autoHideAfter: 1.6)
                    case .copiedNeedsAccessibility:
                        self.hud.show(
                            .done(badge: "Copied (enable Accessibility for auto-paste)", snippet: text),
                            autoHideAfter: 2.8
                        )
                    case .copiedOnly:
                        self.hud.show(.done(badge: "Copied to Clipboard", snippet: text), autoHideAfter: 1.8)
                    }

                case .failure(let error):
                    self.hud.show(.notice(message: error.localizedDescription), autoHideAfter: 2.8)
                }
            }
        }
    }

    private func shortTimeStamp() -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df.string(from: Date())
    }
}
