import SwiftUI
import UIKit

enum KeyboardLayoutMode {
    case letters
    case numbers
    case symbols
}

enum ShiftState {
    case lowercase
    case shifted
    case capsLock

    var isUpper: Bool { self != .lowercase }
}

struct CatppuccinKeyboardView: View {
    @ObservedObject var theme: ThemeStore
    @ObservedObject var model: KeyboardBridgeModel

    let onPrimaryMicTap: () -> Void
    let onCancelRecording: () -> Void
    let onKeyTap: (String) -> Void
    let onSwipeComplete: ([CGPoint]) -> Void
    let onSuggestionTap: (String) -> Void
    let onInsertLatest: () -> Void
    let onUndoLastInsert: () -> Void
    let onShiftTap: () -> Void
    let onSpaceTap: () -> Void
    let onDeleteTap: () -> Void
    let onDeleteHoldStart: () -> Void
    let onDeleteHoldEnd: () -> Void
    let onReturnTap: () -> Void
    let onNextKeyboard: () -> Void

    @State private var layoutMode: KeyboardLayoutMode = .letters
    @State private var swipePoints: [CGPoint] = []
    @State private var isSwiping: Bool = false
    @State private var activeHoverKey: Character? = nil
    @State private var isHoldingDelete: Bool = false

    private var palette: CatppuccinPalette { theme.palette }

    private let row1Letters: [Character] = Array("qwertyuiop")
    private let row2Letters: [Character] = Array("asdfghjkl")
    private let row3Letters: [Character] = Array("zxcvbnm")

