import AppKit
import SwiftUI

enum CatppuccinFlavor: String, CaseIterable, Identifiable {
    case mocha = "mocha"
    case macchiato = "macchiato"
    case frappe = "frappe"
    case latte = "latte"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .mocha: return "Mocha"
        case .macchiato: return "Macchiato"
        case .frappe: return "Frappé"
        case .latte: return "Latte"
        }
    }

    var isDark: Bool { self != .latte }

    var palette: CatppuccinPalette {
        switch self {
        case .mocha:
            return CatppuccinPalette(
                crust: Color(hex: 0x11111B),
                mantle: Color(hex: 0x181825),
                base: Color(hex: 0x1E1E2E),
                surface0: Color(hex: 0x313244),
                surface1: Color(hex: 0x45475A),
                surface2: Color(hex: 0x585B70),
                overlay0: Color(hex: 0x6C7086),
                overlay1: Color(hex: 0x7F849C),
                subtext0: Color(hex: 0xA6ADC8),
                subtext1: Color(hex: 0xBAC2DE),
                text: Color(hex: 0xCDD6F4),
                rosewater: Color(hex: 0xF5E0DC),
                flamingo: Color(hex: 0xF2CDCD),
                pink: Color(hex: 0xF5C2E7),
                mauve: Color(hex: 0xCBA6F7),
                red: Color(hex: 0xF38BA8),
                maroon: Color(hex: 0xEBA0AC),
                peach: Color(hex: 0xFAB387),
                yellow: Color(hex: 0xF9E2AF),
                green: Color(hex: 0xA6E3A1),
                teal: Color(hex: 0x94E2D5),
                sky: Color(hex: 0x89DCEB),
                sapphire: Color(hex: 0x74C7EC),
                blue: Color(hex: 0x89B4FA),
                lavender: Color(hex: 0xB4BEFE)
            )
        case .macchiato:
            return CatppuccinPalette(
                crust: Color(hex: 0x181926),
                mantle: Color(hex: 0x1E2030),
                base: Color(hex: 0x24273A),
                surface0: Color(hex: 0x363A4F),
                surface1: Color(hex: 0x494D64),
                surface2: Color(hex: 0x5B6078),
                overlay0: Color(hex: 0x6E738D),
                overlay1: Color(hex: 0x8087A2),
                subtext0: Color(hex: 0xA5ADCB),
                subtext1: Color(hex: 0xB8C0E0),
                text: Color(hex: 0xCAD3F5),
                rosewater: Color(hex: 0xF4DBD6),
                flamingo: Color(hex: 0xF0C6C6),
                pink: Color(hex: 0xF5BDE6),
                mauve: Color(hex: 0xC6A0F6),
                red: Color(hex: 0xED8796),
                maroon: Color(hex: 0xEE99A0),
                peach: Color(hex: 0xF5A97F),
                yellow: Color(hex: 0xEED49F),
                green: Color(hex: 0xA6DA95),
                teal: Color(hex: 0x8BD5CA),
                sky: Color(hex: 0x91D7E3),
                sapphire: Color(hex: 0x7DC4E4),
                blue: Color(hex: 0x8AADF4),
                lavender: Color(hex: 0xB7BDF8)
            )
        case .frappe:
            return CatppuccinPalette(
                crust: Color(hex: 0x232634),
                mantle: Color(hex: 0x292C3C),
                base: Color(hex: 0x303446),
                surface0: Color(hex: 0x414559),
                surface1: Color(hex: 0x51576D),
                surface2: Color(hex: 0x626880),
                overlay0: Color(hex: 0x737994),
                overlay1: Color(hex: 0x838BA7),
                subtext0: Color(hex: 0xA5ADCE),
                subtext1: Color(hex: 0xB5BFE2),
                text: Color(hex: 0xC6D0F5),
                rosewater: Color(hex: 0xF2D5CF),
                flamingo: Color(hex: 0xEEBEBE),
                pink: Color(hex: 0xF4B8E4),
                mauve: Color(hex: 0xCA9EE6),
                red: Color(hex: 0xE78284),
                maroon: Color(hex: 0xEA999C),
                peach: Color(hex: 0xEF9F76),
                yellow: Color(hex: 0xE5C890),
                green: Color(hex: 0xA6D189),
                teal: Color(hex: 0x81C8BE),
                sky: Color(hex: 0x99D1DB),
                sapphire: Color(hex: 0x85C1DC),
                blue: Color(hex: 0x8CAAEE),
                lavender: Color(hex: 0xBABBF1)
            )
        case .latte:
            return CatppuccinPalette(
                crust: Color(hex: 0xDCE0E8),
                mantle: Color(hex: 0xE6E9EF),
                base: Color(hex: 0xEFF1F5),
                surface0: Color(hex: 0xCCD0DA),
                surface1: Color(hex: 0xBCC0CC),
                surface2: Color(hex: 0xACB0BE),
                overlay0: Color(hex: 0x9CA0B0),
                overlay1: Color(hex: 0x8C8FA1),
                subtext0: Color(hex: 0x6C6F85),
                subtext1: Color(hex: 0x5C5F77),
                text: Color(hex: 0x4C4F69),
                rosewater: Color(hex: 0xDC8A78),
                flamingo: Color(hex: 0xDD7878),
                pink: Color(hex: 0xEA76CB),
                mauve: Color(hex: 0x8839EF),
                red: Color(hex: 0xD20F39),
                maroon: Color(hex: 0xE64553),
                peach: Color(hex: 0xFE640B),
                yellow: Color(hex: 0xDF8E1D),
                green: Color(hex: 0x40A02B),
                teal: Color(hex: 0x179299),
                sky: Color(hex: 0x04A5E5),
                sapphire: Color(hex: 0x209FB5),
                blue: Color(hex: 0x1E66F5),
                lavender: Color(hex: 0x7287FD)
            )
        }
    }
}

