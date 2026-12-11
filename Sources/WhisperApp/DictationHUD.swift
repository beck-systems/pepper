import AppKit
import SwiftUI

enum DictationHUDState: Equatable {
    case hidden
    case listening(hint: String)
    case transcribing(message: String)
    case done(badge: String, snippet: String)
    case notice(message: String)
}

@MainActor
final class DictationHUDModel: ObservableObject {
    @Published var state: DictationHUDState = .hidden
}

private struct DictationHUDView: View {
    @ObservedObject var hudModel: DictationHUDModel
    @ObservedObject var recorder: AudioRecorder
    @ObservedObject var theme: ThemeManager
    var onCancel: () -> Void
    var onStop: () -> Void

    private var palette: CatppuccinPalette { theme.palette }

    var body: some View {
        Group {
            switch hudModel.state {
            case .hidden:
                EmptyView()

            case .listening(let hint):
                HStack(spacing: 12) {
                    Circle()
                        .fill(palette.red)
                        .frame(width: 10, height: 10)
                        .shadow(color: palette.red.opacity(0.8), radius: 6)

                    HStack(alignment: .center, spacing: 2.5) {
                        ForEach(Array(recorder.levels.suffix(14).enumerated()), id: \.offset) { idx, level in
                            let color = idx % 3 == 0 ? palette.mauve : (idx % 3 == 1 ? palette.pink : palette.red)
                            Capsule()
                                .fill(color)
                                .frame(width: 3, height: max(5, level * 22))
                                .animation(.easeOut(duration: 0.07), value: level)
                        }
                    }
                    .frame(height: 24)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(formatTimer(recorder.elapsedTime))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.text)
                        Text(hint)
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.subtext0)
                    }

                    Button(action: onStop) {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(palette.mauve)
                    }
                    .buttonStyle(.plain)
                    .help("Stop and transcribe")

                    Button(action: onCancel) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(palette.overlay1)
                    }
                    .buttonStyle(.plain)
                    .help("Cancel (Esc)")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(pillBackground(border: palette.red.opacity(0.65)))

            case .transcribing(let message):
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text(message)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.text)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background(pillBackground(border: palette.mauve.opacity(0.7)))

            case .done(let badge, let snippet):
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(palette.green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(badge)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.green)
                        Text(snippet)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.text)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: 260, alignment: .leading)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(pillBackground(border: palette.green.opacity(0.6)))

            case .notice(let message):
                HStack(spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.peach)
                    Text(message)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.text)
                        .lineLimit(2)
                        .frame(maxWidth: 300, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(pillBackground(border: palette.peach.opacity(0.65)))
            }
        }
        .preferredColorScheme(theme.colorScheme)
        .fixedSize()
        .padding(8)
    }

    private func pillBackground(border: Color) -> some View {
        Capsule(style: .continuous)
            .fill(palette.crust.opacity(0.95))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(border, lineWidth: 1.3)
            )
            .shadow(color: palette.crust.opacity(0.55), radius: 14, y: 6)
    }

    private func formatTimer(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private final class NonActivatingHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class DictationHUDController {
    private let model = DictationHUDModel()
    private var panel: NonActivatingHUDPanel?
    private var hostingView: NSHostingView<DictationHUDView>?
    private var hideWorkItem: DispatchWorkItem?
    private weak var recorder: AudioRecorder?
    private let theme: ThemeManager
    var onCancel: (() -> Void)?
    var onStop: (() -> Void)?

    init(recorder: AudioRecorder, theme: ThemeManager) {
        self.recorder = recorder
        self.theme = theme
    }

    func show(_ state: DictationHUDState, autoHideAfter delay: TimeInterval? = nil) {
        hideWorkItem?.cancel()
        hideWorkItem = nil

        if state == .hidden {
            hide()
            return
        }

        ensurePanel()
        model.state = state

        if let hosting = hostingView, let panel {
            hosting.layoutSubtreeIfNeeded()
            let fitSize = hosting.fittingSize
            let targetScreen = activeScreen()
            let visible = targetScreen.visibleFrame
            let x = visible.midX - fitSize.width / 2.0
            let y = visible.minY + 34.0
            panel.setFrame(NSRect(x: x, y: y, width: fitSize.width, height: fitSize.height), display: true)
            panel.orderFrontRegardless()
        }

        if let delay {
            let item = DispatchWorkItem { [weak self] in
                self?.hide()
            }
            hideWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }

    func hide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        model.state = .hidden
        panel?.orderOut(nil)
    }

    private func ensurePanel() {
        if panel != nil { return }
        guard let recorder else { return }

        let view = DictationHUDView(
            hudModel: model,
            recorder: recorder,
            theme: theme,
            onCancel: { [weak self] in self?.onCancel?() },
            onStop: { [weak self] in self?.onStop?() }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.translatesAutoresizingMaskIntoConstraints = false

        let p = NonActivatingHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 60),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isFloatingPanel = true
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = hosting

        self.hostingView = hosting
        self.panel = p
    }

    private func activeScreen() -> NSScreen {
        let mouseLoc = NSEvent.mouseLocation
        for screen in NSScreen.screens where screen.frame.contains(mouseLoc) {
            return screen
        }
        return NSScreen.main ?? NSScreen.screens[0]
    }
}
