import AppKit
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    let theme = ThemeManager()
    let engine = WhisperEngine()
    let recorder = AudioRecorder()
    let player = AudioPlayerController()
    let fnDictation: FnDictationManager
    let menuBar = MenuBarController()
    @Published var incomingExternalFile: URL? = nil

    init() {
        self.fnDictation = FnDictationManager(engine: engine, recorder: recorder, theme: theme)

        engine.onEngineReady = { [weak self] in
            self?.fnDictation.preloadIfReady()
        }

        fnDictation.onStateChange = { [weak self] in
            self?.menuBar.refresh()
        }
    }

    func setupMenuBar(onShowWindow: @escaping () -> Void) {
        menuBar.setup(fnDictation: fnDictation, onShowWindow: onShowWindow)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    var openMainWindowAction: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        MainActor.assumeIsolated {
            appState?.fnDictation.refreshPermissions()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let first = urls.first else { return }
        Task { @MainActor in
            appState?.incomingExternalFile = first
            showOrOpenMainWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MainActor.assumeIsolated {
                showOrOpenMainWindow()
            }
        }
        return true
    }

    @MainActor
    func showOrOpenMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let existing = NSApp.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) }) {
            existing.makeKeyAndOrderFront(nil)
        } else {
            openMainWindowAction?()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            appState?.fnDictation.shutdown()
            appState?.recorder.stopRecording()
            appState?.player.stop()
            appState?.engine.stopWorker()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return MainActor.assumeIsolated {
            !(appState?.fnDictation.isEnabled ?? false)
        }
    }
}

struct FnDictationMenuSection: View {
    @ObservedObject var fnDictation: FnDictationManager

    var body: some View {
        Toggle("Enable Fn (🌐) Dictation", isOn: $fnDictation.isEnabled)

        Picker("Fn Trigger Mode", selection: $fnDictation.triggerMode) {
            ForEach(FnTriggerMode.allCases) { mode in
                Text(mode.displayName).tag(mode)
            }
        }
    }
}

struct ThemeMenuSection: View {
    @ObservedObject var theme: ThemeManager

    var body: some View {
        Picker("Catppuccin Theme", selection: $theme.flavor) {
            ForEach(CatppuccinFlavor.allCases) { flavor in
                Text("Catppuccin \(flavor.displayName)").tag(flavor)
            }
        }
    }
}

@main
struct WhisperDesktopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()
    @Environment(\.openWindow) private var openWindow
    @State private var didConfigure = false

    var body: some Scene {
        Window("Whisper", id: "main") {
            ContentView(
                engine: appState.engine,
                recorder: appState.recorder,
                player: appState.player,
                fnDictation: appState.fnDictation,
                theme: appState.theme,
                incomingExternalFile: $appState.incomingExternalFile
            )
            .onAppear {
                appDelegate.appState = appState
                appState.theme.applyWindowAppearance()
                appDelegate.openMainWindowAction = { [openWindow] in
                    openWindow(id: "main")
                }
                if !didConfigure {
                    didConfigure = true
                    appState.setupMenuBar { [weak appDelegate] in
                        Task { @MainActor in
                            appDelegate?.showOrOpenMainWindow()
                        }
                    }
                }
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Audio or Video…") {
                    NotificationCenter.default.post(name: .openAudioFile, object: nil)
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Start / Stop Microphone Recording") {
                    NotificationCenter.default.post(name: .toggleRecording, object: nil)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Divider()

                FnDictationMenuSection(fnDictation: appState.fnDictation)

                Divider()

                ThemeMenuSection(theme: appState.theme)

                Divider()

                Menu("Export Transcript") {
                    ForEach(ExportFormat.allCases) { format in
                        Button(format.description) {
                            NotificationCenter.default.post(name: .exportTranscript, object: format)
                        }
                    }
                }
                .disabled(appState.engine.currentResult == nil)
            }
        }
    }
}
