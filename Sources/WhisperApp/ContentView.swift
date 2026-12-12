import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var engine: WhisperEngine
    @ObservedObject var recorder: AudioRecorder
    @ObservedObject var player: AudioPlayerController
    @ObservedObject var fnDictation: FnDictationManager
    @ObservedObject var theme: ThemeManager
    @Binding var incomingExternalFile: URL?

    @State private var selectedTab: DashboardTab
    @State private var selectedFileURL: URL? = nil
    @State private var selectedTask: WhisperTask = .transcribe
    @State private var autoTranscribeRecording: Bool = true
    @State private var viewMode: TranscriptViewMode
    @State private var searchQuery: String = ""
    @State private var isDropTargeted: Bool = false
    @State private var copiedFeedback: Bool = false
    @State private var exportBannerMessage: String? = nil
    @State private var editableText: String = ""

    init(
        engine: WhisperEngine,
        recorder: AudioRecorder,
        player: AudioPlayerController,
        fnDictation: FnDictationManager,
        theme: ThemeManager,
        incomingExternalFile: Binding<URL?>,
        initialTab: DashboardTab = .studio,
        initialViewMode: TranscriptViewMode = .plainText
    ) {
        self.engine = engine
        self.recorder = recorder
        self.player = player
        self.fnDictation = fnDictation
        self.theme = theme
        self._incomingExternalFile = incomingExternalFile
        self._selectedTab = State(initialValue: initialTab)
        self._viewMode = State(initialValue: initialViewMode)
    }

    private var palette: CatppuccinPalette { theme.palette }

    var body: some View {
        HStack(spacing: 0) {
            navigationRail
            Rectangle()
                .fill(palette.surface0)
                .frame(width: 1)
            mainContentArea
        }
        .background(palette.base)
        .background(WindowChromeConfigurator(backgroundColor: palette.crust, isDark: theme.flavor.isDark))
        .preferredColorScheme(theme.colorScheme)
        .frame(minWidth: 1020, minHeight: 680)
        .onAppear {
            if let result = engine.currentResult, editableText.isEmpty {
                editableText = result.text
            }
        }
        .onChange(of: engine.currentResult?.id) { _, _ in
            if let result = engine.currentResult {
                editableText = result.text
                if let url = result.sourceURL, player.loadedURL != url {
                    player.load(url: url)
                }
            }
        }
        .onChange(of: incomingExternalFile) { _, newURL in
            guard let url = newURL else { return }
            selectedTab = .studio
            selectFile(url)
            incomingExternalFile = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .openAudioFile)) { _ in
            selectedTab = .studio
            chooseFileWithPanel()
        }
        .onReceive(NotificationCenter.default.publisher(for: .toggleRecording)) { _ in
            selectedTab = .studio
            handleRecordToggle()
        }
        .onReceive(NotificationCenter.default.publisher(for: .exportTranscript)) { note in
            if let format = note.object as? ExportFormat {
                exportCurrent(format: format)
            }
        }
    }

    // MARK: - Left Navigation Rail

    private var navigationRail: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Brand header (with room for macOS traffic lights above)
            HStack(spacing: 11) {
                if let iconImg = theme.iconVariant.loadNSImage() {
                    Image(nsImage: iconImg)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 40, height: 40)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(palette.accentGradient)
                            .frame(width: 36, height: 36)
                        Image(systemName: "waveform")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(palette.crust)
                    }
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Whisper")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.text)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(engine.isBusy ? palette.mauve : (engine.isReady ? palette.green : palette.peach))
                            .frame(width: 6.5, height: 6.5)
                        Text(engine.isBusy ? "Processing…" : (engine.isReady ? "Local Ready" : "Starting…"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.subtext0)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 38)
            .padding(.bottom, 22)

            // Section label
            Text("WORKSPACE")
                .font(.system(size: 10, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(palette.overlay0)
                .padding(.horizontal, 18)
                .padding(.bottom, 8)

            // Navigation tabs
            VStack(spacing: 4) {
                ForEach(DashboardTab.allCases) { tab in
                    navRailButton(tab)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            // Quick Fn Status Card in Rail
            Button {
                selectedTab = .fnDictation
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Image(systemName: "globe")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(fnDictation.isEnabled ? palette.mauve : palette.overlay1)
                        Text("Fn Dictation")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.text)
                        Spacer()
                        Circle()
                            .fill(fnDictation.isEnabled ? (fnDictation.accessibilityGranted ? palette.green : palette.peach) : palette.overlay0)
                            .frame(width: 7, height: 7)
                    }

                    Text(
                        !fnDictation.isEnabled
                            ? "Off · Click to enable"
                            : (fnDictation.accessibilityGranted ? "\(fnDictation.triggerMode.displayName) active" : "Grant Accessibility…")
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(palette.subtext0)
                }
                .padding(12)
                .background(palette.base, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            fnDictation.isEnabled && !fnDictation.accessibilityGranted
                                ? palette.peach.opacity(0.55)
                                : palette.surface0,
                            lineWidth: 1
                        )
                )
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.bottom, 12)

            // Catppuccin Flavor + 5-Icon Switcher
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("CATPPUCCIN")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(1.0)
                        .foregroundStyle(palette.overlay0)
                    Spacer()
                    Text(theme.flavor.displayName)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.mauve)
                }

                HStack(spacing: 8) {
                    ForEach(CatppuccinFlavor.allCases) { flavor in
                        let isSelected = theme.flavor == flavor
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                theme.flavor = flavor
                            }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(flavor.palette.base)
                                    .frame(width: 24, height: 24)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(isSelected ? palette.mauve : flavor.palette.surface1, lineWidth: isSelected ? 2.2 : 1)
                                    )
                                Circle()
                                    .fill(flavor.palette.mauve)
                                    .frame(width: 9, height: 9)
                            }
                        }
                        .buttonStyle(.plain)
                        .help("Catppuccin \(flavor.displayName)")
                    }
                    Spacer()
                }

                Divider().overlay(palette.surface0)

                HStack {
                    Text("APP ICON")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(1.0)
                        .foregroundStyle(palette.overlay0)
                    Spacer()
                    Text(theme.iconVariant.displayName)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.lavender)
                }

                HStack(spacing: 5) {
                    ForEach(AppIconVariant.allCases) { variant in
                        let isSelected = theme.iconVariant == variant
                        Button {
                            theme.iconVariant = variant
                        } label: {
                            Group {
                                if let img = variant.loadNSImage() {
                                    Image(nsImage: img)
                                        .resizable()
                                        .interpolation(.high)
                                        .aspectRatio(contentMode: .fit)
                                } else {
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(palette.surface0)
                                }
                            }
                            .frame(width: 30, height: 30)
                            .padding(1.5)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(isSelected ? palette.mauve : Color.clear, lineWidth: 1.8)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("\(variant.displayName) App Icon")
                    }
                }
            }
            .padding(12)
            .background(palette.crust.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.surface0, lineWidth: 1))
            .padding(.horizontal, 12)
            .padding(.bottom, 14)
        }
        .frame(width: 224)
        .background(palette.mantle)
    }

    private func navRailButton(_ tab: DashboardTab) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 10) {
                Image(systemName: tab.icon)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? palette.mauve : palette.subtext0)
                    .frame(width: 20)

                Text(tab.rawValue)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? palette.text : palette.subtext0)

                Spacer()

                if tab == .history && !engine.history.isEmpty {
                    Text("\(engine.history.count)")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(isSelected ? palette.crust : palette.subtext0)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(isSelected ? palette.mauve : palette.surface0, in: Capsule())
                } else if tab == .fnDictation && fnDictation.isEnabled {
                    Circle()
                        .fill(fnDictation.accessibilityGranted ? palette.green : palette.peach)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? palette.surface0.opacity(0.85) : Color.clear)
            )
            .overlay(
                HStack {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(palette.mauve)
                            .frame(width: 3, height: 18)
                    }
                    Spacer()
                }
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Main Content Area

    private var mainContentArea: some View {
        VStack(spacing: 0) {
            dashboardTopBar
            Rectangle()
                .fill(palette.surface0)
                .frame(height: 1)

            switch selectedTab {
            case .studio:
                studioDashboardView
            case .fnDictation:
                FnDictationDashboardView(fnDictation: fnDictation, engine: engine, palette: palette)
            case .history:
                HistoryDashboardView(engine: engine, palette: palette) { item in
                    engine.currentResult = item
                    editableText = item.text
                    if let url = item.sourceURL, FileManager.default.fileExists(atPath: url.path) {
                        player.load(url: url)
                    }
                    selectedTab = .studio
                }
            case .models:
                ModelsDashboardView(engine: engine, fnDictation: fnDictation, palette: palette)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.base)
    }

    private var dashboardTopBar: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(selectedTab.rawValue)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.text)
                Text(selectedTab.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.subtext0)
            }

            Spacer()

            // Quick Model Pill Picker
            Menu {
                ForEach(engine.models) { model in
                    let cached = engine.downloadedModels.contains(model.id) ? " ✓" : ""
                    Button("\(model.label) (\(model.size))\(cached)") {
                        fnDictation.selectedModel = model.id
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "cpu")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.mauve)
                    Text(fnDictation.selectedModel.capitalized)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.text)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(palette.overlay1)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(palette.mantle, in: Capsule())
                .overlay(Capsule().strokeBorder(palette.surface0, lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Select OpenAI Whisper model")

            // Quick Language Pill Picker
            Menu {
                ForEach(WhisperLanguage.all) { lang in
                    Button(lang.name) {
                        fnDictation.selectedLanguage = lang.code
                    }
                }
            } label: {
                let langName = WhisperLanguage.all.first(where: { $0.code == fnDictation.selectedLanguage })?.name ?? "Auto-detect"
                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.sapphire)
                    Text(langName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.text)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(palette.overlay1)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(palette.mantle, in: Capsule())
                .overlay(Capsule().strokeBorder(palette.surface0, lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Select spoken language or Auto-detect")

            // Quick Task Toggle Pill
            Button {
                selectedTask = (selectedTask == .transcribe) ? .translate : .transcribe
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: selectedTask == .translate ? "character.bubble.fill" : "text.alignleft")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(selectedTask == .translate ? palette.peach : palette.teal)
                    Text(selectedTask == .translate ? "Translate → EN" : "Transcribe")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.text)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(palette.mantle, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(
                        selectedTask == .translate ? palette.peach.opacity(0.5) : palette.surface0,
                        lineWidth: 1
                    )
                )
            }
            .buttonStyle(.plain)
            .help("Toggle between Transcribe and Translate to English")
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .background(palette.base)
    }

    // MARK: - Studio Dashboard View

    private var studioDashboardView: some View {
        VStack(spacing: 16) {
            // Top 2-card Input Deck (File Drop + Live Mic side-by-side)
            HStack(spacing: 14) {
                fileDropDeckCard
                microphoneDeckCard
            }
            .frame(height: 196)

            // Active Progress Strip
            if engine.isBusy {
                studioProgressCard
            }

            // Error / Export Notice Banners
            if let err = engine.errorMessage {
                studioAlertBanner(icon: "exclamationmark.triangle.fill", text: err, tint: palette.red) {
                    engine.errorMessage = nil
                }
            }

            if let exportMsg = exportBannerMessage {
                studioAlertBanner(icon: "checkmark.circle.fill", text: exportMsg, tint: palette.green) {
                    exportBannerMessage = nil
                }
            }

            // Transcript Canvas
            transcriptCanvasCard
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(20)
    }

    private var fileDropDeckCard: some View {
        CtpCard(
            palette: palette,
            borderColor: isDropTargeted ? palette.mauve : palette.surface0,
            padding: 16
        ) {
            VStack(spacing: 10) {
                HStack {
                    Label("Audio / Video File", systemImage: "doc.badge.plus")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.lavender)
                    Spacer()
                    if selectedFileURL != nil {
                        Button("Clear") {
                            selectedFileURL = nil
                            player.load(url: nil)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.overlay1)
                    }
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isDropTargeted ? palette.mauve.opacity(0.14) : palette.base.opacity(0.75))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    isDropTargeted ? palette.mauve : palette.surface1,
                                    style: StrokeStyle(lineWidth: isDropTargeted ? 1.8 : 1, dash: [6, 5])
                                )
                        )

                    if let fileURL = selectedFileURL {
                        VStack(spacing: 8) {
                            HStack(spacing: 10) {
                                Image(systemName: "waveform.circle.fill")
                                    .font(.system(size: 26))
                                    .foregroundStyle(palette.mauve)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(fileURL.lastPathComponent)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.text)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text(formattedFileSize(fileURL) ?? "Ready to transcribe")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.subtext0)
                                }
                                Spacer()
                                Button("Change…") {
                                    chooseFileWithPanel()
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.sapphire)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(palette.sapphire.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                            }

                            if player.canPlay && player.loadedURL == fileURL {
                                compactPlayerBar
                            }
                        }
                        .padding(.horizontal, 12)
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "arrow.down.doc")
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(isDropTargeted ? palette.mauve : palette.overlay1)
                            Text("Drop MP3, WAV, M4A, MP4, MOV, FLAC…")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.subtext1)
                            Button("Browse Files…") {
                                chooseFileWithPanel()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.mauve)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(palette.mauve.opacity(0.14), in: Capsule())
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
                    handleDrop(providers: providers)
                }

                // Transcribe / Cancel Primary Action
                if engine.isBusy {
                    Button {
                        engine.cancelCurrentJob()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "stop.fill")
                            Text("Cancel Transcription")
                                .fontWeight(.semibold)
                        }
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.crust)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(palette.red, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else {
                    let canRun = selectedFileURL != nil && !recorder.isRecording && engine.isReady
                    Button(action: runSelectedFileTranscription) {
                        HStack(spacing: 7) {
                            Image(systemName: "sparkles")
                            Text(selectedTask == .translate ? "Translate File to English" : "Transcribe File")
                                .fontWeight(.semibold)
                        }
                        .font(.system(size: 12.5))
                        .foregroundStyle(canRun ? palette.crust : palette.overlay0)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            canRun
                                ? AnyShapeStyle(palette.ctaGradient)
                                : AnyShapeStyle(palette.surface0),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canRun)
                    .keyboardShortcut(.return, modifiers: .command)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var microphoneDeckCard: some View {
        CtpCard(
            palette: palette,
            borderColor: recorder.isRecording ? palette.red.opacity(0.75) : palette.surface0,
            padding: 16
        ) {
            VStack(spacing: 10) {
                HStack {
                    Label("Live Microphone", systemImage: "mic.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(recorder.isRecording ? palette.red : palette.pink)
                    Spacer()
                    Toggle("Auto-transcribe", isOn: $autoTranscribeRecording)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.subtext0)
                }

                // Live Catppuccin waveform canvas
                VStack(spacing: 8) {
                    HStack(alignment: .center, spacing: 3) {
                        ForEach(Array(recorder.levels.suffix(24).enumerated()), id: \.offset) { idx, level in
                            let barColor = recorder.isRecording
                                ? (idx % 3 == 0 ? palette.red : (idx % 3 == 1 ? palette.pink : palette.mauve))
                                : palette.surface1
                            Capsule()
                                .fill(barColor)
                                .frame(width: 4, height: max(6, level * 38))
                                .animation(.easeOut(duration: 0.07), value: level)
                        }
                    }
                    .frame(height: 40)

                    HStack(spacing: 8) {
                        if recorder.isRecording {
                            Circle()
                                .fill(palette.red)
                                .frame(width: 8, height: 8)
                        }
                        Text(formatElapsedRecording(recorder.elapsedTime))
                            .font(.system(size: 20, weight: .semibold, design: .monospaced))
                            .foregroundStyle(recorder.isRecording ? palette.text : palette.subtext0)
                    }

                    if let err = recorder.permissionError {
                        Text(err)
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.red)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.base.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(recorder.isRecording ? palette.red.opacity(0.45) : palette.surface0, lineWidth: 1)
                )

                // Record / Stop CTA
                let recordDisabled = engine.isBusy && !recorder.isRecording
                Button(action: handleRecordToggle) {
                    HStack(spacing: 7) {
                        Image(systemName: recorder.isRecording ? "stop.fill" : "mic.fill")
                        Text(recorder.isRecording ? "Stop & Transcribe" : "Start Recording")
                            .fontWeight(.semibold)
                    }
                    .font(.system(size: 12.5))
                    .foregroundStyle(recordDisabled ? palette.overlay0 : palette.crust)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        recordDisabled
                            ? AnyShapeStyle(palette.surface0)
                            : (recorder.isRecording ? AnyShapeStyle(palette.recordGradient) : AnyShapeStyle(LinearGradient(colors: [palette.pink, palette.mauve], startPoint: .leading, endPoint: .trailing))),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .disabled(recordDisabled)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var compactPlayerBar: some View {
        HStack(spacing: 8) {
            Button {
                player.togglePlay()
            } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(palette.sapphire)
            }
            .buttonStyle(.plain)

            Slider(
                value: Binding(
                    get: { player.currentTime },
                    set: { player.seek(to: $0) }
                ),
                in: 0...max(0.1, player.duration)
            )
            .tint(palette.mauve)
            .controlSize(.mini)

            Text("\(formatDurationShort(player.currentTime)) / \(formatDurationShort(player.duration))")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(palette.subtext0)
        }
    }

    private var studioProgressCard: some View {
        CtpCard(palette: palette, borderColor: palette.mauve.opacity(0.45), padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    ProgressView()
                        .controlSize(.small)
                    Text(engine.statusMessage)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.text)
                    Spacer()
                    if let pct = engine.progress {
                        Text("\(Int((pct * 100).rounded()))%")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.mauve)
                    }
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(palette.surface0)
                        if let pct = engine.progress {
                            Capsule()
                                .fill(palette.accentGradient)
                                .frame(width: max(10, geo.size.width * pct))
                                .animation(.easeOut(duration: 0.15), value: pct)
                        } else {
                            Capsule()
                                .fill(palette.accentGradient)
                                .frame(width: geo.size.width * 0.35)
                        }
                    }
                }
                .frame(height: 6)
            }
        }
    }

    private func studioAlertBanner(icon: String, text: String, tint: Color, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.text)
                .textSelection(.enabled)
            Spacer()
            Button("Dismiss", action: onDismiss)
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(tint.opacity(0.35), lineWidth: 1))
    }

    // MARK: - Transcript Canvas Card

    private var transcriptCanvasCard: some View {
        CtpCard(palette: palette, padding: 0) {
            VStack(spacing: 0) {
                // Canvas Header Toolbar
                HStack(spacing: 12) {
                    // View Mode Pill Toggle
                    HStack(spacing: 2) {
                        ForEach(TranscriptViewMode.allCases) { mode in
                            let active = viewMode == mode
                            Button {
                                viewMode = mode
                            } label: {
                                Text(mode.rawValue)
                                    .font(.system(size: 12, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? palette.crust : palette.subtext0)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(active ? palette.mauve : Color.clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(palette.base, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.surface0, lineWidth: 1))
                    .disabled(engine.currentResult == nil)
                    .opacity(engine.currentResult == nil ? 0.5 : 1)

                    if viewMode == .timestamps && engine.currentResult != nil {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.overlay1)
                            TextField("Filter timestamps…", text: $searchQuery)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.text)
                            if !searchQuery.isEmpty {
                                Button { searchQuery = "" } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.overlay1)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(palette.base, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.surface0, lineWidth: 1))
                        .frame(maxWidth: 210)
                    }

                    Spacer()

                    // Copy Button
                    Button(action: copyTranscript) {
                        Label(copiedFeedback ? "Copied" : "Copy", systemImage: copiedFeedback ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(copiedFeedback ? palette.green : palette.text)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                copiedFeedback ? palette.green.opacity(0.15) : palette.surface0,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(engine.currentResult == nil)
                    .opacity(engine.currentResult == nil ? 0.45 : 1)

                    // Export Menu
                    Menu {
                        ForEach(ExportFormat.allCases) { format in
                            Button(format.description) {
                                exportCurrent(format: format)
                            }
                        }
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.crust)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(palette.mauve, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(engine.currentResult == nil)
                    .opacity(engine.currentResult == nil ? 0.45 : 1)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Rectangle().fill(palette.surface0).frame(height: 1)

                if let result = engine.currentResult {
                    // Metadata Pill Bar
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            CtpBadge(icon: "doc.fill", text: result.sourceName, tint: palette.lavender, palette: palette)
                            CtpBadge(icon: "cpu", text: result.model, tint: palette.mauve, palette: palette)
                            CtpBadge(icon: "globe", text: result.languageName, tint: palette.sapphire, palette: palette)
                            CtpBadge(icon: "clock", text: formatDurationShort(result.duration), tint: palette.teal, palette: palette)
                            CtpBadge(icon: "bolt.fill", text: String(format: "%.1fs", result.elapsed), tint: palette.green, palette: palette)
                            CtpBadge(icon: "textformat.abc", text: "\(result.wordCount) words", tint: palette.peach, palette: palette)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                    }
                    .background(palette.crust.opacity(0.4))

                    Rectangle().fill(palette.surface0).frame(height: 1)

                    if viewMode == .plainText {
                        TextEditor(text: $editableText)
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(palette.text)
                            .lineSpacing(6)
                            .scrollContentBackground(.hidden)
                            .padding(18)
                            .background(palette.mantle)
                            .onChange(of: editableText) { _, newValue in
                                if var updated = engine.currentResult, updated.text != newValue {
                                    updated.text = newValue
                                    engine.currentResult = updated
                                }
                            }
                    } else {
                        segmentsListView(result: result)
                    }
                } else {
                    emptyTranscriptView
                }
            }
        }
    }

    private var emptyTranscriptView: some View {
        VStack(spacing: 12) {
            Spacer()
            ZStack {
                Circle()
                    .fill(palette.mauve.opacity(0.12))
                    .frame(width: 72, height: 72)
                Image(systemName: "waveform.and.mic")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(palette.mauve)
            }
            Text("Ready to Transcribe")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.text)
            Text("Drop a file or record above, or press Fn (🌐) anywhere on your Mac.\nEverything runs 100% locally using OpenAI Whisper.")
                .font(.system(size: 13))
                .foregroundStyle(palette.subtext0)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func segmentsListView(result: TranscriptionResult) -> some View {
        let filtered = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? result.segments
            : result.segments.filter { $0.text.localizedCaseInsensitiveContains(searchQuery) }

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if filtered.isEmpty {
                    Text(result.segments.isEmpty ? "No timestamped segments available." : "No segments match \"\(searchQuery)\".")
                        .foregroundStyle(palette.subtext0)
                        .padding(.top, 36)
                        .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    ForEach(filtered) { seg in
                        let isPlayingHere = player.isPlaying && player.currentTime >= seg.start && player.currentTime <= seg.end
                        HStack(alignment: .top, spacing: 12) {
                            Button {
                                if player.canPlay {
                                    player.seek(to: seg.start, autoplay: true)
                                }
                            } label: {
                                Text("\(formatDisplayTimestamp(seg.start)) → \(formatDisplayTimestamp(seg.end))")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(isPlayingHere ? palette.crust : palette.lavender)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(
                                        isPlayingHere ? palette.mauve : palette.lavender.opacity(0.14),
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(player.canPlay ? "Click to play from this timestamp" : "")

                            Text(seg.text)
                                .font(.system(size: 14.5))
                                .foregroundStyle(palette.text)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(11)
                        .background(
                            isPlayingHere ? palette.mauve.opacity(0.12) : palette.base.opacity(0.75),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(isPlayingHere ? palette.mauve.opacity(0.5) : palette.surface0, lineWidth: 1)
                        )
                    }
                }
            }
            .padding(16)
        }
    }

    // MARK: - Actions

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            var resolvedURL: URL?
            if let data = item as? Data {
                resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
            } else if let url = item as? URL {
                resolvedURL = url
            }
            guard let url = resolvedURL else { return }
            Task { @MainActor in
                selectFile(url)
            }
        }
        return true
    }

    private func chooseFileWithPanel() {
        let panel = NSOpenPanel()
        panel.title = "Choose Audio or Video File"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.audio, .movie, .mpeg4Movie, .quickTimeMovie]
        if panel.runModal() == .OK, let url = panel.url {
            selectFile(url)
        }
    }

    private func selectFile(_ url: URL) {
        selectedFileURL = url
        player.load(url: url)
    }

    private func handleRecordToggle() {
        recorder.toggleRecording { recordedURL in
            player.load(url: recordedURL)
            if autoTranscribeRecording && engine.isReady && !engine.isBusy {
                engine.transcribe(
                    fileURL: recordedURL,
                    displayName: recordedURL.lastPathComponent,
                    model: fnDictation.selectedModel,
                    language: fnDictation.selectedLanguage,
                    task: selectedTask
                )
            }
        }
    }

    private func runSelectedFileTranscription() {
        guard let url = selectedFileURL else { return }
        engine.transcribe(
            fileURL: url,
            displayName: url.lastPathComponent,
            model: fnDictation.selectedModel,
            language: fnDictation.selectedLanguage,
            task: selectedTask
        )
    }

    private func copyTranscript() {
        guard let result = engine.currentResult else { return }
        let content: String
        if viewMode == .timestamps && !result.segments.isEmpty {
            content = result.segments
                .map { "[\(formatDisplayTimestamp($0.start)) → \(formatDisplayTimestamp($0.end))] \($0.text)" }
                .joined(separator: "\n")
        } else {
            content = editableText
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(content, forType: .string)
        copiedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            copiedFeedback = false
        }
    }

    private func exportCurrent(format: ExportFormat) {
        guard var result = engine.currentResult else { return }
        result.text = editableText
        if let savedURL = TranscriptExporter.saveWithPanel(result: result, format: format) {
            exportBannerMessage = "Exported \(format.rawValue) to \(savedURL.lastPathComponent)"
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
                if exportBannerMessage?.contains(savedURL.lastPathComponent) == true {
                    exportBannerMessage = nil
                }
            }
        }
    }

    private func formattedFileSize(_ url: URL) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let bytes = attrs[.size] as? Int64 else {
            return nil
        }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func formatElapsedRecording(_ interval: TimeInterval) -> String {
        let totalTenths = Int((interval * 10).rounded())
        let mins = totalTenths / 600
        let secs = (totalTenths % 600) / 10
        let tenths = totalTenths % 10
        return String(format: "%02d:%02d.%d", mins, secs, tenths)
    }
}

extension Notification.Name {
    static let openAudioFile = Notification.Name("WhisperApp.openAudioFile")
    static let toggleRecording = Notification.Name("WhisperApp.toggleRecording")
    static let exportTranscript = Notification.Name("WhisperApp.exportTranscript")
}
