import AppKit
import SwiftUI

enum DashboardTab: String, CaseIterable, Identifiable {
    case studio = "Studio"
    case fnDictation = "Fn Dictation"
    case history = "History"
    case models = "Models"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .studio: return "waveform.badge.mic"
        case .fnDictation: return "globe"
        case .history: return "clock.arrow.circlepath"
        case .models: return "cpu"
        }
    }

    var subtitle: String {
        switch self {
        case .studio: return "Transcribe audio, video, or live microphone speech locally"
        case .fnDictation: return "Global speech-to-text anywhere on your Mac with the Fn (🌐) key"
        case .history: return "Browse, search, copy, and export your recent transcriptions"
        case .models: return "Manage local OpenAI Whisper models cached on this Mac"
        }
    }
}

// MARK: - Shared Catppuccin Components

struct CtpCard<Content: View>: View {
    let palette: CatppuccinPalette
    var borderColor: Color? = nil
    var padding: CGFloat = 18
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(palette.mantle)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(borderColor ?? palette.surface0, lineWidth: 1)
            )
    }
}

struct CtpBadge: View {
    let icon: String?
    let text: String
    let tint: Color
    let palette: CatppuccinPalette

    init(icon: String? = nil, text: String, tint: Color, palette: CatppuccinPalette) {
        self.icon = icon
        self.text = text
        self.tint = tint
        self.palette = palette
    }

    var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.28), lineWidth: 0.8))
    }
}

struct KeycapBadge: View {
    let topText: String
    let bottomText: String
    let accent: Color
    let palette: CatppuccinPalette
    let isActive: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Spacer()
                Text(topText)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(isActive ? accent : palette.subtext0)
            }
            Text(bottomText)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isActive ? accent : palette.text)
        }
        .padding(8)
        .frame(width: 48, height: 48)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isActive ? accent.opacity(0.16) : palette.surface0.opacity(0.85))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isActive ? accent : palette.surface2, lineWidth: isActive ? 1.5 : 1)
        )
        .shadow(color: palette.crust.opacity(0.45), radius: 4, y: 2)
    }
}

// MARK: - Fn Dictation Dashboard

struct FnDictationDashboardView: View {
    @ObservedObject var fnDictation: FnDictationManager
    @ObservedObject var engine: WhisperEngine
    let palette: CatppuccinPalette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Hero Status Banner
                CtpCard(
                    palette: palette,
                    borderColor: fnDictation.isEnabled ? palette.mauve.opacity(0.45) : palette.surface0,
                    padding: 20
                ) {
                    HStack(spacing: 16) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(
                                    fnDictation.isEnabled
                                        ? AnyShapeStyle(palette.accentGradient)
                                        : AnyShapeStyle(palette.surface0)
                                )
                                .frame(width: 52, height: 52)
                            Image(systemName: fnDictation.isEnabled ? "globe" : "waveform.slash")
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundStyle(fnDictation.isEnabled ? palette.crust : palette.overlay1)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text("Global Fn (🌐) Dictation")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(palette.text)

                                CtpBadge(
                                    icon: fnDictation.isEnabled ? "checkmark.circle.fill" : "pause.circle.fill",
                                    text: fnDictation.isEnabled ? "Active" : "Paused",
                                    tint: fnDictation.isEnabled ? palette.green : palette.overlay1,
                                    palette: palette
                                )
                            }

