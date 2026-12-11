import AppKit
import Foundation

@MainActor
final class MenuBarController: NSObject {
    private var statusItem: NSStatusItem?
    private weak var fnDictation: FnDictationManager?
    private var onShowWindow: (() -> Void)?

    func setup(fnDictation: FnDictationManager, onShowWindow: @escaping () -> Void) {
        self.fnDictation = fnDictation
        self.onShowWindow = onShowWindow

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.statusItem = item
        refresh()
    }

    func refresh() {
        guard let item = statusItem, let fn = fnDictation else { return }

        if let button = item.button {
            let symbolName: String
            switch fn.phase {
            case .listening:
                symbolName = "mic.fill"
            case .transcribing:
                symbolName = "ellipsis.circle.fill"
            case .idle:
                symbolName = fn.isEnabled ? "waveform" : "waveform.slash"
            }
            let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Whisper")
            image?.isTemplate = (fn.phase != .listening)
            button.image = image
            button.contentTintColor = (fn.phase == .listening) ? .systemRed : nil
            button.toolTip = fn.isEnabled
                ? "Whisper · \(fn.triggerMode.displayName) to dictate"
                : "Whisper · Fn Dictation off"
        }

        let menu = NSMenu()

        // Status header
        let statusTitle: String
        switch fn.phase {
        case .listening:
            statusTitle = "● Listening… (\(fn.triggerMode.shortHint))"
        case .transcribing:
            statusTitle = "Transcribing speech…"
        case .idle:
            if !fn.isEnabled {
                statusTitle = "Fn Dictation: Off"
            } else if !fn.accessibilityGranted {
                statusTitle = "Fn Dictation: Needs Accessibility Permission"
            } else {
                statusTitle = "Fn Dictation: Ready (\(fn.triggerMode.displayName))"
            }
        }
        let header = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        // Master toggle
        let enableItem = NSMenuItem(
            title: "Enable Fn (🌐) Dictation",
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        enableItem.target = self
        enableItem.state = fn.isEnabled ? .on : .off
        menu.addItem(enableItem)

        // Trigger mode options
        let holdItem = NSMenuItem(
            title: "Hold Fn (Push-to-Talk)",
            action: #selector(selectHoldMode),
            keyEquivalent: ""
        )
        holdItem.target = self
        holdItem.state = (fn.triggerMode == .hold) ? .on : .off
        menu.addItem(holdItem)

        let doubleTapItem = NSMenuItem(
            title: "Double-tap Fn (Toggle)",
            action: #selector(selectDoubleTapMode),
            keyEquivalent: ""
        )
        doubleTapItem.target = self
        doubleTapItem.state = (fn.triggerMode == .doubleTap) ? .on : .off
        menu.addItem(doubleTapItem)

        menu.addItem(.separator())

        // Auto-paste toggle
        let autoPasteItem = NSMenuItem(
            title: "Auto-Paste into Active App",
            action: #selector(toggleAutoPaste),
            keyEquivalent: ""
        )
        autoPasteItem.target = self
        autoPasteItem.state = fn.autoPaste ? .on : .off
        menu.addItem(autoPasteItem)

        if !fn.accessibilityGranted {
            let axItem = NSMenuItem(
                title: "Grant Accessibility Permission…",
                action: #selector(openAccessibility),
                keyEquivalent: ""
            )
            axItem.target = self
            menu.addItem(axItem)
        }

        menu.addItem(.separator())

        let openItem = NSMenuItem(
            title: "Show Whisper Window",
            action: #selector(showMainWindow),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        let quitItem = NSMenuItem(
            title: "Quit Whisper",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
    }

    @objc private func toggleEnabled() {
        fnDictation?.isEnabled.toggle()
    }

    @objc private func selectHoldMode() {
        fnDictation?.triggerMode = .hold
        if fnDictation?.isEnabled == false {
            fnDictation?.isEnabled = true
        }
    }

    @objc private func selectDoubleTapMode() {
        fnDictation?.triggerMode = .doubleTap
        if fnDictation?.isEnabled == false {
            fnDictation?.isEnabled = true
        }
    }

    @objc private func toggleAutoPaste() {
        fnDictation?.autoPaste.toggle()
    }

    @objc private func openAccessibility() {
        TextInjector.requestAccessibilityPrompt()
        TextInjector.openAccessibilitySettings()
    }

    @objc private func showMainWindow() {
        onShowWindow?()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
