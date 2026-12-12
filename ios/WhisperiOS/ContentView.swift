import SwiftUI
import UIKit

enum IOSAppIconOption: String, CaseIterable, Identifiable {
    case mocha
    case macchiato
    case frappe
    case latte
    case midnight

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mocha: return "Mocha"
        case .macchiato: return "Macchiato"
        case .frappe: return "Frappé"
        case .latte: return "Latte"
        case .midnight: return "Deep"
        }
    }

    /// Nil selects the primary AppIcon (Mocha).
    var alternateIconName: String? {
        switch self {
        case .mocha: return nil
        case .macchiato: return "AppIconMacchiato"
        case .frappe: return "AppIconFrappe"
        case .latte: return "AppIconLatte"
        case .midnight: return "AppIconMidnight"
        }
    }

    var previewAsset: String {
        switch self {
        case .mocha: return "IconPreviewMocha"
        case .macchiato: return "IconPreviewMacchiato"
        case .frappe: return "IconPreviewFrappe"
        case .latte: return "IconPreviewLatte"
        case .midnight: return "IconPreviewMidnight"
        }
    }
}

enum IOSTab: String, CaseIterable, Identifiable {
    case dictate = "Dictate"
    case keyboard = "Keyboard"
    case history = "History"
    case models = "Models"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .dictate: return "waveform.badge.mic"
        case .keyboard: return "keyboard"
        case .history: return "clock.arrow.circlepath"
        case .models: return "cpu"
        }
    }
}

struct ContentView: View {
    @ObservedObject var theme: ThemeStore
    @ObservedObject var engine: WhisperKitEngine
    @ObservedObject var recorder: IOSAudioRecorder
    @ObservedObject var bgSession: BackgroundDictationSession
    @Binding var launchedFromKeyboard: Bool
    @Binding var armedFromKeyboard: Bool

    @State private var selectedTab: IOSTab = .dictate
    @State private var showReturnBanner: Bool = false
    @State private var keyboardTestText: String = ""
    @State private var copiedFeedback: Bool = false
    @State private var activeIconName: String? = UIApplication.shared.alternateIconName

    private var palette: CatppuccinPalette { theme.palette }
    private let timeoutChoices = [5, 15, 30, 60]