                            Text(
                                fnDictation.isEnabled
                                    ? "Whisper stays ready in your menu bar — speak into any Mac app using the Fn key."
                                    : "Enable to dictate directly into Notes, Slack, Chrome, Terminal, or any text field."
                            )
                            .font(.system(size: 13))
                            .foregroundStyle(palette.subtext0)
                        }

                        Spacer()

                        Toggle("", isOn: $fnDictation.isEnabled)
                            .toggleStyle(.switch)
                            .tint(palette.mauve)
                            .labelsHidden()
                            .scaleEffect(1.1)
                    }
                }

                // Trigger Mode Selector Cards
                VStack(alignment: .leading, spacing: 10) {
                    Text("TRIGGER MODE")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(palette.subtext0)

                    HStack(spacing: 14) {
                        triggerModeCard(
                            mode: .hold,
                            title: "Hold Fn (Push-to-Talk)",
                            description: "Press and hold Fn while speaking. Release Fn to transcribe and paste immediately.",
                            badge: "Fastest for quick replies",
                            doubleKey: false
                        )

                        triggerModeCard(
                            mode: .doubleTap,
                            title: "Double-tap Fn (Toggle)",
                            description: "Tap Fn twice to start hands-free recording. Tap Fn once again to stop & paste (Esc cancels).",
                            badge: "Best for longer thoughts",
                            doubleKey: true
                        )
                    }
                }

                // Two-column bottom row: Permissions + Behavior
                HStack(alignment: .top, spacing: 14) {
                    // System Permissions & Setup
                    CtpCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Label("macOS Setup", systemImage: "checkmark.shield")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(palette.text)
                                Spacer()
                                Button {
                                    fnDictation.refreshPermissions()
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(palette.subtext0)
                                }
                                .buttonStyle(.plain)
                                .help("Refresh permission status")
                            }

                            // Step 1: Accessibility
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: fnDictation.accessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(fnDictation.accessibilityGranted ? palette.green : palette.peach)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("1. Accessibility Permission")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.text)
                                    Text(
                                        fnDictation.accessibilityGranted
                                            ? "Granted — Whisper can detect Fn globally and auto-paste."
                                            : "Required so Whisper can detect the Fn key in other apps and paste text."
                                    )
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.subtext0)

                                    if !fnDictation.accessibilityGranted {
                                        Button {
                                            TextInjector.requestAccessibilityPrompt()
                                            TextInjector.openAccessibilitySettings()
                                        } label: {
                                            Text("Grant Accessibility…")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(palette.crust)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(palette.peach, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                        .padding(.top, 4)
                                    }
                                }
                                Spacer()
                            }

                            Divider().overlay(palette.surface0)

                            // Step 2: Keyboard Globe Key
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: "keyboard")
                                    .font(.system(size: 16))
                                    .foregroundStyle(palette.sapphire)
                                    .frame(width: 20)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("2. Disable macOS 🌐 Emoji / Dictation")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.text)
                                    Text("Set \"Press 🌐 key to\" → Do Nothing in Keyboard Settings so macOS won't open the Emoji picker.")
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.subtext0)

                                    Button {
                                        TextInjector.openKeyboardSettings()
                                    } label: {
                                        Label("Open Keyboard Settings…", systemImage: "arrow.up.forward.app")
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(palette.sapphire)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 5)
                                            .background(palette.sapphire.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.top, 4)
                                }
                                Spacer()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)

                    // Behavior Settings
                    CtpCard(palette: palette) {
                        VStack(alignment: .leading, spacing: 14) {
                            Label("Dictation Behavior", systemImage: "slider.horizontal.3")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(palette.text)

                            Toggle(isOn: $fnDictation.autoPaste) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Auto-paste at cursor")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(palette.text)
                                    Text("Automatically pastes transcribed speech into your active app.")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(palette.subtext0)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .toggleStyle(.switch)
                            .tint(palette.mauve)

                            Divider().overlay(palette.surface0)

                            Toggle(isOn: $fnDictation.restoreClipboard) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Restore previous clipboard")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(palette.text)
                                    Text("Preserves whatever you had copied before dictating.")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(palette.subtext0)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .toggleStyle(.switch)
                            .tint(palette.mauve)
                            .disabled(!fnDictation.autoPaste)
                            .opacity(fnDictation.autoPaste ? 1.0 : 0.45)

                            Divider().overlay(palette.surface0)

                            HStack {
                                Text("Active Model")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.subtext0)
                                Spacer()
                                CtpBadge(
                                    icon: "cpu",
                                    text: fnDictation.selectedModel,
                                    tint: palette.mauve,
                                    palette: palette
                                )
                            }

                            HStack {
                                Text("Language")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.subtext0)
                                Spacer()
                                let langName = WhisperLanguage.all.first(where: { $0.code == fnDictation.selectedLanguage })?.name ?? "Auto-detect"
                                CtpBadge(
                                    icon: "globe",
                                    text: langName,
                                    tint: palette.sapphire,
                                    palette: palette
                                )
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(22)
        }
    }

    private func triggerModeCard(
        mode: FnTriggerMode,
        title: String,
        description: String,
        badge: String,
        doubleKey: Bool
    ) -> some View {
        let isSelected = fnDictation.triggerMode == mode
        return Button {
            fnDictation.triggerMode = mode
            if !fnDictation.isEnabled {
                fnDictation.isEnabled = true
            }
        } label: {
            CtpCard(
                palette: palette,
                borderColor: isSelected ? palette.mauve : palette.surface0,
                padding: 18
            ) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center) {
                        HStack(spacing: 6) {
                            KeycapBadge(topText: "fn", bottomText: "🌐", accent: palette.mauve, palette: palette, isActive: isSelected)
                            if doubleKey {
                                Text("×2")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(isSelected ? palette.mauve : palette.subtext0)
                            } else {
                                Text("HOLD")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(isSelected ? palette.mauve : palette.subtext0)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background((isSelected ? palette.mauve : palette.surface1).opacity(0.2), in: Capsule())
                            }
                        }

                        Spacer()

                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 20))
                            .foregroundStyle(isSelected ? palette.mauve : palette.surface2)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.text)
                        Text(description)
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.subtext0)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    CtpBadge(
                        text: badge,
                        tint: isSelected ? palette.lavender : palette.overlay1,
                        palette: palette
                    )
                }
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - History Dashboard

