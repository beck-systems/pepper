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
    @State private var activeHoverKey: Character? = nil
    @State private var isSwiping: Bool = false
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

                // Native 120Hz UIKit Touch + Glowing Catppuccin Swipe Trail Overlay.
                // Passes touches on Shift & Backspace corners straight through to the buttons below.
                SwipeTouchOverlay(
                    rowHeight: keyHeight,
                    actionCornerWidth: unitWidth * 1.48,
                    startColor: UIColor(palette.mauve),
                    endColor: UIColor(palette.sapphire),
                    onHoverChanged: { pt in
                        if let pt {
                            activeHoverKey = letterAt(pt, in: gridSize)
                        } else {
                            activeHoverKey = nil
                        }
                    },
                    onSwipingChanged: { swiping in
                        if isSwiping != swiping {
                            isSwiping = swiping
                        }
                    },
                    onTap: { pt in
                        if let ch = letterAt(pt, in: gridSize) {
                            let str = model.shiftState.isUpper ? String(ch).uppercased() : String(ch)
                            onKeyTap(str)
                        }
                    },
                    onSwipeFinished: { rawPoints in
                        let normalized = rawPoints.map { pt in
                            CGPoint(
                                x: max(0, min(1, pt.x / max(1, gridSize.width))),
                                y: max(0, min(1, pt.y / max(1, gridSize.height)))
                            )
                        }
                        onSwipeComplete(normalized)
                    }
                )
            }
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

    private func formatTimer(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Native UIKit 120Hz Touch + Glowing Swipe Trail View

private struct SwipeTouchOverlay: UIViewRepresentable {
    let rowHeight: CGFloat
    let actionCornerWidth: CGFloat
    let startColor: UIColor
    let endColor: UIColor
    let onHoverChanged: (CGPoint?) -> Void
    let onSwipingChanged: (Bool) -> Void
    let onTap: (CGPoint) -> Void
    let onSwipeFinished: ([CGPoint]) -> Void

    func makeUIView(context: Context) -> SwipeCanvasUIView {
        let view = SwipeCanvasUIView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isMultipleTouchEnabled = false
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ uiView: SwipeCanvasUIView, context: Context) {
        uiView.rowHeight = rowHeight
        uiView.actionCornerWidth = actionCornerWidth
        uiView.startColor = startColor
        uiView.endColor = endColor
        uiView.onHoverChanged = onHoverChanged
        uiView.onSwipingChanged = onSwipingChanged
        uiView.onTap = onTap
        uiView.onSwipeFinished = onSwipeFinished
    }
}

private final class SwipeCanvasUIView: UIView {
    var rowHeight: CGFloat = 46
    var actionCornerWidth: CGFloat = 52
    var startColor: UIColor = .systemPurple
    var endColor: UIColor = .systemCyan
    var onHoverChanged: ((CGPoint?) -> Void)?
    var onSwipingChanged: ((Bool) -> Void)?
    var onTap: ((CGPoint) -> Void)?
    var onSwipeFinished: (([CGPoint]) -> Void)?

    private var points: [CGPoint] = []
    private var totalTravel: CGFloat = 0
    private var swiping: Bool = false

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // Let taps on Shift (bottom-left) and Backspace (bottom-right) fall straight through to their buttons.
        guard bounds.contains(point) else { return false }
        let inBottomRow = point.y >= bounds.height - rowHeight - 4
        if inBottomRow && (point.x <= actionCornerWidth || point.x >= bounds.width - actionCornerWidth) {
            return false
        }
        return true
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let pt = touch.location(in: self)
        points = [pt]
        totalTravel = 0
        swiping = false
        onHoverChanged?(pt)
        onSwipingChanged?(false)
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let pt = touch.location(in: self)
        if let prev = points.last {
            let d = hypot(pt.x - prev.x, pt.y - prev.y)
            if d >= 2.0 && points.count < 600 {
                totalTravel += d
                points.append(pt)
            }
        } else {
            points = [pt]
        }

        if !swiping && totalTravel >= 14.0 {
            swiping = true
            onSwipingChanged?(true)
        }
        onHoverChanged?(pt)
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let endPt = touches.first?.location(in: self) ?? points.last
        let capturedPoints = points
        let wasSwiping = swiping

        points = []
        totalTravel = 0
        swiping = false
        onHoverChanged?(nil)
        onSwipingChanged?(false)
        setNeedsDisplay()

        if wasSwiping && capturedPoints.count >= 3 {
            onSwipeFinished?(capturedPoints)
        } else if let endPt {
            onTap?(endPt)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        points = []
        totalTravel = 0
        swiping = false
        onHoverChanged?(nil)
        onSwipingChanged?(false)
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard swiping, points.count >= 2, let ctx = UIGraphicsGetCurrentContext() else { return }

        // Only draw the most recent ~36 points as a sleek comet tail while keeping full path for decoding
        let tail = points.count > 36 ? Array(points.suffix(36)) : points
        let count = tail.count

        var r1: CGFloat = 0.8, g1: CGFloat = 0.65, b1: CGFloat = 0.97, a1: CGFloat = 1
        var r2: CGFloat = 0.45, g2: CGFloat = 0.78, b2: CGFloat = 0.93, a2: CGFloat = 1
        startColor.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        endColor.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)

        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        for i in 1..<count {
            let t = CGFloat(i) / CGFloat(max(1, count - 1))
            let r = r1 + (r2 - r1) * t
            let g = g1 + (g2 - g1) * t
            let b = b1 + (b2 - b1) * t

            let p0 = tail[i - 1]
            let p1 = tail[i]

            // Soft outer glow
            ctx.setStrokeColor(UIColor(red: r, green: g, blue: b, alpha: 0.28 * t).cgColor)
            ctx.setLineWidth(4.0 + t * 11.0)
            ctx.beginPath()
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.strokePath()

            // Crisp bright inner core
            ctx.setStrokeColor(UIColor(red: r, green: g, blue: b, alpha: 0.45 + 0.55 * t).cgColor)
            ctx.setLineWidth(1.8 + t * 5.2)
            ctx.beginPath()
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.strokePath()
        }
    }
}
