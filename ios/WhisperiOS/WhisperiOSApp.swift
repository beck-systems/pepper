import SwiftUI

@main
struct WhisperiOSApp: App {
    @StateObject private var theme = ThemeStore()
    @StateObject private var engine = WhisperKitEngine()
    @StateObject private var recorder = IOSAudioRecorder()
    @State private var launchedFromKeyboard = false

    var body: some Scene {
        WindowGroup {
            ContentView(
                theme: theme,
                engine: engine,
                recorder: recorder,
                launchedFromKeyboard: $launchedFromKeyboard
            )
            .preferredColorScheme(theme.colorScheme)
            .onOpenURL { url in
                if url.scheme == "whisperios" && url.host == "dictate" {
                    launchedFromKeyboard = true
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