    private let row1Numbers = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
    private let row2Numbers = ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""]
    private let row3Punct = [".", ",", "?", "!", "'"]

    private let row1Symbols = ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]
    private let row2Symbols = ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"]

    var body: some View {
        VStack(spacing: 7) {
            topWhisperAndSuggestionsBar
                .frame(height: 42)

            if layoutMode == .letters {
                lettersGridWithSwipe
            } else {
                numbersAndSymbolsGrid
            }

            bottomControlRow
                .frame(height: 42)
        }
        .padding(.horizontal, 5)
        .padding(.top, 6)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.base)
        .preferredColorScheme(theme.colorScheme)
    }

    // MARK: - Top Whisper Dictation + Suggestions Bar

    @ViewBuilder
    private var topWhisperAndSuggestionsBar: some View {
        if model.bgAlive && model.bgPhase == .recording {
            // Live Zero-Hop Dictation Strip right above the QWERTY keys
            HStack(spacing: 8) {
                Button(action: onCancelRecording) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.subtext1)
                        .frame(width: 34, height: 36)
                        .background(palette.surface0, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Button(action: onPrimaryMicTap) {
                    HStack(spacing: 8) {
                        HStack(alignment: .center, spacing: 2.5) {
                            ForEach(Array(model.waveformLevels.enumerated()), id: \.offset) { idx, lvl in
                                Capsule()
                                    .fill(idx % 2 == 0 ? palette.crust : palette.crust.opacity(0.72))
                                    .frame(width: 2.8, height: max(5, lvl * 22))
                                    .animation(.easeOut(duration: 0.08), value: lvl)
                            }
                        }
                        .frame(height: 24)

                        Spacer()

                        Text(formatTimer(model.recordingElapsed))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.crust.opacity(0.85))

                        HStack(spacing: 4) {
                            Image(systemName: "waveform")
                                .font(.system(size: 13, weight: .bold))
                            Text("Listening…")
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(palette.crust)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(palette.recordGradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
            }
            .padding(.horizontal, 2)
        } else if model.bgAlive && model.bgPhase == .transcribing {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(palette.mauve)
                    .scaleEffect(0.85)
                Text("Transcribing locally on Neural Engine…")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.text)
                Spacer()
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(palette.mantle, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(palette.mauve.opacity(0.5), lineWidth: 1))
            .padding(.horizontal, 2)
        } else {
            HStack(spacing: 6) {
                // Compact Whisper Mic Pill (always 1 tap away)
                Button(action: onPrimaryMicTap) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(model.bgAlive ? palette.green : palette.crust.opacity(0.55))
                            .frame(width: 6.5, height: 6.5)
                        Image(systemName: model.bgAlive ? "mic.fill" : "waveform")
                            .font(.system(size: 13, weight: .bold))
                        Text(model.bgAlive ? "Speak" : "Arm")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(palette.crust)
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(palette.ctaGradient, in: Capsule())
                }

                // Dynamic Suggestions or Status / Quick Actions
                if !model.suggestions.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(Array(model.suggestions.prefix(3).enumerated()), id: \.offset) { idx, word in
                            Button {
                                onSuggestionTap(word)
                            } label: {
                                Text(word)
                                    .font(.system(size: 13.5, weight: idx == 0 ? .semibold : .regular))
                                    .foregroundStyle(idx == 0 ? palette.mauve : palette.text)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(
                                        idx == 0 ? palette.mauve.opacity(0.14) : palette.mantle,
                                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(idx == 0 ? palette.mauve.opacity(0.4) : palette.surface0, lineWidth: 0.8)
                                    )
                            }
                        }
                    }
                } else {
                    HStack(spacing: 6) {
                        Text(
                            model.statusBanner
                                ?? (!model.hasFullAccess
                                    ? "Enable Allow Full Access in Settings"
                                    : (model.bgAlive ? "Swipe or tap · Zero-Hop Ready" : "Tap Arm in Whisper for Zero-Hop"))
                        )
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(
                            model.statusBanner != nil
                                ? palette.green
                                : (!model.hasFullAccess ? palette.peach : (model.bgAlive ? palette.green : palette.subtext0))
                        )
                        .lineLimit(1)
                        .padding(.leading, 4)

                        Spacer()

                        if model.lastInsertedText != nil {
                            Button(action: onUndoLastInsert) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.peach)
                                    .frame(width: 32, height: 32)
                                    .background(palette.peach.opacity(0.14), in: Circle())
                            }
                        }

                        if model.availableTranscript != nil {
                            Button(action: onInsertLatest) {
                                Image(systemName: "text.insert")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(palette.sapphire)
                                    .frame(width: 32, height: 32)
                                    .background(palette.sapphire.opacity(0.14), in: Circle())
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: - QWERTY Letters Grid + Real-Time Swipe Gesture Trail

    private var lettersGridWithSwipe: some View {
        GeometryReader { geo in
            let gridSize = geo.size
            let rowSpacing: CGFloat = 8
            let keyHeight: CGFloat = (gridSize.height - rowSpacing * 2) / 3.0
            let keyGap: CGFloat = 5
            let unitWidth = (gridSize.width - keyGap * 9) / 10.0

            ZStack {
                VStack(spacing: rowSpacing) {
                    // Row 1: Q W E R T Y U I O P
                    HStack(spacing: keyGap) {
                        ForEach(row1Letters, id: \.self) { ch in
                            letterKeyView(ch, width: unitWidth, height: keyHeight)
                        }
                    }

                    // Row 2: A S D F G H J K L (centered)
                    HStack(spacing: keyGap) {
                        ForEach(row2Letters, id: \.self) { ch in
                            letterKeyView(ch, width: unitWidth, height: keyHeight)
                        }
                    }
                    .padding(.horizontal, unitWidth * 0.5)

                    // Row 3: [Shift] Z X C V B N M [Backspace]
                    HStack(spacing: keyGap) {
                        shiftKeyButton(width: unitWidth * 1.32, height: keyHeight)
                        Spacer(minLength: 2)
                        HStack(spacing: keyGap) {
                            ForEach(row3Letters, id: \.self) { ch in
                                letterKeyView(ch, width: unitWidth, height: keyHeight)
                            }
                        }
                        Spacer(minLength: 2)
                        deleteKeyButton(width: unitWidth * 1.32, height: keyHeight)
                    }
                }

                // Glowing Catppuccin Tapered Swipe Trail Overlay
                if isSwiping && swipePoints.count >= 2 {
                    Canvas { context, _ in
                        let total = swipePoints.count
                        for i in 1..<total {
                            let progress = Double(i) / Double(max(1, total - 1))
                            var seg = Path()
                            seg.move(to: swipePoints[i - 1])
                            seg.addLine(to: swipePoints[i])
                            let strokeWidth = CGFloat(2.5 + progress * 5.5)
                            let color = progress < 0.5 ? palette.mauve : palette.sapphire
                            context.stroke(
                                seg,
                                with: .color(color.opacity(0.35 + progress * 0.6)),
                                style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round)
                            )
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            // Simultaneous drag gesture covers the letter rows while letting Shift & Backspace buttons handle taps cleanly.
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        let loc = value.location
                        // Ignore touches starting on the Shift or Backspace outer corners of row 3
                        if swipePoints.isEmpty && isActionCorner(loc, in: gridSize, rowHeight: keyHeight, actionWidth: unitWidth * 1.45) {
                            return
                        }
                        if swipePoints.isEmpty {
                            swipePoints = [loc]
                            activeHoverKey = letterAt(loc, in: gridSize)
                        } else {
                            let prev = swipePoints.last ?? loc
                            if hypot(loc.x - prev.x, loc.y - prev.y) >= 3.0 {
                                swipePoints.append(loc)
                            }
                            activeHoverKey = letterAt(loc, in: gridSize)
                            if !isSwiping && pathDistance(swipePoints) >= 18.0 {
                                isSwiping = true
                            }
                        }
                    }
                    .onEnded { value in
                        defer {
                            swipePoints = []
                            isSwiping = false
                            activeHoverKey = nil
                        }
                        guard !swipePoints.isEmpty else { return }

                        if isSwiping && swipePoints.count >= 3 {
                            let normalized = swipePoints.map { pt in
                                CGPoint(
                                    x: max(0, min(1, pt.x / max(1, gridSize.width))),
                                    y: max(0, min(1, pt.y / max(1, gridSize.height)))
                                )
                            }
                            onSwipeComplete(normalized)
                        } else if let ch = letterAt(value.location, in: gridSize) ?? activeHoverKey {
                            let str = model.shiftState.isUpper ? String(ch).uppercased() : String(ch)
                            onKeyTap(str)
                        }
                    }
            )
        }
        .frame(height: 152)
    }

    private func letterKeyView(_ ch: Character, width: CGFloat, height: CGFloat) -> some View {
        let label = model.shiftState.isUpper ? String(ch).uppercased() : String(ch)
        let isHighlighted = activeHoverKey == ch
        return ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isHighlighted ? palette.mauve.opacity(0.32) : palette.surface0)
                .shadow(color: palette.crust.opacity(0.5), radius: 0.5, y: 1)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(isHighlighted ? palette.mauve : palette.surface1.opacity(0.45), lineWidth: isHighlighted ? 1.2 : 0.6)
                )
            Text(label)
                .font(.system(size: 21, weight: .regular, design: .rounded))
                .foregroundStyle(isHighlighted ? palette.mauve : palette.text)
        }
        .frame(width: max(22, width), height: height)
        .scaleEffect(isHighlighted && !isSwiping ? 1.07 : 1.0)
        .animation(.easeOut(duration: 0.06), value: isHighlighted)
    }

    private func shiftKeyButton(width: CGFloat, height: CGFloat) -> some View {
        let isActive = model.shiftState != .lowercase
        let iconName: String = {
            switch model.shiftState {
            case .lowercase: return "shift"
            case .shifted: return "shift.fill"
            case .capsLock: return "capslock.fill"
            }
        }()
        return Button(action: onShiftTap) {
            Image(systemName: iconName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isActive ? palette.crust : palette.text)
                .frame(width: max(36, width), height: height)
                .background(
                    isActive ? palette.mauve : palette.mantle,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(isActive ? palette.mauve : palette.surface1.opacity(0.6), lineWidth: 0.8)
                )
        }
    }

    private func deleteKeyButton(width: CGFloat, height: CGFloat) -> some View {
        Image(systemName: "delete.left.fill")
            .font(.system(size: 16))
            .foregroundStyle(palette.red)
            .frame(width: max(36, width), height: height)
            .background(
                isHoldingDelete ? palette.red.opacity(0.25) : palette.mantle,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(palette.surface1.opacity(0.6), lineWidth: 0.8)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                onDeleteTap()
            }
            .onLongPressGesture(minimumDuration: 0.32, pressing: { pressing in
                if pressing {
                    isHoldingDelete = true
                    onDeleteHoldStart()
                } else {
                    isHoldingDelete = false
                    onDeleteHoldEnd()
                }
            }, perform: {})
    }

    // MARK: - Numbers (123) & Symbols (#+=) Grid

    private var numbersAndSymbolsGrid: some View {
        let topRow = (layoutMode == .numbers) ? row1Numbers : row1Symbols
        let midRow = (layoutMode == .numbers) ? row2Numbers : row2Symbols

        return VStack(spacing: 8) {
            HStack(spacing: 5) {
                ForEach(topRow, id: \.self) { sym in
                    symbolKeyButton(sym)
                }
            }

            HStack(spacing: 5) {
                ForEach(midRow, id: \.self) { sym in
                    symbolKeyButton(sym)
                }
            }

            HStack(spacing: 5) {
                Button {
                    layoutMode = (layoutMode == .numbers) ? .symbols : .numbers
                } label: {
                    Text(layoutMode == .numbers ? "#+=" : "123")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.lavender)
                        .frame(width: 48, height: 45)
                        .background(palette.mantle, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.surface1.opacity(0.6), lineWidth: 0.8))
                }

                ForEach(row3Punct, id: \.self) { sym in
                    symbolKeyButton(sym)
                }

                deleteKeyButton(width: 48, height: 45)
            }
        }
        .frame(height: 152)
    }

    private func symbolKeyButton(_ symbol: String) -> some View {
        Button {
            onKeyTap(symbol)
        } label: {
            Text(symbol)
                .font(.system(size: 19, weight: .regular, design: .rounded))
                .foregroundStyle(palette.text)
                .frame(maxWidth: .infinity)
                .frame(height: 45)
                .background(palette.surface0, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .shadow(color: palette.crust.opacity(0.5), radius: 0.5, y: 1)
        }
    }

    // MARK: - Bottom Control Row

    private var bottomControlRow: some View {
        HStack(spacing: 6) {
            // 123 / ABC Switcher
            Button {
                layoutMode = (layoutMode == .letters) ? .numbers : .letters
            } label: {
                Text(layoutMode == .letters ? "123" : "ABC")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.lavender)
                    .frame(width: 50, height: 42)
                    .background(palette.mantle, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.surface1.opacity(0.6), lineWidth: 0.8))
            }

            // Globe (Next Keyboard)
            if model.needsGlobeKey {
                Button(action: onNextKeyboard) {
                    Image(systemName: "globe")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(palette.lavender)
                        .frame(width: 44, height: 42)
                        .background(palette.mantle, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.surface1.opacity(0.6), lineWidth: 0.8))
                }
            }

            // Spacebar
            Button(action: onSpaceTap) {
                Text("space")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.subtext1)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(palette.surface0, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: palette.crust.opacity(0.5), radius: 0.5, y: 1)
            }

            // Return Key
            Button(action: onReturnTap) {
                Text("return")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.crust)
                    .frame(width: 78, height: 42)
                    .background(palette.mauve, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    // MARK: - Touch Geometry Helpers

    private func isActionCorner(_ pt: CGPoint, in size: CGSize, rowHeight: CGFloat, actionWidth: CGFloat) -> Bool {
        let inRow3 = pt.y >= size.height - rowHeight - 4
        guard inRow3 else { return false }
        return pt.x <= actionWidth || pt.x >= size.width - actionWidth
    }

    private func letterAt(_ pt: CGPoint, in size: CGSize) -> Character? {
        let nx = max(0, min(1, pt.x / max(1, size.width)))
        let ny = max(0, min(1, pt.y / max(1, size.height)))
        if ny < 1.0 / 3.0 {
            let idx = min(row1Letters.count - 1, max(0, Int(nx * 10.0)))
            return row1Letters[idx]
        } else if ny < 2.0 / 3.0 {
            let adjusted = (nx - 0.05) * 10.0
            let idx = min(row2Letters.count - 1, max(0, Int(adjusted)))
            return row2Letters[idx]
        } else {
            let adjusted = (nx - 0.15) * 10.0
            let idx = min(row3Letters.count - 1, max(0, Int(adjusted)))
            return row3Letters[idx]
        }
    }

    private func pathDistance(_ pts: [CGPoint]) -> CGFloat {
        guard pts.count >= 2 else { return 0 }
        var total: CGFloat = 0
        for i in 1..<pts.count {
            total += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)
        }
        return total
    }

    private func formatTimer(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