struct CatppuccinPalette {
    let crust: Color
    let mantle: Color
    let base: Color
    let surface0: Color
    let surface1: Color
    let surface2: Color
    let overlay0: Color
    let overlay1: Color
    let subtext0: Color
    let subtext1: Color
    let text: Color
    let rosewater: Color
    let flamingo: Color
    let pink: Color
    let mauve: Color
    let red: Color
    let maroon: Color
    let peach: Color
    let yellow: Color
    let green: Color
    let teal: Color
    let sky: Color
    let sapphire: Color
    let blue: Color
    let lavender: Color

    var accentGradient: LinearGradient {
        LinearGradient(
            colors: [mauve, lavender, sapphire],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var ctaGradient: LinearGradient {
        LinearGradient(
            colors: [mauve, blue],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    var recordGradient: LinearGradient {
        LinearGradient(
            colors: [red, maroon, peach],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

enum AppIconVariant: String, CaseIterable, Identifiable {
    case mocha = "mocha"
    case macchiato = "macchiato"
    case frappe = "frappe"
    case latte = "latte"
    case midnight = "midnight"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .mocha: return "Mocha"
        case .macchiato: return "Macchiato"
        case .frappe: return "Frappé"
        case .latte: return "Latte"
        case .midnight: return "Deep"
        }
    }

    var resourceName: String { "icon-\(rawValue)" }

    func loadNSImage() -> NSImage? {
        if let url = Bundle.main.url(forResource: resourceName, withExtension: "png") {
            return NSImage(contentsOf: url)
        }
        let cwd = FileManager.default.currentDirectoryPath
        let builtPath = "\(cwd)/build/Whisper.app/Contents/Resources/\(resourceName).png"
        if FileManager.default.fileExists(atPath: builtPath) {
            return NSImage(contentsOfFile: builtPath)
        }
        return nil
    }
}

@MainActor
final class ThemeManager: ObservableObject {
    @Published var flavor: CatppuccinFlavor {
        didSet {
            UserDefaults.standard.set(flavor.rawValue, forKey: Self.storageKey)
            applyWindowAppearance()
        }
    }

    @Published var iconVariant: AppIconVariant {
        didSet {
            UserDefaults.standard.set(iconVariant.rawValue, forKey: Self.iconStorageKey)
            applyAppIcon()
        }
    }

    var palette: CatppuccinPalette { flavor.palette }
    var colorScheme: ColorScheme { flavor.isDark ? .dark : .light }

    private static let storageKey = "Whisper.Theme.catppuccinFlavor"
    private static let iconStorageKey = "Whisper.Theme.appIconVariant"

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.storageKey) ?? ""
        self.flavor = CatppuccinFlavor(rawValue: saved) ?? .mocha
        let savedIcon = UserDefaults.standard.string(forKey: Self.iconStorageKey) ?? ""
        self.iconVariant = AppIconVariant(rawValue: savedIcon) ?? .mocha
        applyWindowAppearance()
        applyAppIcon()
    }

    func applyAppIcon() {
        if let img = iconVariant.loadNSImage() {
            NSApp.applicationIconImage = img
        }
    }

    func applyWindowAppearance() {
        let appearanceName: NSAppearance.Name = flavor.isDark ? .darkAqua : .aqua
        NSApp.appearance = NSAppearance(named: appearanceName)
        let bgColor = NSColor(palette.crust)
        for window in NSApp.windows where !(window is NSPanel) {
            window.appearance = NSAppearance(named: appearanceName)
            window.backgroundColor = bgColor
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

/// Configures the hosting macOS window for seamless transparent titlebar chrome.
struct WindowChromeConfigurator: NSViewRepresentable {
    let backgroundColor: Color
    let isDark: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            configure(window: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            configure(window: nsView.window)
        }
    }

    private func configure(window: NSWindow?) {
        guard let window else { return }
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.styleMask.insert(.fullSizeContentView)
        window.isMovableByWindowBackground = true
        window.backgroundColor = NSColor(backgroundColor)
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    }
}
