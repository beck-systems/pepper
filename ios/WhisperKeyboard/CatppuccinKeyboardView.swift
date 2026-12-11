import SwiftUI

struct CatppuccinKeyboardView: View {
    @ObservedObject var theme: ThemeStore
    @ObservedObject var model: KeyboardBridgeModel

    let onPrimaryMicTap: () -> Void
    let onCancelRecording: () -> Void
    let onInsertText: (String) -> Void
    let onInsertLatest: () -> Void
    let onUndoLastInsert: () -> Void
    let onDeleteBackward: () -> Void
    let onReturnTap: () -> Void
    let onNextKeyboard: () -> Void

    private var palette: CatppuccinPalette { theme.palette }
    private let punctuation = [".", ",", "?", "!", "—", ":"]

    var body: some View {
        VStack(spacing: 10) {
            // Top Status / Quick Insert Ribbon
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 7, height: 7)
                    Text(statusHeadline)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(statusTextColor)
                        .lineLimit(1)
                }

                Spacer()

                if model.lastInsertedText != nil {
                    Button(action: onUndoLastInsert) {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.peach)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(palette.peach.opacity(0.15), in: Capsule())
                    }
                }

                if model.availableTranscript != nil && model.bgPhase != .recording {
                    Button(action: onInsertLatest) {
                        Label("Insert Last", systemImage: "text.insert")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.sapphire)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(palette.sapphire.opacity(0.15), in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 4)

            // Hero Action Area (Zero-Hop Live Recording OR Ready / Arm Button)
            heroControlArea

            // Quick Punctuation Row
            HStack(spacing: 6) {
                ForEach(punctuation, id: \.self) { symbol in
                    Button {
                        onInsertText(symbol)
                    } label: {
                        Text(symbol)
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.text)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(palette.surface0, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
            }

            // Bottom Control Row (Globe, Space, Backspace, Return)
            HStack(spacing: 8) {
                if model.needsGlobeKey {
                    Button(action: onNextKeyboard) {
                        Image(systemName: "globe")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(palette.lavender)
                            .frame(width: 48, height: 42)
                            .background(palette.surface0, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }

                Button {
                    onInsertText(" ")
                } label: {
                    Text("space")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.subtext1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(palette.mantle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.surface1, lineWidth: 1))
                }

                Button(action: onDeleteBackward) {
                    Image(systemName: "delete.left.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(palette.red)
                        .frame(width: 54, height: 42)
                        .background(palette.surface0, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Button(action: onReturnTap) {
                    Image(systemName: "return")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.crust)
                        .frame(width: 66, height: 42)
                        .background(palette.mauve, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.base)
        .preferredColorScheme(theme.colorScheme)
    }

    // MARK: - Hero Control Area

    @ViewBuilder
    private var heroControlArea: some View {
        if model.bgAlive && model.bgPhase == .recording {
            // LIVE IN-PLACE RECORDING DECK (ZERO APP SWITCH!)
            HStack(spacing: 10) {
                Button(action: onCancelRecording) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(palette.subtext1)
                        .frame(width: 44, height: 58)
                        .background(palette.surface0, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                Button(action: onPrimaryMicTap) {
                    HStack(spacing: 10) {
                        HStack(alignment: .center, spacing: 2.5) {
                            ForEach(Array(model.waveformLevels.enumerated()), id: \.offset) { idx, lvl in
                                let c = idx % 3 == 0 ? palette.crust : palette.crust.opacity(0.75)
                                Capsule()
                                    .fill(c)
                                    .frame(width: 3, height: max(6, lvl * 28))
                                    .animation(.easeOut(duration: 0.08), value: lvl)
                            }
                        }
                        .frame(height: 30)

                        Spacer()

                        VStack(alignment: .trailing, spacing: 1) {
                            Text("Stop & Insert")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.crust)
                            Text(formatTimer(model.recordingElapsed))
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.crust.opacity(0.82))
                        }

                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 26))
                            .foregroundStyle(palette.crust)
                    }
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(palette.recordGradient, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .shadow(color: palette.red.opacity(0.35), radius: 10, y: 4)
                }
            }
        } else if model.bgAlive && model.bgPhase == .transcribing {
            HStack(spacing: 12) {
                ProgressView()
                    .tint(palette.mauve)
                Text("Transcribing on Apple Neural Engine…")
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.text)
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(palette.mantle, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(palette.mauve.opacity(0.65), lineWidth: 1.2))
        } else {
            Button(action: onPrimaryMicTap) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(palette.crust.opacity(0.22))
                            .frame(width: 40, height: 40)
                        Image(systemName: model.bgAlive ? "mic.fill" : "bolt.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(palette.crust)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(primaryButtonTitle)
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.crust)
                        Text(primaryButtonSubtitle)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.crust.opacity(0.78))
                    }

                    Spacer()

                    Image(systemName: "waveform")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(palette.crust.opacity(0.85))
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
                .frame(height: 58)
                .background(palette.ctaGradient, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .shadow(color: palette.mauve.opacity(0.32), radius: 10, y: 4)
            }
        }
    }

    private var primaryButtonTitle: String {
        if model.bgAlive {
            return "Tap to Speak"
        }
        return model.hasAppGroup ? "Arm In-Place Mic (One-Time)" : "Tap to Dictate with Whisper"
    }

    private var primaryButtonSubtitle: String {
        if !model.hasFullAccess {
            return "Enable Allow Full Access in Settings → Keyboards"
        }
        if model.bgAlive {
            return "Stays right here — inserts straight into this text box"
        }
        return model.hasAppGroup
            ? "Starts background session once for zero-hop dictation"
            : "Runs locally on Apple Neural Engine"
    }

    private var statusDotColor: Color {
        if model.bgAlive {
            switch model.bgPhase {
            case .recording: return palette.red
            case .transcribing: return palette.mauve
            case .armed: return palette.green
            default: return palette.peach
            }
        }
        return palette.overlay1
    }

    private var statusHeadline: String {
        if let banner = model.statusBanner {
            return banner
        }
        if model.bgAlive {
            switch model.bgPhase {
            case .recording: return "Listening in-place…"
            case .transcribing: return "Transcribing…"
            case .armed: return "In-Place Ready · Zero Hop"
            default: return "Whisper On-Device"
            }
        }
        return model.hasAppGroup ? "Whisper · Tap to Arm" : "Whisper On-Device"
    }

    private var statusTextColor: Color {
        if model.statusBanner != nil || (model.bgAlive && model.bgPhase == .armed) {
            return palette.green
        }
        if model.bgPhase == .recording { return palette.red }
        if model.bgPhase == .transcribing { return palette.mauve }
        return palette.subtext0
    }

    private func formatTimer(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
