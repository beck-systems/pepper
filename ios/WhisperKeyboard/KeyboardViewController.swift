import SwiftUI
import UIKit

@MainActor
final class KeyboardBridgeModel: ObservableObject {
    @Published var statusBanner: String? = nil
    @Published var lastInsertedText: String? = nil
    @Published var availableTranscript: String? = nil
    @Published var hasFullAccess: Bool = false
    @Published var needsGlobeKey: Bool = true

    // Full QWERTY + Swipe typing state
    @Published var shiftState: ShiftState = .shifted
    @Published var suggestions: [String] = []

    // Live zero-hop background Whisper session state (via 127.0.0.1 loopback IPC)
    @Published var bgPhase: BackgroundSessionPhase = .inactive
    @Published var bgAlive: Bool = false
    @Published var waveformLevels: [CGFloat] = Array(repeating: 0.12, count: 16)
    @Published var recordingElapsed: TimeInterval = 0
}

final class KeyboardViewController: UIInputViewController {
    private let theme = ThemeStore()
    private let bridgeModel = KeyboardBridgeModel()
    private let swipeEngine = SwipeTypingEngine()
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    private var hostingController: UIHostingController<CatppuccinKeyboardView>?
    private var pollTimer: Timer?
    private var deleteRepeatTimer: Timer?
    private var lastShiftTapAt: Date?
    private var lastSpaceTapAt: Date?
    private var lastSwipedLength: Int = 0
    private var lastInsertedViaSwipe: Bool = false

    override func viewDidLoad() {
        super.viewDidLoad()

        haptic.prepare()
        bridgeModel.hasFullAccess = hasFullAccess
        bridgeModel.needsGlobeKey = needsInputModeSwitchKey

        let keyboardView = CatppuccinKeyboardView(
            theme: theme,
            model: bridgeModel,
            onPrimaryMicTap: { [weak self] in self?.handlePrimaryMicTap() },
            onCancelRecording: { [weak self] in self?.handleCancelRecording() },
            onKeyTap: { [weak self] text in self?.handleKeyTap(text) },
            onSwipeComplete: { [weak self] points in self?.handleSwipeComplete(points) },
            onSuggestionTap: { [weak self] word in self?.handleSuggestionTap(word) },
            onInsertLatest: { [weak self] in self?.insertLatestAvailable() },
            onUndoLastInsert: { [weak self] in self?.undoLastInsertedText() },
            onShiftTap: { [weak self] in self?.handleShiftTap() },
            onSpaceTap: { [weak self] in self?.handleSpaceTap() },
            onDeleteTap: { [weak self] in self?.handleDeleteBackward() },
            onDeleteHoldStart: { [weak self] in self?.startRepeatDelete() },
            onDeleteHoldEnd: { [weak self] in self?.stopRepeatDelete() },
            onReturnTap: { [weak self] in self?.handleReturnTap() },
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
            host.view.heightAnchor.constraint(equalToConstant: 264),
        ])
        host.didMove(toParent: self)
        self.hostingController = host

