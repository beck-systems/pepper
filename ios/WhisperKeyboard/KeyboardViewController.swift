import SwiftUI
import UIKit

@MainActor
final class KeyboardBridgeModel: ObservableObject {
    @Published var statusBanner: String? = nil
    @Published var lastInsertedText: String? = nil
    @Published var availableTranscript: String? = nil
    @Published var hasFullAccess: Bool = false
    @Published var needsGlobeKey: Bool = true
}

final class KeyboardViewController: UIInputViewController {
    private let theme = ThemeStore()
    private let bridgeModel = KeyboardBridgeModel()
    private var hostingController: UIHostingController<CatppuccinKeyboardView>?

    override func viewDidLoad() {
        super.viewDidLoad()

        bridgeModel.hasFullAccess = hasFullAccess
        bridgeModel.needsGlobeKey = needsInputModeSwitchKey

        let keyboardView = CatppuccinKeyboardView(
            theme: theme,
            model: bridgeModel,
            onDictateTap: { [weak self] in self?.openMainAppToDictate() },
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
            host.view.heightAnchor.constraint(equalToConstant: 248),
        ])
        host.didMove(toParent: self)
        self.hostingController = host
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        theme.reload()
        bridgeModel.hasFullAccess = hasFullAccess
        bridgeModel.needsGlobeKey = needsInputModeSwitchKey
        refreshAndAutoInsertIfPending()
    }

    private func refreshAndAutoInsertIfPending() {
        if let pending = SharedBridge.consumePendingKeyboardTranscript() {
            insertText(pending)
            bridgeModel.lastInsertedText = pending
            bridgeModel.statusBanner = "Inserted Whisper transcript ✓"
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                self?.bridgeModel.statusBanner = nil
            }
        }
        bridgeModel.availableTranscript = SharedBridge.latestAvailableTranscript(hasFullAccess: hasFullAccess)
    }

    private func insertText(_ text: String) {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let needsLeadingSpace = !before.isEmpty && !before.hasSuffix(" ") && !before.hasSuffix("\n")
            && !(text.count == 1 && ".,?!—\n ".contains(text))
        let payload = needsLeadingSpace ? " \(text)" : text
        textDocumentProxy.insertText(payload)
    }

    private func insertLatestAvailable() {
        guard let latest = SharedBridge.latestAvailableTranscript(hasFullAccess: hasFullAccess) else {
            bridgeModel.statusBanner = hasFullAccess
                ? "No recent transcript yet — tap Dictate"
                : "Enable Allow Full Access in Settings → Keyboards"
            return
        }
        insertText(latest)
        bridgeModel.lastInsertedText = latest
        bridgeModel.statusBanner = "Inserted ✓"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.bridgeModel.statusBanner = nil
        }
    }

    private func undoLastInsertedText() {
        guard let inserted = bridgeModel.lastInsertedText, !inserted.isEmpty else { return }
        for _ in 0..<inserted.count {
            textDocumentProxy.deleteBackward()
        }
        bridgeModel.lastInsertedText = nil
        bridgeModel.statusBanner = "Undone"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.bridgeModel.statusBanner = nil
        }
    }

    private func openMainAppToDictate() {
        guard hasFullAccess else {
            bridgeModel.statusBanner = "Turn on Allow Full Access in Settings → Keyboards → Whisper"
            return
        }

        let url = SharedBridge.dictateDeepLink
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
