import SwiftUI

struct CatppuccinKeyboardView: View {
    @ObservedObject var theme: ThemeStore
    @ObservedObject var model: KeyboardBridgeModel

    let onDictateTap: () -> Void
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
                HStack(spacing: 5) {
                    Image(systemName: "waveform")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(palette.mauve)
                    Text(model.statusBanner ?? "Whisper On-Device")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(model.statusBanner != nil ? palette.green : palette.subtext0)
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

                if model.availableTranscript != nil {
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

            // Hero Dictate Button (Opens WhisperiOS into active recording)
            Button(action: onDictateTap) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(palette.crust.opacity(0.22))
                            .frame(width: 42, height: 42)
                        Image(systemName: "mic.fill")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(palette.crust)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tap to Dictate with Whisper")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.crust)
                        Text(
                            model.hasFullAccess
                                ? "Runs locally on Apple Neural Engine"
                                : "Enable Allow Full Access in Settings → Keyboards"
                        )
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.crust.opacity(0.78))
                    }

                    Spacer()

                    Image(systemName: "waveform")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(palette.crust.opacity(0.85))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .background(palette.ctaGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: palette.mauve.opacity(0.32), radius: 10, y: 4)
            }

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
}