        DarwinNotify.observe(DarwinNotify.evtStateChanged, observer: self) { [weak self] in
            self?.syncWithHostApp()
        }
    }

    deinit {
        pollTimer?.invalidate()
        deleteRepeatTimer?.invalidate()
        DarwinNotify.removeAll(for: self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        theme.reload()
        bridgeModel.hasFullAccess = hasFullAccess
        bridgeModel.needsGlobeKey = needsInputModeSwitchKey
        updateAutoCapitalization()
        syncWithHostApp()
        startPolling()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pollTimer?.invalidate()
        pollTimer = nil
        stopRepeatDelete()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        updateAutoCapitalization()
    }

    // MARK: - QWERTY Tap & Swipe Typing

    private func handleKeyTap(_ text: String) {
        haptic.impactOccurred()
        lastInsertedViaSwipe = false
        lastSwipedLength = 0
        textDocumentProxy.insertText(text)

        if bridgeModel.shiftState == .shifted && text.rangeOfCharacter(from: .letters) != nil {
            bridgeModel.shiftState = .lowercase
        }
        refreshTapSuggestions()
    }

    private func handleSwipeComplete(_ normalizedPoints: [CGPoint]) {
        let candidates = swipeEngine.decodeSwipe(normalizedPoints: normalizedPoints, maxResults: 3)
        guard let topRaw = candidates.first else { return }

        haptic.impactOccurred()
        let formattedTop = applyShiftCasing(to: topRaw)
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let needsLeadingSpace = !before.isEmpty && !before.hasSuffix(" ") && !before.hasSuffix("\n") && !before.hasSuffix("(") && !before.hasSuffix("\"")
        let payload = needsLeadingSpace ? " \(formattedTop)" : formattedTop

        textDocumentProxy.insertText(payload)
        lastInsertedViaSwipe = true
        lastSwipedLength = formattedTop.count

        if bridgeModel.shiftState == .shifted {
            bridgeModel.shiftState = .lowercase
        }

        // Show top 3 swipe candidates so tapping #2 or #3 swaps the word immediately.
        bridgeModel.suggestions = candidates.map { applyShiftCasingIfNeeded($0, reference: formattedTop) }
    }

    private func handleSuggestionTap(_ word: String) {
        haptic.impactOccurred()
        if lastInsertedViaSwipe && lastSwipedLength > 0 {
            for _ in 0..<lastSwipedLength {
                textDocumentProxy.deleteBackward()
            }
            textDocumentProxy.insertText(word)
            lastSwipedLength = word.count
            return
        }

        // Replace currently typed partial word + add trailing space
        let current = currentWordBeforeCursor()
        for _ in 0..<current.count {
            textDocumentProxy.deleteBackward()
        }
        textDocumentProxy.insertText(word + " ")
        bridgeModel.suggestions = []
        updateAutoCapitalization()
    }

    private func handleShiftTap() {
        haptic.impactOccurred()
        let now = Date()
        if let prev = lastShiftTapAt, now.timeIntervalSince(prev) <= 0.35, bridgeModel.shiftState == .shifted {
            bridgeModel.shiftState = .capsLock
            lastShiftTapAt = nil
            return
        }
        lastShiftTapAt = now
        switch bridgeModel.shiftState {
        case .lowercase:
            bridgeModel.shiftState = .shifted
        case .shifted, .capsLock:
            bridgeModel.shiftState = .lowercase
        }
    }

    private func handleSpaceTap() {
        haptic.impactOccurred()
        lastInsertedViaSwipe = false
        lastSwipedLength = 0
        bridgeModel.suggestions = []

        // Double-space inserts ". " after a word
        let now = Date()
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        if let prev = lastSpaceTapAt,
           now.timeIntervalSince(prev) <= 0.35,
           before.hasSuffix(" "),
           before.dropLast().last?.isLetter == true || before.dropLast().last?.isNumber == true {
            textDocumentProxy.deleteBackward()
            textDocumentProxy.insertText(". ")
            lastSpaceTapAt = nil
            updateAutoCapitalization()
            return
        }

        lastSpaceTapAt = now
        textDocumentProxy.insertText(" ")
        updateAutoCapitalization()
    }

    private func handleReturnTap() {
        haptic.impactOccurred()
        lastInsertedViaSwipe = false
        lastSwipedLength = 0
        bridgeModel.suggestions = []
        textDocumentProxy.insertText("\n")
        updateAutoCapitalization()
    }

    private func handleDeleteBackward() {
        haptic.impactOccurred()
        // If user immediately hits backspace right after a swipe, delete the whole swiped word cleanly!
        if lastInsertedViaSwipe && lastSwipedLength > 0 {
            for _ in 0..<lastSwipedLength {
                textDocumentProxy.deleteBackward()
            }
            if (textDocumentProxy.documentContextBeforeInput ?? "").hasSuffix(" ") {
                textDocumentProxy.deleteBackward()
            }
            lastInsertedViaSwipe = false
            lastSwipedLength = 0
            bridgeModel.suggestions = []
            updateAutoCapitalization()
            return
        }

        textDocumentProxy.deleteBackward()
        refreshTapSuggestions()
        updateAutoCapitalization()
    }

    private func startRepeatDelete() {
        stopRepeatDelete()
        deleteRepeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.lastInsertedViaSwipe = false
                self.lastSwipedLength = 0
                self.textDocumentProxy.deleteBackward()
            }
        }
    }

    private func stopRepeatDelete() {
        deleteRepeatTimer?.invalidate()
        deleteRepeatTimer = nil
        refreshTapSuggestions()
        updateAutoCapitalization()
    }

    private func currentWordBeforeCursor() -> String {
        guard let before = textDocumentProxy.documentContextBeforeInput, !before.isEmpty else {
            return ""
        }
        var chars: [Character] = []
        for ch in before.reversed() {
            if ch.isLetter || ch == "'" {
                chars.append(ch)
            } else {
                break
            }
        }
        return String(chars.reversed())
    }

    private func refreshTapSuggestions() {
        let partial = currentWordBeforeCursor()
        if partial.count >= 2 {
            bridgeModel.suggestions = swipeEngine.suggestions(forCurrentWord: partial, maxResults: 3)
        } else {
            bridgeModel.suggestions = []
        }
    }

    private func updateAutoCapitalization() {
        guard bridgeModel.shiftState != .capsLock else { return }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        if before.isEmpty || before.hasSuffix("\n") || before.hasSuffix(". ") || before.hasSuffix("? ") || before.hasSuffix("! ") {
            bridgeModel.shiftState = .shifted
        } else if before.last?.isLetter == true {
            bridgeModel.shiftState = .lowercase
        }
    }

    private func applyShiftCasing(to word: String) -> String {
        switch bridgeModel.shiftState {
        case .capsLock:
            return word.uppercased()
        case .shifted:
            return word.prefix(1).uppercased() + word.dropFirst()
        case .lowercase:
            return word
        }
    }

    private func applyShiftCasingIfNeeded(_ candidate: String, reference: String) -> String {
        if reference == reference.uppercased() && reference.count > 1 {
            return candidate.uppercased()
        }
        if let first = reference.first, first.isUppercase {
            return candidate.prefix(1).uppercased() + candidate.dropFirst()
        }
        return candidate
    }

    // MARK: - Live Whisper Zero-Hop Sync, Live Streaming & Metering

    private var pollInFlight = false
    private var lastConsumedPendingId: String? = nil
    private var activeStreamingSessionId: String? = nil
    private var streamedText: String = ""
    private var needsLeadingSpaceForStream: Bool = false

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncWithHostApp()
            }
        }
    }

    private func syncWithHostApp() {
        // Primary path: live 127.0.0.1 loopback directly into backgrounded WhisperiOS RAM
        // (always fresh even while WhisperiOS is in the background, whereas iOS restricts
        // background writes to UIPasteboard).
        if hasFullAccess {
            guard !pollInFlight else { return }
            pollInFlight = true
            LoopbackIPCClient.send("status") { [weak self] resp in
                guard let self else { return }
                self.pollInFlight = false
                if let resp {
                    self.applyHostResponse(resp)
                } else if let boardState = PrivatePasteboardIPC.readState() {
                    self.applyHostResponse(boardState)
                } else {
                    self.applyHostResponse(nil)
                }
            }
            return
        }

        // Fallback when Full Access is off: private named pasteboard only.
        if let boardState = PrivatePasteboardIPC.readState() {
            applyHostResponse(boardState)
        } else {
            applyHostResponse(nil)
        }
    }

    private func applyHostResponse(_ resp: LoopbackIPCResponse?) {
        guard let resp else {
            if bridgeModel.bgAlive { bridgeModel.bgAlive = false }
            if bridgeModel.bgPhase != .inactive { bridgeModel.bgPhase = .inactive }
            if bridgeModel.recordingElapsed != 0 { bridgeModel.recordingElapsed = 0 }
            return
        }

        let phase = BackgroundSessionPhase(rawValue: resp.phase) ?? .inactive
        let alive = (phase != .inactive)
        if bridgeModel.bgAlive != alive { bridgeModel.bgAlive = alive }
        if bridgeModel.bgPhase != phase { bridgeModel.bgPhase = phase }
        if abs(bridgeModel.recordingElapsed - resp.elapsed) >= 0.05 {
            bridgeModel.recordingElapsed = resp.elapsed
        }
        if bridgeModel.availableTranscript != resp.lastText {
            bridgeModel.availableTranscript = resp.lastText
        }

        if let flavor = CatppuccinFlavor(rawValue: resp.flavor), theme.flavor != flavor {
            theme.flavor = flavor
        }

        if phase == .recording {
            bridgeModel.waveformLevels.removeFirst()
            bridgeModel.waveformLevels.append(CGFloat(max(0.08, min(1.0, resp.level))))

            // LIVE STREAMING: actively push partial Whisper text into the text window as the user talks!
            if let sid = resp.sessionId, let live = resp.liveText, !live.isEmpty {
                applyLiveStreamUpdate(sessionId: sid, liveText: live)
            }
        }

        if let err = resp.error, !err.isEmpty, phase == .error {
            bridgeModel.statusBanner = err
        }

        // AUTO-PUSH FINAL TRANSCRIPT (zero confirmation tap needed!)
        if let pid = resp.pendingId,
           pid != lastConsumedPendingId,
           let pending = resp.pendingText,
           !pending.isEmpty {
            lastConsumedPendingId = pid
            finalizeStreamOrInsert(sessionId: pid, finalText: pending)
            DarwinNotify.post(DarwinNotify.cmdConsumePending)
            if hasFullAccess {
                LoopbackIPCClient.send("consume") { _ in }
            }
        } else if phase == .armed && activeStreamingSessionId != nil && resp.pendingId == nil {
            // Host returned to armed cleanly (e.g. short recording with empty final pass);
            // keep any already-streamed words intact rather than deleting them!
            activeStreamingSessionId = nil
            streamedText = ""
            needsLeadingSpaceForStream = false
        }
    }

    /// Computes minimal common-prefix edit so live text streams smoothly into the chat box without flicker.
    private func applyLiveStreamUpdate(sessionId: String, liveText: String) {
        lastInsertedViaSwipe = false
        lastSwipedLength = 0
        bridgeModel.suggestions = []

        if activeStreamingSessionId != sessionId {
            activeStreamingSessionId = sessionId
            streamedText = ""
            let before = textDocumentProxy.documentContextBeforeInput ?? ""
            needsLeadingSpaceForStream = !before.isEmpty && !before.hasSuffix(" ") && !before.hasSuffix("\n")
        }

        let target = (needsLeadingSpaceForStream ? " " : "") + liveText
        applyStreamDelta(from: streamedText, to: target)
        streamedText = target
    }

    private func finalizeStreamOrInsert(sessionId: String, finalText: String) {
        lastInsertedViaSwipe = false
        lastSwipedLength = 0
        bridgeModel.suggestions = []

        if activeStreamingSessionId == sessionId {
            let target = (needsLeadingSpaceForStream ? " " : "") + finalText
            applyStreamDelta(from: streamedText, to: target)
            activeStreamingSessionId = nil
            streamedText = ""
            needsLeadingSpaceForStream = false
        } else {
            let before = textDocumentProxy.documentContextBeforeInput ?? ""
            let needsLeadingSpace = !before.isEmpty && !before.hasSuffix(" ") && !before.hasSuffix("\n")
            textDocumentProxy.insertText(needsLeadingSpace ? " \(finalText)" : finalText)
        }

        bridgeModel.lastInsertedText = finalText
        bridgeModel.availableTranscript = finalText
        bridgeModel.statusBanner = "Inserted ✓"
        updateAutoCapitalization()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            if self?.bridgeModel.statusBanner == "Inserted ✓" {
                self?.bridgeModel.statusBanner = nil
            }
        }
    }

    private func applyStreamDelta(from oldText: String, to newText: String) {
        if oldText == newText { return }
        let oldChars = Array(oldText)
        let newChars = Array(newText)

        var common = 0
        let limit = min(oldChars.count, newChars.count)
        while common < limit && oldChars[common] == newChars[common] {
            common += 1
        }

        let toDelete = oldChars.count - common
        if toDelete > 0 {
            for _ in 0..<toDelete {
                textDocumentProxy.deleteBackward()
            }
        }

        if common < newChars.count {
            let suffix = String(newChars[common...])
            textDocumentProxy.insertText(suffix)
        }
    }

    private func applyIncomingTranscript(_ text: String) {
        finalizeStreamOrInsert(sessionId: UUID().uuidString, finalText: text)
    }

    private func handlePrimaryMicTap() {
        haptic.impactOccurred()

        if bridgeModel.bgAlive {
            switch bridgeModel.bgPhase {
            case .armed:
                activeStreamingSessionId = nil
                streamedText = ""
                needsLeadingSpaceForStream = false
                bridgeModel.waveformLevels = Array(repeating: 0.12, count: 16)
                bridgeModel.bgPhase = .recording
                DarwinNotify.post(DarwinNotify.cmdStartRecording)
                if hasFullAccess {
                    LoopbackIPCClient.send("start") { [weak self] resp in
                        if let resp { self?.applyHostResponse(resp) }
                    }
                }
            case .recording:
                bridgeModel.bgPhase = .transcribing
                DarwinNotify.post(DarwinNotify.cmdStopRecording)
                if hasFullAccess {
                    LoopbackIPCClient.send("stop") { [weak self] resp in
                        if let resp { self?.applyHostResponse(resp) }
                    }
                }
            case .transcribing:
                break
            case .inactive, .error:
                openHostURL(SharedBridge.armDeepLink)
            }
            return
        }

        // Not armed yet: one-time hop to arm the background audio session.
        openHostURL(SharedBridge.armDeepLink)
    }

    private func handleCancelRecording() {
        guard bridgeModel.bgAlive && bridgeModel.bgPhase == .recording else { return }
        // Cleanly remove any live-streamed draft text on explicit cancel.
        if !streamedText.isEmpty {
            for _ in 0..<streamedText.count {
                textDocumentProxy.deleteBackward()
            }
        }
        activeStreamingSessionId = nil
        streamedText = ""
        needsLeadingSpaceForStream = false
        bridgeModel.bgPhase = .armed
        bridgeModel.recordingElapsed = 0
        DarwinNotify.post(DarwinNotify.cmdCancelRecording)
        if hasFullAccess {
            LoopbackIPCClient.send("cancel") { [weak self] resp in
                if let resp { self?.applyHostResponse(resp) }
            }
        }
    }

    private func insertLatestAvailable() {
        if let latest = bridgeModel.availableTranscript, !latest.isEmpty {
            applyIncomingTranscript(latest)
            return
        }
        if hasFullAccess, let clip = UIPasteboard.general.string, !clip.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            applyIncomingTranscript(clip.trimmingCharacters(in: .whitespacesAndNewlines))
            return
        }
        bridgeModel.statusBanner = "No recent transcript yet"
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