    private var currentIconOption: IOSAppIconOption {
        IOSAppIconOption.allCases.first(where: { $0.alternateIconName == activeIconName }) ?? .mocha
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            dictateTab
                .tabItem { Label(IOSTab.dictate.rawValue, systemImage: IOSTab.dictate.icon) }
                .tag(IOSTab.dictate)

            keyboardSetupTab
                .tabItem { Label(IOSTab.keyboard.rawValue, systemImage: IOSTab.keyboard.icon) }
                .tag(IOSTab.keyboard)

            historyTab
                .tabItem { Label(IOSTab.history.rawValue, systemImage: IOSTab.history.icon) }
                .tag(IOSTab.history)

            modelsTab
                .tabItem { Label(IOSTab.models.rawValue, systemImage: IOSTab.models.icon) }
                .tag(IOSTab.models)
        }
        .tint(palette.mauve)
        .onChange(of: launchedFromKeyboard) { _, triggered in
            if triggered {
                selectedTab = .dictate
                showReturnBanner = false
            }
        }
        .onChange(of: armedFromKeyboard) { _, triggered in
            if triggered {
                selectedTab = .dictate
            }
        }
    }

    // MARK: - In-Place Background Keyboard Session Card

    private var inPlaceSessionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            bgSession.isArmedOrActive
                                ? AnyShapeStyle(palette.accentGradient)
                                : AnyShapeStyle(palette.surface0)
                        )
                        .frame(width: 42, height: 42)
                    Image(systemName: bgSession.isArmedOrActive ? "waveform.circle.fill" : "keyboard")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(bgSession.isArmedOrActive ? palette.crust : palette.subtext0)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Zero-Hop Keyboard")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.text)
                        pill(
                            bgSessionStatusLabel,
                            tint: bgSessionStatusTint
                        )
                    }
                    Text(
                        bgSession.isArmedOrActive
                            ? "Armed! Swipe back to any app — dictate right inside the keyboard with zero app switching."
                            : "Arm once so the Whisper keyboard records & inserts speech directly without leaving your app."
                    )
                    .font(.caption)
                    .foregroundStyle(palette.subtext0)
                }

                Spacer()

                Toggle(
                    "",
                    isOn: Binding(
                        get: { bgSession.isArmedOrActive },
                        set: { shouldArm in
                            if shouldArm {
                                if recorder.isRecording {
                                    _ = recorder.stopRecording()
                                }
                                bgSession.armSession()
                            } else {
                                armedFromKeyboard = false
                                bgSession.disarmSession()
                            }
                        }
                    )
                )
                .labelsHidden()
                .tint(palette.green)
            }

            if bgSession.isArmedOrActive {
                HStack(spacing: 6) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(palette.teal)
                        .font(.caption)
                    Text("Connected via on-device local loopback (100% offline, no App Group required).")
                        .font(.caption2)
                        .foregroundStyle(palette.subtext0)
                }
                .padding(9)
                .background(palette.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if bgSession.isArmedOrActive {
                Toggle(isOn: $bgSession.autoStopOnSilence) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Auto-stop when done talking")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.text)
                        Text("Hands-free: stops & inserts automatically after you pause.")
                            .font(.caption2)
                            .foregroundStyle(palette.subtext0)
                    }
                }
                .tint(palette.mauve)

                if bgSession.autoStopOnSilence {
                    HStack {
                        Text("Pause delay")
                            .font(.caption)
                            .foregroundStyle(palette.subtext0)
                        Spacer()
                        Picker("Pause delay", selection: $bgSession.autoStopPauseSeconds) {
                            Text("0.8s").tag(0.8)
                            Text("1.2s").tag(1.2)
                            Text("1.8s").tag(1.8)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 190)
                    }
                }

                HStack {
                    Text("Auto-sleep when idle")
                        .font(.caption)
                        .foregroundStyle(palette.subtext0)
                    Spacer()
                    Picker("Auto-sleep", selection: $bgSession.idleTimeoutMinutes) {
                        ForEach(timeoutChoices, id: \.self) { mins in
                            Text("\(mins) min").tag(mins)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                }
            }

            if let err = bgSession.errorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(palette.red)
            }
        }
        .padding(16)
        .background(palette.mantle, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    bgSession.isArmedOrActive ? palette.green.opacity(0.5) : palette.surface0,
                    lineWidth: 1.2
                )
        )
    }

    private var bgSessionStatusLabel: String {
        switch bgSession.phase {
        case .inactive: return "Off"
        case .armed: return "Ready"
        case .recording: return "Listening"
        case .transcribing: return "Transcribing"
        case .error: return "Error"
        }
    }

    private var bgSessionStatusTint: Color {
        switch bgSession.phase {
        case .inactive: return palette.overlay1
        case .armed: return palette.green
        case .recording: return palette.red
        case .transcribing: return palette.mauve
        case .error: return palette.peach
        }
    }

    // MARK: - Dictate Tab

    private var dictateTab: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if armedFromKeyboard && bgSession.isArmedOrActive {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(palette.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("In-Place Keyboard Armed!")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.text)
                                Text("Tap the top-left Back button now. You can dictate directly inside your keyboard without hopping back here.")
                                    .font(.caption)
                                    .foregroundStyle(palette.subtext0)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(palette.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(palette.green.opacity(0.45), lineWidth: 1))
                    }

                    if showReturnBanner {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(palette.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Ready for your Keyboard!")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.text)
                                Text("Tap the top-left Back button to return — your text will insert automatically.")
                                    .font(.caption)
                                    .foregroundStyle(palette.subtext0)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(palette.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(palette.green.opacity(0.45), lineWidth: 1))
                    }

                    // Zero-Hop Keyboard Session Control
                    inPlaceSessionCard

                    // Engine Status Pill Row
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(engine.isModelLoaded ? palette.green : palette.peach)
                                .frame(width: 8, height: 8)
                            Text(engine.statusMessage)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.subtext1)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.mantle, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.surface0, lineWidth: 1))

                        Spacer()

                        Text(engine.displayName(for: engine.selectedModel))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.mauve)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(palette.mauve.opacity(0.14), in: Capsule())
                    }

                    // Hero Recorder Card (In-App Dictation)
                    VStack(spacing: 18) {
                        HStack(alignment: .center, spacing: 4) {
                            ForEach(Array(recorder.levels.enumerated()), id: \.offset) { idx, level in
                                let barColor = recorder.isRecording
                                    ? (idx % 3 == 0 ? palette.red : (idx % 3 == 1 ? palette.pink : palette.mauve))
                                    : palette.surface1
                                Capsule()
                                    .fill(barColor)
                                    .frame(width: 5, height: max(8, level * 48))
                                    .animation(.easeOut(duration: 0.07), value: level)
                            }
                        }
                        .frame(height: 52)

                        Text(formatTimer(recorder.elapsedTime))
                            .font(.system(size: 28, weight: .semibold, design: .monospaced))
                            .foregroundStyle(recorder.isRecording ? palette.text : palette.subtext0)

                        Button(action: toggleRecord) {
                            ZStack {
                                Circle()
                                    .fill(
                                        recorder.isRecording
                                            ? AnyShapeStyle(palette.recordGradient)
                                            : AnyShapeStyle(palette.ctaGradient)
                                    )
                                    .frame(width: 78, height: 78)
                                    .shadow(color: (recorder.isRecording ? palette.red : palette.mauve).opacity(0.45), radius: 14, y: 6)

                                if engine.isTranscribing || engine.isLoadingModel {
                                    ProgressView()
                                        .tint(palette.crust)
                                        .scaleEffect(1.25)
                                } else {
                                    Image(systemName: recorder.isRecording ? "stop.fill" : "mic.fill")
                                        .font(.system(size: 30, weight: .bold))
                                        .foregroundStyle(palette.crust)
                                }
                            }
                        }
                        .disabled(engine.isTranscribing || engine.isLoadingModel)

                        Text(
                            recorder.isRecording
                                ? "Tap to stop & transcribe on Neural Engine"
                                : "Quick in-app dictation"
                        )
                        .font(.footnote)
                        .foregroundStyle(palette.subtext0)

                        if let err = recorder.permissionError ?? engine.errorMessage {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(palette.red)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity)
                    .background(palette.mantle, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(recorder.isRecording ? palette.red.opacity(0.65) : palette.surface0, lineWidth: 1.2)
                    )

                    // Latest Transcript Card
                    if let latest = engine.lastTranscript {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Label("Latest Transcript", systemImage: "text.quote")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(palette.lavender)
                                Spacer()
                                Button {
                                    UIPasteboard.general.string = latest.text
                                    copiedFeedback = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                        copiedFeedback = false
                                    }
                                } label: {
                                    Label(copiedFeedback ? "Copied" : "Copy", systemImage: copiedFeedback ? "checkmark" : "doc.on.doc")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(copiedFeedback ? palette.green : palette.mauve)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(palette.surface0, in: Capsule())
                                }
                            }

                            Text(latest.text)
                                .font(.body)
                                .foregroundStyle(palette.text)
                                .textSelection(.enabled)

                            HStack(spacing: 8) {
                                pill(latest.model, tint: palette.mauve)
                                pill(latest.language, tint: palette.sapphire)
                                pill("\(latest.wordCount) words", tint: palette.teal)
                            }
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.mantle, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(palette.surface0, lineWidth: 1))
                    }
                }
                .padding(18)
            }
            .background(palette.base.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 10) {
                        Image(currentIconOption.previewAsset)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 32, height: 32)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(palette.mauve.opacity(0.45), lineWidth: 1)
                            )
                        Text("Whisper")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.text)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(CatppuccinFlavor.allCases) { flavor in
                            Button {
                                theme.flavor = flavor
                            } label: {
                                Label("Catppuccin \(flavor.displayName)", systemImage: theme.flavor == flavor ? "checkmark" : "paintpalette")
                            }
                        }
                    } label: {
                        Image(systemName: "paintpalette.fill")
                            .foregroundStyle(palette.mauve)
                    }
                }
            }
        }
    }

    // MARK: - Keyboard Setup Tab

    private var keyboardSetupTab: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    inPlaceSessionCard

                    VStack(alignment: .leading, spacing: 12) {
                        Label("Enable Whisper Keyboard on iPhone", systemImage: "keyboard.badge.ellipsis")
                            .font(.headline)
                            .foregroundStyle(palette.text)

                        stepRow("1", "Open iPhone Settings → General → Keyboard → Keyboards", tint: palette.mauve)
                        stepRow("2", "Tap Add New Keyboard… and select Whisper", tint: palette.sapphire)
                        stepRow("3", "Tap Whisper → toggle Allow Full Access ON", tint: palette.teal)
                        stepRow("4", "Turn Zero-Hop Keyboard ON above, then switch to Whisper with 🌐 in any app — speak directly in-place!", tint: palette.green)

                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label("Open iPhone Settings", systemImage: "gear")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.crust)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(palette.ctaGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .padding(.top, 4)
                    }
                    .padding(18)
                    .background(palette.mantle, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(palette.surface0, lineWidth: 1))

                    VStack(alignment: .leading, spacing: 10) {
                        Label("Test Zero-Hop Keyboard Here", systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.lavender)
                        Text("Arm Zero-Hop above, tap below, switch to Whisper with 🌐, and dictate without leaving this screen.")
                            .font(.caption)
                            .foregroundStyle(palette.subtext0)

                        TextEditor(text: $keyboardTestText)
                            .scrollContentBackground(.hidden)
                            .foregroundStyle(palette.text)
                            .frame(minHeight: 110)
                            .padding(10)
                            .background(palette.base, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.surface1, lineWidth: 1))
                    }
                    .padding(18)
                    .background(palette.mantle, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(palette.surface0, lineWidth: 1))
                }
                .padding(18)
            }
            .background(palette.base.ignoresSafeArea())
            .navigationTitle("Keyboard")
        }
    }

    // MARK: - History Tab

    private var historyTab: some View {
        NavigationStack {
            Group {
                if engine.history.isEmpty {
                    ContentUnavailableView(
                        "No Transcripts Yet",
                        systemImage: "waveform",
                        description: Text("Your local Whisper dictations will appear here.")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(engine.history) { item in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption)
                                            .foregroundStyle(palette.overlay1)
                                        Spacer()
                                        pill(item.model, tint: palette.mauve)
                                        pill(item.language, tint: palette.sapphire)
                                    }
                                    Text(item.text)
                                        .font(.subheadline)
                                        .foregroundStyle(palette.text)
                                    HStack {
                                        Button {
                                            SharedBridge.publishTranscriptForKeyboard(item.text)
                                        } label: {
                                            Label("Send to Keyboard & Copy", systemImage: "keyboard")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(palette.mauve)
                                        }
                                        Spacer()
                                    }
                                }
                                .padding(14)
                                .background(palette.mantle, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(palette.surface0, lineWidth: 1))
                            }
                        }
                        .padding(18)
                    }
                }
            }
            .background(palette.base.ignoresSafeArea())
            .navigationTitle("History")
        }
    }

    // MARK: - Models & Theme Tab

    private var modelsTab: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("CORE ML WHISPER MODELS (NEURAL ENGINE)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(palette.overlay1)

                    ForEach(IOSWhisperModel.catalog) { model in
                        let isLoaded = engine.loadedModelName == model.id
                        let isLoadingThis = engine.loadingModelId == model.id && engine.isLoadingModel
                        VStack(alignment: .leading, spacing: 11) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 7) {
                                        Text(model.label)
                                            .font(.headline)
                                            .foregroundStyle(palette.text)
                                        Text(model.params)
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundStyle(palette.lavender)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(palette.lavender.opacity(0.16), in: Capsule())
                                    }
                                    Text(model.note)
                                        .font(.caption)
                                        .foregroundStyle(palette.subtext0)
                                }
                                Spacer()
                                if isLoaded {
                                    pill("Loaded", tint: palette.green)
                                } else if isLoadingThis {
                                    pill("Loading…", tint: palette.peach)
                                } else {
                                    pill(model.formatTag, tint: palette.overlay1)
                                }
                            }

                            // 4-Tile Model Specs Grid
                            HStack(spacing: 6) {
                                iosSpecTile(title: "PARAMS", value: model.params, tint: palette.lavender)
                                iosSpecTile(title: "SIZE", value: model.size, tint: palette.sapphire)
                                iosSpecTile(title: "RAM", value: model.memory, tint: palette.peach)
                                iosSpecTile(title: "SPEED", value: model.relativeSpeed, tint: palette.teal)
                            }

                            // Architecture & Mel Spec Line
                            HStack(spacing: 5) {
                                Image(systemName: "cpu")
                                    .font(.system(size: 10))
                                    .foregroundStyle(palette.overlay1)
                                Text("\(model.architecture) · \(model.melBins) Mel")
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(palette.subtext0)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }

                            // Speed & Accuracy Bars
                            VStack(spacing: 5) {
                                iosMetricBar(label: "Speed", value: model.speed, color: palette.teal)
                                iosMetricBar(label: "Accuracy", value: model.accuracy, color: palette.mauve)
                            }

                            if isLoadingThis {
                                VStack(spacing: 8) {
                                    if let pct = engine.downloadProgress {
                                        ProgressView(value: pct, total: 1.0)
                                            .tint(palette.mauve)
                                        HStack {
                                            Text(engine.statusMessage)
                                                .font(.caption2)
                                                .foregroundStyle(palette.subtext0)
                                            Spacer()
                                            Text("\(Int((pct * 100).rounded()))%")
                                                .font(.caption2.monospacedDigit().weight(.semibold))
                                                .foregroundStyle(palette.mauve)
                                        }
                                    } else {
                                        HStack(spacing: 8) {
                                            ProgressView().tint(palette.mauve)
                                            Text(engine.statusMessage)
                                                .font(.caption)
                                                .foregroundStyle(palette.subtext0)
                                            Spacer()
                                        }
                                    }

                                    Button {
                                        engine.cancelModelLoad()
                                    } label: {
                                        Text("Cancel Load")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(palette.red)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 7)
                                            .background(palette.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    }
                                }
                            } else {
                                Button {
                                    engine.startLoadingModel(model.id)
                                } label: {
                                    Text(isLoaded ? "Active Model" : "Download & Use \(model.label)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(isLoaded ? palette.crust : palette.text)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(
                                            isLoaded ? AnyShapeStyle(palette.ctaGradient) : AnyShapeStyle(palette.surface0),
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        )
                                }
                            }
                        }
                        .padding(16)
                        .background(palette.mantle, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(isLoaded ? palette.mauve : (isLoadingThis ? palette.peach : palette.surface0), lineWidth: 1.2)
                        )
                    }

                    if let err = engine.errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(palette.red)
                            .padding(.top, 4)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("CATPPUCCIN THEME")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(palette.overlay1)

                        HStack(spacing: 10) {
                            ForEach(CatppuccinFlavor.allCases) { flavor in
                                let active = theme.flavor == flavor
                                Button {
                                    theme.flavor = flavor
                                } label: {
                                    VStack(spacing: 6) {
                                        Circle()
                                            .fill(flavor.palette.base)
                                            .frame(width: 34, height: 34)
                                            .overlay(Circle().strokeBorder(active ? palette.mauve : flavor.palette.surface1, lineWidth: active ? 2.5 : 1))
                                            .overlay(Circle().fill(flavor.palette.mauve).frame(width: 12, height: 12))
                                        Text(flavor.displayName)
                                            .font(.caption2.weight(active ? .bold : .medium))
                                            .foregroundStyle(active ? palette.mauve : palette.subtext0)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(palette.mantle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(active ? palette.mauve : palette.surface0, lineWidth: 1))
                                }
                            }
                        }
                    }
                    .padding(.top, 8)

                    // 5 Catppuccin Dog App Icons (Home Screen Switcher)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("APP ICON")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(palette.overlay1)

                        HStack(spacing: 8) {
                            ForEach(IOSAppIconOption.allCases) { icon in
                                let isSelected = activeIconName == icon.alternateIconName
                                Button {
                                    UIApplication.shared.setAlternateIconName(icon.alternateIconName) { err in
                                        if err == nil {
                                            Task { @MainActor in
                                                activeIconName = icon.alternateIconName
                                            }
                                        }
                                    }
                                } label: {
                                    VStack(spacing: 6) {
                                        Image(icon.previewAsset)
                                            .resizable()
                                            .interpolation(.high)
                                            .aspectRatio(contentMode: .fit)
                                            .frame(width: 48, height: 48)
                                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                    .strokeBorder(isSelected ? palette.mauve : palette.surface1, lineWidth: isSelected ? 2.2 : 0.8)
                                            )
                                        Text(icon.label)
                                            .font(.system(size: 10, weight: isSelected ? .bold : .medium))
                                            .foregroundStyle(isSelected ? palette.mauve : palette.subtext0)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(palette.mantle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isSelected ? palette.mauve : palette.surface0, lineWidth: 1))
                                }
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(18)
            }
            .background(palette.base.ignoresSafeArea())
            .navigationTitle("Models")
        }
    }

    // MARK: - Helpers

    private func toggleRecord() {
        if bgSession.isArmedOrActive {
            bgSession.disarmSession()
        }
        if recorder.isRecording {
            guard let captured = recorder.stopRecording() else { return }
            Task {
                let text = await engine.transcribe(
                    audioURL: captured.url,
                    duration: captured.duration,
                    publishToKeyboard: true
                )
                try? FileManager.default.removeItem(at: captured.url)
                if text != nil {
                    showReturnBanner = true
                    launchedFromKeyboard = false
                }
            }
        } else {
            showReturnBanner = false
            recorder.startRecording()
        }
    }

    private func stepRow(_ num: String, _ text: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(num)
                .font(.caption.weight(.bold))
                .foregroundStyle(palette.crust)
                .frame(width: 22, height: 22)
                .background(tint, in: Circle())
            Text(text)
                .font(.subheadline)
                .foregroundStyle(palette.subtext1)
        }
    }

    private func iosSpecTile(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 8.5, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(palette.overlay0)
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background(palette.base, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.surface0, lineWidth: 0.8))
    }

    private func iosMetricBar(label: String, value: Double, color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(palette.overlay1)
                .frame(width: 54, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.surface0)
                    Capsule()
                        .fill(color)
                        .frame(width: max(8, geo.size.width * value))
                }
            }
            .frame(height: 5)
        }
    }

    private func pill(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.15), in: Capsule())
    }

    private func formatTimer(_ interval: TimeInterval) -> String {
        let total = max(0, Int((interval * 10).rounded()))
        let mins = total / 600
        let secs = (total % 600) / 10
        let tenths = total % 10
        return String(format: "%02d:%02d.%d", mins, secs, tenths)
    }
}