struct HistoryDashboardView: View {
    @ObservedObject var engine: WhisperEngine
    let palette: CatppuccinPalette
    var onOpenResult: (TranscriptionResult) -> Void
    @State private var query: String = ""
    @State private var copiedId: String? = nil

    private var filteredHistory: [TranscriptionResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return engine.history }
        return engine.history.filter {
            $0.sourceName.localizedCaseInsensitiveContains(q)
                || $0.text.localizedCaseInsensitiveContains(q)
                || $0.languageName.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Search Bar Header
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(palette.overlay1)
                    TextField("Search transcripts, filenames, or languages…", text: $query)
                        .textFieldStyle(.plain)
                        .foregroundStyle(palette.text)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(palette.overlay1)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(palette.mantle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.surface0, lineWidth: 1))

                CtpBadge(
                    icon: "doc.text",
                    text: "\(filteredHistory.count) \(filteredHistory.count == 1 ? "item" : "items")",
                    tint: palette.lavender,
                    palette: palette
                )
            }
            .padding(.horizontal, 22)
            .padding(.top, 18)
            .padding(.bottom, 12)

            if filteredHistory.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(palette.surface2)
                    Text(engine.history.isEmpty ? "No Transcriptions Yet" : "No Matching Transcripts")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.text)
                    Text(
                        engine.history.isEmpty
                            ? "Files you transcribe in Studio and quick Fn dictations will appear here."
                            : "Try a different search keyword."
                    )
                    .font(.system(size: 13))
                    .foregroundStyle(palette.subtext0)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredHistory) { item in
                            historyRow(item)
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 22)
                }
            }
        }
    }

    private func historyRow(_ item: TranscriptionResult) -> some View {
        let isFn = item.sourceName.hasPrefix("Fn Dictation")
        return CtpCard(palette: palette, padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: isFn ? "globe" : "waveform")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isFn ? palette.mauve : palette.sapphire)
                        .frame(width: 30, height: 30)
                        .background((isFn ? palette.mauve : palette.sapphire).opacity(0.15), in: RoundedRectangle(cornerRadius: 8))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.sourceName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.text)
                            .lineLimit(1)
                        Text(item.createdAt.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.overlay1)
                    }

                    Spacer()

                    CtpBadge(text: item.model, tint: palette.mauve, palette: palette)
                    CtpBadge(text: item.languageName, tint: palette.sapphire, palette: palette)
                    CtpBadge(text: "\(item.wordCount) words", tint: palette.teal, palette: palette)
                }

                Text(item.text.isEmpty ? "(No speech detected)" : item.text)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.subtext1)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Button {
                        onOpenResult(item)
                    } label: {
                        Label("Open in Studio", systemImage: "arrow.up.right.square")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.mauve)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(palette.mauve.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)

                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(item.text, forType: .string)
                        copiedId = item.id
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            if copiedId == item.id { copiedId = nil }
                        }
                    } label: {
                        Label(copiedId == item.id ? "Copied" : "Copy", systemImage: copiedId == item.id ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(copiedId == item.id ? palette.green : palette.subtext1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(palette.surface0, in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)

                    Menu {
                        ForEach(ExportFormat.allCases) { fmt in
                            Button(fmt.description) {
                                _ = TranscriptExporter.saveWithPanel(result: item, format: fmt)
                            }
                        }
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.subtext1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(palette.surface0, in: RoundedRectangle(cornerRadius: 7))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Spacer()
                }
            }
        }
    }
}

// MARK: - Models Manager Dashboard

