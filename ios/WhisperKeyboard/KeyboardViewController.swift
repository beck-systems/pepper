import SwiftUI
import UIKit

@MainActor
final class KeyboardBridgeModel: ObservableObject {
    @Published var statusBanner: String? = nil
    @Published var lastInsertedText: String? = nil
    @Published var availableTranscript: String? = nil
    @Published var hasFullAccess: Bool = false
    @Published var needsGlobeKey: Bool = true
    @Published var hasAppGroup: Bool = SharedBridge.isAppGroupAvailable

    // Live zero-hop background session state
    @Published var bgPhase: BackgroundSessionPhase = .inactive
    @Published var bgAlive: Bool = false
    @Published var waveformLevels: [CGFloat] = Array(repeating: 0.12, count: 18)
    @Published var recordingElapsed: TimeInterval = 0
}

final class KeyboardViewController: UIInputViewController {
    private let theme = ThemeStore()
    private let bridgeModel = KeyboardBridgeModel()
    private var hostingController: UIHostingController<CatppuccinKeyboardView>?
    private var pollTimer: Timer?
    private var recordingStartedAt: Date?

    override func viewDidLoad() {
        super.viewDidLoad()

        bridgeModel.hasFullAccess = hasFullAccess
        bridgeModel.needsGlobeKey = needsInputModeSwitchKey
        bridgeModel.hasAppGroup = SharedBridge.isAppGroupAvailable

        let keyboardView = CatppuccinKeyboardView(
            theme: theme,
            model: bridgeModel,
            onPrimaryMicTap: { [weak self] in self?.handlePrimaryMicTap() },
            onCancelRecording: { [weak self] in self?.handleCancelRecording() },
            onInsertText: { [weak self] text in self?.insertText(text) },
            onInsertLatest: { [weak self] in self?.insertLatestAvailable() },
            onUndoLastInsert: { [weak self] in self?.undoLastInsertedText() },
            onDeleteBackward: { [weak self] in self?.textDocumentProxy.deleteBackward() },
            onReturnTap: { [weak self] in self?.textDocumentProxy.insertText("\n") },
            onNextKeyboard: { [weak self] in self?.advanceToNextInputMode() }
        )

        let host = UIHostingController(rootView: keyboardView)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear

        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.heightAnchor.constraint(equalToConstant: 256),
        ])
        host.didMove(toParent: self)
        self.hostingController = host

        DarwinNotify.observe(DarwinNotify.evtStateChanged, observer: self) { [weak self] in
            self?.syncWithHostApp()
        }
    }

    deinit {
        pollTimer?.invalidate()
        DarwinNotify.removeAll(for: self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        theme.reload()
        bridgeModel.hasFullAccess = hasFullAccess
        bridgeModel.needsGlobeKey = needsInputModeSwitchKey
        bridgeModel.hasAppGroup = SharedBridge.isAppGroupAvailable
        syncWithHostApp()
        startPolling()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pollTimer?.invalidate()
        pollTimer = nil
    }

    // MARK: - Live Sync & Metering

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollTick()
            }
        }
    }

    private func pollTick() {
        let state = SharedBridge.readLiveSessionState()
        bridgeModel.bgAlive = state.isAlive
        bridgeModel.bgPhase = state.phase

        if state.phase == .recording {
            if let started = state.startedAt {
                recordingStartedAt = started
                bridgeModel.recordingElapsed = max(0, Date().timeIntervalSince(started))
            }
            bridgeModel.waveformLevels.removeFirst()
            bridgeModel.waveformLevels.append(CGFloat(state.level))
        } else {
            recordingStartedAt = nil
            bridgeModel.recordingElapsed = 0
        }

        // Also catch any transcript published between Darwin notifications.
        if let pending = SharedBridge.consumePendingKeyboardTranscript() {
            applyIncomingTranscript(pending)
        }
    }

    private func syncWithHostApp() {
        let state = SharedBridge.readLiveSessionState()
        bridgeModel.bgAlive = state.isAlive
        bridgeModel.bgPhase = state.phase
        if let err = state.error, state.phase == .error {
            bridgeModel.statusBanner = err
        }

        if let pending = SharedBridge.consumePendingKeyboardTranscript() {
            applyIncomingTranscript(pending)
        }
        bridgeModel.availableTranscript = SharedBridge.latestAvailableTranscript(hasFullAccess: hasFullAccess)
    }

    private func applyIncomingTranscript(_ text: String) {
        insertText(text)
        bridgeModel.lastInsertedText = text
        bridgeModel.availableTranscript = text
        bridgeModel.statusBanner = "Inserted ✓"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            if self?.bridgeModel.statusBanner == "Inserted ✓" {
                self?.bridgeModel.statusBanner = nil
            }
        }
    }

    // MARK: - Zero-Hop Mic Control

    private func handlePrimaryMicTap() {
        // If background host app is armed and alive: stay 100% IN-PLACE (zero app hop!).
        if bridgeModel.bgAlive {
            switch bridgeModel.bgPhase {
            case .armed:
                bridgeModel.waveformLevels = Array(repeating: 0.12, count: 18)
                bridgeModel.bgPhase = .recording
                recordingStartedAt = Date()
                DarwinNotify.post(DarwinNotify.cmdStartRecording)
            case .recording:
                bridgeModel.bgPhase = .transcribing
                DarwinNotify.post(DarwinNotify.cmdStopRecording)
            case .transcribing:
                break
            case .inactive, .error:
                openHostURL(bridgeModel.hasAppGroup ? SharedBridge.armDeepLink : SharedBridge.dictateDeepLink)
            }
            return
        }

        // Not armed yet: one-time hop to arm (if App Group available), or direct dictation fallback (free Apple ID).
        if bridgeModel.hasAppGroup {
            openHostURL(SharedBridge.armDeepLink)
        } else {
            openHostURL(SharedBridge.dictateDeepLink)
        }
    }

    private func handleCancelRecording() {
        guard bridgeModel.bgAlive && bridgeModel.bgPhase == .recording else { return }
        bridgeModel.bgPhase = .armed
        bridgeModel.recordingElapsed = 0
        DarwinNotify.post(DarwinNotify.cmdCancelRecording)
    }

    private func insertText(_ text: String) {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let needsLeadingSpace = !before.isEmpty && !before.hasSuffix(" ") && !before.hasSuffix("\n")
            && !(text.count == 1 && ".,?!—:\n ".contains(text))
        let payload = needsLeadingSpace ? " \(text)" : text
        textDocumentProxy.insertText(payload)
    }

    private func insertLatestAvailable() {
        guard let latest = SharedBridge.latestAvailableTranscript(hasFullAccess: hasFullAccess) else {
            bridgeModel.statusBanner = hasFullAccess
                ? "No recent transcript yet"
                : "Enable Allow Full Access in Settings → Keyboards"
            return
        }
        applyIncomingTranscript(latest)
    }

    private func undoLastInsertedText() {
        guard let inserted = bridgeModel.lastInsertedText, !inserted.isEmpty else { return }
        for _ in 0..<inserted.count {
            textDocumentProxy.deleteBackward()
        }
        bridgeModel.lastInsertedText = nil
        bridgeModel.statusBanner = "Undone"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            if self?.bridgeModel.statusBanner == "Undone" {
                self?.bridgeModel.statusBanner = nil
            }
        }
    }

    private func openHostURL(_ url: URL) {
        guard hasFullAccess else {
            bridgeModel.statusBanner = "Turn on Allow Full Access in Settings → Keyboards → Whisper"
            return
        }
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                application.open(url, options: [:], completionHandler: nil)
                return
            }
            responder = current.next
        }
    }
}
