import SwiftUI

@main
struct WhisperiOSApp: App {
    @StateObject private var theme = ThemeStore()
    @StateObject private var engine: WhisperKitEngine
    @StateObject private var recorder = IOSAudioRecorder()
    @StateObject private var bgSession: BackgroundDictationSession
    @State private var launchedFromKeyboard = false
    @State private var armedFromKeyboard = false

    init() {
        let eng = WhisperKitEngine()
        _engine = StateObject(wrappedValue: eng)
        _bgSession = StateObject(wrappedValue: BackgroundDictationSession(whisperEngine: eng))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(
                theme: theme,
                engine: engine,
                recorder: recorder,
                bgSession: bgSession,
                launchedFromKeyboard: $launchedFromKeyboard,
                armedFromKeyboard: $armedFromKeyboard
            )
            .preferredColorScheme(theme.colorScheme)
            .onOpenURL { url in
                guard url.scheme == "pepper" || url.scheme == "whisperios" else { return }
                if url.host == "arm" {
                    armedFromKeyboard = true
                    launchedFromKeyboard = false
                    bgSession.armSession()
                } else if url.host == "dictate" {
                    launchedFromKeyboard = true
                    armedFromKeyboard = false
                    if bgSession.isArmedOrActive {
                        bgSession.disarmSession()
                    }
                    if !recorder.isRecording && !engine.isTranscribing {
                        recorder.startRecording()
                    }
                }
            }
            .task {
                await engine.loadSelectedModelIfNeeded()
            }
        }
    }
}