struct ModelsDashboardView: View {
    @ObservedObject var engine: WhisperEngine
    @ObservedObject var fnDictation: FnDictationManager
    let palette: CatppuccinPalette

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                CtpCard(palette: palette, padding: 16) {
                    HStack(spacing: 12) {
                        Image(systemName: "internaldrive")
                            .font(.system(size: 18))
                            .foregroundStyle(palette.teal)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Local Model Cache")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(palette.text)
                            Text("Models are stored in ~/.cache/whisper and run 100% offline once downloaded.")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.subtext0)
                        }
                        Spacer()
                        CtpBadge(
                            icon: "checkmark.circle.fill",
                            text: "\(engine.downloadedModels.count) of \(engine.models.count) cached",
                            tint: palette.green,
                            palette: palette
                        )
                    }
                }

                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(engine.models) { model in
                        modelCard(model)
                    }
                }
            }
            .padding(22)
        }
    }

    private struct ModelSpec {
        let params: String
        let memory: String
        let relativeSpeed: String
        let architecture: String
        let melBins: String
        let speed: Double
        let accuracy: Double
    }

    private func modelCard(_ model: WhisperModelInfo) -> some View {
        let isActive = fnDictation.selectedModel == model.id
        let isDownloaded = engine.downloadedModels.contains(model.id)
        let spec = modelSpec(model.id)

        return CtpCard(
            palette: palette,
            borderColor: isActive ? palette.mauve : palette.surface0,
            padding: 18
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(model.label)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(palette.text)
                            Text(spec.params)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.lavender)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(palette.lavender.opacity(0.15), in: Capsule())
                        }
                        Text(model.note)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.subtext0)
                    }

                    Spacer()

                    if isDownloaded {
                        CtpBadge(icon: "checkmark.circle.fill", text: "Cached", tint: palette.green, palette: palette)
                    } else {
                        CtpBadge(icon: "arrow.down.circle", text: "On Demand", tint: palette.overlay1, palette: palette)
                    }
                }

                // Compact 4-metric spec grid (Params, Disk, RAM, Speed)
                HStack(spacing: 6) {
                    specTile(title: "PARAMS", value: spec.params, tint: palette.lavender)
                    specTile(title: "DISK", value: model.size, tint: palette.sapphire)
                    specTile(title: "RAM", value: spec.memory, tint: palette.peach)
                    specTile(title: "SPEED", value: spec.relativeSpeed, tint: palette.teal)
                }

                // Architecture details strip
                HStack(spacing: 6) {
                    Image(systemName: "cpu")
                        .font(.system(size: 10))
                        .foregroundStyle(palette.overlay1)
                    Text("\(spec.architecture)  ·  \(spec.melBins) Mel")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.subtext0)
                        .lineLimit(1)
                }

                // Speed & Accuracy visual meters
                VStack(spacing: 6) {
                    metricRow(label: "Speed", value: spec.speed, color: palette.teal)
                    metricRow(label: "Accuracy", value: spec.accuracy, color: palette.mauve)
                }

                HStack(spacing: 8) {
                    Button {
                        fnDictation.selectedModel = model.id
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isActive ? "checkmark.circle.fill" : "sparkles")
                            Text(isActive ? "Active Model" : "Use \(model.label)")
                                .fontWeight(.semibold)
                        }
                        .font(.system(size: 12.5))
                        .foregroundStyle(isActive ? palette.crust : palette.text)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            isActive
                                ? AnyShapeStyle(palette.ctaGradient)
                                : AnyShapeStyle(palette.surface0),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)

                    if isDownloaded {
                        Button {
                            engine.deleteCachedModel(model.id)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.red)
                                .frame(width: 34, height: 31)
                                .background(palette.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("Remove cached model file to free disk space")
                    }
                }
            }
        }
    }

    private func specTile(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 8.5, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(palette.overlay0)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(tint)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(palette.base.opacity(0.8), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.surface0, lineWidth: 0.8))
    }

    private func metricRow(label: String, value: Double, color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(palette.overlay1)
                .frame(width: 56, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(palette.surface0)
                    Capsule()
                        .fill(color)
                        .frame(width: max(8, geo.size.width * value))
                }
            }
            .frame(height: 5)
        }
    }

    private func modelSpec(_ id: String) -> ModelSpec {
        switch id {
        case "tiny":
            return ModelSpec(params: "39M", memory: "~1 GB", relativeSpeed: "~10×", architecture: "4L Enc / 4L Dec · 384d · 6H", melBins: "80", speed: 1.0, accuracy: 0.45)
        case "base":
            return ModelSpec(params: "74M", memory: "~1 GB", relativeSpeed: "~7×", architecture: "6L Enc / 6L Dec · 512d · 8H", melBins: "80", speed: 0.88, accuracy: 0.62)
        case "small":
            return ModelSpec(params: "244M", memory: "~2 GB", relativeSpeed: "~4×", architecture: "12L Enc / 12L Dec · 768d · 12H", melBins: "80", speed: 0.68, accuracy: 0.78)
        case "medium":
            return ModelSpec(params: "769M", memory: "~5 GB", relativeSpeed: "~2×", architecture: "24L Enc / 24L Dec · 1024d · 16H", melBins: "80", speed: 0.45, accuracy: 0.88)
        case "turbo":
            return ModelSpec(params: "809M", memory: "~6 GB", relativeSpeed: "~8×", architecture: "32L Enc / 4L Dec · 1280d · 20H", melBins: "128", speed: 0.78, accuracy: 0.94)
        case "large-v3":
            return ModelSpec(params: "1.55B", memory: "~10 GB", relativeSpeed: "1×", architecture: "32L Enc / 32L Dec · 1280d · 20H", melBins: "128", speed: 0.28, accuracy: 1.0)
        default:
            return ModelSpec(params: "—", memory: "—", relativeSpeed: "—", architecture: "Transformer", melBins: "80", speed: 0.6, accuracy: 0.7)
        }
    }
}
