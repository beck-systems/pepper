import AppKit
import ApplicationServices
import Carbon
import Foundation

enum InjectionOutcome {
    case pasted
    case copiedNeedsAccessibility
    case copiedOnly
}

enum TextInjector {
    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func requestAccessibilityPrompt() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openKeyboardSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    static func injectText(_ text: String, autoPaste: Bool, restoreClipboard: Bool) -> InjectionOutcome {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .copiedOnly }

        let pasteboard = NSPasteboard.general
        let previousString = restoreClipboard ? pasteboard.string(forType: .string) : nil
        let previousChangeCount = pasteboard.changeCount

        pasteboard.clearContents()
        pasteboard.setString(trimmed, forType: .string)

        guard autoPaste else {
            return .copiedOnly
        }

        guard isAccessibilityTrusted else {
            return .copiedNeedsAccessibility
        }

        // Brief delay ensures pasteboard update is visible to the frontmost app before Cmd+V.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            postCommandV()

            if restoreClipboard, let previousString {
                let injectedChangeCount = pasteboard.changeCount
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    // Only restore if the user hasn't copied something else in the meantime.
                    if pasteboard.changeCount == injectedChangeCount && injectedChangeCount != previousChangeCount {
                        pasteboard.clearContents()
                        pasteboard.setString(previousString, forType: .string)
                    }
                }
            }
        }

        return .pasted
    }

    private static func postCommandV() {
        let source = CGEventSource(stateID: .hidSystemState)
        let vKeyCode = CGKeyCode(kVK_ANSI_V)

        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) else {
            return
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand

        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
